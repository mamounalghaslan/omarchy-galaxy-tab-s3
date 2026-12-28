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

# the finished system, built by scripts/build-rootfs.sh
rootfs_list() {
	local f=$S/../downloads/omarchy/rootfs.tar.zst
	[ -f "$f" ] || fail "the system is not built"
	[ "$f.list" -nt "$f" ] || tar --zstd --xattrs --xattrs-include='*' -tvvf "$f" > "$f.list" || fail "cannot read it"
	LISTING=$f.list ROOTFS=$f
}
rootfs_cat() { tar --zstd -xOf "$ROOTFS" "$@"; }
t_rootfs_has_tablet_packages_and_no_forbidden_ones() {
	rootfs_list
	local names p; names=$(grep -oP '\./var/lib/pacman/local/\K[^/]+(?=-[^-/]+-[^-/]+/desc$)' "$LISTING")
	[ "$(wc -l <<< "$names")" -gt 500 ] || fail "only $(wc -l <<< "$names") packages"
	for p in omarchy omarchy-settings hyprland quickshell squeekboard chromium foot neovim linux-gts3 gts3-support iio-sensor-proxy zram-generator pipewire-pulse; do
		grep -qx "$p" <<< "$names" || fail "no $p"
	done
	! grep -xE 'linux|linux-aarch64|linux-omarchy.*|omarchy-boot.*|limine.*|rmtfs.*|fcitx5.*|snapper|docker.*' <<< "$names" || fail "forbidden"
}
t_rootfs_is_ready_to_start() {
	rootfs_list; local f
	for f in ./etc/systemd/{system/user.slice.d/zz,zram-generator.conf.d/95}-omarchy-low-memory.conf \
		./boot/gts3/omarchy/{vmlinuz,initramfs,gts3.dtb} ./usr/lib/systemd/systemd ./etc/greetd/config.toml ./etc/fstab \
		./etc/systemd/system/{display-manager.service,multi-user.target.wants/{NetworkManager,sshd,ufw}.service,bluetooth.target.wants/bluetooth.service}; do
		grep -qF " $f" "$LISTING" || fail "no $f"
	done
	grep -A2 ' ./usr/bin/newuidmap$' "$LISTING" | grep -q security.capability || fail "newuidmap lost its file capability"
	! grep -E ' \./(dev|proc|run|tmp)/.' "$LISTING" | head -3 | grep . || fail "leftovers"
	f=$(rootfs_cat ./etc/pacman.conf); grep -q '^DisableSandboxFilesystem$' <<< "$f" || fail "pacman setting"
	grep -q '^SigLevel *= *Required' <<< "$f" || fail "signature checks are off"
	! rootfs_cat ./etc/shadow | awk -F: '$2 !~ /^[!*]/' | grep -q . || fail "an account has a password or needs none"
}

