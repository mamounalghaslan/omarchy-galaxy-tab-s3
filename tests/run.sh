#!/usr/bin/env bash
# Tests for the backup and restore scripts. No tablet needed. Usage: tests/run.sh [test name]
set -u
HERE=$(cd "$(dirname "$0")" && pwd); S=$HERE/../scripts
fail() { echo "    $*"; exit 1; }

setup() {	# a fake tablet with the given partitions, 64 KiB each
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
	export FAKE_DEV=$D/tab ADB=$HERE/fake-adb TAB_SYS=$D/tab/sys TAB_DEV=$D/tab/dev
	mkdir -p "$TAB_SYS" "$TAB_DEV"
	head -c 32768 /dev/urandom > "$TAB_DEV/mmcblk0"
	local i=0 n
	for n in "$@"; do
		i=$((i + 1)); mkdir "$TAB_SYS/mmcblk0p$i"
		head -c 65536 /dev/urandom > "$TAB_DEV/$n"
		echo 128 > "$TAB_SYS/mmcblk0p$i/size"
		printf 'DEVNAME=%s\nPARTNAME=%s\n' "$n" "$n" > "$TAB_SYS/mmcblk0p$i/uevent"
	done
	O=$D/out
}
hash_of() { sha256sum < "$1" | cut -d' ' -f1; }
no_writes() { [ ! -e "$FAKE_DEV/writes.log" ] || fail "wrote to the tablet: $(cat "$FAKE_DEV/writes.log")"; }
backup() { bash "$S/backup.sh" "$O" > "$D/log" 2>&1; }
restore() { bash "$S/restore.sh" "$O" "$@" > "$D/log" 2>&1; }

t_backup_all() {
	setup boot efs system userdata
	backup || fail "exit $?: $(cat "$D/log")"
	for n in boot efs system; do
		[ "$(hash_of "$O/$n.img")" = "$(hash_of "$TAB_DEV/$n")" ] || fail "$n differs"
	done
	[ ! -e "$O/userdata.img" ] || fail "userdata was dumped"
	(cd "$O" && sha256sum --quiet -c SHA256SUMS) || fail "SHA256SUMS"
	[ "$(grep -c '\.img$' "$O/SHA256SUMS")" = 3 ] || fail "SHA256SUMS lists the wrong images"
	[ "$(stat -c %a "$O")" = 700 ] || fail "folder mode $(stat -c %a "$O")"
	[ "$(stat -c %s "$O/gpt-primary.bin")" = 17408 ] || fail "gpt-primary.bin"
	grep -q "^efs $TAB_DEV/efs 65536$" "$O/partitions.txt" || fail "partitions.txt"
	no_writes
}
t_backup_truncated() {
	setup boot efs
	FAKE_FAIL=efs backup && fail "reported success"
	[ ! -e "$O/efs.img" ] || fail "a partial efs.img passes as a backup"
	! grep -q efs "$O/SHA256SUMS" || fail "efs listed in SHA256SUMS"
	grep -q 'FAILED.*efs' "$D/log" || fail "efs not named as failed"
	[ -e "$O/boot.img" ] || fail "the other partition was not saved"
}
t_backup_resumes() {
	setup boot efs
	FAKE_FAIL=efs backup && fail "first run reported success"
	backup || fail "second run failed: $(cat "$D/log")"
	(cd "$O" && sha256sum --quiet -c SHA256SUMS) || fail "SHA256SUMS"
	[ "$(sort "$O/SHA256SUMS" | uniq -d | wc -l)" = 0 ] || fail "duplicate lines in SHA256SUMS"
	[ "$(grep -c '\.img$' "$O/SHA256SUMS")" = 2 ] || fail "SHA256SUMS incomplete"
}
t_backup_mutating_once() {
	setup system
	FAKE_MUTATE=system:1 backup || fail "did not retry: $(cat "$D/log")"
	[ "$(hash_of "$O/system.img")" = "$(hash_of "$TAB_DEV/system")" ] || fail "saved a stale image"
}
t_backup_mutating_always() {
	setup system
	FAKE_MUTATE=system:9 backup && fail "accepted a partition that kept changing"
	[ ! -e "$O/system.img" ] || fail "kept an inconsistent image"
	grep -q 'FAILED.*system' "$D/log" || fail "system not named as failed"
}
refused_early() {	# backup must fail with 1 and read nothing
	backup; [ $? = 1 ] || fail "exit code"
	[ ! -e "$O/boot.img" ] || fail "read a partition anyway"
}
t_backup_wrong_model() { setup boot; export FAKE_MODEL=gts3lwifi; refused_early; }
t_backup_two_devices() { setup boot; export FAKE_DEVICES=2; refused_early; }
t_backup_no_root() { setup boot; export FAKE_UID=2000; refused_early; }
t_backup_wifi_file() {
	setup system
	mkdir -p "$D/root/system/vendor/firmware"; echo board-data > "$D/root/system/vendor/firmware/bdwlan30.bin"
	truncate -s 8M "$TAB_DEV/system"; mke2fs -q -F -t ext4 -d "$D/root" "$TAB_DEV/system" 8M 2> /dev/null
	echo 16384 > "$TAB_SYS/mmcblk0p1/size"
	backup || fail "exit $?: $(cat "$D/log")"
	[ "$(cat "$O/bdwlan30.bin")" = board-data ] || fail "bdwlan30.bin not extracted"
}

