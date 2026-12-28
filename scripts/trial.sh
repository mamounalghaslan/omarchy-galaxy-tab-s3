#!/usr/bin/env bash
# Tries the built system on the tablet before anything is erased: it goes into a folder on Nura's partition and
# gets its own entry in the boot menu. Nura stays complete, and stays what starts by default.
#   trial.sh install    copy the system and add the entry
#   trial.sh update     copy it again, keeping the account's files in the trial
#   trial.sh pack <file>   copy it back to this computer, with the account in it, for make-image.sh
#   trial.sh remove     take away the entry, the startup files and the folder
# Needs Nura running, and SSH=<command that runs its argument on the tablet, with sudo that asks nothing>.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
SSH=${SSH:-private/ssh.sh}
IMG=${IMG:-downloads/omarchy/rootfs.tar.zst}
NAME=omarchy-trial
die() { echo "error: $*" >&2; exit 1; }
tab() { "$SSH" "sudo sh -euc '$1'"; }	# no single quotes in $1

tools() {	# BusyBox tar loses file capabilities, so the new system's own tar does the work, from a small chroot
	T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
	tar -C "$T" --zstd -xf downloads/buildroot.tar.zst ./usr/bin/tar ./usr/bin/zstd ./usr/lib/ld-linux-aarch64.so.1 ./lib \
		--wildcards './usr/lib/lib[ac]*.so*' './usr/lib/libz*.so*' './usr/lib/liblz*.so*' './usr/lib/libxxhash.so*' './usr/lib/libpthread.so*' './usr/lib/libgcc_s.so*'
	tab 'if grep -q " /omarchy.tools" /proc/mounts; then exit 1; fi' || die "/omarchy.tools is still in use: restart the tablet"
	tar -C "$T" -cf - . | tab 'rm -rf /omarchy.tools; mkdir -p /omarchy.tools/out; tar -C /omarchy.tools -xf -'
}

tab 'tr "\0" "\n" < /proc/device-tree/compatible | grep -qx samsung,gts3llte; [ "$(findmnt -n -o SOURCE /)" = /dev/mapper/gts3-nura ]; [ ! -d /run/nura ]' ||
	die "this is not an SM-T825 running Nura"

