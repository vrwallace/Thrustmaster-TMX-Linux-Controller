#!/usr/bin/env bash
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
  echo "Please run with sudo: sudo bash $0"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="1.0"
USE_DKMS=1

for arg in "$@"; do
  case "${arg}" in
    --no-dkms) USE_DKMS=0 ;;
    -h|--help)
      echo "Usage: sudo bash $0 [--no-dkms]"
      echo "  (default)  Build and install hid-t150 via DKMS (auto-rebuilds on kernel updates)"
      echo "  --no-dkms  Build hid-t150 directly with make, sign if MOK exists, install to /lib/modules/\$(uname -r)/extra/"
      exit 0
      ;;
    *)
      echo "Unknown option: ${arg} (use --no-dkms or --help)"
      exit 1
      ;;
  esac
done

if [[ "${USE_DKMS}" -eq 1 ]]; then
  echo "=== 1/5 Installing dependencies (dkms, python3-libusb1, joystick, git) ==="
  apt-get update
  apt-get install -y dkms python3-libusb1 joystick git
else
  echo "=== 1/5 Installing dependencies (build-essential, python3-libusb1, joystick, git) ==="
  apt-get update
  apt-get install -y build-essential python3-libusb1 joystick git
fi

if [[ ! -d "${SCRIPT_DIR}/tmdrv" ]]; then
  echo "Cloning patched tmdrv..."
  git clone -b fix/switch-wait-timeout https://github.com/vrwallace/tmdrv.git "${SCRIPT_DIR}/tmdrv"
fi

if [[ ! -d "${SCRIPT_DIR}/t150_driver" ]]; then
  echo "Cloning patched t150_driver..."
  git clone -b fix/ffb-atomic-gain-and-safety https://github.com/vrwallace/t150_driver.git "${SCRIPT_DIR}/t150_driver"
fi

echo "=== 2/5 Installing patched tmdrv to /usr/local/lib/tmdrv ==="
rm -rf /usr/local/lib/tmdrv
mkdir -p /usr/local/lib/tmdrv
cp -a "${SCRIPT_DIR}/tmdrv/tmdrv.py" /usr/local/lib/tmdrv/
cp -a "${SCRIPT_DIR}/tmdrv/tmdrv_devices" /usr/local/lib/tmdrv/
chmod 0755 /usr/local/lib/tmdrv/tmdrv.py

if [[ "${USE_DKMS}" -eq 1 ]]; then
  echo "=== 3/5 Building & installing patched hid-t150 (${VERSION}) via DKMS ==="
  old_vers="$(dkms status 2>/dev/null | awk -F'[,/ ]+' '/^t150/{print $2}' | sort -u || true)"
  for v in ${old_vers}; do
    dkms remove -m t150 -v "${v}" --all || true
  done
  rmmod hid_t150 2>/dev/null || true

  rm -rf "/usr/src/t150-${VERSION}"
  mkdir -p "/usr/src/t150-${VERSION}/build"
  cp -TR "${SCRIPT_DIR}/t150_driver/hid-t150" "/usr/src/t150-${VERSION}/hid-t150"
  cp "${SCRIPT_DIR}/t150_driver/dkms_make.mak" "/usr/src/t150-${VERSION}/Makefile"
  cp "${SCRIPT_DIR}/t150_driver/dkms.conf" "/usr/src/t150-${VERSION}/"

  dkms add -m t150 -v "${VERSION}"
  dkms build -m t150 -v "${VERSION}"
  dkms install -m t150 -v "${VERSION}"
else
  echo "=== 3/5 Building & installing patched hid-t150 without DKMS ==="
  KVER="$(uname -r)"
  rmmod hid_t150 2>/dev/null || true
  make -C "${SCRIPT_DIR}/t150_driver/hid-t150" clean
  make -C "${SCRIPT_DIR}/t150_driver/hid-t150" KDIR="/lib/modules/${KVER}/build" all

  if [[ -f /var/lib/shim-signed/mok/MOK.priv && -f /var/lib/shim-signed/mok/MOK.der ]] && command -v kmodsign >/dev/null 2>&1; then
    echo "Signing hid-t150.ko with MOK key for Secure Boot..."
    kmodsign sha512 /var/lib/shim-signed/mok/MOK.priv /var/lib/shim-signed/mok/MOK.der "${SCRIPT_DIR}/t150_driver/hid-t150/hid-t150.ko"
  fi

  install -d "/lib/modules/${KVER}/extra"
  install -m 0644 "${SCRIPT_DIR}/t150_driver/hid-t150/hid-t150.ko" "/lib/modules/${KVER}/extra/hid-t150.ko"
  depmod -a "${KVER}"
  make -C "${SCRIPT_DIR}/t150_driver/hid-t150" clean
  echo "Installed non-DKMS module to /lib/modules/${KVER}/extra/hid-t150.ko (re-run after kernel updates)."