desk_setup() {	# stand-ins for what the desktop helpers call; each call is logged
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT; mkdir -p "$D"/{bin,run,state,home}
	local c; for c in systemctl hyprctl omarchy-hyprland-monitor-rotate busctl; do
		printf '#!/bin/bash\necho "%s $*" >> "%s/log"\n[ "%s $1" != "busctl --user" ] || [ "$2" != get-property ] || echo "b ${VISIBLE:-false}"\n' $c "$D" $c > "$D/bin/$c"
	done
	chmod +x "$D"/bin/*; : > "$D/log"
	export HOME=$D/home XDG_STATE_HOME=$D/state XDG_RUNTIME_DIR=$D/run GTS3_RESUMED=$D/resumed GTS3_UPTIME=$D/uptime GTS3_ONLINE=$D/online
	echo "1000.50 900" > "$D/uptime"; echo 0 > "$D/online"
	# time passes: $NAPS steps in the idle loop, and then somebody touches the tablet
	cat > "$D/bin/sleep" <<-'F'
		#!/bin/bash
		D=$(dirname "$(dirname "$0")"); echo x >> "$D/naps"; n=$(wc -l < "$D/naps")
		[ "$n" != "${UNPLUG_AT:-}" ] || echo 0 > "$D/online"
		[ "$n" -lt "${NAPS:-1}" ] || rm -f "$D/run/gts3-idle"
	F
	chmod +x "$D/bin/sleep"
}
desk() { local p=$1; shift; PATH=$D/bin:$PATH bash "$SUP/$p" "$@" > "$D/out" 2>&1; }
did() { grep -q "$1" "$D/log"; }

t_power_key_sleeps_but_not_right_after_waking() {
	desk_setup; desk gts3-power key; did 'systemctl suspend' || fail "did not sleep"
	: > "$D/log"; echo 998.10 > "$D/resumed"; desk gts3-power key; ! did suspend || fail "the press that woke it put it back to sleep"
	echo 990.10 > "$D/resumed"; desk gts3-power key; did suspend || fail "ignored a later press"
}
t_power_key_only_wakes_a_dark_screen() {
	desk_setup; desk gts3-power screen-off; did 'dpms' || fail "screen not switched off: $(cat "$D/log")"
	: > "$D/log"; desk gts3-power key; ! did suspend || fail "slept instead of waking the screen"
	desk gts3-power screen-on; echo "1001.0 900" > "$D/uptime"; : > "$D/log"
	desk gts3-power key; ! did suspend || fail "the press that lit the screen also put it to sleep"
	echo "1010.0 900" > "$D/uptime"; desk gts3-power key; did suspend || fail "ignored a later press"
}
t_idle_sleep_only_on_battery_and_unless_told_to_stay_awake() {
	desk_setup; desk gts3-power idle; did suspend || fail "did not sleep on battery"
	: > "$D/log"; echo 1 > "$D/online"; desk gts3-power idle; ! did suspend || fail "slept on the charger"
	echo 0 > "$D/online"; mkdir -p "$D/home/.local/state/omarchy/indicators"; : > "$D/home/.local/state/omarchy/indicators/stay-awake"
	desk gts3-power idle; desk gts3-power screen-off; [ ! -s "$D/log" ] || fail "ignored Stay Awake: $(cat "$D/log")"
}
t_idle_sleeps_later_when_unplugged_or_woken_by_accident() {
	desk_setup; echo 1 > "$D/online"; UNPLUG_AT=3 NAPS=5 desk gts3-power idle
	did suspend || fail "unplugged after the idle time, and it never slept"
	desk_setup; NAPS=80 desk gts3-power idle
	[ "$(grep -c suspend "$D/log")" -gt 1 ] || fail "woken without a touch, and it stayed awake"
	desk_setup; NAPS=80 desk gts3-power idle; grep -A1 suspend "$D/log" | grep -q 'dpms.*on' || fail "woke up with a dark screen"
}
t_rotation_turns_screen_and_touch_together() {
	desk_setup; desk gts3-rotate apply left-up || fail "exit $?: $(cat "$D/out")"
	did 'omarchy-hyprland-monitor-rotate 90' || fail "screen: $(cat "$D/log")"
	did 'hyprctl eval.*touchdevice.*transform = 1' || fail "touch: $(cat "$D/log")"
	did 'tablet.*transform = 1' || fail "pen: $(cat "$D/log")"
	[ "$(cat "$D/state/gts3/transform")" = 1 ] || fail "not remembered for a reload"
	: > "$D/log"; desk gts3-rotate apply undefined; [ ! -s "$D/log" ] || fail "lying flat turned the screen"
}
t_rotation_lock_holds_and_catches_up() {
	desk_setup; desk gts3-rotate toggle-lock; : > "$D/log"
	desk gts3-rotate apply bottom-up; ! did rotate || fail "turned while locked"
	desk gts3-rotate toggle-lock; did 'rotate 180' || fail "did not catch up after unlocking"
}
t_keyboard_button_toggles() {
	desk_setup; VISIBLE=false desk gts3-osk toggle; did 'SetVisible b true' || fail "$(cat "$D/log")"
	: > "$D/log"; VISIBLE=true desk gts3-osk toggle; did 'SetVisible b false' || fail "$(cat "$D/log")"
}

t_user_setup_is_complete_and_repeatable() {
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT; export HOME=$D GTS3_SHARE=$SUP/desktop
	local O=$S/../downloads/omarchy-defaults	# Omarchy's own starting files, see below
	[ -d "$O" ] || { mkdir -p "$O.part" && bsdtar -xf "$S"/../downloads/pkgcache/omarchy-settings-4*.pkg.tar.zst -C "$O.part" etc/skel/.config && mv "$O.part" "$O"; } || fail "no omarchy-settings package"
	cp -r "$O/etc/skel/.config" "$D/"
	bash "$SUP/gts3-setup-user" || fail "exit $?"; find "$D" -type f -exec sha256sum {} + | sort > "$D.1"
	bash "$SUP/gts3-setup-user" || fail "second run: exit $?"; find "$D" -type f -exec sha256sum {} + | sort > "$D.2"
	cmp -s "$D.1" "$D.2" || fail "a second run changed something"; rm "$D.1" "$D.2"
	local j=$D/.config/omarchy/shell.json m=$D/.config/omarchy/extensions/omarchy-menu.jsonc
	[ "$(jq -c '[.idle.screensaver, .idle.lock]' "$j")" = '[0,0]' ] || fail "it would still lock"
	[ "$(jq -r '.bar.layout.right[-1].id' "$j")" = gts3.touch ] || fail "buttons not on the bar"
	[ "$(jq '.bar.layout.right | length' "$j")" -gt 3 ] || fail "lost Omarchy's own widgets"
	jq -e '.plugins | any(.id == "gts3.touch")' "$j" > /dev/null || fail "plugin not enabled"
	for i in system.lock system.logout system.screensaver; do	# each ends where nothing can be typed
		[ "$(sed 's|^ *//.*||' "$m" | jq -r --arg i $i '.[$i].when')" = false ] || fail "$i still in the menu"
	done
	[ "$(grep -c 'gts3/hyprland.lua' "$D/.config/hypr/hyprland.lua")" = 1 ] || fail "Hyprland settings not loaded once"
	[ -f "$D/.config/omarchy/plugins/gts3.touch/BarWidget.qml" ] || fail "no plugin"
	[ -x "$D/.config/omarchy/hooks/pre-refresh-pacman.d/gts3" ] || fail "no pacman hook"
}

