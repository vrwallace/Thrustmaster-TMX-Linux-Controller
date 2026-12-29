#!/usr/bin/env bash
# tmxmenu.sh — Interactive control panel for Thrustmaster TMX (hid-t150 + tmdrv) on Linux
set -u

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
UDEV_RULE="/etc/udev/rules.d/99-thrustmaster-tmx.rules"
WF2_PFX="${HOME}/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/compatdata/1203190/pfx"
WF2_LOG="${HOME}/.var/app/com.valvesoftware.Steam/steam-1203190.log"
BY_ID_EV="/dev/input/by-id/usb-Thrustmaster_Thrustmaster_TMX_Racing_Wheel-event-joystick"
BY_ID_JS="/dev/input/by-id/usb-Thrustmaster_Thrustmaster_TMX_Racing_Wheel-joystick"

# Colors (disabled automatically if not a TTY)
if [[ -t 1 ]]; then
  BOLD=$'\033[1m'
  DIM=$'\033[2m'
  GREEN=$'\033[32m'
  YELLOW=$'\033[33m'
  RED=$'\033[31m'
  CYAN=$'\033[36m'
  RESET=$'\033[0m'
else
  BOLD=""; DIM=""; GREEN=""; YELLOW=""; RED=""; CYAN=""; RESET=""
fi

find_sysfs_dir() {
  local d
  for d in /sys/bus/hid/drivers/hid-t150/0003:044F:B67F.* /sys/bus/hid/drivers/hid-t150/0003:044F:B677.*; do
    if [[ -d "${d}" ]]; then
      echo "${d}"
      return 0
    fi
  done
  return 1
}

pause() {
  echo ""
  read -rp "Press Enter to return to menu..." _
}

pct_from_u16() {
  local val="${1:-0}"
  if [[ "${val}" =~ ^[0-9]+$ ]]; then
    echo $(( (val * 100 + 32767) / 65535 ))
  else
    echo "?"
  fi
}

u16_from_pct() {
  local pct="$1"
  echo $(( (pct * 65535 + 50) / 100 ))
}

print_status_banner() {
  local usb_line="Not connected"
  local usb_color="${RED}"
  if lsusb -d 044f:b67f >/dev/null 2>&1; then
    usb_line="044f:b67f (Native PC Wheel Mode)"
    usb_color="${GREEN}"
  elif lsusb -d 044f:b67e >/dev/null 2>&1; then
    usb_line="044f:b67e (Xbox/GIP Mode — needs switch)"
    usb_color="${YELLOW}"
  elif lsusb -d 044f:b65d >/dev/null 2>&1; then
    usb_line="044f:b65d (Boot/Init Mode — needs switch)"
    usb_color="${YELLOW}"
  fi

  local mod_line="Not loaded"
  local mod_color="${RED}"
  if lsmod | grep -q '^hid_t150 '; then
    mod_line="hid_t150 loaded"
    mod_color="${GREEN}"
  fi

  local sysfs_dir
  local range="n/a" gain="n/a" gain_pct="?" ac="n/a" ac_pct="?" ac_en="n/a" fw="n/a"
  if sysfs_dir="$(find_sysfs_dir)"; then
    range="$(cat "${sysfs_dir}/range" 2>/dev/null || echo "n/a")"
    gain="$(cat "${sysfs_dir}/gain" 2>/dev/null || echo "n/a")"
    gain_pct="$(pct_from_u16 "${gain}")"
    ac="$(cat "${sysfs_dir}/autocenter" 2>/dev/null || echo "n/a")"
    ac_pct="$(pct_from_u16 "${ac}")"
    ac_en="$(cat "${sysfs_dir}/enable_autocenter" 2>/dev/null || echo "n/a")"
    fw="$(cat "${sysfs_dir}/firmware_version" 2>/dev/null || echo "n/a")"
  fi

  echo "${BOLD}${CYAN}======================================================${RESET}"
  echo "${BOLD}        Thrustmaster TMX Control Panel (Linux)${RESET}"
  echo "${BOLD}${CYAN}======================================================${RESET}"
  echo "  USB Mode   : ${usb_color}${usb_line}${RESET}"
  echo "  Driver     : ${mod_color}${mod_line}${RESET}   ${DIM}(FW: ${fw})${RESET}"
  echo "  Rotation   : ${BOLD}${range}°${RESET}   |   FFB Gain: ${BOLD}${gain_pct}%${RESET} ${DIM}(${gain})${RESET}"
  echo "  Autocenter : ${BOLD}${ac_en}${RESET}   |   Strength: ${BOLD}${ac_pct}%${RESET} ${DIM}(${ac})${RESET}"
  echo "${CYAN}------------------------------------------------------${RESET}"
}

