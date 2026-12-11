<!-- Draft comment for https://github.com/miskcoo/ugreen_leds_controller/pull/100 (or a new issue "DXP4800 GT: v0.4-beta works on TrueNAS SCALE / HexOS") -->

**Test report: DXP4800 GT on TrueNAS SCALE 25.10 (HexOS), plus DXP2800 on PBS 4: v0.4-beta CLI works**

Thanks for the GT support in v0.4-beta. Results from two DXP4800 GT units and two DXP2800 units, using the CLI only (no `led-ugreen` module):

**DXP4800 GT (2 units)**
- OS: TrueNAS SCALE 25.10 (HexOS), kernel `6.12.113-production+truenas`, Debian 12 base
- CLI: v0.4-beta, built static with the repo Makefile (g++ 13, Ubuntu 24.04)
- Modules loaded: `i2c_piix4`, `i2c-dev`. No I801 adapter, so the new fallback probe was used.
- I²C adapters: `i2c-0`/`i2c-1` Synopsys DesignWare, `i2c-2`/`i2c-3`/`i2c-4` SMBus PIIX4 (ports 0, 2 at 0b00; port 1 at 0b20), `i2c-5` AMDGPU DM. The CLI found the controller by itself.
- `all -status` works. The controller reports disk1–disk8, netdev and power. At boot, power and one disk LED were at brightness 180.
- Writes work with `UGREEN_LEDS_WRITE_PROTOCOL=smbus-block`: on/off, color, brightness and blink on power, netdev, disk1–4.
- Bay order: disk1–disk4 light the bays left to right, and SATA HCTL order (`0:0:0:0` … `3:0:0:0`) matched the drive labels left to right on one unit.

**DXP2800 (2 units)**
- OS: Proxmox Backup Server 4, kernel `7.0.14-30-pve`, Debian 13
- Found on `SMBus I801 adapter at 0000:00:1f.4`. The default protocol works.
- The controller reports disk1–disk4 although the box has 2 bays. At power-on the firmware lights all of them white, so disk3/disk4 need an explicit `-off`.

Running it from a cron job / systemd timer once a minute for status (ZFS pool health, link and gateway, SMART), writing only on change. Scripts are here if useful for others: https://github.com/VSeidel-Lab/ugreen-leds-userspace

Happy to test further builds on the GT.
