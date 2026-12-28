#!/usr/bin/env bash
# Writes one image from a backup.sh folder back to the tablet, then reads it back to check.
# Only the partitions this project may write; efs, modem and the rest are refused.
# usage: restore.sh <backup folder> <name> --yes-write-<name>
set -euo pipefail
. "$(dirname "$0")/lib.sh"
TAB_MOUNTS=${TAB_MOUNTS:-/proc/mounts}
[ $# -ge 2 ] || { log "usage: restore.sh <backup folder> <name> --yes-write-<name>"; exit 2; }
DIR=$1 NAME=$2 IMG=$1/$2.img

case "$NAME" in
boot | recovery | system | cache | hidden) ;;
*) log "refused: '$NAME' is not a partition this script may write"; exit 2 ;;
esac
[ "${3:-}" = "--yes-write-$NAME" ] || { log "refused: add --yes-write-$NAME to confirm"; exit 2; }

require_tablet
[ -f "$IMG" ] || die "no $IMG"
want=$(awk -v f="$NAME.img" '$2 == f { print $1 }' "$DIR/SHA256SUMS")
[ -n "$want" ] || die "$NAME.img is not listed in SHA256SUMS"
[ "$(file_hash "$IMG")" = "$want" ] || die "$NAME.img is damaged"
read -r node bytes <<< "$(part_list | awk -v n="$NAME" '$1 == n { print $2, $3 }')"
[ -n "${node:-}" ] || die "the tablet has no partition named $NAME"
[ "$(stat -c %s "$IMG")" = "$bytes" ] || die "$NAME is $bytes bytes on the tablet, the image is not"
! on_tablet "cat $TAB_MOUNTS" | awk '{ print $1 }' | grep -qxE "$node|/dev/.*/by-name/$NAME" || die "$NAME is mounted on the tablet: do this from recovery"

log "Writing $NAME ($((bytes / 1048576)) MiB)..."
# not dd: the recovery's cannot take large blocks through adb ("Bad address")
"$ADB" shell -T "cat > $node && sync" < "$IMG" || log "the write reported an error; checking what arrived"
on_tablet "echo 3 > /proc/sys/vm/drop_caches" 2> /dev/null || true
[ "$(tablet_hash "$node")" = "$want" ] || die "$NAME does not match the image after writing. Do not restart the tablet: run this again"
log "$NAME restored and checked"
