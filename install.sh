#!/usr/bin/env bash
set -euo pipefail

PROJECT="MedusaHC Core"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ACTION="${1:-install}"
shift || true
PURGE=0
YES=0

for argument in "$@"; do
  case "${argument}" in
    --purge) PURGE=1 ;;
    --yes|-y) YES=1 ;;
    *) printf '[%s] Unknown option: %s\n' "${PROJECT}" "${argument}" >&2; exit 2 ;;
  esac
done

log() { printf '[%s] %s\n' "${PROJECT}" "$*"; }
die() { log "ERROR: $*" >&2; exit 1; }
confirm() {
  [[ "${YES}" == 1 ]] && return 0
  [[ -t 0 ]] || return 1
  local answer
  read -r -p "$1 [y/N]: " answer
  [[ "${answer}" =~ ^([yY]|[yY][eE][sS])$ ]]
}

detect_user() {
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != root ]]; then
    printf '%s' "${SUDO_USER}"
  else
    id -un
  fi
}

INSTALL_USER="${MEDUSAHC_USER:-$(detect_user)}"
if command -v getent >/dev/null 2>&1; then
  INSTALL_HOME="$(getent passwd "${INSTALL_USER}" | cut -d: -f6)"
elif [[ "${INSTALL_USER}" == "$(id -un)" ]]; then
  INSTALL_HOME="${HOME}"
else
  INSTALL_HOME=""
fi
[[ -n "${INSTALL_HOME}" ]] || die "Cannot determine home for ${INSTALL_USER}."
KLIPPER_DIR="${KLIPPER_DIR:-${INSTALL_HOME}/klipper}"
CONFIG_DIR="${PRINTER_CONFIG_DIR:-${INSTALL_HOME}/printer_data/config}"
TARGET_CONFIG_DIR="${MEDUSAHC_CONFIG_DIR:-${CONFIG_DIR}/MedusaHC}"
TARGET_EXTRA_DIR="${KLIPPER_DIR}/klippy/extras"
TARGET_CONTROLLER="${TARGET_EXTRA_DIR}/medusahc.py"
TARGET_PIN_WATCH="${TARGET_EXTRA_DIR}/pin_watch.py"
TARGET_DOCK_TEACH="${TARGET_EXTRA_DIR}/medusahc_dock_teach.py"

CHECKOUT="${MEDUSAHC_DIR:-${SCRIPT_DIR}}"
MOONRAKER_CFG="${MOONRAKER_CFG:-${CONFIG_DIR}/moonraker.conf}"
BACKUP_DIR="${MEDUSAHC_BACKUP_DIR:-${INSTALL_HOME}/medusahc-backups}"

core_files() {
  python3 -I "${SCRIPT_DIR}/core_files.py" "$1" "${CHECKOUT}" "${TARGET_EXTRA_DIR}" "${TARGET_CONFIG_DIR}" "${BACKUP_DIR}" "${MOONRAKER_CFG}"
}

activate_core() {
  core_files link
  if [[ -f "${MOONRAKER_CFG}" ]] && ! grep -Eq '^[[:space:]]*\[update_manager[[:space:]]+medusahc-core\]' "${MOONRAKER_CFG}"; then
    if confirm "Enable stable MedusaHC Core updates in Mainsail via ${MOONRAKER_CFG}?"; then
      core_files register || log "Moonraker registration skipped. Core files are installed."
    else
      log "Moonraker unchanged. Run update again to register Core."
    fi
  fi
  log "MHC_macros.cfg now tracks Core. Review saved local changes, including pin_watch and sensor_timeout, before restarting."
}

SOURCE_CONFIG_DIR="${SCRIPT_DIR}/config/MedusaHC"
SOURCE_EXTRA_DIR="${SCRIPT_DIR}/klippy/extras"

require_layout() {
  [[ -d "${TARGET_EXTRA_DIR}" ]] || die "Klipper extras not found: ${TARGET_EXTRA_DIR}"
  [[ -d "${CONFIG_DIR}" ]] || die "Printer config directory not found: ${CONFIG_DIR}"
}

install_file() {
  local source="$1" target="$2"
  install -m 0644 "${source}" "${target}"
  if [[ "$(id -u)" == 0 ]]; then
    chown "${INSTALL_USER}:$(id -gn "${INSTALL_USER}")" "${target}"
  fi
}