action_set_range() {
  local sysfs_dir
  if ! sysfs_dir="$(find_sysfs_dir)"; then
    echo "${RED}TMX wheel is not bound to hid-t150 right now.${RESET}"
    pause
    return
  fi

  echo ""
  echo "${BOLD}Set Steering Rotation Range (270° – 900°):${RESET}"
  echo "  1) 270°  (kart / ultra-twitchy)"
  echo "  2) 360°  (arcade / quick binding)"
  echo "  3) 540°  (rally soft-stop)"
  echo "  4) 720°  (GT / street)"
  echo "  5) 900°  (full TMX physical lock — recommended, no wraparound)"
  echo "  6) Custom angle (270–900)"
  echo "  0) Cancel"
  read -rp "Choose [0-6]: " c
  local deg=""
  case "${c}" in
    1) deg=270 ;;
    2) deg=360 ;;
    3) deg=540 ;;
    4) deg=720 ;;
    5) deg=900 ;;
    6)
      read -rp "Enter degrees (270-900): " deg
      if ! [[ "${deg}" =~ ^[0-9]+$ ]] || (( deg < 270 || deg > 900 )); then
        echo "${RED}Invalid angle. Must be between 270 and 900.${RESET}"
        pause
        return
      fi
      ;;
    0|"") return ;;
    *) echo "${RED}Invalid choice.${RESET}"; pause; return ;;
  esac

  if echo "${deg}" > "${sysfs_dir}/range" 2>/dev/null; then
    echo "${GREEN}Rotation range set to $(cat "${sysfs_dir}/range")°.${RESET}"
  else
    echo "${RED}Failed to write range (try running with sudo or checking udev rules).${RESET}"
  fi
  pause
}

action_set_gain() {
  local sysfs_dir
  if ! sysfs_dir="$(find_sysfs_dir)"; then
    echo "${RED}TMX wheel is not bound to hid-t150 right now.${RESET}"
    pause
    return
  fi

  echo ""
  echo "${BOLD}Set Hardware Force Feedback Gain (0% – 100%):${RESET}"
  echo "  1) 0%   (FFB off)"
  echo "  2) 50%"
  echo "  3) 75%  (default)"
  echo "  4) 85%"
  echo "  5) 100%"
  echo "  6) Custom percentage (0–100)"
  echo "  0) Cancel"
  read -rp "Choose [0-6]: " c
  local pct=""
  case "${c}" in
    1) pct=0 ;;
    2) pct=50 ;;
    3) pct=75 ;;
    4) pct=85 ;;
    5) pct=100 ;;
    6)
      read -rp "Enter gain % (0-100): " pct
      if ! [[ "${pct}" =~ ^[0-9]+$ ]] || (( pct < 0 || pct > 100 )); then
        echo "${RED}Invalid percentage. Must be between 0 and 100.${RESET}"
        pause
        return
      fi
      ;;
    0|"") return ;;
    *) echo "${RED}Invalid choice.${RESET}"; pause; return ;;
  esac

  local raw
  raw="$(u16_from_pct "${pct}")"
  if echo "${raw}" > "${sysfs_dir}/gain" 2>/dev/null; then
    echo "${GREEN}FFB Gain set to ${pct}% (raw ${raw}).${RESET}"
  else
    echo "${RED}Failed to write gain.${RESET}"
  fi
  pause
}

