#!/usr/bin/env bash
# Builds an Arch Linux ARM + Omarchy root filesystem on an x86 PC, without root on the PC.
# Needs an Omarchy or Arch PC with qemu-user-static-binfmt and the Omarchy package (for the keys).
# Every package's signature is checked. No kernel or boot loader goes in: the tablet has its own.
# usage: build-rootfs.sh <out.tar.zst>        CACHE=<folder> keeps downloads between runs
#        PACKAGES="..." builds from another package list
set -euo pipefail
# squeekboard needs libbsd but its package does not say so
PACKAGES=${PACKAGES:-"base archlinuxarm-keyring omarchy foot chromium mesa mesa-utils squeekboard libbsd grim"}
FORBIDDEN='^(linux|linux-aarch64|linux-omarchy.*|omarchy-boot.*|limine.*)$'
ALARM_KEY=68B3537F39A313B3E574D06777193F152BDBE6A6
KEYS=/usr/share/omarchy/default/pacman/keys/$ALARM_KEY.asc
OMARCHY_KEYS=/usr/share/pacman/keyrings/omarchy.gpg

if [ "${1:-}" != --inside ]; then
	[ $# = 1 ] || { echo "usage: build-rootfs.sh <out.tar.zst>" >&2; exit 2; }
	[ -r "$KEYS" ] && [ -r "$OMARCHY_KEYS" ] || { echo "error: signing keys not found" >&2; exit 1; }
	export CACHE=${CACHE:-$HOME/.cache/tab-s3-packages}
	mkdir -p "$CACHE" "$(dirname "$1")"
	exec unshare --map-auto --map-root-user --mount --pid --fork "$(readlink -f "$0")" --inside "$(readlink -f "$(dirname "$1")")/$(basename "$1")"
fi
OUT=$2
W=$(mktemp -d /var/tmp/tab-s3-rootfs.XXXXXX)
trap 'gpgconf --homedir "$W/gpg" --kill all 2> /dev/null || true; umount -R "$W/root/dev" 2> /dev/null || true; umount -R "$W/root/proc" 2> /dev/null || true; mountpoint -q "$W/root/dev" || rm -rf --one-file-system "$W"' EXIT
R=$W/root
mkdir -p "$R"/{dev,proc,var/lib/pacman,etc/pacman.d/hooks} "$W/gpg"
chmod 755 "$W" "$R"; chmod 700 "$W/gpg"

{
	printf '[options]\nArchitecture = aarch64\nSigLevel = Required DatabaseOptional\nParallelDownloads = 8\nDisableSandbox\n'
	printf '[omarchy]\nServer = https://pkgs.omarchy.org/stable/$arch\n'
	for r in core extra alarm; do printf '[%s]\nServer = https://arm-stable-mirror.omarchy.org/$arch/$repo\n' $r; done
} > "$W/pacman.conf"

echo "== Keys"
pacman-key --gpgdir "$W/gpg" --init > /dev/null 2>&1
pacman-key --gpgdir "$W/gpg" --add "$KEYS" "$OMARCHY_KEYS" > /dev/null 2>&1
for k in $ALARM_KEY $(cut -d: -f1 /usr/share/pacman/keyrings/omarchy-trusted); do
	pacman-key --gpgdir "$W/gpg" --lsign-key "$k" > /dev/null 2>&1 || { echo "error: cannot trust key $k" >&2; exit 1; }
done

P=(pacman --root "$R" --dbpath "$R/var/lib/pacman" --config "$W/pacman.conf" --gpgdir "$W/gpg"
	--cachedir "$CACHE" --hookdir "$R/etc/pacman.d/hooks" --logfile /dev/null --noconfirm)
echo "== Packages"
"${P[@]}" -Sy > /dev/null
list=$("${P[@]}" -Sp --print-format %n $PACKAGES)
if bad=$(grep -xE "$FORBIDDEN" <<< "$list"); then echo "error: this would install $bad" >&2; exit 1; fi
echo "$(wc -l <<< "$list") packages"
# a private /dev with the harmless nodes only: package scripts must not reach the PC's devices
mount -t tmpfs -o mode=755 tmpfs "$R/dev"
for n in null zero full random urandom tty; do touch "$R/dev/$n"; mount --bind "/dev/$n" "$R/dev/$n"; done
ln -s /proc/self/fd "$R/dev/fd"; ln -s fd/0 "$R/dev/stdin"; ln -s fd/1 "$R/dev/stdout"; ln -s fd/2 "$R/dev/stderr"; mkdir "$R/dev/shm"
mount -t proc proc "$R/proc"
"${P[@]}" -S --noprogressbar $PACKAGES

echo "== Setup"
echo 'en_US.UTF-8 UTF-8' > "$R/etc/locale.gen"; echo 'LANG=en_US.UTF-8' > "$R/etc/locale.conf"
chroot "$R" locale-gen > /dev/null
chroot "$R" useradd -m -G video,input,render,wheel -s /bin/bash gate
umount -R "$R/dev"; umount -R "$R/proc"
[ -z "$(ls -A "$R/dev")" ] || { echo "error: files left in /dev" >&2; exit 1; }
echo "== Packing"
tar -C "$R" --numeric-owner --xattrs -cf - . | zstd -q -T0 -10 -f -o "$OUT.part"
mv "$OUT.part" "$OUT"
echo "== Done: $OUT ($(du -h "$OUT" | cut -f1)), $(du -sh "$R" | cut -f1) unpacked"