t_backup_never_overwrites() {	# a second run after the tablet has changed
	setup boot efs
	backup || fail "first run: $(cat "$D/log")"
	local good; good=$(hash_of "$O/efs.img")
	head -c 65536 /dev/urandom > "$TAB_DEV/efs"
	backup && fail "reported success although efs no longer matches"
	[ "$(hash_of "$O/efs.img")" = "$good" ] || fail "the good efs image was replaced or removed"
	(cd "$O" && sha256sum --quiet -c SHA256SUMS) || fail "SHA256SUMS"
	[ "$(grep -c '\.img$' "$O/SHA256SUMS")" = 2 ] || fail "SHA256SUMS lost an image"
	grep -q 'new folder' "$D/log" || fail "does not say what to do"
}

t_backup_retries_partition_table() {
	setup boot
	mkdir -p "$O"; printf short > "$O/gpt-primary.bin"
	backup || fail "exit $?: $(cat "$D/log")"
	[ "$(stat -c %s "$O/gpt-primary.bin")" = 17408 ] || fail "kept the cut-off copy"
}

t_restore_refuses() {
	setup boot efs persist modem misc userdata
	backup || fail "backup: $(cat "$D/log")"
	cp "$O/boot.img" "$O/userdata.img"
	for n in efs persist modem misc userdata nonsense; do
		restore "$n" "--yes-write-$n"; [ $? = 2 ] || fail "$n: exit code"
	done
	no_writes
}
t_restore_needs_flag() {
	setup boot recovery; backup || fail backup
	restore boot; [ $? = 2 ] || fail "no flag: exit code"
	restore boot --yes-write-recovery; [ $? = 2 ] || fail "another partition's flag: exit code"
	no_writes
}
t_restore_damaged_image() {
	setup boot; backup || fail backup
	printf x | dd of="$O/boot.img" conv=notrunc 2> /dev/null
	restore boot --yes-write-boot; [ $? = 1 ] || fail "exit code"
	no_writes
}
t_restore_unlisted_image() {
	setup boot; backup || fail backup
	sed -i '/boot/d' "$O/SHA256SUMS"
	restore boot --yes-write-boot; [ $? = 1 ] || fail "exit code"
	no_writes
}
t_restore_wrong_size() {
	setup boot; backup || fail backup
	echo 256 > "$TAB_SYS/mmcblk0p1/size"
	restore boot --yes-write-boot; [ $? = 1 ] || fail "exit code"
	no_writes
}
t_restore_wrong_model() {
	setup boot; backup || fail backup
	FAKE_MODEL=gts3lwifi restore boot --yes-write-boot; [ $? = 1 ] || fail "exit code"
	no_writes
}
t_restore_mounted() {
	setup system; backup || fail backup
	export TAB_MOUNTS=$D/mounts; echo "$TAB_DEV/system / ext4 ro 0 0" > "$TAB_MOUNTS"
	restore system --yes-write-system; [ $? = 1 ] || fail "exit code"
	no_writes
}
t_restore_mounted_by_name() {	# how LineageOS lists its mounts
	setup system; backup || fail backup
	export TAB_MOUNTS=$D/mounts; echo "/dev/block/platform/soc/7464900.sdhci/by-name/system / ext4 ro 0 0" > "$TAB_MOUNTS"
	restore system --yes-write-system; [ $? = 1 ] || fail "exit code"
	no_writes
}
t_sizes_over_2_gib() {
	setup system; echo 8192000 > "$TAB_SYS/mmcblk0p1/size"
	got=$(. "$S/lib.sh"; part_list)
	[ "$got" = "system $TAB_DEV/system 4194304000" ] || fail "got: $got"
}
t_restore_ok() {
	setup boot efs; backup || fail backup
	local efs; efs=$(hash_of "$TAB_DEV/efs")
	head -c 65536 /dev/urandom > "$TAB_DEV/boot"
	restore boot --yes-write-boot || fail "exit $?: $(cat "$D/log")"
	[ "$(hash_of "$TAB_DEV/boot")" = "$(hash_of "$O/boot.img")" ] || fail "boot differs from the backup"
	[ "$(hash_of "$TAB_DEV/efs")" = "$efs" ] || fail "efs was touched"
}
t_restore_bad_write() {
	setup boot; backup || fail backup
	FAKE_BADWRITE=boot restore boot --yes-write-boot; [ $? = 1 ] || fail "a corrupted write passed"
}

