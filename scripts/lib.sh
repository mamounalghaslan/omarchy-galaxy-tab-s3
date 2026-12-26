# Shared by the PC-side scripts. ADB, TAB_SYS and TAB_DEV are overridden by the tests.
ADB=${ADB:-adb}
TAB_SYS=${TAB_SYS:-/sys/class/block}
TAB_DEV=${TAB_DEV:-/dev/block}

log() { printf '%s\n' "$*" >&2; }
die() { log "error: $*"; exit 1; }
on_tablet() { "$ADB" shell -T "$@" < /dev/null; }

# Exactly one device, an SM-T825, with a root shell.
require_tablet() {
	local n model uid
	n=$("$ADB" devices | awk 'NR > 1 && ($2 == "device" || $2 == "recovery")' | wc -l)
	[ "$n" = 1 ] || die "need exactly one tablet over USB, found $n"
	model=$(on_tablet getprop ro.product.device | tr -d '\r')
	[ "$model" = gts3llte ] || die "this is '$model', not an SM-T825 (gts3llte)"
	uid=$(on_tablet id -u | tr -d '\r')
	[ "$uid" = 0 ] || die "no root shell on the tablet (try: adb root)"
}

# <name> <node> <bytes> for every eMMC partition
part_list() {
	on_tablet "for d in $TAB_SYS/mmcblk0p*; do
		n=\$(sed -n 's/^PARTNAME=//p' \$d/uevent); v=\$(sed -n 's/^DEVNAME=//p' \$d/uevent)
		echo \"\$n $TAB_DEV/\$v \$(cat \$d/size)\"; done" | tr -d '\r' |
		while read -r n v sectors; do echo "$n $v $((sectors * 512))"; done	# not on the tablet: its shell is 32-bit
}

tablet_hash() { on_tablet "sha256sum $1" | cut -d' ' -f1; }
file_hash() { sha256sum < "$1" | cut -d' ' -f1; }
