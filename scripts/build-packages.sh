#!/usr/bin/env bash
# Builds the tablet's own packages (packages/*) on an x86 PC, without root, into downloads/packages/.
# The one piece of C (the speaker plugin) is compiled by Arch Linux ARM's own gcc through qemu-user.
# Needs what build-rootfs.sh needs, plus base-devel. usage: build-packages.sh [package ...]
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
ROOT=$PWD; DL=$ROOT/downloads; ARM=$DL/buildroot
export CACHE=${CACHE:-$DL/pkgcache}
if [ ! -x "$ARM/usr/bin/gcc" ]; then
	echo "== ARM build system"
	PACKAGES="base base-devel archlinuxarm-keyring ladspa mkinitcpio btrfs-progs device-mapper" \
		scripts/build-rootfs.sh "$DL/buildroot.tar.zst"
	mkdir -p "$ARM"
	tar -C "$ARM" --zstd --no-same-owner -xf "$DL/buildroot.tar.zst" --exclude='./dev/*'
fi
W=$(mktemp -d "$DL/makepkg.XXXXXX"); trap 'rm -rf "$W"' EXIT
cp /etc/makepkg.conf "$W/makepkg.conf"
cat >> "$W/makepkg.conf" <<-C
	CARCH=aarch64
	CHOST=aarch64-unknown-linux-gnu
	STRIP=true
	BUILDDIR=$W/build
	PKGDEST=$DL/packages
	PACKAGER="omarchy-galaxy-tab-s3 <noreply@github.com>"
	COMPRESSZST=(zstd -c -T0 -10 -)
C
export CC="$ARM/usr/bin/gcc --sysroot=$ARM -B$ARM/usr/bin/" QEMU_LD_PREFIX=$ARM
mkdir -p "$DL/packages" "$DL/port"
[ $# -gt 0 ] || set -- linux-gts3 gts3-support
jobs=()
for n in "$@"; do
	SRCDEST=$DL/port; [ "$n" != linux-gts3 ] || SRCDEST=$DL/nura
	(cd "packages/$n" && SRCDEST=$SRCDEST makepkg --config "$W/makepkg.conf" --nodeps --force --noconfirm --nosign > "$W/$n.log" 2>&1) &
	jobs+=($!)
done
bad=0 i=0
for n in "$@"; do
	if wait "${jobs[i]}"; then echo "== $n built"; else echo "== $n FAILED"; tail -20 "$W/$n.log"; bad=1; fi
	i=$((i + 1))
done
[ $bad = 0 ]
ls -l "$DL/packages"