# the packages for the tablet, built by scripts/build-packages.sh
PKG=$S/../downloads/packages
pkg_file() { ls "$PKG"/$1-[0-9]*-aarch64.pkg.tar.zst 2> /dev/null | tail -1 | grep . || fail "$1 is not built"; }
pkg_unpack() { local f; f=$(pkg_file "$1") || { echo "$f"; exit 1; }; D=$(mktemp -d); trap 'rm -rf "$D"' EXIT; bsdtar -xf "$f" -C "$D" || fail unpack; }

t_kernel_package_has_msm_and_no_boot_files() {
	pkg_unpack linux-gts3
	[ -f "$D/usr/lib/modules/7.3.1/kernel/drivers/gpu/drm/msm/msm.ko.zst" ] || fail "no display driver"
	[ "$(hash_of "$D/usr/lib/gts3/kernel/vmlinuz")" = 8f651ecd5d59dfdb3df238df1e65f1fad00bdb648d8e1bd2a471f79313bf4d0f ] || fail "not the kernel Nura runs"
	[ "$(hash_of "$D/usr/lib/gts3/kernel/msm8996-samsung-gts3llte.dtb")" = dbc2458ac4379be33486ab0820bac3e4e54326256c6bcd2847b32771231d079e ] || fail "not the device tree Nura uses"
	[ ! -e "$D/boot" ] && [ ! -e "$D/lib" ] || fail "files in /boot or /lib"
	[ ! -e "$D/.INSTALL" ] || fail "has an install script"
}
t_support_package_mounts_efs_readonly_noload() {	# runs the real programs with a stand-in for mount
	pkg_unpack gts3-support
	mkdir -p "$D"/{bin,parts,fw}; touch "$D"/parts/{efs,apnhlos,modem,system} "$D/capacity_max"
	printf '#!/bin/sh\necho "$@" >> "%s/mounts"\n' "$D" > "$D/bin/mount"
	printf '#!/bin/sh\n' > "$D/bin/umount"; printf '#!/bin/sh\n' > "$D/bin/btmgmt"; chmod +x "$D"/bin/*
	local f found; found=$(grep -rlE 'by-partlabel' "$D/usr" --include='gts3-*' --exclude='*.service' | sort)
	[ "$(sed 's|.*/||' <<< "$found" | xargs)" = "gts3-bdaddr gts3-firmware gts3-battery-scale" ] || fail "programs that open partitions: $found"
	for f in $found; do
		sed -e "s|/dev/disk/by-partlabel|$D/parts|g; s|/lib/firmware/updates|$D/fw|; s|/sys/class/power_supply/sm5705-battery|$D|; s|/var/lib/gts3-battery|$D/none|; s|\[ -b |[ -e |" "$f" > "$D/prog"
		: > "$D/mounts"; PATH=$D/bin:$PATH sh "$D/prog" restore > /dev/null 2>&1
		grep -q "parts/efs" "$D/mounts" || fail "${f##*/} never mounted efs in this test"
		! grep "parts/efs" "$D/mounts" | grep -v -- '-o ro,noload ' || fail "${f##*/} mounts efs without ro,noload"
		! grep -v -- '-o ro' "$D/mounts" || fail "${f##*/} mounts something writable"
	done
}
t_support_package_has_no_recovery_done_or_rmtfs() {
	pkg_unpack gts3-support
	local bad; bad=$(find "$D" | grep -E 'recovery-done|rmtfs|tqftpserv|gnss|waydroid|greeter-sleep|charger') && fail "$bad"
	! grep -rnE '^[^#]*(by-partlabel/|mount_part )(misc|modemst|fsg|fsc|persist)' "$D/usr" || fail "touches partitions it must not"
	[ -f "$D/usr/lib/udev/rules.d/61-gts3-accel.rules" ] || fail "no rotation rule"
	file "$D/usr/lib/ladspa/gts3_speaker.so" | grep -q 'ARM aarch64' || fail "speaker plugin is not for ARM"
}