install_config_tree() {
  local destination="$1" source name
  for source in "${SOURCE_CONFIG_DIR}"/*.cfg; do
    [[ -f "${source}" ]] || die "No configuration files found in ${SOURCE_CONFIG_DIR}."
    name="$(basename -- "${source}")"
    if [[ "$name" == MHC_macros.cfg ]]; then continue; fi
    install_file "${source}" "${destination}/${name}"
  done
}

print_manual_steps() {
  cat <<EOF

MedusaHC example configuration installed in:
  ${TARGET_CONFIG_DIR}

The supplied configuration is an example for:
  - Duender
  - BTT Manta M8P V2.0
  - 4 tools
  - V-Front dock layout

IMPORTANT:
MHC_config.cfg contains the complete hotend configuration, including the
primary [extruder] section. Your existing printer configuration probably
already contains [extruder] and other conflicting sections. Klipper cannot
load duplicate sections.

Before enabling MedusaHC, review every MCU name, pin, thermistor, heater,
fan, PID value, tool sensor, dock coordinate, axis limit, offset, and
cleaning/priming position. Remove or comment conflicting sections yourself.

Only after that, add this line to printer.cfg manually:
  [include MedusaHC/MHC_config.cfg]

Provide _HOME_REQUEST (or HOME_REQUEST) in an included config. A helper is
provided in macros_examples.cfg; copy it selectively and review its homing
checks. The example file is not automatically included.

The installer did not modify printer.cfg and did not restart Klipper.
EOF
}

install_core() {
  require_layout
  [[ -f "${SOURCE_EXTRA_DIR}/medusahc.py" ]] || die "medusahc.py is missing from the package."
  [[ -f "${SOURCE_EXTRA_DIR}/pin_watch.py" ]] || die "pin_watch.py is missing from the package."
  [[ -f "${SOURCE_EXTRA_DIR}/medusahc_dock_teach.py" ]] || die "medusahc_dock_teach.py is missing from the package."
  [[ -f "${SOURCE_CONFIG_DIR}/MHC_config.cfg" ]] || die "MHC_config.cfg is missing from the package."
  [[ -f "${SOURCE_CONFIG_DIR}/MHC_variables.cfg" ]] || die "MHC_variables.cfg is missing from the package."
  [[ -f "${SOURCE_CONFIG_DIR}/MHC_macros.cfg" ]] || die "MHC_macros.cfg is missing from the package."
  if [[ -e "${TARGET_CONFIG_DIR}" ]]; then
    if [[ -f "${TARGET_CONFIG_DIR}/MHC_config.cfg" && -f "${TARGET_CONFIG_DIR}/MHC_variables.cfg" ]]; then
      update_core
      print_manual_steps
      return
    fi
    die "${TARGET_CONFIG_DIR} already exists. Existing configuration was not changed. Use update or choose another MEDUSAHC_CONFIG_DIR."
  fi
  mkdir -p "${TARGET_CONFIG_DIR}"
  if [[ "$(id -u)" == 0 ]]; then
    chown "${INSTALL_USER}:$(id -gn "${INSTALL_USER}")" "${TARGET_CONFIG_DIR}"
  fi
  install_config_tree "${TARGET_CONFIG_DIR}"
  activate_core
  print_manual_steps
}

update_core() {
  require_layout
  [[ -f "${TARGET_CONFIG_DIR}/MHC_config.cfg" && -f "${TARGET_CONFIG_DIR}/MHC_variables.cfg" ]] || die "No complete Core configuration in ${TARGET_CONFIG_DIR}. Existing files were not changed."
  [[ -f "${SOURCE_EXTRA_DIR}/medusahc.py" ]] || die "medusahc.py is missing from the package."
  [[ -f "${SOURCE_EXTRA_DIR}/pin_watch.py" ]] || die "pin_watch.py is missing from the package."
  [[ -f "${SOURCE_EXTRA_DIR}/medusahc_dock_teach.py" ]] || die "medusahc_dock_teach.py is missing from the package."
  activate_core
  local examples="${SOURCE_CONFIG_DIR}"
  log "Current reference configs: ${examples}"
  local config="${TARGET_CONFIG_DIR}/MHC_config.cfg" included=0
  if grep -Eq '^[[:space:]]*\[include[[:space:]]+(\./)?dock_teach\.cfg\]' "${config}" 2>/dev/null; then
    included=1
  fi
  if [[ ! -f "${TARGET_CONFIG_DIR}/dock_teach.cfg" || "${included}" == 0 ]]; then
    log "To enable the optional TEACH_DOCK command for dock XY measurement:"
    if [[ ! -f "${TARGET_CONFIG_DIR}/dock_teach.cfg" ]]; then
      log "Copy ${examples}/dock_teach.cfg to ${TARGET_CONFIG_DIR}/"
    fi
    if [[ "${included}" == 0 ]]; then
      log "Add [include dock_teach.cfg] to ${config} only if not already included elsewhere."
    fi
    log "Restart Klipper when the printer is idle to load the changes."
  fi
  log "Klipper was not restarted."
}

uninstall_core() {
  require_layout
  if [[ -f "${TARGET_EXTRA_DIR}/medusahc_calibrate.py" ]]; then
    die "MedusaHC-Calibrate is still installed. Remove it before removing Core."
  fi
  if [[ -f /etc/systemd/system/medusahc-control.service || -f "${INSTALL_HOME}/medusahc-control/medusahc_control/__main__.py" || -f /opt/medusahc-control/medusahc_control/__main__.py ]]; then
    die "MedusaHC Control is still installed. Remove it before removing Core."
  fi
  core_files unregister || log "Check the medusahc-core updater in ${MOONRAKER_CFG}."
  core_files unlink
  log "Core detached. Git checkout and migration backups kept."
  if [[ "${PURGE}" == 1 ]]; then
    local config_root target_root
    config_root="$(realpath -m -- "${CONFIG_DIR}")"
    target_root="$(realpath -m -- "${TARGET_CONFIG_DIR}")"
    case "${target_root}" in
      "${config_root}"/*) ;;
      *) die "Refusing to purge a path outside the printer config directory: ${target_root}" ;;
    esac
    confirm "Delete ${TARGET_CONFIG_DIR} and all configuration inside it?" || die "Configuration purge cancelled."
    rm -rf -- "${TARGET_CONFIG_DIR}"
    log "Removed ${TARGET_CONFIG_DIR}."
  else
    log "Configuration kept: ${TARGET_CONFIG_DIR}"
  fi
  log "Remove [include MedusaHC/MHC_config.cfg] manually if it is present."
  log "Klipper was not restarted."
}

show_status() {
  if [[ -d "${CHECKOUT}/.git" ]]; then
    log "Git checkout: ${CHECKOUT} ($(git -C "${CHECKOUT}" describe --tags --always))"
  fi
  if [[ -L "${TARGET_CONFIG_DIR}/MHC_macros.cfg" ]]; then log "MHC_macros.cfg: linked"; fi
  if [[ -f "${MOONRAKER_CFG}" ]] && grep -Eq '^[[:space:]]*\[update_manager[[:space:]]+medusahc-core\]' "${MOONRAKER_CFG}"; then
    log "Moonraker: registered"
  else
    log "Moonraker: not registered"
  fi
  [[ -f "${TARGET_CONTROLLER}" ]] && controller=installed || controller=missing
  [[ -f "${TARGET_PIN_WATCH}" ]] && watcher=installed || watcher=missing
  [[ -f "${TARGET_DOCK_TEACH}" ]] && dock_teach=installed || dock_teach=missing
  [[ -d "${TARGET_CONFIG_DIR}" ]] && configuration=present || configuration=missing
  log "medusahc.py: ${controller}"
  log "pin_watch.py: ${watcher}"
  log "medusahc_dock_teach.py: ${dock_teach}"
  log "configuration: ${configuration} (${TARGET_CONFIG_DIR})"
}

if [[ "$ACTION" == install || "$ACTION" == update ]]; then
  if [[ ! -d "$SCRIPT_DIR/.git" || "$(realpath -m "$CHECKOUT")" != "$SCRIPT_DIR" ]]; then
    die "Install from a permanent Git checkout or use install-online.sh."
  fi
  if [[ "$(realpath -m "$TARGET_CONFIG_DIR")" == "$(realpath "$SOURCE_CONFIG_DIR")" ]]; then
    die "Keep live configuration outside the Core checkout."
  fi
fi

case "${ACTION}" in
  install) install_core ;;
  update) update_core ;;
  uninstall|remove) uninstall_core ;;
  status) show_status ;;
  *) die "Usage: $0 [install|update|uninstall|status] [--purge] [--yes]" ;;
esac