action_set_autocenter() {
  local sysfs_dir
  if ! sysfs_dir="$(find_sysfs_dir)"; then
    echo "${RED}TMX wheel is not bound to hid-t150 right now.${RESET}"
    pause
    return
  fi

  echo ""
  echo "${BOLD}Autocenter Spring Settings:${RESET}"
  echo "  1) Disable autocenter during games (recommended for FFB games)"
  echo "  2) Enable autocenter during games (forced spring)"
  echo "  3) Set autocenter strength % (0–100)"
  echo "  0) Cancel"
  read -rp "Choose [0-3]: " c
  case "${c}" in
    1)
      echo n > "${sysfs_dir}/enable_autocenter" && echo "${GREEN}Autocenter during games: disabled (n).${RESET}"
      ;;
    2)
      echo y > "${sysfs_dir}/enable_autocenter" && echo "${GREEN}Autocenter during games: enabled (y).${RESET}"
      ;;
    3)
      read -rp "Enter autocenter strength % (0-100): " pct
      if ! [[ "${pct}" =~ ^[0-9]+$ ]] || (( pct < 0 || pct > 100 )); then
        echo "${RED}Invalid percentage.${RESET}"
      else
        local raw
        raw="$(u16_from_pct "${pct}")"
        echo "${raw}" > "${sysfs_dir}/autocenter" && echo "${GREEN}Autocenter strength set to ${pct}% (raw ${raw}).${RESET}"
      fi
      ;;
    0|"") return ;;
    *) echo "${RED}Invalid choice.${RESET}" ;;
  esac
  pause
}

action_zero_deadzone() {
  if [[ ! -e "${BY_ID_EV}" ]]; then
    echo "${RED}TMX evdev device not found at ${BY_ID_EV}.${RESET}"
    pause
    return
  fi
  if ! command -v evdev-joystick >/dev/null 2>&1; then
    echo "${RED}evdev-joystick not installed (package: joystick).${RESET}"
    pause
    return
  fi
  echo "Current evdev calibration:"
  evdev-joystick --showcal "${BY_ID_EV}"
  echo ""
  read -rp "Set deadzone (flatness) and fuzz to 0 on all axes? [y/N]: " yn
  if [[ "${yn,,}" == "y" ]]; then
    evdev-joystick --evdev "${BY_ID_EV}" --deadzone 0 --fuzz 0
    echo "${GREEN}Deadzone and fuzz set to 0.${RESET}"
    evdev-joystick --showcal "${BY_ID_EV}"
  fi
  pause
}

action_test_jstest() {
  if [[ ! -e "${BY_ID_JS}" ]]; then
    echo "${RED}TMX joystick device not found at ${BY_ID_JS}.${RESET}"
    pause
    return
  fi
  echo "${CYAN}Starting jstest — turn wheel, press pedals & buttons. Press Ctrl+C to return.${RESET}"
  ( trap 'exit 0' INT; jstest "${BY_ID_JS}" )
  echo ""
  pause
}

action_test_evtest() {
  if [[ ! -e "${BY_ID_EV}" ]]; then
    echo "${RED}TMX evdev device not found at ${BY_ID_EV}.${RESET}"
    pause
    return
  fi
  echo "${CYAN}Starting evtest — turn wheel, press pedals & buttons. Press Ctrl+C to return.${RESET}"
  ( trap 'exit 0' INT; evtest "${BY_ID_EV}" )
  echo ""
  pause
}

action_test_fftest() {
  if [[ ! -e "${BY_ID_EV}" ]]; then
    echo "${RED}TMX evdev device not found at ${BY_ID_EV}.${RESET}"
    pause
    return
  fi
  echo "${YELLOW}${BOLD}WARNING: Keep a hand loosely on the wheel — fftest spins the motor!${RESET}"
  echo "${DIM}Tip: Press 0 (Constant force) or 2 (Periodic sine), or -1 / Ctrl+C to quit.${RESET}"
  read -rp "Start fftest? [y/N]: " yn
  if [[ "${yn,,}" == "y" ]]; then
    ( trap 'exit 0' INT; fftest "${BY_ID_EV}" )
  fi
  pause
}