# the start and size of the tablet's real partitions (the same on every SM-T825)
SPANS="a:1163264:8192000 b:9355264:409600 c:9764864:81920 d:9846784:51224543"
SUP=$S/../packages/gts3-support
table() { (gts3_segs=$1; . "$SUP/initcpio-hook"; gts3_table "$2" "$3"); }

t_mapping_table_matches_tablet() {	# "dmsetup table" on the tablet, under Nura
	local want='0 7141376 linear a 1050624
7141376 409600 linear b 0
7550976 81920 linear c 0
7632896 51224504 linear d 0' got
	got=$(table "$SPANS" $((1163264 + 1050624)) 58857400) || fail "exit $?"
	[ "$got" = "$want" ] || fail "root: $got"
	got=$(table "$SPANS" $((1163264 + 2048)) 1048576) || fail "exit $?"
	[ "$got" = "0 1048576 linear a 2048" ] || fail "boot: $got"
}
t_mapping_refuses_gap_between_partitions() {
	table "a:1163264:8192000 c:9764864:81920 d:9846784:51224543" 2213888 58857400 > /dev/null; [ $? = 1 ] || fail "mapped across a gap"
	table "$SPANS" 2213888 58857500 > /dev/null; [ $? = 1 ] || fail "mapped past the last partition"
	table "$SPANS" 1000 2000 > /dev/null; [ $? = 1 ] || fail "mapped before the first partition"
}

