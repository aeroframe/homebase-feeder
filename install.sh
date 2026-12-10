#!/usr/bin/env bash
# Installs Homebase Feeder on a station that already runs an ADS-B decoder, then runs its setup.
#
#   sudo ./install.sh                 from a clone of this repository
#   sudo ./install.sh --key hbf_…     any setup options are passed through
#   sudo ./install.sh --no-setup      install only; run "sudo homebase-feeder setup" later
#
# It copies one script and one systemd unit, and adds an unprivileged "homebase-feeder" system
# user. It does not install packages or touch dump1090, readsb, dump978, or any other feeder.
set -euo pipefail

REPO_RAW="${HOMEBASE_FEEDER_RAW:-https://raw.githubusercontent.com/aeroframe/homebase-feeder/main}"
BIN=/usr/local/bin/homebase-feeder
UNIT=/etc/systemd/system/homebase-feeder.service
CONF_DIR=/etc/homebase-feeder
USER_NAME=homebase-feeder

say()  { printf '\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || fail "Run as root: sudo ./install.sh"
[ "$(uname -s)" = "Linux" ] || fail "Homebase Feeder runs on Linux (Raspberry Pi OS, Debian, Ubuntu, DietPi, …)."

RUN_SETUP=1
SETUP_ARGS=()
for arg in "$@"; do
  if [ "$arg" = "--no-setup" ]; then RUN_SETUP=0; else SETUP_ARGS+=("$arg"); fi
done

# Python 3.7+ ships with Raspberry Pi OS and Debian; it is not installed here.
command -v python3 >/dev/null 2>&1 || fail "python3 is missing. Install it with your package manager (sudo apt install python3), then run this again."
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 7) else 1)' \
  || fail "Homebase Feeder needs Python 3.7 or newer (found $(python3 --version 2>&1))."

# The files: next to this script when run from a clone, otherwise downloaded.
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
TMP=""
if [ -z "$SRC_DIR" ] || [ ! -f "$SRC_DIR/homebase-feeder" ] || [ ! -f "$SRC_DIR/systemd/homebase-feeder.service" ]; then
  command -v curl >/dev/null 2>&1 || fail "Run this from a clone of the repository, or install curl."
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  say "Downloading Homebase Feeder…"
  mkdir -p "$TMP/systemd"
  curl -fsSL "$REPO_RAW/homebase-feeder" -o "$TMP/homebase-feeder"
  curl -fsSL "$REPO_RAW/systemd/homebase-feeder.service" -o "$TMP/systemd/homebase-feeder.service"
  SRC_DIR="$TMP"
fi
python3 -m py_compile "$SRC_DIR/homebase-feeder" 2>/dev/null || true
rm -rf "$SRC_DIR/__pycache__" 2>/dev/null || true

say "Installing Homebase Feeder…"
if ! id "$USER_NAME" >/dev/null 2>&1; then
  NOLOGIN="$(command -v nologin || echo /usr/sbin/nologin)"
  useradd --system --no-create-home --home-dir /nonexistent --shell "$NOLOGIN" "$USER_NAME"
  echo "  added system user $USER_NAME"
fi
install -m 0755 "$SRC_DIR/homebase-feeder" "$BIN"
echo "  $BIN ($("$BIN" --version))"
install -d -m 0750 -o root -g "$USER_NAME" "$CONF_DIR"
[ -f "$CONF_DIR/config.json" ] && chgrp "$USER_NAME" "$CONF_DIR/config.json" && chmod 0640 "$CONF_DIR/config.json"

if [ -d /run/systemd/system ]; then
  install -m 0644 "$SRC_DIR/systemd/homebase-feeder.service" "$UNIT"
  systemctl daemon-reload
  echo "  $UNIT"
  # An upgrade: pick up the new script if it was already running.
  if systemctl is-active --quiet homebase-feeder; then
    systemctl restart homebase-feeder
    echo "  restarted the running service"
  fi
else
  echo "  systemd not found: run '$BIN run' under your own supervisor."
fi
echo

if [ "$RUN_SETUP" -eq 1 ]; then
  # Setup asks questions; read them from the terminal even when this script was piped in.
  if [ -t 0 ]; then
    exec "$BIN" setup "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
  elif [ -r /dev/tty ]; then
    exec "$BIN" setup "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}" < /dev/tty
  else
    exec "$BIN" setup --yes "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
  fi
fi
say "Installed. Next: sudo homebase-feeder setup"