entry_setup() {	# a boot menu like the tablet's
	D=$(mktemp -d); trap 'rm -rf "$D"' EXIT; M=$D/extlinux.conf
	printf '# Galaxy Tab S3 (Nura only).\ndefault nura\n\nlabel nura\n\tlinux /vmlinuz\n\tappend console=tty0 a=b  c\n\nlabel orangefox\n\tlinux /gts3/android/Image.gz\n' > "$M"
	cp "$M" "$D/before"
}
entry() { bash "$S/boot-entry.sh" "$M" "$@" > "$D/log" 2>&1; }
t_boot_entry_leaves_the_rest_and_the_default_alone() {
	entry_setup; entry add omarchy-trial /gts3/omarchy "root=/dev/mapper/gts3-nura rw" || fail "exit $?: $(cat "$D/log")"
	[ "$(head -c "$(stat -c %s "$D/before")" "$M" | sha256sum)" = "$(sha256sum < "$D/before")" ] || fail "changed what was there"
	[ "$(grep -c '^default ' "$M")" = 1 ] && grep -qx 'default nura' "$M" || fail "default"
	grep -A4 '^label omarchy-trial$' "$M" | grep -qP '^\tinitrd /gts3/omarchy/initramfs$' || fail "$(cat "$M")"
	entry add omarchy-trial /gts3/omarchy "root=/dev/mapper/gts3-nura rw" || fail "second time"
	[ "$(grep -c '^label omarchy-trial$' "$M")" = 1 ] || fail "added twice"
}
t_boot_entry_removed_exactly() {
	entry_setup; entry add omarchy-trial /gts3/omarchy x; entry remove omarchy-trial || fail "exit $?"
	cmp "$M" "$D/before" || fail "not as before"
	entry remove nura; [ $? = 1 ] || fail "removed the default"; cmp "$M" "$D/before" || fail "changed"
}
t_boot_entry_default_must_exist() {
	entry_setup; entry default omarchy; [ $? = 1 ] || fail "accepted"; cmp "$M" "$D/before" || fail "changed"
	entry default orangefox || fail "exit $?"; grep -qx 'default orangefox' "$M" || fail "not set"
	[ "$(diff "$D/before" "$M" | grep -c '^[<>]')" = 2 ] || fail "changed more"
}

