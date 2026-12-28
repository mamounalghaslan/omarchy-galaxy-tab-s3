#!/bin/sh
# Edits the tablet's boot menu (extlinux.conf, read by lk2nd). Runs on the tablet, in any Linux.
#   boot-entry.sh <conf> add <label> <folder on the boot partition> <kernel arguments>
#   boot-entry.sh <conf> remove <label>
#   boot-entry.sh <conf> default <label>
# The other entries stay as they are, byte for byte. The new file replaces the old one in one step.
set -eu
C=$1 cmd=$2 L=$3
die() { echo "boot-entry: $*. The boot menu was not changed." >&2; exit 1; }
case "$L" in *[!a-z0-9-]*|'') die "bad label: $L" ;; esac
has() { grep -qx "label $L" "$C"; }
# everything but our entry: from the empty line before it to the next empty line or the end
without() {
	awk -v l="label $L" '
		{ line[NR] = $0 }
		END {
			for (i = 1; i <= NR; i++) if (line[i] == l) { a = i; for (b = i; b < NR && line[b + 1] != ""; b++); }
			if (a && line[a - 1] == "") a--
			for (i = 1; i <= NR; i++) if (!a || i < a || i > b) print line[i]
		}' "$C"
}
N=$C.new; trap 'rm -f "$N"' EXIT
case "$cmd" in
add)
	[ -n "${4:-}" ] && [ -n "${5:-}" ] || die "add needs a folder and kernel arguments"
	without > "$N"
	printf '\nlabel %s\n\tlinux %s/vmlinuz\n\tinitrd %s/initramfs\n\tfdt %s/gts3.dtb\n\tappend %s\n' "$L" "$4" "$4" "$4" "$5" >> "$N" ;;
remove)
	! grep -qx "default $L" "$C" || die "$L is what starts by default"
	without > "$N" ;;
default)
	has || die "there is no $L"
	sed "s/^default .*/default $L/" "$C" > "$N" ;;
*) die "unknown command $cmd" ;;
esac
d=$(sed -n 's/^default //p' "$N")
[ -n "$d" ] && grep -qx "label $d" "$N" || die "the default entry would be missing"
sync; mv "$N" "$C"; sync
