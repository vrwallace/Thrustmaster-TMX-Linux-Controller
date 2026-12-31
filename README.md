# Thrustmaster TMX Linux Controller

Interactive terminal control panel (`tmxmenu.sh`), DKMS installer (`install-tmx.sh`), and `udev` + `systemd` auto-switcher for the **Thrustmaster TMX Force Feedback Racing Wheel** on Linux (Ubuntu / Debian / Zorin OS).

## Why this exists

Out of the box on Linux, the Thrustmaster TMX boots in Xbox/GIP mode (`044f:b67e`) and gets claimed by `xpad` as a generic Xbox pad with broken steering/pedals and no Force Feedback.

This setup:
1. **Automatically switches** only the TMX (`044f:b67e` or intermediate `044f:b65d` after a warm reboot from Windows → `044f:b67f`) on boot and hotplug via `udev` + `systemd` using patched [`tmdrv`](https://github.com/vrwallace/tmdrv) (**without** blacklisting `xpad`, so your other Xbox/game controllers keep working).
2. **Builds and installs** patched [`hid-t150`](https://github.com/vrwallace/t150_driver) via DKMS for full 16-bit steering (zero deadzone and zero fuzz), 3 separate analog pedals, configurable rotation angle (`270°–900°`), Force Feedback, sleep/wake recovery, and autocenter control.
3. **Provides `tmxmenu.sh`**, an interactive terminal menu for adjusting wheel settings live (no `sudo` needed), testing inputs/FFB, saving boot defaults, and configuring Proton/Steam (Wreckfest 2).

## Upstream Pull Requests

Bug fixes discovered while setting this up on Linux `7.0` (`PREEMPT_DYNAMIC`) have been submitted upstream:
- [`scarburato/t150_driver#73`](https://github.com/scarburato/t150_driver/pull/73) — `GFP_ATOMIC` in spinlock-held FFB callbacks, fixed 2-byte `0x43` FFB gain wire scaling, zero-initialized effect structs, envelope `fade_length` & periodic `phase` fixes, zeroed `flat`/`fuzz` on steering & pedals, `250 ms` USB timeouts, `CONFIG_PM` `.reset_resume`, and safe disconnect teardown order.
- [`her001/tmdrv#14`](https://github.com/her001/tmdrv/pull/14) — bounded timeout, poll sleep, explicit `handle.close()`, and resuming from intermediate/final USB PIDs (`044f:b65d`, `044f:b67f`).

## Quick Install (Ubuntu / Debian / Zorin OS)

```bash
git clone https://github.com/vrwallace/Thrustmaster-TMX-Linux-Controller.git ~/tmx
cd ~/tmx
sudo bash install-tmx.sh
```

### Non-DKMS install (optional)
If you prefer not to use DKMS (or are on a distro without DKMS), pass `--no-dkms`:
```bash
sudo bash install-tmx.sh --no-dkms
```
This compiles `hid-t150.ko` directly for the running kernel, signs it automatically if `/var/lib/shim-signed/mok/MOK.priv` exists, and installs it to `/lib/modules/$(uname -r)/extra/`. *(You will need to re-run it after kernel updates.)*

> **Secure Boot note:** If Secure Boot is enabled, DKMS automatically signs `hid-t150.ko.zst` with `/var/lib/shim-signed/mok/MOK.der`. If `modprobe hid-t150` reports `Key was rejected by service`, run:
> ```bash
> sudo mokutil --import /var/lib/shim-signed/mok/MOK.der
> ```
> Pick a temporary password, reboot, and choose **Enroll MOK → Continue → Yes → enter password → Reboot**.

## Usage (`tmxmenu.sh`)

```bash
~/tmx/tmxmenu.sh
# Or quick status check:
~/tmx/tmxmenu.sh --status
```

Optional global command symlink:
```bash
sudo ln -sf ~/tmx/tmxmenu.sh /usr/local/bin/tmxmenu
```

### Menu features
- **Live status header:** USB mode (`044f:b67f` vs `044f:b67e`), `hid_t150` module status, firmware version, current rotation angle, FFB gain `%`, and autocenter state
- **Instant settings (no `sudo`):** Rotation range (`270°–900°`, `900°` recommended to avoid soft-stop wraparound), FFB gain `%`, autocenter spring toggle & strength, and zeroing `evdev` center deadzone
- **Testing & diagnostics:** `jstest`, `evtest`, `fftest`, and full USB/DKMS/kernel-log status
- **Boot defaults & Steam/Proton tools:** Save default rotation range & autocenter to `udev`, trigger manual Xbox→PC mode switch, and manage Wreckfest 2 Proton `winebus` settings (`DisableHidraw=1`, `Enable SDL=1`)

## Steam / Proton notes (e.g., Wreckfest 2)

1. In Steam: **Game Properties → Controller → Disable Steam Input** (keeps Steam Input enabled for your other games/controllers).
2. In Steam: **Game Properties → General → Launch Options**, add:
   ```bash
   PROTON_DISABLE_HIDRAW=1 %command%
   ```
   Because `hid-t150` starts USB input streaming when `/dev/input/event*` (`evdev`) is opened (not `/dev/hidraw*`), disabling `hidraw` ensures Proton/Wine always reads your TMX through `hid-t150` — even across Proton updates and reboots. (`install-tmx.sh` also intentionally omits `hidraw` permissions, and `tmxmenu.sh` → **Option 11 → 2** sets `DisableHidraw=1` + `Enable SDL=1` in Wreckfest 2's prefix.)
3. Thrustmaster pedals report `1023` (max) untouched and `0` when pressed — toggle **Invert** on Gas/Brake/Clutch in-game.
4. Recommended in-game wheel tuning for Wreckfest 2: set **Steering Deadzone = `0%`**, **Steering Saturation = `100%`**, **Steering Speed Sensitivity = `0%`**, keep **FFB Gain / Main Force** around `50–75%`, lower **Dynamic Damping** if straight-line steering feels stiff, and set **`enable_autocenter = n`** ("By the game", via `tmxmenu.sh` Option 3 / Option 10) so the hardware centering spring doesn't fight Wreckfest 2's grid-start FFB.
5. Plug the TMX directly into a rear motherboard USB port rather than a chained USB hub for reliable FFB and low latency.
