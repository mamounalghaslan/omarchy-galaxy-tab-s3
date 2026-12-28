# Part of build-rootfs.sh, for the whole system only: the tablet's packages, Omarchy's own setup steps, the
# owner's account and the services. Runs with $R (the new system), in_root and "${P[@]}" from there.
U=$TAB_USER

GTS3_BOOT=/boot "${P[@]}" -U --noprogressbar "$REPO"/downloads/packages/{linux-gts3,gts3-support}-[0-9]*.pkg.tar.zst 2>&1 | tee "$W/log"
installed_cleanly || { echo "error: the tablet's packages were not installed cleanly" >&2; exit 1; }

echo "-- Omarchy's system setup"
in_root pacman-key --init > /dev/null 2>&1; in_root pacman-key --populate > /dev/null 2>&1
in_root omarchy-apply-pacman stable
in_root gts3-pacman-conf
# left out: docker, ntsync, snapper (not installed), region (stays "global"), firewall (below, without Docker)
for s in theme-system browser-policy increase-lockout-limit lockscreen-pam ssh-command-path ssh-keepalive locale language; do
	in_root bash -eo pipefail -c '. "$OMARCHY_INSTALL/config/$1.sh"' _ $s || { echo "error: Omarchy's $s step failed" >&2; exit 1; }
done

# 3.8 GB: without this step the kernel ends the whole desktop when memory runs out. It reads the memory size,
# which here would be the PC's.
echo 'MemTotal: 3900000 kB' > "$R/tmp/meminfo"
in_root env OMARCHY_MEMINFO=/tmp/meminfo bash -eo pipefail -c '. "$OMARCHY_INSTALL/hardware/low-memory.sh"'

echo "-- Account"
in_root useradd -m -G video,input,render,wheel -s /bin/bash "$U"	# no password yet: sign-in is automatic
echo '%wheel ALL=(ALL:ALL) ALL' > "$R/etc/sudoers.d/10-wheel"; chmod 440 "$R/etc/sudoers.d/10-wheel"
for s in theme chromium xcompose mise-work default-keyring; do
	in_root runuser -u "$U" -- env HOME="/home/$U" USER="$U" OMARCHY_SETUP_CONTEXT=image OMARCHY_USER_NAME= OMARCHY_USER_EMAIL= \
		bash -eo pipefail -c 'cd; . "$OMARCHY_INSTALL/user/$1.sh"' _ $s || { echo "error: Omarchy's $s step for the account failed" >&2; exit 1; }
done
in_root runuser -u "$U" -- env HOME="/home/$U" gts3-setup-user
in_root omarchy-system-login "$U" --autologin

echo "-- Settings"
echo tab-s3 > "$R/etc/hostname"
: > "$R/etc/machine-id"	# made on the first start
ln -sf "../usr/share/zoneinfo/$TAB_TZ" "$R/etc/localtime"; [ -e "$R/usr/share/zoneinfo/$TAB_TZ" ] || { echo "error: no time zone $TAB_TZ" >&2; exit 1; }
echo '/dev/mapper/gts3-gts3_boot /boot ext2 nodev,nosuid,noexec 0 0' > "$R/etc/fstab"
ln -sf ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
# its default is to refuse everything that comes in; gts3-firewall.service adds the exceptions on the first start
grep -q '^DEFAULT_INPUT_POLICY="DROP"' "$R/etc/default/ufw"
sed -i 's/^ENABLED=.*/ENABLED=yes/' "$R/etc/ufw/ufw.conf"
in_root systemctl enable NetworkManager bluetooth systemd-resolved systemd-timesyncd systemd-oomd power-profiles-daemon \
	ufw sshd greetd avahi-daemon 2>&1 | grep -v '^Created symlink' || true
in_root systemctl mask NetworkManager-wait-online.service systemd-networkd-wait-online.service 2> /dev/null
