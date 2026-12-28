#!/bin/sh
# Runs on Nura, as root: starts Omarchy's real desktop from a folder, on the tablet's own screen.
# Nura's desktop is stopped meanwhile and always comes back: when the time is up, on "stop",
# if the test crashes, or after a restart of the tablet.
# usage: gate.sh start <rootfs folder> [minutes] [--reduced]
#        gate.sh rehearse <rootfs folder>    start the system without a desktop; Nura's stays open
#        gate.sh run <command>               run something in the test system, as its user
#        gate.sh shot <file.png> | stop | status
#        gate.sh collect <rootfs folder> <output folder>
set -eu
UNIT=omarchy-gate
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

case "${1:-}" in
stop) systemctl stop $UNIT; exit 0 ;;
status) systemctl status $UNIT --no-pager | head -n 12; exit 0 ;;
collect)
	R=$2 O=$3; mkdir -p "$O"
	# the whole start, not dmesg: warnings can push older lines out of the kernel's buffer
	journalctl -k -b --no-pager -o short-monotonic > "$O/dmesg.txt"
	journalctl -D "$R/var/log/journal" --no-pager -o short-monotonic > "$O/container.txt" 2>&1 || true
	cp "$R/home/gate/hyprland.log" "$O/" 2> /dev/null || echo "no Hyprland log" >&2
	echo "GPU faults and hangs in the kernel log: $(grep -ciE 'gpu fault|hangcheck|offending task' "$O/dmesg.txt")"
	echo "Kernel warnings since startup, by place:"
	grep -oE '(WARNING|BUG): [^ ]+( at [^ ,]+)?' "$O/dmesg.txt" | sort | uniq -c || true
	exit 0 ;;
run | shot)
	PID=$(pgrep -P "$(systemctl show -p MainPID --value $UNIT)" | head -n 1)
	[ -n "$PID" ] || { echo "the test isn't running" >&2; exit 1; }
	inside() {
		nsenter -t "$PID" -m -u -i -p -- /usr/bin/runuser -u gate -- /bin/bash -c '
			cd; export XDG_RUNTIME_DIR=/run/user/$(id -u)
			for w in "$XDG_RUNTIME_DIR"/wayland-?; do [ ! -S "$w" ] || export WAYLAND_DISPLAY=${w##*/}; done
			for h in "$XDG_RUNTIME_DIR"/hypr/*/; do [ ! -d "$h" ] || export HYPRLAND_INSTANCE_SIGNATURE=$(basename "$h"); done
			export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
			eval "$1"' gate "$1"
	}
	if [ "$1" = run ]; then inside "$2"; else inside 'grim -' > "$2"; fi
	exit 0 ;;
start | rehearse) ;;
*) sed -n '2,11p' "$0" >&2; exit 2 ;;
esac

MODE=$1
R=$(readlink -f "$2") MIN=${3:-20} REDUCED=${4:-}
[ -x "$R/usr/bin/Hyprland" ] || { echo "no Omarchy in $R" >&2; exit 1; }
systemctl is-active --quiet $UNIT && { echo "already running" >&2; exit 1; }

# the test user may open the graphics devices: same group numbers as on Nura
for n in /dev/dri/card0 /dev/dri/renderD128; do
	g=$(stat -c %g "$n")
	grep -q "^[^:]*:[^:]*:$g:.*gate" "$R/etc/group" || echo "nura$g:x:$g:gate" >> "$R/etc/group"
done
mkdir -p "$R/var/log/journal" "$R/etc/environment.d" "$R/etc/systemd/system/multi-user.target.wants"
printf 'LIBSEAT_BACKEND=seatd\n' > "$R/etc/environment.d/50-gate.conf"
# seatd hands Hyprland the screen and input devices; there are no virtual terminals in a container
cat > "$R/etc/systemd/system/gate-seatd.service" << 'EOF'
[Service]
Environment=SEATD_VTBOUND=0
ExecStart=/usr/bin/seatd -g video
EOF
cat > "$R/etc/systemd/system/gate-desktop.service" << 'EOF'
[Unit]
Requires=gate-seatd.service
After=gate-seatd.service systemd-user-sessions.service network.target
[Service]
User=gate
PAMName=login
Environment=LIBSEAT_BACKEND=seatd
WorkingDirectory=/home/gate
# uwsm normally learns the seat from the console, which a container does not have
ExecStart=/usr/bin/env XDG_SEAT=seat0 /usr/bin/uwsm start -g -1 -e -D Hyprland hyprland.desktop
# the log lives in memory: keep a copy
ExecStop=-/bin/sh -c 'cp /run/user/*/hypr/*/hyprland.log /home/gate/'
EOF
WANTS=$R/etc/systemd/system/multi-user.target.wants/gate-desktop.service
rm -f "$WANTS"
[ "$MODE" = rehearse ] || ln -s ../gate-desktop.service "$WANTS"
for s in greetd systemd-networkd systemd-resolved NetworkManager systemd-firstboot; do
	ln -sf /dev/null "$R/etc/systemd/system/$s.service"
done
L=$R/home/gate/.config/hypr/looknfeel.lua
sed -i '/-- gate:reduced/d' "$L" 2> /dev/null || true
[ "$REDUCED" != --reduced ] ||
	echo 'hl.config({ animations = { enabled = false }, decoration = { blur = { enabled = false }, shadow = { enabled = false } } }) -- gate:reduced' >> "$L"

# KillMode and Delegate as in systemd's own systemd-nspawn@.service
run() {
	systemd-run --quiet --unit=$UNIT --collect -p Delegate=yes -p KillMode=mixed -p TimeoutStopSec=30 "$@" \
		--quiet --keep-unit --register=no --machine=$UNIT --directory="$R" --boot --console=passive \
		--link-journal=no --resolv-conf=bind-host $BINDS
}
BINDS=
if [ "$MODE" = rehearse ]; then
	run -p RuntimeMaxSec=90 systemd-nspawn
	echo "rehearsing for 90 seconds at most"
	exit 0
fi

# free the screen: Nura's desktop session and login screen
systemctl stop plasmalogin
for s in $(loginctl list-sessions --no-legend | awk '{ print $1 }'); do
	[ "$(loginctl show-session "$s" -p Type --value)" != wayland ] || loginctl terminate-session "$s" || true
done
sleep 2
chvt 8 || true

BINDS="--bind=/dev/dri --bind=/dev/input --bind-ro=/run/udev"
if ! run -p RuntimeMaxSec=$((MIN * 60)) \
	-p ExecStopPost="/bin/sh -c 'chvt 1; systemctl start --no-block plasmalogin'" \
	-p "DeviceAllow=char-drm rw" -p "DeviceAllow=char-input rw" systemd-nspawn; then
	systemctl start plasmalogin
	exit 1
fi
# without Plasma, the power key would shut the tablet down
systemd-run --quiet --unit=$UNIT-awake --collect -p BindsTo=$UNIT.service -p After=$UNIT.service \
	systemd-inhibit --what=handle-power-key:handle-lid-switch:sleep:idle --who=gate --why=test sleep infinity || true
echo "started; Nura's desktop returns in $MIN minutes at the latest"