mkboot_setup() {	# a /boot with a working set, and a stand-in mkinitcpio that "builds" the names in $LIST
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
	mkdir -p "$D"/{bin,kernel,boot/gts3/omarchy}
	echo old | tee "$D"/boot/gts3/omarchy/{vmlinuz,initramfs,gts3.dtb} > /dev/null
	echo new | tee "$D"/kernel/{vmlinuz,msm8996-samsung-gts3llte.dtb} > /dev/null; echo 7.3.1 > "$D/kernel/version"
	LIST='hooks/gts3 usr/bin/dmsetup usr/bin/losetup usr/lib/modules/7.3.1/kernel/msm.ko usr/lib/modules/7.3.1/kernel/panel-samsung-ams968hh01.ko'
	printf '#!/bin/bash\nwhile [ "$1" != -g ]; do shift; done; tr " " "\\n" <<< "$LIST" > "$2"; exit ${MKINITCPIO_EXIT:-0}\n' > "$D/bin/mkinitcpio"
	printf '#!/bin/bash\ncat "${@: -1}"\n' > "$D/bin/lsinitcpio"
	chmod +x "$D"/bin/*
}
mkboot() { LIST=$LIST PATH=$D/bin:$PATH GTS3_KERNEL=$D/kernel GTS3_BOOT=$D/boot bash "$SUP/gts3-mkboot" > "$D/log" 2>&1; }
mkboot_refused() {
	mkboot && fail "accepted it"
	grep -q "$1" "$D/log" || fail "reason not named: $(cat "$D/log")"
	[ "$(cat "$D"/boot/gts3/omarchy/* | sort -u)" = old ] || fail "the working files changed"
	[ "$(ls "$D/boot/gts3")" = omarchy ] || fail "left behind: $(ls "$D/boot/gts3" | xargs)"
}
t_mkboot_keeps_old_image_when_new_lacks_hook() { mkboot_setup; LIST=${LIST/hooks\/gts3/}; mkboot_refused hooks/gts3; }
t_mkboot_keeps_old_image_when_new_lacks_msm() { mkboot_setup; LIST=${LIST/msm.ko/x.ko}; mkboot_refused msm.ko; }
t_mkboot_keeps_old_image_when_mkinitcpio_fails() { mkboot_setup; export MKINITCPIO_EXIT=1; mkboot_refused mkinitcpio; }
t_mkboot_replaces_and_keeps_previous() {
	mkboot_setup; mkboot || fail "exit $?: $(cat "$D/log")"
	[ "$(cat "$D/boot/gts3/omarchy/vmlinuz" "$D/boot/gts3/omarchy/gts3.dtb" | sort -u)" = new ] || fail "kernel not replaced"
	grep -q hooks/gts3 "$D/boot/gts3/omarchy/initramfs" || fail "startup image not replaced"
	[ "$(cat "$D"/boot/gts3/omarchy-previous/* | sort -u)" = old ] || fail "previous files not kept"
	mkboot || fail "second run"
	grep -q hooks/gts3 "$D/boot/gts3/omarchy-previous/initramfs" || fail "previous not updated"
	[ "$(ls "$D/boot/gts3" | xargs)" = "omarchy omarchy-previous" ] || fail "left behind: $(ls "$D/boot/gts3" | xargs)"
}

undo_setup() {	# a fake btrfs drive in $D/top; $1: the subvolume the system runs from
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
	mkdir -p "$D"/{bin,run} "$D"/top/{@,@home,@undo} "$D"/boot/gts3/omarchy
	echo now > "$D/top/@/state"; echo older > "$D/top/@undo/state"; echo now > "$D/boot/gts3/omarchy/initramfs"; echo mine > "$D/top/@home/file"
	printf '#!/bin/bash\n[ "${@: -2:1}" = FSTYPE ] && echo ${FSTYPE:-btrfs} || echo "$ROOT_SUBVOL"\n' > "$D/bin/findmnt"
	cat > "$D/bin/btrfs" <<-'F'
		#!/bin/bash
		echo "$*" >> "$LOG"
		[ -z "${BTRFS_FAIL:-}" ] || exit 1
		case "$1 $2" in
		"subvolume snapshot") [ ! -e "$4" ] && cp -r "$3" "$4" ;;
		"subvolume delete") shift 2; [ "$1" != -R ] || shift; rm -r "$1" ;;
		*) exit 9 ;;
		esac
	F
	chmod +x "$D"/bin/*; export LOG=$D/log ROOT_SUBVOL=/$1 GTS3_TOP=$D/top GTS3_RUN=$D/run GTS3_BOOT=$D/boot
}
undo() { PATH=$D/bin:$PATH bash "$SUP/gts3-undo" "$@" > "$D/out" 2>&1; }
state() { cat "$D/top/$1/state"; }

t_undo_taken_once_per_start() {
	undo_setup @
	undo take || fail "exit $?: $(cat "$D/out")"
	[ "$(state @undo)" = now ] || fail "copy not taken"
	[ "$(cat "$D/boot/gts3/omarchy-undo/initramfs")" = now ] || fail "startup files not copied"
	echo half-updated > "$D/top/@/state"
	undo take || fail "second run failed"
	[ "$(state @undo)" = now ] || fail "a second transaction replaced the good copy"
	[ "$(ls "$D/top" | xargs)" = "@ @home @undo" ] || fail "left behind: $(ls "$D/top" | xargs)"
}
t_undo_replaced_only_after_new_copy_exists() {
	undo_setup @; export BTRFS_FAIL=1
	undo take; [ $? = 1 ] || fail "a failed copy did not stop the update"
	[ "$(state @undo)" = older ] || fail "the old copy is gone"
	unset BTRFS_FAIL; : > "$LOG"; undo take || fail "retry failed: $(cat "$D/out")"
	head -1 "$LOG" | grep -q '^subvolume snapshot' || fail "deleted before copying: $(cat "$LOG")"
}
t_undo_skipped_quietly_when_root_is_not_btrfs() {
	undo_setup @; FSTYPE=ext4 undo take || fail "exit $?"
	[ ! -s "$D/out" ] && [ ! -e "$LOG" ] || fail "did something: $(cat "$D/out")"
	ROOT_SUBVOL=/@undo undo take || fail "exit $? from the undo system"
	[ "$(state @undo)" = older ] || fail "overwrote the system it runs from"
}
t_keep_refuses_from_normal_system() {
	undo_setup @; undo keep; [ $? = 1 ] || fail "accepted"
	[ ! -e "$LOG" ] && [ "$(state @)" = now ] || fail "changed something"
}
t_keep_makes_undo_system_the_normal_one() {
	undo_setup @undo; mkdir "$D/boot/gts3/omarchy-undo"; echo older > "$D/boot/gts3/omarchy-undo/initramfs"
	undo keep || fail "exit $?: $(cat "$D/out")"
	[ "$(state @)" = older ] && [ "$(state @undo)" = older ] || fail "not kept: $(state @)"
	[ "$(cat "$D/boot/gts3/omarchy/initramfs")" = older ] || fail "startup files not restored"
	[ "$(cat "$D/top/@home/file")" = mine ] || fail "touched personal files"
	[ "$(ls "$D/top" | xargs)" = "@ @home @undo" ] || fail "left behind: $(ls "$D/top" | xargs)"
}
t_pacman_conf_setting_restored_once() {
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT; export GTS3_PACMAN_CONF=$D/pacman.conf
	printf '#DisableSandboxFilesystem\n[options]\nColor\n[core]\nServer = x\n' > "$D/pacman.conf"
	bash "$SUP/gts3-pacman-conf" || fail "exit $?"; bash "$SUP/gts3-pacman-conf" || fail "exit $?"
	[ "$(grep -c '^DisableSandboxFilesystem$' "$D/pacman.conf")" = 1 ] || fail "$(cat "$D/pacman.conf")"
	[ "$(pacman-conf --config "$D/pacman.conf" 2> /dev/null | grep -c DisableSandboxFilesystem)" = 1 ] || fail "pacman does not see it"
	[ "$(grep -v '^DisableSandboxFilesystem$' "$D/pacman.conf")" = "$(printf '#DisableSandboxFilesystem\n[options]\nColor\n[core]\nServer = x')" ] || fail "changed other lines"
	[ "$(stat -c %a "$D/pacman.conf")" = 644 ] || fail "mode"
}

pass=0 bad=0
for t in $(declare -F | awk '{print $3}' | grep '^t_'); do
	[ -z "${1:-}" ] || [ "$t" = "t_$1" ] || continue
	if msg=$( ($t) 2>&1); then echo "ok   ${t#t_}"; pass=$((pass + 1))
	else echo "FAIL ${t#t_}"; echo "$msg"; bad=$((bad + 1)); fi
done
echo "$pass passed, $bad failed"
[ "$bad" = 0 ] && [ "$pass" -gt 0 ]
