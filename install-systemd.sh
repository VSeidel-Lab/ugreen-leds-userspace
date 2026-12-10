#!/bin/bash
# install-systemd.sh - install ugreen-led-status on a systemd host (PBS, Proxmox VE, Debian, Ubuntu).
# Run as root from the repo folder, after ./ugreen-led-preflight.sh has written
# ugreen-led-status.conf.draft and ugreen_leds_cli sits next to this script.
# Not for TrueNAS/HexOS (its root filesystem is reset on updates); see README.
set -eu
cd "$(dirname "$0")"
[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
[ -f ugreen_leds_cli ] || { echo "ugreen_leds_cli missing (build it first, see README)" >&2; exit 1; }
[ -f ugreen-led-status.conf.draft ] || [ -f /etc/ugreen-led-status.conf ] || { echo "run ./ugreen-led-preflight.sh first" >&2; exit 1; }

install -m 755 ugreen_leds_cli ugreen-led-status /usr/local/bin/
echo i2c-dev > /etc/modules-load.d/i2c-dev.conf
modprobe i2c-dev

if [ -f /etc/ugreen-led-status.conf ]; then
  echo "keeping existing /etc/ugreen-led-status.conf"
else
  sed 's#^CLI=.*#CLI=/usr/local/bin/ugreen_leds_cli#' ugreen-led-status.conf.draft > /etc/ugreen-led-status.conf
fi

install -m 644 systemd/ugreen-led-status.service systemd/ugreen-led-status.timer \
               systemd/ugreen-led-off.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now ugreen-led-status.timer ugreen-led-off.service
rm -f /run/ugreen-led-status/*
systemctl start ugreen-led-status.service

echo; cat /etc/ugreen-led-status.conf
echo; systemctl is-active ugreen-led-status.timer ugreen-led-off.service
echo; WP="$(. /etc/ugreen-led-status.conf; echo "${WRITE_PROTOCOL:-}")"
UGREEN_LEDS_WRITE_PROTOCOL="$WP" /usr/local/bin/ugreen_leds_cli all -status
