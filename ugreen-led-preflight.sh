#!/bin/bash
# ugreen-led-preflight.sh - check and test UGREEN front-LED control on a DXP4800 GT (or DXP2800)
# running TrueNAS/HexOS or PBS, before installing ugreen-led-status.
#
# Usage (as root, from the folder holding ugreen_leds_cli and ugreen-led-status):
#   ./ugreen-led-preflight.sh            read-only checks, prints a draft config
#   ./ugreen-led-preflight.sh --write    also runs LED write tests and one status update
#
# Read-only mode changes nothing except loading the stock i2c-dev module.
# --write changes only the front LEDs; it turns them all off at the end.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
CLI="${CLI:-$HERE/ugreen_leds_cli}"
STATUS="$HERE/ugreen-led-status"
DRAFT="$HERE/ugreen-led-status.conf.draft"
WRITE=0; [ "${1:-}" = "--write" ] && WRITE=1

ok()   { printf '  \033[32mOK\033[0m    %s\n' "$*"; }
warn() { printf '  \033[33mWARN\033[0m  %s\n' "$*"; }
fail() { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; }
hdr()  { printf '\n== %s\n' "$*"; }
die()  { fail "$*"; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run as root (sudo -i first)"

hdr "System"
model="$(cat /sys/class/dmi/id/product_name 2>/dev/null)"
echo "  model:  ${model:-unknown}"
echo "  kernel: $(uname -r)"
. /etc/os-release 2>/dev/null && echo "  os:     ${PRETTY_NAME:-?}"
case "$model" in
  *4800*GT*) PROTO=smbus-block ;;
  *) PROTO="" ;;
esac
PROTO="${WRITE_PROTOCOL-$PROTO}"          # override: WRITE_PROTOCOL=legacy ./ugreen-led-preflight.sh
echo "  write protocol to use: ${PROTO:-default (legacy)}"

hdr "Kernel modules"
if lsmod | grep -q '^led_ugreen'; then
  die "led_ugreen kernel module is loaded; the CLI won't work while it is (rmmod led_ugreen)"
else
  ok "led_ugreen not loaded"
fi
if modprobe i2c-dev 2>/dev/null || [ -d /sys/class/i2c-dev ]; then
  ok "i2c-dev available"
else
  die "i2c-dev cannot be loaded; LED control isn't possible without kernel changes"
fi
for m in i2c_designware_platform i2c_designware_core i2c_piix4 i2c_i801; do
  if lsmod | grep -q "^$m "; then echo "  loaded: $m"; fi
done

hdr "I2C adapters"
found=0
for d in /sys/class/i2c-dev/i2c-*; do
  [ -e "$d" ] || continue
  found=1
  printf '  %-8s %s\n' "$(basename "$d")" "$(cat "$d/device/name" 2>/dev/null)"
done
[ "$found" -eq 1 ] || die "no /dev/i2c-* buses exposed; LED control isn't possible without kernel changes"

hdr "LED tool"
[ -f "$CLI" ] || die "ugreen_leds_cli not found next to this script"
chmod 755 "$CLI" "$STATUS" 2>/dev/null
"$CLI" >/dev/null 2>&1; rc=$?          # no args = print help, no I2C access
if [ $rc -eq 126 ] || [ $rc -eq 127 ]; then
  die "can't execute $CLI (noexec filesystem?). Move the folder to an unencrypted pool dataset, e.g. /mnt/<pool>/admin/ugreen-leds"
fi
[ -n "$PROTO" ] && export UGREEN_LEDS_WRITE_PROTOCOL="$PROTO"
st="$("$CLI" all -status 2>&1)"; rc=$?
echo "$st" | sed 's/^/  /'
if [ $rc -ne 0 ] || [ -z "$(echo "$st" | grep -v -i 'warning')" ]; then
  die "the tool found no LED controller. Note the output above; nothing was changed"
fi
ok "LED controller answers"