install_setup() {	# the tablet in OrangeFox, with its loop device on the Linux partition, and a small image
	setup boot efs
	export TAB_GTS3=$TAB_DEV/gts3 TAB_MOUNTS=$D/mounts TAB_BOOT=$D/bootfs
	mkdir -p "$TAB_GTS3" "$TAB_SYS/loop3/loop" "$TAB_BOOT/extlinux" "$TAB_BOOT/gts3/omarchy"; : > "$TAB_MOUNTS"
	head -c 9000000 /dev/urandom > "$TAB_DEV/loop3"; ln -s "$TAB_DEV/loop3" "$TAB_GTS3/nura"
	echo 58857400 > "$TAB_SYS/loop3/size"; echo 1133510656 > "$TAB_SYS/loop3/loop/offset"; echo "$TAB_DEV/mmcblk0" > "$TAB_SYS/loop3/loop/backing_file"
	printf 'default nura\n\nlabel nura\n\tlinux /vmlinuz\n\nlabel orangefox\n\tlinux /x\n\nlabel omarchy-trial\n\tlinux /y\n' > "$TAB_BOOT/extlinux/extlinux.conf"
	mkdir -p "$O/boot"; head -c 8388608 /dev/urandom > "$O/omarchy.btrfs"
	for n in vmlinuz initramfs gts3.dtb; do echo "new $n" > "$O/boot/$n"; done
	(cd "$O" && sha256sum omarchy.btrfs boot/* > SHA256SUMS)
}
install_it() { bash "$S/install.sh" "$O" "$@" > "$D/log" 2>&1; }
refused() {	# <exit code> <reason>
	[ "$1" != 0 ] || fail "went ahead"; no_writes; grep -q "$2" "$D/log" || fail "wrong reason: $(cat "$D/log")"
 grep -qx 'default nura' "$TAB_BOOT/extlinux/extlinux.conf" || fail "changed the boot menu"
}
t_install_refuses_wrong_model() { install_setup; FAKE_MODEL=gts3lwifi install_it --yes-erase-nura; refused $? "not an SM-T825"; }
t_install_refuses_target_not_named_nura() {
	install_setup; rm "$TAB_GTS3/nura"; install_it --yes-erase-nura; refused $? "no Linux partition"
	install_setup; ln -sfn "$TAB_DEV/efs" "$TAB_GTS3/nura"; install_it --yes-erase-nura; refused $? "no Linux partition"
}
t_install_refuses_wrong_size() {
	install_setup; echo 58857399 > "$TAB_SYS/loop3/size"; install_it --yes-erase-nura; refused $? "wrong size"
	install_setup; echo 0 > "$TAB_SYS/loop3/loop/offset"; install_it --yes-erase-nura; refused $? "wrong place"
}
t_install_refuses_without_typed_yes() { install_setup; install_it; refused $? "erases Nura"; install_it --yes; refused $? "erases Nura"; }
t_install_refuses_damaged_image_or_mounted_target() {
	install_setup; echo x >> "$O/omarchy.btrfs"; install_it --yes-erase-nura; refused $? damaged
	install_setup; echo "$TAB_DEV/loop3 /nura ext4 rw 0 0" > "$TAB_MOUNTS"; install_it --yes-erase-nura; refused $? "is mounted"
}
t_install_fails_when_readback_differs() {
	install_setup; FAKE_BADWRITE=loop3 install_it --yes-erase-nura && fail "reported success"
	grep -q 'does not match' "$D/log" || fail "reason: $(cat "$D/log")"
	grep -qx 'default nura' "$TAB_BOOT/extlinux/extlinux.conf" || fail "made a bad system the default"
}
t_install_writes_and_sets_the_boot_menu() {
	install_setup; local efs; efs=$(hash_of "$TAB_DEV/efs"); install_it --yes-erase-nura || fail "exit $?: $(cat "$D/log")"
	[ "$(head -c 8388608 "$TAB_DEV/loop3" | sha256sum)" = "$(sha256sum < "$O/omarchy.btrfs")" ] || fail "differs"
	local m; m=$(cat "$TAB_BOOT/extlinux/extlinux.conf")
	[ "$(grep -E '^(default|label)' <<< "$m" | xargs)" = "default omarchy label orangefox label omarchy label omarchy-undo" ] || fail "$m"
	grep -A4 '^label omarchy$' <<< "$m" | grep -q 'rootflags=subvol=@,' || fail "root folder"
	grep -A4 '^label omarchy-undo$' <<< "$m" | grep -q 'subvol=@undo,' || fail "undo folder"
	[ "$(cat "$TAB_BOOT/gts3/omarchy/vmlinuz")" = "new vmlinuz" ] && [ "$(cat "$TAB_BOOT/gts3/omarchy-undo/initramfs")" = "new initramfs" ] || fail "startup files"
	[ "$(hash_of "$TAB_DEV/efs")" = "$efs" ] || fail "efs was touched"
}

t_firewall_files_fit_the_kernel() {	# this kernel can neither log blocked traffic nor match IPv6 routing headers
	setup; local e=$D/etc/ufw n; mkdir -p "$e"
	printf 'ENABLED=no\nLOGLEVEL=low\n' > "$e/ufw.conf"
	for n in user user6; do printf '%s\n' '*filter' '### RULES ###' '-A keep -j ACCEPT' '### END RULES ###' '### LOGGING ###' '-A x -j LOG --log-prefix "[UFW BLOCK] "' '-I x -j RETURN' '### END LOGGING ###' '### RATE LIMITING ###' '-A l -m limit --limit 3/minute -j LOG --log-prefix "[UFW LIMIT BLOCK] "' '-A l -j REJECT' '### END RATE LIMITING ###' COMMIT > "$e/$n.rules"; done
	printf '%s\n' '# drop packets with RH0 headers' '-A ufw6-before-input -m rt --rt-type 0 -j DROP' '-A ufw6-before-input -p icmpv6 -m hl --hl-eq 255 -j ACCEPT' COMMIT > "$e/before6.rules"
	bash "$S/firewall-files.sh" "$D/etc" || fail "exit $?"; bash "$S/firewall-files.sh" "$D/etc" || fail "second run: exit $?"
	[ "$(cat "$e/ufw.conf")" = $'ENABLED=yes\nLOGLEVEL=off' ] || fail "$(cat "$e/ufw.conf")"
	for n in user user6; do
		[ "$(cat "$e/$n.rules")" = $'*filter\n### RULES ###\n-A keep -j ACCEPT\n### END RULES ###\n### LOGGING ###\n### END LOGGING ###\n### RATE LIMITING ###\n-A l -j REJECT\n### END RATE LIMITING ###\nCOMMIT' ] || fail "$n: $(cat "$e/$n.rules")"
	done
	! grep -q -- '-m rt ' "$e/before6.rules" && grep -q -- '--hl-eq 255' "$e/before6.rules" && grep -q COMMIT "$e/before6.rules" || fail "before6: $(cat "$e/before6.rules")"
	rm "$e/before6.rules"; bash "$S/firewall-files.sh" "$D/etc" 2> /dev/null && fail "accepted a missing file"; true
}
t_firewall_exceptions_come_after_the_firewall() {	# ufw can only add a rule to chains it has already made
	local u=$S/../packages/gts3-support/gts3-firewall.service
	grep -q '^After=.*ufw.service' "$u" && ! grep -q '^Before=.*ufw.service' "$u" || fail "$(grep -E '^(After|Before)=' "$u")"
}

t_install_can_be_run_twice() {	# the recovery's umount also frees the loop device under it, unless told not to
	! grep -E 'umount \$BOOT' "$S/install.sh" || fail "umount without -D"
}

pass=0 bad=0
for t in $(declare -F | awk '{print $3}' | grep '^t_'); do
	[ -z "${1:-}" ] || [ "$t" = "t_$1" ] || continue
	if msg=$( ($t) 2>&1); then echo "ok   ${t#t_}"; pass=$((pass + 1))
	else echo "FAIL ${t#t_}"; echo "$msg"; bad=$((bad + 1)); fi
done
echo "$pass passed, $bad failed"
[ "$bad" = 0 ] && [ "$pass" -gt 0 ]
