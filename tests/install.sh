#!/usr/bin/env bash
# Offline fixtures. Never use the calling user's printer paths or Git config.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" KLIPPER_DIR="$tmp/klipper" PRINTER_CONFIG_DIR="$tmp/config"
export MEDUSAHC_DIR="$tmp/medusahc" MEDUSAHC_CONFIG_DIR="$tmp/config/MedusaHC"
export MOONRAKER_CFG="$tmp/config/moonraker.conf" MEDUSAHC_BACKUP_DIR="$tmp/backups"
export GIT_ALLOW_PROTOCOL=file GIT_CONFIG_NOSYSTEM=1
unset SUDO_USER MEDUSAHC_USER MEDUSAHC_REF MEDUSAHC_REPOSITORY
cfg="$MEDUSAHC_CONFIG_DIR"
extras="$KLIPPER_DIR/klippy/extras"
mkdir -p "$extras" "$tmp/remote" "$PRINTER_CONFIG_DIR"
cd "$tmp/remote"
cp -r "$root"/{config,klippy,install.sh,install-online.sh,core_files.py} .
git init -q
git symbolic-ref HEAD refs/heads/main
git config --global url."file://$PWD".insteadOf https://github.com/Irbis3D/MedusaHC.git
git config user.name test
git config user.email test@example.org
git add .
git commit -qm initial
git tag v0.3.0
git commit --allow-empty -qm development
git tag v0.4.0-rc.1
run() { bash install-online.sh "$1" --yes; }
echo '[server]' > "$MOONRAKER_CFG"
cp "$MOONRAKER_CFG" "$tmp/original"
run install
test "$(git -C "$MEDUSAHC_DIR" describe --tags)" = v0.3.0
test "$(git -C "$MEDUSAHC_DIR" rev-parse --abbrev-ref '@{u}')" = origin/main
grep -Fxq 'channel: stable' "$MOONRAKER_CFG"
grep -Fxq 'managed_services: klipper' "$MOONRAKER_CFG"
for file in "$extras"/{medusahc,pin_watch,medusahc_dock_teach}.py "$cfg/MHC_macros.cfg"; do
  test -L "$file" && test -f "$file" || exit 1
done
test ! -d "$MEDUSAHC_BACKUP_DIR"
echo '# custom pins' > "$cfg/MHC_config.cfg"
echo '# calibration' > "$cfg/medusahc_calibrate.cfg"
echo '# released' >> config/MedusaHC/MHC_macros.cfg
git commit -qam update
git tag v0.3.1
run update
cmp config/MedusaHC/MHC_macros.cfg "$cfg/MHC_macros.cfg"
test "$(grep -Fc '[update_manager medusahc-core]' "$MOONRAKER_CFG")" -eq 1
run uninstall
cmp "$MOONRAKER_CFG" "$tmp/original"
test ! -L "$cfg/MHC_macros.cfg"
cmp config/MedusaHC/MHC_macros.cfg "$cfg/MHC_macros.cfg"
test ! -L "$extras/medusahc.py"
echo 'PASS fresh install, stable tags, update and removal'
cp klippy/extras/pin_watch.py "$extras/"
echo '# customized' > "$extras/medusahc.py"
echo 'sensor_timeout: 0.85' > "$cfg/MHC_macros.cfg"
echo '# custom coordinates' > "$cfg/MHC_variables.cfg"
echo '# custom current' > "$cfg/dock_teach.cfg"
cp -r "$cfg" "$tmp/before"
run update
run update
test "$(find "$MEDUSAHC_BACKUP_DIR" -type f | wc -l)" -eq 2
cmp "$MEDUSAHC_BACKUP_DIR"/*/MHC_macros.cfg "$tmp/before/MHC_macros.cfg"
grep -Fxq '# customized' "$MEDUSAHC_BACKUP_DIR"/*/medusahc.py
for f in "$tmp/before"/*.cfg; do
  if [[ "$(basename "$f")" != MHC_macros.cfg ]]; then cmp "$f" "$cfg/$(basename "$f")"; fi
done
test -L "$extras/medusahc_dock_teach.py"
echo '# manual edit' >> "$cfg/MHC_macros.cfg"
if run update; then exit 1; fi
grep -Fxq '# manual edit' "$cfg/MHC_macros.cfg"
echo 'PASS modified, identical, absent files, repeat migration, local edits'

python3 -B - <<'PY'
import os
from pathlib import Path
from unittest.mock import patch
import core_files

root = Path(os.environ["HOME"]) / "rollback"
extras, cfg = root / "extras", root / "config"
extras.mkdir(parents=True)
cfg.mkdir()
local = extras / "pin_watch.py"
local.write_bytes(b"# local module")
replace = os.replace

def fail_on_last_link(src, dst):
    if dst.name == "MHC_macros.cfg":
        raise OSError("simulated interruption")
    replace(src, dst)

with patch("core_files.os.replace", fail_on_last_link):
    try:
        core_files.install_links(Path.cwd(), extras, cfg, root / "backups")
    except OSError as exc:
        assert str(exc) == "simulated interruption"
    else:
        raise AssertionError("expected rollback")
assert list(extras.iterdir()) == [local] and not local.is_symlink()
assert local.read_bytes() == b"# local module"
assert not list(cfg.iterdir())
moon = root / "moonraker.conf"
custom = b"[update_manager medusahc-core]\npath: ~/custom\n"
moon.write_bytes(custom)
for remove in (False, True):
    core_files.updater(moon, Path.cwd(), remove)
    assert moon.read_bytes() == custom
print("PASS interrupted migration and user-managed Moonraker section")
PY