case "${1:-}" in
install|update)
	[ -f "$IMG" ] || die "no $IMG: run build-rootfs.sh first"
	keep=private/nura-boot
	if [ ! -d "$keep" ]; then
		echo "== Saving Nura's boot files to $keep"
		mkdir -p "$keep.part"; chmod 700 "$keep.part"
		tab 'tar -C /boot -cf - .' | tar -C "$keep.part" -xf -
		[ "$(sha256sum < "$keep.part/extlinux/extlinux.conf")" = "$(tab 'cat /boot/extlinux/extlinux.conf' | sha256sum)" ] || die "the copy differs"
		mv "$keep.part" "$keep"
	fi
	echo "== Space"
	tab 'f=$(df -Pm / | awk "NR==2 {print \$4}"); echo "$f MB free"; [ $f -gt 10000 ]' || die "10 GB must be free on the tablet"
	if [ "$1" = update ]; then tab 'cd /; rm -rf /omarchy.home; mv /omarchy/home /omarchy.home; mv /omarchy /omarchy.old'
	else tab '[ ! -e /omarchy ]' || die "/omarchy exists: use update or remove"; fi

	echo "== Copying the system"
	tools; tab 'mkdir /omarchy.new'
	"$SSH" "sudo sh -euc 'mount --bind /omarchy.new /omarchy.tools/out; trap \"umount /omarchy.tools/out\" EXIT
		chroot /omarchy.tools /usr/bin/tar -C /out --use-compress-program=/usr/bin/zstd --xattrs --xattrs-include=* --numeric-owner -xpf -'" < "$IMG"
	tab 'rmdir /omarchy.tools/out; rm -rf /omarchy.tools; mv /omarchy.new /omarchy; sync'

	echo "== Account"
	# on the tablet itself, so that nothing secret passes through here
	tab '
		u=$(awk -F: "\$3 >= 1000 && \$3 < 60000 {print \$1; exit}" /omarchy/etc/passwd)
		id=$(awk -F: -v u=$u "\$1 == u {print \$3 \":\" \$4}" /omarchy/etc/passwd)
		if [ -d /omarchy.home ]; then rm -rf /omarchy/home.new; mv /omarchy/home /omarchy/home.new; mv /omarchy.home /omarchy/home; rm -rf /omarchy/home.new /omarchy.old; fi
		h=$(awk -F: -v u=$u "\$1 == u {print \$2}" /etc/shadow); [ -n "$h" ]
		H=$h awk -F: -v OFS=: -v u=$u "\$1 == u {\$2 = ENVIRON[\"H\"]} {print}" /omarchy/etc/shadow > /omarchy/etc/shadow.new
		chmod 600 /omarchy/etc/shadow.new; mv /omarchy/etc/shadow.new /omarchy/etc/shadow
		mkdir -p /omarchy/home/$u/.ssh; cp /home/$u/.ssh/authorized_keys /omarchy/home/$u/.ssh/; chmod 700 /omarchy/home/$u/.ssh; chown -R $id /omarchy/home/$u/.ssh
		cp -p /etc/NetworkManager/system-connections/*.nmconnection /omarchy/etc/NetworkManager/system-connections/ 2> /dev/null || echo "no saved Wi-Fi"
		cp -p /etc/sudoers.d/zz-tab-s3-setup /omarchy/etc/sudoers.d/ 2> /dev/null || true
		sync'

	echo "== Boot menu"
	tab 'mkdir -p /boot/gts3/omarchy; cp /omarchy/boot/gts3/omarchy/* /boot/gts3/omarchy/; sync; cd /omarchy/boot/gts3/omarchy; for f in *; do cmp $f /boot/gts3/omarchy/$f; done'
	"$SSH" 'cat > /tmp/boot-entry.sh' < scripts/boot-entry.sh
	tab "sh /tmp/boot-entry.sh /boot/extlinux/extlinux.conf add $NAME /gts3/omarchy \"console=tty0 sysctl.kernel.firmware_config.ignore_sysfs_fallback=1 root=/dev/mapper/gts3-nura rw gts3.rootdir=/omarchy\""
	tab 'grep -E "^(default|label)" /boot/extlinux/extlinux.conf'
	tab 'grep -qx "default nura" /boot/extlinux/extlinux.conf' || die "the default is not Nura any more"
	echo "== Ready: restart the tablet, hold Volume Down, choose $NAME" ;;
pack)
	out=${2:?usage: trial.sh pack <file>}; [ ! -e "$out" ] || die "$out exists"
	umask 077; mkdir -p "$(dirname "$out")"
	tools
	# read only, so that nothing changes on the way; what runs in memory and temporary files stay out
	# (tar starts a compressor through a shell, which the small chroot does not have)
	"$SSH" "sudo sh -euc 'set -o pipefail; mount --bind /omarchy /omarchy.tools/out; trap \"umount /omarchy.tools/out\" EXIT; mount -o remount,bind,ro /omarchy.tools/out
		chroot /omarchy.tools /usr/bin/tar -C /out --xattrs --xattrs-include=* --numeric-owner --exclude=./tmp/* --exclude=./var/tmp/* --exclude=./var/cache/pacman/pkg/* -cpf - . | chroot /omarchy.tools /usr/bin/zstd -q -T0 -3 -c'" > "$out.part"
	n=$(tab 'cd /omarchy; find . ! -type s | grep -vcE "^\./(tmp|var/tmp|var/cache/pacman/pkg)/"'); m=$(tar -tf "$out.part" 2> /dev/null | wc -l)
	tab 'rmdir /omarchy.tools/out; rm -rf /omarchy.tools'
	[ "$n" = "$m" ] || die "$n files on the tablet, $m in the copy"
	mv "$out.part" "$out"; echo "== Done: $out, $m files" ;;
remove)
	"$SSH" 'cat > /tmp/boot-entry.sh' < scripts/boot-entry.sh
	tab "sh /tmp/boot-entry.sh /boot/extlinux/extlinux.conf remove $NAME"
	tab 'rm -rf /omarchy /omarchy.old /omarchy.new /omarchy.tools /boot/gts3/omarchy /boot/gts3/omarchy-previous; sync'
	echo "== Removed" ;;
*) sed -n '4,8s/^# *//p' "$0" >&2; exit 2 ;;
esac