action_full_status() {
  echo ""
  echo "${BOLD}=== USB Devices (Thrustmaster) ===${RESET}"
  lsusb -d 044f: || echo "(none)"
  echo ""
  echo "${BOLD}=== Loaded Kernel Modules ===${RESET}"
  lsmod | grep -iE '^(hid_t150|xpad|hid_thrustmaster)' || echo "(none)"
  echo ""
  echo "${BOLD}=== DKMS Status ===${RESET}"
  dkms status 2>/dev/null | grep -i t150 || echo "(not registered)"
  echo ""
  echo "${BOLD}=== Input Nodes & Permissions ===${RESET}"
  ls -la /dev/input/by-id/*Thrustmaster* 2>/dev/null || echo "(none)"
  [[ -e "${BY_ID_EV}" ]] && ls -la "$(readlink -f "${BY_ID_EV}")"
  echo ""
  echo "${BOLD}=== Recent Kernel Messages (TMX/hid-t150) ===${RESET}"
  journalctl -k -b --no-pager 2>/dev/null | grep -iE 't150|tmx|044f|b67' | tail -n 15 || true
  pause
}

action_mode_switch() {
  echo ""
  if lsusb -d 044f:b67f >/dev/null 2>&1; then
    echo "${GREEN}TMX is already in Native PC Wheel mode (044f:b67f).${RESET}"
  elif lsusb -d 044f:b67e >/dev/null 2>&1 || lsusb -d 044f:b65d >/dev/null 2>&1; then
    echo "Running tmdrv mode switch (requires sudo)..."
    sudo systemctl start tmdrv-tmx.service
    sleep 2
    lsusb -d 044f: || true
  else
    echo "${RED}No Thrustmaster wheel detected on USB. Plug it in and try again.${RESET}"
  fi
  pause
}

action_save_boot_range() {
  local cur="900"
  local cur_ac="y"
  local sysfs_dir
  if sysfs_dir="$(find_sysfs_dir)"; then
    cur="$(cat "${sysfs_dir}/range" 2>/dev/null || echo "900")"
    cur_ac="$(cat "${sysfs_dir}/enable_autocenter" 2>/dev/null || echo "y")"
  fi
  echo ""
  read -rp "Enter default rotation angle on boot/plug-in (270-900) [${cur}]: " deg
  deg="${deg:-${cur}}"
  if ! [[ "${deg}" =~ ^[0-9]+$ ]] || (( deg < 270 || deg > 900 )); then
    echo "${RED}Invalid angle. Must be between 270 and 900.${RESET}"
    pause
    return
  fi
  read -rp "Enable autocenter spring during games on boot/plug-in? (y/n) [${cur_ac}]: " ac
  ac="${ac:-${cur_ac}}"
  ac="${ac,,}"
  if [[ "${ac}" != "y" && "${ac}" != "n" ]]; then
    echo "${RED}Invalid choice. Must be y or n.${RESET}"
    pause
    return
  fi

  if [[ ! -f "${UDEV_RULE}" ]]; then
    echo "${RED}${UDEV_RULE} not found. Run the installer first.${RESET}"
    pause
    return
  fi

  echo "Updating ${UDEV_RULE} (range=${deg}°, enable_autocenter=${ac}) (requires sudo)..."
  sudo python3 - "${UDEV_RULE}" "${deg}" "${ac}" <<'PY'
import re, sys
from pathlib import Path

rule_path = Path(sys.argv[1])
deg = sys.argv[2]
ac = sys.argv[3]
text = rule_path.read_text(encoding="utf-8")
new_line = (
    f'ACTION=="add|bind", SUBSYSTEM=="hid", DRIVER=="hid-t150", '
    f'ATTR{{range}}="{deg}", ATTR{{enable_autocenter}}="{ac}", '
    f'RUN+="/bin/chmod 0666 %S%p/range %S%p/gain %S%p/autocenter %S%p/enable_autocenter"'
)
if re.search(r'^ACTION==.*DRIVER=="hid-t150".*$', text, flags=re.M):
    text = re.sub(r'^ACTION==.*DRIVER=="hid-t150".*$', new_line, text, flags=re.M)
else:
    text = text.rstrip() + "\n" + new_line + "\n"
rule_path.write_text(text, encoding="utf-8")
PY
  sudo udevadm control --reload-rules
  if sysfs_dir="$(find_sysfs_dir)"; then
    echo "${deg}" > "${sysfs_dir}/range" 2>/dev/null || true
    echo "${ac}" > "${sysfs_dir}/enable_autocenter" 2>/dev/null || true
  fi
  echo "${GREEN}Saved range=${deg}° and enable_autocenter=${ac} as boot/plug-in defaults.${RESET}"
  pause
}

action_wreckfest_tools() {
  local reg="${WF2_PFX}/system.reg"
  local ctrl_dir="${WF2_PFX}/drive_c/users/steamuser/Documents/My Games/Wreckfest 2"
  local saved_snap="${SCRIPT_DIR}/controllers.riub.good"

  echo ""
  echo "${BOLD}Wreckfest 2 / Proton Tools:${RESET}"
  echo "  1) Show current Proton winebus settings"
  echo "  2) Apply recommended winebus settings (DisableHidraw=1, Enable SDL=1)"
  echo "  3) Delete temporary Proton debug log (steam-1203190.log)"
  echo "  4) Save current controllers.riub as your known-good backup"
  echo "  5) Restore your known-good controllers.riub backup"
  echo "  6) Reset controllers.riub (fixes broken Keyboard/Esc — disable Steam Cloud first!)"
  echo "  0) Back"
  read -rp "Choose [0-6]: " c
  case "${c}" in
    1)
      if [[ -f "${reg}" ]]; then
        grep -A 14 -i 'Services\\\\winebus' "${reg}" || true
      else
        echo "${RED}Wreckfest 2 prefix system.reg not found.${RESET}"
      fi
      ;;
    2)
      if pgrep -f 'Wreckfest2.exe|wineserver' >/dev/null 2>&1; then
        echo "${YELLOW}Please close Wreckfest 2 first before editing system.reg.${RESET}"
      elif [[ ! -f "${reg}" ]]; then
        echo "${RED}system.reg not found at ${reg}.${RESET}"
      else
        cp -a "${reg}" "${reg}.bak-$(date +%Y%m%d-%H%M%S)"
        python3 - "${reg}" <<'PY'
import re, sys
from pathlib import Path
reg = Path(sys.argv[1])
text = reg.read_text(encoding="utf-8", errors="surrogateescape")
anchor = '"Description"="Wine HID bus driver"\n'
idx = text.index(anchor)
end_sec = text.index('\n\n', idx)
sec = text[idx:end_sec]
for key, val in [('"DisableHidraw"', 'dword:00000001'), ('"Enable SDL"', 'dword:00000001')]:
    if re.search(rf'^{re.escape(key)}=.*$', sec, flags=re.M):
        sec = re.sub(rf'^{re.escape(key)}=.*$', f'{key}={val}', sec, flags=re.M)
    else:
        sec += f'\n{key}={val}'
reg.write_text(text[:idx] + sec + text[end_sec:], encoding="utf-8", errors="surrogateescape")
PY
        echo "${GREEN}Applied DisableHidraw=1 and Enable SDL=1 to Wreckfest 2.${RESET}"
      fi
      ;;
    3)
      if [[ -f "${WF2_LOG}" ]]; then
        local sz
        sz="$(du -h "${WF2_LOG}" | awk '{print $1}')"
        rm -f "${WF2_LOG}"
        echo "${GREEN}Removed ${WF2_LOG} (${sz} freed).${RESET}"
      else
        echo "No steam-1203190.log found."
      fi
      ;;
    4)
      local found
      found="$(find "${ctrl_dir}" -path '*/savegame/controllers.riub' 2>/dev/null | head -n 1 || true)"
      if [[ -n "${found}" ]]; then
        cp -a "${found}" "${saved_snap}"
        echo "${GREEN}Saved known-good bindings from ${found} to:${RESET} ${saved_snap}"
      else
        echo "${RED}No savegame/controllers.riub found.${RESET}"
      fi
      ;;
    5)
      if pgrep -f 'Wreckfest2.exe' >/dev/null 2>&1; then
        echo "${YELLOW}Please close Wreckfest 2 first before restoring controllers.riub.${RESET}"
      elif [[ ! -f "${saved_snap}" ]]; then
        echo "${RED}No saved snapshot found at ${saved_snap}. Run option 4 once your bindings are set up.${RESET}"
      else
        local save_dir
        save_dir="$(find "${ctrl_dir}" -maxdepth 3 -type d -name 'savegame' 2>/dev/null | head -n 1 || true)"
        if [[ -n "${save_dir}" ]]; then
          local ts
          ts="$(date +%Y%m%d-%H%M%S)"
          [[ -f "${save_dir}/controllers.riub" ]] && cp -a "${save_dir}/controllers.riub" "${save_dir}/controllers.riub.bak-${ts}"
          cp -a "${saved_snap}" "${save_dir}/controllers.riub"
          echo "${GREEN}Restored known-good bindings to ${save_dir}/controllers.riub.${RESET}"
          local remote_f
          for remote_f in "${HOME}"/.var/app/com.valvesoftware.Steam/.local/share/Steam/userdata/*/1203190/remote/controllers.riub; do
            if [[ -f "${remote_f}" ]]; then
              cp -a "${saved_snap}" "${remote_f}"
              echo "${GREEN}Also updated Steam remote copy: ${remote_f}${RESET}"
            fi
          done
        else
          echo "${RED}Could not locate Wreckfest 2 savegame directory.${RESET}"
        fi
      fi
      ;;
    6)
      if pgrep -f 'Wreckfest2.exe' >/dev/null 2>&1; then
        echo "${YELLOW}Please close Wreckfest 2 first.${RESET}"
      else
        local ts cleared=0 f
        ts="$(date +%Y%m%d-%H%M%S)"
        while IFS= read -r f; do
          [[ -z "${f}" ]] && continue
          mv "${f}" "${f}.bak-${ts}"
          echo "${GREEN}Moved ${f} -> ${f}.bak-${ts}${RESET}"
          cleared=1
        done < <(find "${ctrl_dir}" -path '*/savegame/controllers.riub' 2>/dev/null)
        for f in "${HOME}"/.var/app/com.valvesoftware.Steam/.local/share/Steam/userdata/*/1203190/remote/controllers.riub; do
          if [[ -f "${f}" ]]; then
            mv "${f}" "${f}.bak-${ts}"
            echo "${GREEN}Moved ${f} -> ${f}.bak-${ts}${RESET}"
            cleared=1
          fi
        done
        if [[ "${cleared}" -eq 1 ]]; then
          echo "${YELLOW}Keep Steam Cloud unchecked until after your first launch + rebind so Steam doesn't re-download the old file.${RESET}"
        else
          echo "No controllers.riub found (already cleared)."
        fi
      fi
      ;;
    0|"") return ;;
    *) echo "${RED}Invalid choice.${RESET}" ;;
  esac
  pause
}

action_reinstall_driver() {
  local installer="${SCRIPT_DIR}/install-tmx.sh"
  if [[ ! -f "${installer}" ]]; then
    echo "${RED}Installer not found at ${installer}.${RESET}"
    pause
    return
  fi
  echo ""
  echo "${BOLD}Rebuild / Reinstall TMX Driver:${RESET}"
  echo "  1) DKMS install (recommended — auto-rebuilds on kernel updates)"
  echo "  2) Non-DKMS build & install (--no-dkms — for current kernel only)"
  echo "  0) Cancel"
  read -rp "Choose [0-2]: " c
  case "${c}" in
    1) sudo bash "${installer}" ;;
    2) sudo bash "${installer}" --no-dkms ;;
    0|"") return ;;
    *) echo "${RED}Invalid choice.${RESET}" ;;
  esac
  pause
}

# Support --status for quick non-interactive check
if [[ "${1:-}" == "--status" ]]; then
  print_status_banner
  exit 0
fi

while true; do
  clear 2>/dev/null || true
  print_status_banner
  echo "  ${BOLD}Settings (instant, no sudo)${RESET}"
  echo "    1) Set Steering Rotation Range (270°–900°)"
  echo "    2) Set Force Feedback Gain (0%–100%)"
  echo "    3) Autocenter Spring Settings"
  echo "    4) Zero evdev Center Deadzone"
  echo ""
  echo "  ${BOLD}Testing & Diagnostics${RESET}"
  echo "    5) Test Steering, Pedals & Buttons (jstest)"
  echo "    6) Test Raw Input Events (evtest)"
  echo "    7) Test Force Feedback Motor (fftest)"
  echo "    8) Full Driver & System Status"
  echo ""
  echo "  ${BOLD}System & Wreckfest 2${RESET}"
  echo "    9) Switch TMX Xbox Mode → PC Wheel Mode (tmdrv)"
  echo "   10) Save Default Range & Autocenter for Boot/Plug-in (udev)"
  echo "   11) Wreckfest 2 / Proton Tools (winebus, logs, backups)"
  echo "   12) Rebuild / Reinstall TMX Driver (DKMS or non-DKMS)"
  echo ""
  echo "    0) Quit"
  echo "${CYAN}======================================================${RESET}"
  read -rp "Select option [0-12]: " choice
  case "${choice}" in
    1)  action_set_range ;;
    2)  action_set_gain ;;
    3)  action_set_autocenter ;;
    4)  action_zero_deadzone ;;
    5)  action_test_jstest ;;
    6)  action_test_evtest ;;
    7)  action_test_fftest ;;
    8)  action_full_status ;;
    9)  action_mode_switch ;;
    10) action_save_boot_range ;;
    11) action_wreckfest_tools ;;
    12) action_reinstall_driver ;;
    0|q|Q) echo "Bye!"; exit 0 ;;
    *) echo "${RED}Invalid option.${RESET}"; sleep 1 ;;
  esac
done