hdr "Disks (SATA, in HCTL order = upstream's default bay order, UNVERIFIED on the GT)"
lsblk -S -x hctl -o HCTL,NAME,SERIAL,SIZE,MODEL,TRAN 2>/dev/null | sed 's/^/  /'
mapfile -t SERIALS < <(lsblk -S -x hctl -no SERIAL,TRAN 2>/dev/null | awk '$2=="sata"{print $1}')
# The LED controller has 4 disk LEDs on 2- and 4-bay models; pad with "-" so unused bay LEDs get switched off
while [ "${#SERIALS[@]}" -lt 4 ]; do SERIALS+=("-"); done

hdr "Network (physical interfaces)"
NIFS=()
for n in /sys/class/net/*; do
  i="$(basename "$n")"
  [ -e "$n/device" ] || continue          # skip bridges, bonds, vlans, lo
  printf '  %-12s carrier=%s speed=%s\n' "$i" "$(cat "$n/carrier" 2>/dev/null || echo ?)" "$(cat "$n/speed" 2>/dev/null || echo ?)"
  NIFS+=("$i")
done
echo "  default gateway: $(ip route show default | awk '{print $3; exit}')"

hdr "Pools (for the unencrypted admin dataset)"
if command -v zfs >/dev/null 2>&1; then
  zfs list -H -d 1 -o name,encryption,exec,mountpoint 2>/dev/null | grep -v '^boot-pool' | \
    awk '{printf "  %-40s encryption=%-12s exec=%-4s %s\n",$1,$2,$3,$4}'
  echo "  -> pick or create one with encryption=off and exec=on (e.g. <pool>/admin)"
fi

cat > "$DRAFT" <<EOF
# Draft written by ugreen-led-preflight.sh on $(hostname) $(date -I). Check before use.
CLI=$CLI
WRITE_PROTOCOL=$PROTO
BRIGHTNESS=64
NETIFS=(${NIFS[*]})
# Bay order from HCTL (upstream default); confirm in the --write test
DISK_SERIALS=(${SERIALS[*]})
STATE_DIR=/run/ugreen-led-status
EOF
hdr "Draft config written to $DRAFT"
sed 's/^/  /' "$DRAFT"

if [ "$WRITE" -eq 0 ]; then
  echo; echo "Read-only checks done. Re-run with --write to test the LEDs."
  exit 0
fi

hdr "Write tests (watch the front panel)"
w() { "$CLI" "$@" >/dev/null 2>&1; }
if w power -color 255 255 255 -on -brightness 64; then ok "power -> white"; else
  die "write failed${PROTO:+ with $PROTO}. Try the other protocol: UGREEN_LEDS_WRITE_PROTOCOL=legacy $CLI power -color 255 255 255 -on"
fi
sleep 2
w netdev -color 0 120 255 -on -brightness 64 && ok "netdev -> blue" || fail "netdev write failed"
sleep 2
w all -off
for b in 1 2 3 4; do
  s="${SERIALS[$((b-1))]:--}"
  if w "disk$b" -color 255 0 0 -blink 200 200 -brightness 64; then
    ok "disk$b blinking red for 5 s  (config says serial: $s)"
  else
    fail "disk$b write failed"
  fi
  sleep 5
  w "disk$b" -off
done
echo "  Expect disk1..disk4 left to right (on 2-bay models disk3/disk4 show nothing)."
echo "  The serial-to-bay order is an assumption (SATA HCTL order). Confirm it against"
echo "  the drive labels when the box is next open."

hdr "One full status update with the draft config"
tmpconf="$(mktemp)"; sed 's#^STATE_DIR=.*#STATE_DIR=/run/ugreen-led-preflight#' "$DRAFT" > "$tmpconf"
if bash "$STATUS" "$tmpconf" update; then
  ok "ugreen-led-status ran; LEDs now show live state (power, netdev, disks)"
else
  fail "ugreen-led-status returned an error"
fi
journalctl -t ugreen-led --since "-2min" --no-pager 2>/dev/null | tail -5 | sed 's/^/  log: /'
echo; read -r -t 30 -p "  Look at the panel, then press Enter to turn the LEDs off (30 s)... " _ || true
bash "$STATUS" "$tmpconf" off; rm -rf "$tmpconf" /run/ugreen-led-preflight
echo; ok "done. LEDs off; nothing installed."
