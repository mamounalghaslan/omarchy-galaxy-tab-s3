#!/bin/bash
# usage: firewall-files.sh <etc folder>
# Turns ufw on and takes out the two things this kernel cannot do: logging blocked traffic (no xt_LOG) and matching
# IPv6 routing headers (no ip6t_rt; Linux itself ignores the type 0 ones that rule drops). With them ufw loads only
# part of its rules at startup and then refuses everything that comes in.
set -euo pipefail
E=${1:?usage: firewall-files.sh <etc folder>}/ufw
for f in ufw.conf user.rules user6.rules before6.rules; do [ -f "$E/$f" ] || { echo "error: no $E/$f" >&2; exit 1; }; done
sed -i 's/^ENABLED=.*/ENABLED=yes/; s/^LOGLEVEL=.*/LOGLEVEL=off/' "$E/ufw.conf"
sed -i '/^### LOGGING ###$/,/^### END LOGGING ###$/{/^###/!d}; / -j LOG /d' "$E/user.rules" "$E/user6.rules"
sed -i '/^-A .* -m rt /d' "$E/before6.rules"
