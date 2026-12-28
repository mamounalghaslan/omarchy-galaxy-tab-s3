#!/usr/bin/env bash
# Builds an Arch Linux ARM + Omarchy root filesystem on an x86 PC, without root on the PC.
# Needs an Omarchy or Arch PC with qemu-user-static-binfmt and the Omarchy package (for the keys).
# Every package's signature is checked. No kernel or boot loader goes in: the tablet has its own.
# usage: build-rootfs.sh <out.tar.zst>           the whole system for the tablet; run build-packages.sh first
#        build-rootfs.sh --gate <out.tar.zst>    only what the Hyprland test needs
#        PACKAGES="..." build-rootfs.sh <out>    only these packages
# CACHE=<folder> keeps downloads between runs, TAB_USER=<name> and TAB_TZ=<zone> are for the owner's account
set -euo pipefail
# squeekboard needs libbsd but its package does not say so
GATE="base archlinuxarm-keyring omarchy foot chromium mesa mesa-utils squeekboard libbsd grim"
# added to Omarchy's own list, which build-rootfs.sh takes from the omarchy package itself
TABLET="base archlinuxarm-keyring omarchy-keyring omarchy chromium mesa mesa-utils squeekboard libbsd neovim
	iio-sensor-proxy linux-firmware-atheros linux-firmware-qcom alsa-ucm-conf wpa_supplicant swayidle
	pipewire-pulse pipewire-alsa
	mkinitcpio btrfs-progs device-mapper openssh sudo tar zstd"
FORBIDDEN='^(linux|linux-aarch64|linux-omarchy.*|omarchy-boot.*|limine.*)$'
ALARM_KEY=68B3537F39A313B3E574D06777193F152BDBE6A6
KEYS=/usr/share/omarchy/default/pacman/keys/$ALARM_KEY.asc
OMARCHY_KEYS=/usr/share/pacman/keyrings/omarchy.gpg

if [ "${1:-}" != --inside ]; then
	if [ "${1:-}" = --gate ]; then PACKAGES=$GATE; shift; fi
	[ $# = 1 ] || { echo "usage: build-rootfs.sh [--gate] <out.tar.zst>" >&2; exit 2; }
	export PACKAGES=${PACKAGES:-} TAB_USER=${TAB_USER:-tablet} TAB_TZ=${TAB_TZ:-UTC}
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
	printf '[options]\nArchitecture = aarch64\nSigLevel = Required DatabaseOptional\nLocalFileSigLevel = Optional\nParallelDownloads = 8\nDisableSandbox\n'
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
REPO=$(dirname "$(dirname "$(readlink -f "$0")")")
FULL=; [ -n "$PACKAGES" ] || FULL=1

# runs a command as root in the new system
in_root() { chroot "$R" /usr/bin/env -i PATH=/usr/share/omarchy/bin:/usr/bin HOME=/root LANG=en_US.UTF-8 \
	OMARCHY_PATH=/usr/share/omarchy OMARCHY_INSTALL=/usr/share/omarchy/install GTS3_BOOT=/boot "$@"; }
mounts() {	# a private /dev with the harmless nodes only: package scripts must not reach the PC's devices
	mount -t tmpfs -o mode=755 tmpfs "$R/dev"
	for n in null zero full random urandom tty; do touch "$R/dev/$n"; mount --bind "/dev/$n" "$R/dev/$n"; done
	ln -s /proc/self/fd "$R/dev/fd"; ln -s fd/0 "$R/dev/stdin"; ln -s fd/1 "$R/dev/stdout"; ln -s fd/2 "$R/dev/stderr"
	mkdir "$R/dev/shm"; mount -t proc proc "$R/proc"
}
# pacman carries on after a package's own script fails; a build must not
installed_cleanly() { ! grep -E '^error:|command failed to execute correctly' "$W/log" >&2; }
pack() {	# <zstd level> <out>: what is only good while building stays out
	tar -C "$R" --numeric-owner --xattrs --xattrs-include='*' --exclude='./dev/*' --exclude='./proc/*' --exclude='./run/*' \
		--exclude='./tmp/*' --exclude='./var/tmp/*' -cf - . | zstd -q -T0 "-$1" -f -o "$2.part"
	mv "$2.part" "$2"
}

echo "== Packages"
"${P[@]}" -Sy > /dev/null
if [ -n "$FULL" ]; then
	"${P[@]}" -Swdd omarchy > /dev/null 2>&1
	theirs=$(bsdtar -xOf "$CACHE/$("${P[@]}" -Sddp --print-format %f omarchy)" \
		usr/share/omarchy/install/omarchy-base.packages usr/share/omarchy/install/omarchy-aarch64.packages | grep -vE '^#|^$' | sort -u)
	while read -r pattern; do
		theirs=$(while read -r n; do [[ $n == $pattern ]] || echo "$n"; done <<< "$theirs")
	done < <(grep -vE '^#|^$' "$REPO/config/tablet/packages-left-out")
	missing=$("${P[@]}" -Sddp $theirs 2>&1 > /dev/null | sed -n 's/^error: target not found: //p' || true)
	for n in $missing; do echo "not available for ARM, left out: $n"; theirs=$(grep -vxF "$n" <<< "$theirs"); done
	PACKAGES="$theirs $TABLET"
fi
list=$("${P[@]}" -Sp --print-format '%n %v' $PACKAGES)
if bad=$(cut -d' ' -f1 <<< "$list" | grep -xE "$FORBIDDEN"); then echo "error: this would install $bad" >&2; exit 1; fi
echo "$(wc -l <<< "$list") packages"
# installing them under emulation is the slow part, so the result is kept until a version changes
STAGE=$(dirname "$OUT")/stage-$(sort <<< "$list" | sha256sum | cut -c1-16).tar.zst
if [ -n "$FULL" ] && [ -f "$STAGE" ]; then
	echo "using ${STAGE##*/}"
	tar -C "$R" --zstd --xattrs --xattrs-include='*' --numeric-owner -xpf "$STAGE"
	mounts
else
	mounts
	install -d -m 755 "$R/run" "$R/run/lock"	# Omarchy's sudo cleanup fails without it
	# base first: some packages' scripts call systemctl without asking for systemd
	{ "${P[@]}" -S --noprogressbar base; "${P[@]}" -S --needed --noprogressbar $PACKAGES; } 2>&1 | tee "$W/log"
	if [ -n "$FULL" ]; then
		installed_cleanly || { echo "error: a package was not installed cleanly" >&2; exit 1; }
		pack 3 "$STAGE"
	fi
fi

echo "== Setup"
echo 'en_US.UTF-8 UTF-8' > "$R/etc/locale.gen"; echo 'LANG=en_US.UTF-8' > "$R/etc/locale.conf"
in_root locale-gen > /dev/null
if [ -z "$FULL" ]; then
	in_root useradd -m -G video,input,render,wheel -s /bin/bash gate
else
	. "$REPO/scripts/setup-rootfs.sh"
fi
in_root gpgconf --homedir /etc/pacman.d/gnupg --kill all 2> /dev/null || true
umount -R "$R/dev"; umount -R "$R/proc"
[ -z "$(ls -A "$R/dev")" ] || { echo "error: files left in /dev" >&2; exit 1; }
echo "== Packing"
pack 6 "$OUT"
echo "== Done: $OUT ($(du -h "$OUT" | cut -f1)), $(du -sh "$R" | cut -f1) unpacked"
