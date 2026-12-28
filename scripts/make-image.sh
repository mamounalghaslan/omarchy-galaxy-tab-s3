#!/usr/bin/env bash
# Turns a packed system into the btrfs image that install.sh writes. No root needed.
#   @      the system      @home   personal files, which an undo never rolls back
# usage: make-image.sh <system.tar.zst> <new folder>
set -euo pipefail
BLOCK=4194304
if [ "${1:-}" != --inside ]; then
	[ $# = 2 ] && [ -f "$1" ] && [ ! -e "$2" ] || { echo "usage: make-image.sh <system.tar.zst> <new folder>" >&2; exit 2; }
	mkdir -m 700 "$2"
	exec unshare --map-auto --map-root-user --mount "$(readlink -f "$0")" --inside "$(readlink -f "$1")" "$(readlink -f "$2")"
fi
IN=$2 OUT=$3
W=$(mktemp -d /var/tmp/tab-s3-image.XXXXXX); trap 'rm -rf --one-file-system "$W"' EXIT
mkdir -p "$W/top/@"; chmod 755 "$W/top" "$W/top/@"
# the account's temporary rule from setting things up stays out
tar -C "$W/top/@" --zstd --xattrs --xattrs-include='*' --numeric-owner --exclude='./etc/sudoers.d/zz-tab-s3-setup' -xpf "$IN"
mv "$W/top/@/home" "$W/top/@home"; mkdir -m 755 "$W/top/@/home"
cp -r "$W/top/@/boot/gts3/omarchy" "$OUT/boot"
# /boot is a partition of its own on the tablet
mv "$W/top/@/boot" "$W/boot.old"; mkdir -m 755 "$W/top/@/boot"
cat > "$W/top/@/etc/fstab" <<-F
	/dev/mapper/gts3-gts3_boot /boot ext2 nodev,nosuid,noexec 0 0
	/dev/mapper/gts3-nura /home btrfs subvol=@home,compress=zstd:1,noatime,x-systemd.growfs 0 0
F
files=$(find "$W/top" | wc -l)
truncate -s 28G "$OUT/omarchy.btrfs"
mkfs.btrfs -q -L omarchy --rootdir "$W/top" --shrink --compress zstd:3 --subvol rw:@ --subvol rw:@home "$OUT/omarchy.btrfs"
size=$(stat -c %s "$OUT/omarchy.btrfs"); truncate -s $(((size + BLOCK - 1) / BLOCK * BLOCK)) "$OUT/omarchy.btrfs"

echo "== Checking"
btrfs check --readonly "$OUT/omarchy.btrfs" > "$W/check" 2>&1 || { cat "$W/check" >&2; exit 1; }
# everything that went in is in there, and a file capability survived
btrfs inspect-internal dump-tree "$OUT/omarchy.btrfs" > "$W/tree" 2> /dev/null
names=$(grep -c 'DIR_INDEX' "$W/tree")
[ "$names" -ge $((files - 1)) ] || { echo "error: $files files went in, the image has $names names" >&2; exit 1; }
grep -q 'security.capability' "$W/tree" || { echo "error: file capabilities are missing" >&2; exit 1; }
(cd "$OUT" && sha256sum omarchy.btrfs boot/* > SHA256SUMS)
echo "== Done: $OUT/omarchy.btrfs ($(du -h "$OUT/omarchy.btrfs" | cut -f1)), $files files"
