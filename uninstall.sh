#!/usr/bin/env bash
# Removes Homebase Feeder from this station.
#
#   sudo ./uninstall.sh           stop the service and remove the script and unit (keeps the config)
#   sudo ./uninstall.sh --purge   also remove /etc/homebase-feeder (with the feeder key) and the system user
#
# Your decoders are not touched. The feeder stays listed in your Aeroframe account until you
# remove it there (Homebase → Feeders), which also stops its key from working.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo ./uninstall.sh" >&2; exit 1; }
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

if [ -d /run/systemd/system ]; then
  systemctl disable --now homebase-feeder 2>/dev/null || true
  rm -f /etc/systemd/system/homebase-feeder.service
  systemctl daemon-reload
fi
rm -f /usr/local/bin/homebase-feeder
echo "Removed the homebase-feeder service and script."

if [ "$PURGE" -eq 1 ]; then
  rm -rf /etc/homebase-feeder /run/homebase-feeder
  if id homebase-feeder >/dev/null 2>&1; then
    userdel homebase-feeder 2>/dev/null || true
  fi
  echo "Removed /etc/homebase-feeder and the homebase-feeder user."
else
  echo "Kept /etc/homebase-feeder/config.json (reinstalling picks it up). Use --purge to remove it."
fi
echo "Remove the feeder from your account too: Homebase → Feeders → the feeder → Remove feeder."
