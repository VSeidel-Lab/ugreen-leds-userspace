<!-- Draft post for the HexOS community forum. Suggested category: Hardware / Guides. -->

# Working front LEDs on the UGREEN DXP4800 GT with HexOS: no kernel module, survives updates

Out of the box, HexOS leaves the DXP4800 GT's front LEDs in their boot state: power on, everything else dark or random. Here's how I got them showing real status again. You don't need to build a kernel module or touch the boot drive, and it survives HexOS/TrueNAS updates.

**What you get**
- **Power LED:** white when all pools are healthy, amber blinking when a pool isn't.
- **Network LED:** blue when the link is up and the gateway answers, amber when there's a link but no gateway, red blinking when there's no link.
- **Disk LEDs:** green when the disk is OK, amber when a SMART value is at its threshold, red when SMART reports a failing disk, red blinking when a disk is missing.
- No activity blinking: that would need the kernel module.

**How it works**
The open-source project [miskcoo/ugreen_leds_controller](https://github.com/miskcoo/ugreen_leds_controller) includes a small command-line tool that talks to the LED chip directly. Its **v0.4-beta** release added DXP4800 GT support. A short script runs it once a minute from a TrueNAS cron job. Everything lives on a pool dataset, so HexOS updates don't remove it.

I've tested it on two DXP4800 GTs (HexOS on TrueNAS 25.10) and two DXP2800s running Proxmox Backup Server. Scripts and full instructions: **https://github.com/Pacsterdude/ugreen-leds-userspace**

## Steps (about 15 minutes)

You'll need the TrueNAS UI (HexOS → Settings → open TrueNAS), SSH access, and any Linux machine or container to build the tool on.

1. **Build the LED tool once**, on a throwaway Ubuntu/Debian machine or container:
   ```bash
   sudo apt install -y git build-essential
   git clone https://github.com/miskcoo/ugreen_leds_controller.git
   cd ugreen_leds_controller && git checkout v0.4-beta && cd cli && make
   ```
   Use v0.4-beta or newer: older versions can't find the GT's LED chip. (Or download the prebuilt file from the repo's Releases.)

2. **Create an unencrypted dataset** in the TrueNAS UI: Datasets → your pool → Add Dataset → `admin`, no share. It must be unencrypted, because encrypted datasets may still be locked at boot.

3. **Make a folder for the files.** In the TrueNAS UI's System → Shell:
   ```bash
   sudo -i
   mkdir -p /mnt/<pool>/admin/ugreen-leds && chown <your-user> /mnt/<pool>/admin/ugreen-leds
   ```

4. **Copy three files there:** `ugreen_leds_cli` (built in step 1), plus `ugreen-led-status` and `ugreen-led-preflight.sh` from the repo. For example:
   ```bash
   scp ugreen_leds_cli ugreen-led-status ugreen-led-preflight.sh <your-user>@<nas-ip>:/mnt/<pool>/admin/ugreen-leds/
   ```

5. **Test.** Back in System → Shell, as root:
   ```bash
   cd /mnt/<pool>/admin/ugreen-leds && chmod 755 ugreen_leds_cli ugreen-led-status ugreen-led-preflight.sh
   ./ugreen-led-preflight.sh             # read-only checks, writes a draft config
   ./ugreen-led-preflight.sh --write     # watch the front panel: power, network, then disk 1 to 4
   cp ugreen-led-status.conf.draft ugreen-led-status.conf
   ```

6. **Make it permanent** in the TrueNAS UI:
   - System → Advanced Settings → **Init/Shutdown Scripts** → Add, type Command, when **Post Init**:
     `modprobe i2c-dev && /mnt/<pool>/admin/ugreen-leds/ugreen-led-status /mnt/<pool>/admin/ugreen-leds/ugreen-led-status.conf update`
   - Add a second one, when **Shutdown**:
     `/mnt/<pool>/admin/ugreen-leds/ugreen-led-status /mnt/<pool>/admin/ugreen-leds/ugreen-led-status.conf off`
   - System → Advanced Settings → **Cron Jobs** → Add: user `root`, schedule `* * * * *`, hide output, with the same command as Post Init but without `modprobe i2c-dev &&`.

7. **Reboot once.** The LEDs stay dark during boot and come on when TrueNAS has finished starting. That's expected.

## Good to know
- **Check the bay order.** The disks are mapped to bays in SATA port order. That matched the drive labels on my unit, but check the serials on yours before you trust a red LED to point at the right drive.
- **Updates and backups:** the cron job and init scripts are part of the TrueNAS config, so they survive HexOS updates and are included in config backups.
- **To undo:** delete the cron job and the two init scripts, then run `ugreen_leds_cli all -off`.
- **Risk:** this is community software, and GT support upstream is still marked beta. It worked fine for me, but use it at your own risk.

Questions and test reports from other UGREEN models are welcome.
