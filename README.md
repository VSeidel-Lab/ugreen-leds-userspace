# ugreen-leds-userspace

Status LEDs for UGREEN NAS boxes running **TrueNAS SCALE / HexOS** or **Proxmox Backup Server / Proxmox VE / Debian**, without building or loading a kernel module.

A small bash script reads system state once a minute and sets the front LEDs through `ugreen_leds_cli`, the userspace tool from [miskcoo/ugreen_leds_controller](https://github.com/miskcoo/ugreen_leds_controller). All the hard work of decoding the LED controller is miskcoo's; this repo adds the glue for appliance-style systems where you can't (or don't want to) install kernel modules.

| LED | Meaning |
|---|---|
| power | white = OK · amber blinking = a ZFS pool is not healthy |
| netdev | blue = link up and gateway answers · amber = link but no gateway · red blinking = no link |
| diskN | green = present, SMART OK (or spun down) · amber = SMART attribute at threshold · red = SMART says FAILING · red blinking = configured disk missing · off = empty bay |

No disk activity blinking: that needs the kernel module. The script only writes to the LED controller when a state changes.

## Tested on

| Model | OS | Write protocol | Result |
|---|---|---|---|
| DXP4800 GT (AMD Ryzen Embedded) | TrueNAS 25.10 / HexOS, kernel 6.12 | `smbus-block` | Works (2 units) |
| DXP2800 (Intel N100) | Proxmox Backup Server 4, kernel 7.0 PVE | default | Works (2 units) |

Other models supported by the upstream CLI should work the same way. Reports welcome.

**DXP4800 GT:** you need upstream **v0.4-beta or newer**. Older releases only look for the Intel "SMBus I801 adapter" and won't find the GT's LED controller. v0.4-beta probes each I²C bus for a controller at address `0x3a` (read-only) and adds the `smbus-block` write mode the GT needs.

## Files

| File | Purpose |
|---|---|
| `ugreen-led-status` | The status script. `ugreen-led-status <config> update` (every minute) or `off` (at shutdown). |
| `ugreen-led-preflight.sh` | Checks a box before installing: model, modules, I²C buses, LED controller, disks, network ports. Writes a draft config. `--write` also tests the LEDs. |
| `install-systemd.sh`, `uninstall-systemd.sh` | Install/remove on systemd hosts (PBS, PVE, Debian). |
| `systemd/` | Timer, update service and shutdown service. |
| `examples/` | Example configs for TrueNAS/HexOS and PBS. |
| `.github/workflows/build-cli.yml` | Optional: builds a static `ugreen_leds_cli` from upstream in GitHub Actions. |

## 1. Get `ugreen_leds_cli` (static binary)

Build it yourself on any throwaway x86-64 Debian/Ubuntu machine or container. No compiler is needed on the NAS:

```bash
sudo apt update && sudo apt install -y git build-essential file
git clone https://github.com/miskcoo/ugreen_leds_controller.git
cd ugreen_leds_controller && git checkout v0.4-beta && cd cli && make
file ugreen_leds_cli                 # must say "statically linked"
./ugreen_leds_cli | head -3          # help must list -write-protocol
```

Or download it from this repo's Releases, built by the workflow from an unmodified upstream tag. The build is reproducible: building v0.4-beta on Ubuntu 24.04 gives SHA-256 bda08c13dfbf0da07556604313a4c9f2d0ac64b3565b8ba44bdfc688486e39f5, so you can check a self-built binary against the release.

## 2. Preflight (any OS)

Put `ugreen_leds_cli`, `ugreen-led-status` and `ugreen-led-preflight.sh` in one folder on the box, then as root:

```bash
./ugreen-led-preflight.sh            # read-only; writes ugreen-led-status.conf.draft
./ugreen-led-preflight.sh --write    # LED test: power white, netdev blue, disk1..4 blink in turn, then off
```

Check the draft config:
- `WRITE_PROTOCOL` is set from the model (`smbus-block` on the DXP4800 GT).
- `NETIFS` lists the physical ports. The LED counts as "up" if any of them has a link.
- `DISK_SERIALS` lists the SATA disks in HCTL order, padded with `-` to four entries. HCTL order matched the physical bays left to right on the units tested here, but **confirm it against the drive labels** before you trust a red LED to point at the right drive.

If the read-only run finds no LED controller, nothing has been changed. Open an issue with its output.

## 3a. Install on TrueNAS SCALE / HexOS

The TrueNAS root filesystem is reset on updates, so everything lives on a pool dataset and is started from the TrueNAS UI.

1. **Datasets → Add Dataset**: create an **unencrypted** dataset such as `<pool>/admin` with no share. Don't use an encrypted dataset: it may still be locked when the box boots.
2. In **System → Shell** (as root), create the folder and let your SSH user write to it:
   ```bash
   mkdir -p /mnt/<pool>/admin/ugreen-leds && chown <user> /mnt/<pool>/admin/ugreen-leds
   ```
   Copy the three files there (for example with `scp`), run the preflight from that folder, then `cp ugreen-led-status.conf.draft ugreen-led-status.conf`.
3. **System → Advanced Settings → Init/Shutdown Scripts → Add** two entries of type **Command**:
   - When **Post Init**:
     `modprobe i2c-dev && /mnt/<pool>/admin/ugreen-leds/ugreen-led-status /mnt/<pool>/admin/ugreen-leds/ugreen-led-status.conf update`
   - When **Shutdown**:
     `/mnt/<pool>/admin/ugreen-leds/ugreen-led-status /mnt/<pool>/admin/ugreen-leds/ugreen-led-status.conf off`

   The default 10 s timeout is enough.
4. **System → Advanced Settings → Cron Jobs → Add**: user `root`, schedule `* * * * *`, hide stdout and stderr, command:
   `/mnt/<pool>/admin/ugreen-leds/ugreen-led-status /mnt/<pool>/admin/ugreen-leds/ugreen-led-status.conf update`
5. Reboot once to check.

The init scripts and cron job are part of the TrueNAS configuration, so they survive updates and are included in config backups. The files stay on the pool.

## 3b. Install on PBS / Proxmox VE / Debian

From the folder where you ran the preflight, with this repo's files next to it:

```bash
./install-systemd.sh
```

It installs to `/usr/local/bin`, loads `i2c-dev` at boot, copies the draft to `/etc/ugreen-led-status.conf`, and enables a one-minute timer plus a shutdown unit. At the end it prints the LED state read back from the controller.

## Notes

- **Don't load the `led-ugreen` kernel module** at the same time: the CLI refuses to work while it's loaded.
- **Dark LEDs during boot are normal.** The LED controller keeps its state across a reboot, and the shutdown step turns everything off. The LEDs come back when the Post Init command or the timer runs. After a full power cut, the firmware lights all LEDs white until then.
- **2-bay models:** the LED controller exposes four disk LEDs, and the firmware lights all of them at power-on. Keep the `- -` padding so the unused ones get switched off.
- **Spun-down disks:** `smartctl -n standby` doesn't wake them, and they show green.
- **All LEDs stay off and `/run/ugreen-led-status/` is empty?** The cron job (or timer) is probably running the script with `off` instead of `update`. The shutdown command and the cron command look almost identical, so this is easy to mix up. On TrueNAS check with `midclt call cronjob.query | jq -c '.[] | {id, command}'`: the LED entry must end in `ugreen-led-status.conf update`. `all -status` then shows every LED as `status = off`.
- **Force a full rewrite:** `rm /run/ugreen-led-status/*`. Write failures are logged with tag `ugreen-led` (`journalctl -t ugreen-led`).
- **To remove:** delete the cron job and init scripts (TrueNAS) or run `./uninstall-systemd.sh`, then `ugreen_leds_cli all -off`.

## Disclaimer

Use at your own risk. The CLI briefly reads address `0x3a` on each I²C bus while looking for the LED controller, and writes only to the controller it finds. Nothing here is affiliated with UGREEN, iXsystems, HexOS or Proxmox.

## Credits and license

- `ugreen_leds_cli` and the LED protocol work: [miskcoo/ugreen_leds_controller](https://github.com/miskcoo/ugreen_leds_controller), MIT. DXP4800 GT support from PR #100.
- Scripts in this repo: MIT, see `LICENSE`.
