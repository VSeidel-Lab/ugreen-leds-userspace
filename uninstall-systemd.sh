#!/bin/bash
# uninstall-systemd.sh - remove what install-systemd.sh installed and turn the LEDs off.
set -u
[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
systemctl disable --now ugreen-led-status.timer ugreen-led-off.service 2>/dev/null
[ -x /usr/local/bin/ugreen-led-status ] && /usr/local/bin/ugreen-led-status /etc/ugreen-led-status.conf off
rm -f /etc/systemd/system/ugreen-led-status.{service,timer} /etc/systemd/system/ugreen-led-off.service
systemctl daemon-reload
rm -f /usr/local/bin/ugreen-led-status /usr/local/bin/ugreen_leds_cli /etc/modules-load.d/i2c-dev.conf
echo "removed; /etc/ugreen-led-status.conf kept"
