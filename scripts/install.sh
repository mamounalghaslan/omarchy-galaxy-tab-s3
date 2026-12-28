#!/usr/bin/env bash
# Writes the finished Omarchy image over Nura and makes it what the tablet starts. ERASES NURA.
# The tablet must be in OrangeFox (boot menu: orangefox) with USB connected.
# usage: install.sh <folder from make-image.sh> --yes-erase-nura
set -euo pipefail
. "$(dirname "$0")/lib.sh"
TAB_MOUNTS=${TAB_MOUNTS:-/proc/mounts}
TAB_GTS3=${TAB_GTS3:-/dev/block/gts3}	# made by OrangeFox's gts3-dualboot-fox
SECTORS=58857400	# of the Linux partition on an SM-T825, and where it starts on the storage:
OFFSET=1133510656
BLOCK=4194304
[ $# -ge 1 ] || { log "usage: install.sh <folder from make-image.sh> --yes-erase-nura"; exit 2; }
DIR=$1 IMG=$1/omarchy.btrfs
[ "${2:-}" = --yes-erase-nura ] || { log "refused: this erases Nura and everything in it. Add --yes-erase-nura to confirm"; exit 2; }

require_tablet
(cd "$DIR" && sha256sum --quiet --strict -c SHA256SUMS > /dev/null 2>&1) || die "the image in $DIR is damaged"
want=$(awk '$2 == "omarchy.btrfs" { print $1 }' "$DIR/SHA256SUMS")
bytes=$(stat -c %s "$IMG")
[ $((bytes % BLOCK)) = 0 ] && [ "$bytes" -le $((SECTORS * 512)) ] || die "the image has a wrong size"

# the target has to be a loop device, on the internal storage, of exactly this place and size
node=$(on_tablet "readlink -f $TAB_GTS3/nura" | tr -d '\r')
name=${node##*/}
[[ $name =~ ^loop[0-9]+$ ]] || die "no Linux partition: run /system/bin/gts3-dualboot-fox on the tablet first"
[ "$(on_tablet "cat $TAB_SYS/$name/size" | tr -d '\r')" = $SECTORS ] || die "$node has a wrong size"
[ "$(on_tablet "cat $TAB_SYS/$name/loop/offset" | tr -d '\r')" = $OFFSET ] || die "$node starts in a wrong place"
[[ $(on_tablet "cat $TAB_SYS/$name/loop/backing_file" | tr -d '\r') == */mmcblk0 ]] || die "$node is not on the internal storage"
! on_tablet "cat $TAB_MOUNTS" | awk '{ print $1 }' | grep -qxF "$node" || die "Nura's partition is mounted: unmount it in OrangeFox"

if [ -n "${TAB_BOOT:-}" ]; then BOOT=$TAB_BOOT	# tests
else
	BOOT=/tmp/gts3boot
	on_tablet "mkdir -p $BOOT; grep -q ' $BOOT ' /proc/mounts || mount -t ext2 $TAB_GTS3/gts3_boot $BOOT"
	trap 'on_tablet "sync; umount -D $BOOT" || true' EXIT
fi
MENU=$BOOT/extlinux/extlinux.conf
put() { "$ADB" shell -T "cat > $2" < "$1"; [ "$(tablet_hash "$2")" = "$(file_hash "$1")" ] || die "$2 did not arrive"; }
menu() { on_tablet "sh $BOOT/gts3/boot-entry.sh $MENU $*"; }

log "Startup files..."
put "$(dirname "$0")/boot-entry.sh" "$BOOT/gts3/boot-entry.sh"
for d in omarchy omarchy-undo; do	# the first undo is the system as installed
	on_tablet "mkdir -p $BOOT/gts3/$d"
	for f in vmlinuz initramfs gts3.dtb; do put "$DIR/boot/$f" "$BOOT/gts3/$d/$f"; done
done

log "Writing $((bytes / 1048576)) MiB over Nura..."
# not dd: the recovery's cannot take large blocks through adb ("Bad address")
"$ADB" shell -T "cat > $node && sync" < "$IMG" || log "the write reported an error; checking what arrived"
on_tablet "echo 3 > /proc/sys/vm/drop_caches" 2> /dev/null || true
got=$(on_tablet "dd if=$node bs=$BLOCK count=$((bytes / BLOCK)) 2>/dev/null | sha256sum" | cut -d' ' -f1)
[ "$got" = "$want" ] || die "what arrived does not match the image. Do not restart the tablet: run this again"

log "Boot menu..."
ARGS="console=tty0 sysctl.kernel.firmware_config.ignore_sysfs_fallback=1 root=/dev/mapper/gts3-nura rootfstype=btrfs rw"
menu "add omarchy /gts3/omarchy '$ARGS rootflags=subvol=@,compress=zstd:1,noatime'"
menu "add omarchy-undo /gts3/omarchy-undo '$ARGS rootflags=subvol=@undo,compress=zstd:1,noatime'"
menu "default omarchy"
menu "remove nura"
menu "remove omarchy-trial"
on_tablet "cat $MENU" | grep -E '^(default|label)' >&2
log "Done and checked. Restart the tablet: Omarchy starts by itself"