fi

echo "hid-t150" > /etc/modules-load.d/hid-t150.conf
MOK_PENDING=0
if ! modprobe hid-t150; then
  echo ""
  echo "NOTE: modprobe hid-t150 failed (likely Secure Boot MOK enrollment is required)."
  echo "Continuing with udev/systemd setup and wheel mode-switch..."
  MOK_PENDING=1
fi

echo "=== 4/5 Installing systemd service & udev rules (keeping xpad enabled for other controllers) ==="
cat <<'EOF' > /etc/systemd/system/tmdrv-tmx.service
[Unit]
Description=Switch Thrustmaster TMX from Xbox/GIP mode to native PC wheel mode
After=systemd-udevd.service

[Service]
Type=oneshot
ExecStartPre=/bin/sleep 1
ExecStart=/usr/bin/python3 /usr/local/lib/tmdrv/tmdrv.py -d thrustmaster_tmx
TimeoutStartSec=20
EOF

cat <<'EOF' > /etc/udev/rules.d/99-thrustmaster-tmx.rules
# Auto-switch Thrustmaster TMX from Xbox/GIP mode (044f:b67e) or intermediate FFB mode (044f:b65d, e.g. warm reboot from Windows) to native PC wheel mode (044f:b67f)
# Does NOT blacklist xpad, so other Xbox/game controllers keep working normally
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="044f", ATTR{idProduct}=="b67e|b65d", TAG+="systemd", ENV{SYSTEMD_WANTS}+="tmdrv-tmx.service"

# Grant direct access for Steam/Proton (via evdev / hid-t150) and wheel tools (Oversteer)
# Intentionally do NOT grant hidraw access so Proton/Wine always uses evdev through hid-t150
SUBSYSTEM=="usb", ATTRS{idVendor}=="044f", ATTRS{idProduct}=="b67f", MODE="0666", TAG+="uaccess"
SUBSYSTEM=="input", ATTRS{idVendor}=="044f", ATTRS{idProduct}=="b67f", ENV{ID_INPUT_JOYSTICK}="1", TAG+="uaccess"

# Default to 900° full physical lock + autocenter enabled, and allow user-space adjustment of hid-t150 attributes
ACTION=="add|bind", SUBSYSTEM=="hid", DRIVER=="hid-t150", ATTR{range}="900", ATTR{enable_autocenter}="y", RUN+="/bin/chmod 0666 %S%p/range %S%p/gain %S%p/autocenter %S%p/enable_autocenter"
EOF

systemctl daemon-reload
udevadm control --reload-rules

echo "=== 5/5 Switching connected TMX wheel & verifying ==="
if lsusb -d 044f:b67e >/dev/null 2>&1 || lsusb -d 044f:b65d >/dev/null 2>&1; then
  echo "Detected TMX in Xbox/GIP or intermediate mode (044f:b67e / 044f:b65d) — switching to native PC mode..."
  systemctl start tmdrv-tmx.service
  sleep 2
  udevadm trigger --attr-match=idVendor=044f --attr-match=idProduct=b67f || true
elif lsusb -d 044f:b67f >/dev/null 2>&1; then
  echo "TMX is already in native PC mode (044f:b67f)."
  udevadm trigger --attr-match=idVendor=044f --attr-match=idProduct=b67f || true
else
  echo "TMX not currently detected; it will switch automatically when plugged in."
fi

echo ""
echo "=== Verification ==="
echo "USB device:"
lsusb -d 044f: || true
echo ""
echo "Loaded module:"
lsmod | grep -E '^hid_t150' || true
echo ""
echo "DKMS status:"
dkms status | grep t150 || true
echo ""
echo "Input devices:"
ls -la /dev/input/by-id/*Thrustmaster* 2>/dev/null || echo "(none yet — try replugging the wheel)"
echo ""
if [[ "${MOK_PENDING}" -eq 1 ]]; then
  echo "=== Action needed for Secure Boot (Force Feedback module hid-t150) ==="
  if mokutil --test-key /var/lib/shim-signed/mok/MOK.der 2>/dev/null | grep -qi "already enrolled"; then
    echo "MOK key is already enrolled; try rebooting and running: sudo modprobe hid-t150"
  elif mokutil --list-new 2>/dev/null | grep -q "Subject:"; then
    echo "A MOK key is already queued for enrollment!"
    echo "Reboot your PC -> choose 'Enroll MOK' -> 'Continue' -> 'Yes' -> enter your MOK password -> 'Reboot'."
  else
    echo "Run: sudo mokutil --import /var/lib/shim-signed/mok/MOK.der"
    echo "(Pick a temporary password, then reboot -> 'Enroll MOK' -> 'Continue' -> 'Yes' -> enter password -> 'Reboot'.)"
  fi
  echo ""
fi
echo "Done!"
