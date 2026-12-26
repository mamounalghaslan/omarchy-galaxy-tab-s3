#!/usr/bin/env bash
# Copies every eMMC partition except userdata to a folder on the PC. Only reads from the tablet.
# An image is kept only if the tablet's hash before, the file's, and the tablet's after all agree.
# Run it again after a failure to finish the job. An image that is already saved is never
# replaced: if the tablet has changed since, use a new folder.
# usage: backup.sh <folder>      The images hold the IMEI: keep them private.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
[ $# = 1 ] || { log "usage: backup.sh <folder>"; exit 2; }
OUT=$1

require_tablet
umask 077
mkdir -p "$OUT"
chmod 700 "$OUT"
parts=$(part_list)
[ -n "$parts" ] || die "no partitions found"
printf '%s\n' "$parts" > "$OUT/partitions.txt"

save() {	# <name> <node> <bytes>: prints the hash
	local img=$OUT/$1.img try before file after
	if [ -f "$img" ]; then
		file=$(awk -v f="$1.img" '$2 == f { print $1 }' "$OUT/SHA256SUMS" 2> /dev/null) || true
		file=${file:-$(file_hash "$img")}
		echo "$file"
		[ "$(tablet_hash "$2")" != "$file" ] || return 0
		log "  $1: already saved, but the tablet's copy has changed since. Kept; use a new folder"
		return 1
	fi
	for try in 1 2 3; do
		before=$(tablet_hash "$2") || before=
		"$ADB" exec-out "dd if=$2 bs=4194304 2>/dev/null" > "$img.part" < /dev/null || true
		if [ "$(stat -c %s "$img.part")" != "$3" ]; then
			log "  $1: got $(stat -c %s "$img.part") of $3 bytes (try $try)"
			continue
		fi
		file=$(file_hash "$img.part")
		after=$(tablet_hash "$2") || after=
		if [ -n "$before" ] && [ "$before" = "$file" ] && [ "$file" = "$after" ]; then
			mv -f "$img.part" "$img"
			echo "$file"
			return 0
		fi
		log "  $1: changed while it was read (try $try)"
	done
	return 1
}

failed=
: > "$OUT/SHA256SUMS.new"
while read -r name node bytes; do
	[ "$name" != userdata ] || continue
	log "$name ($((bytes / 1024)) KiB)"
	sum=$(save "$name" "$node" "$bytes") || failed="$failed $name"
	[ -z "$sum" ] || printf '%s  %s.img\n' "$sum" "$name" >> "$OUT/SHA256SUMS.new"
done <<< "$parts"
mv -f "$OUT/SHA256SUMS.new" "$OUT/SHA256SUMS"

[ "$(stat -c %s "$OUT/gpt-primary.bin" 2> /dev/null)" = 17408 ] || "$ADB" exec-out "dd if=$TAB_DEV/mmcblk0 bs=512 count=34 2>/dev/null" > "$OUT/gpt-primary.bin" < /dev/null
[ "$(stat -c %s "$OUT/gpt-primary.bin")" = 17408 ] || failed="$failed partition-table"

# Wi-Fi board data: the new system needs it, and the install overwrites the partition it is on
if [ -f "$OUT/system.img" ]; then
	rm -f "$OUT/bdwlan30.bin"
	for f in system/vendor/firmware vendor/firmware system/etc/firmware etc/firmware; do
		debugfs -R "dump /$f/bdwlan30.bin $OUT/bdwlan30.bin" "$OUT/system.img" > /dev/null 2>&1 || true
		[ ! -s "$OUT/bdwlan30.bin" ] || break
	done
	[ -s "$OUT/bdwlan30.bin" ] || { rm -f "$OUT/bdwlan30.bin"; log "WARNING: no bdwlan30.bin (Wi-Fi board data) found in system.img"; }
fi

[ -z "$failed" ] || { log "FAILED:$failed"; exit 1; }
log "Backup complete: $(wc -l < "$OUT/SHA256SUMS") partitions in $OUT"
