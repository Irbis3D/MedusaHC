# MedusaHC Core installation

The online installer tracks stable Core tags on `main`. It supports new
installations and upgrades of the Python controller. Users of the frozen
`legacy-macros` branch must migrate their printer setup separately.

> [!WARNING]
> Do not install, update, remove, or restart Klipper during a print. Keep a
> backup of the working printer configuration before enabling MedusaHC.

## Requirements

- An existing Klipper installation.
- A normal `printer_data/config` directory.
- Git, Bash, Python 3 and curl. Older installations may also require tar for
  status or uninstall.
- Run as the printer user with write access to Klipper extras and printer
  configuration files.

## Install

Run this command in an SSH terminal on the printer:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Irbis3D/MedusaHC/main/install-online.sh)"
```

The installer:

1. Creates a persistent Git checkout at `~/medusahc` on the latest stable tag.
2. Links `medusahc.py`, `pin_watch.py` and `medusahc_dock_teach.py` into
   `~/klipper/klippy/extras/`.
3. Copies the editable examples to a new `~/printer_data/config/MedusaHC/`
   directory and links `MHC_macros.cfg` to the same checkout.
4. Offers to add a marked `[update_manager medusahc-core]` section in
   `moonraker.conf`. Accept with `y` to use Mainsail or Fluidd. Passing
   `--yes` accepts that prompt automatically.
5. Prints the remaining manual configuration steps.

The optional macro and purge examples are installed as `macros_examples.cfg`
and `Line_Purge_examples.cfg`. These files are not included automatically and
can be copied from selectively if needed.

Core requires a `_HOME_REQUEST` (or `HOME_REQUEST`) macro. If your configuration
does not define one, copy `_HOME_REQUEST` from `macros_examples.cfg` into an
included configuration file and adapt its homing checks to your printer.
Do not include all the examples just to obtain this helper: they also define
print start, end and pause macros which may conflict with your own.

The installer does not edit `printer.cfg` or restart any services. Restart
Moonraker while idle after registering the updater. Reinstallation with a
retained configuration follows the update procedure below.

The supplied configuration is an example for a four-tool V-Front Duender with
a BTT Manta M8P V2.0. It is not a universal ready-to-run printer configuration.

Before enabling it, review every MCU name, pin, thermistor, heater, fan, PID
value, tool sensor, tool count, dock coordinate, axis limit, offset, cleaning
position, and priming position. Dock coordinates can be measured with
[TEACH_DOCK](README.md#measuring-dock-coordinates-with-teach_dock).

`MHC_config.cfg` includes complete hotend definitions, including the primary
`[extruder]` section. If the same sections already exist in `printer.cfg` or an
included file, move, remove, or comment the duplicates manually. Klipper cannot
load two sections with the same name.

Only after resolving those conflicts, add this line to `printer.cfg`:

```ini
[include MedusaHC/MHC_config.cfg]
```

Then review the Klipper configuration and perform a firmware restart while the
printer is idle.

## Status

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Irbis3D/MedusaHC/main/install-online.sh)" -- status
```

This reports whether the three Python modules and the MedusaHC configuration
directory are present. It does not change anything.

## Update

**First migration from a copied Python installation** - With the printer
idle, choose **Update components > MedusaHC Core** in MedusaHC Installer,
or use this SSH command. No uninstall is needed. Answer `y` to register
the updater, then restart Moonraker.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Irbis3D/MedusaHC/main/install-online.sh)" -- update
```

The migration compares the four managed files byte for byte. Only files
with differing contents get a backup under `~/medusahc-backups/migration-*/`.
Identical and missing files become links without backups. Existing correct
links stay in place. Backups are outside the active configuration.

> [!IMPORTANT]
> The release versions become active after restarting Klipper. Review any
> saved edits to `MHC_macros.cfg`, including `pin_watch` and `sensor_timeout`,
> and custom Python code before restarting. Changes in backup files do not
> take effect automatically. Editing linked files changes the Git checkout
> and can block future updates. Keep personal macros in a separate file.

`MHC_config.cfg`, `MHC_variables.cfg`, `dock_teach.cfg`, calibration files,
`saved_vars.cfg`, and other local settings stay in place. Compare them with
`~/medusahc/config/MedusaHC/` for new options. Older `upstream-examples`
folders are left alone.

**Later updates** — Refresh Update Manager and select **medusahc-core**.
The stable channel follows final version tags such as `v0.3.0`. A normal
commit on main alone does not publish an update. Moonraker restarts Klipper
after updating, so only update while idle. For SSH updates restart Klipper
yourself. Review the changelog for any one-time setup steps.

**Enabling [TEACH_DOCK](README.md#measuring-dock-coordinates-with-teach_dock) after an upgrade**

Fresh installations already include this command. For older installations,
choose **Update components → MedusaHC Core** in MedusaHC Installer or run
the command above. Updating MedusaHC Control in Mainsail updates only Control.

1. Copy `~/medusahc/config/MedusaHC/dock_teach.cfg` to the active MedusaHC
   directory if missing. Keep any existing settings.
2. Add `[include dock_teach.cfg]` to `MHC_config.cfg` unless the file is
   already included elsewhere.
3. Restart Klipper when the printer is idle.

The Python controller registers only `MHC_*` G-code commands. If a custom
configuration called the removed unprefixed Python aliases, use the supplied
macro wrappers or the controller commands instead: `DROP` → `_DROP` or
`MHC_DROP`, `TOOL_OFFSET_T` → `_TOOL_OFFSET_T` or `MHC_TOOL_OFFSET`,
`LAYER_SET` → `_LAYER_SET` or `MHC_LAYER_SET`, and `PRIME_FLAGS_SET` →
`_PRIME_FLAGS_SET`. Update MedusaHC Control before Core if Control is installed;
the matching Control release applies active-tool offsets through
`MHC_TOOL_OFFSET`.

If this update adds `MHC_RESUME`, also update your active `PAUSE` and `RESUME`
macros before restarting Klipper. The updater preserves them, and the old
`RESUME` macro will keep its old recovery behavior. Follow the
[PAUSE/RESUME migration guide](docs/recovery.md); keep your printer's own
parking coordinates and macro names.

## Uninstall

First remove MedusaHC-Calibrate and MedusaHC Control if installed.
The Core uninstaller refuses to continue while detected
dependent components remain.

Normal removal detaches the Core links and removes only the marked Core
updater section. It leaves a regular copy of the current macros, the Git
checkout, migration backups and user settings in place. Restart Moonraker
if the updater was removed.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Irbis3D/MedusaHC/main/install-online.sh)" -- uninstall
```

Afterward, manually remove or comment this line in `printer.cfg` before
restarting Klipper:

```ini
[include MedusaHC/MHC_config.cfg]
```

To also delete the complete `~/printer_data/config/MedusaHC/` directory, use:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Irbis3D/MedusaHC/main/install-online.sh)" -- uninstall --purge
```

The purge action asks for confirmation and is irreversible unless a separate
backup exists. It does not edit `printer.cfg` for you.

## Manual installation

For an unmanaged fresh installation only, copy files manually. This bypasses
Moonraker registration and can overwrite existing settings. For updates use
the migration procedure above.

```bash
git clone https://github.com/Irbis3D/MedusaHC.git ~/MedusaHC-source
install -m 0644 ~/MedusaHC-source/klippy/extras/medusahc.py ~/klipper/klippy/extras/medusahc.py
install -m 0644 ~/MedusaHC-source/klippy/extras/pin_watch.py ~/klipper/klippy/extras/pin_watch.py
install -m 0644 ~/MedusaHC-source/klippy/extras/medusahc_dock_teach.py ~/klipper/klippy/extras/medusahc_dock_teach.py
mkdir -p ~/printer_data/config/MedusaHC
cp -a ~/MedusaHC-source/config/MedusaHC/. ~/printer_data/config/MedusaHC/
```

The copied `MHC_config.cfg` already starts with the
required relative includes:

```ini
[include MHC_variables.cfg]
[include MHC_macros.cfg]
[include dock_teach.cfg]
```

Do not add a second copy of them.

Configure the files for the actual printer, resolve duplicate Klipper sections,
and finally add `[include MedusaHC/MHC_config.cfg]` to `printer.cfg`.

Manual removal is the reverse operation: remove the include from `printer.cfg`,
delete `medusahc.py`, `pin_watch.py`, and `medusahc_dock_teach.py` from `klippy/extras`, and delete the
`MedusaHC` configuration directory only if its settings are no longer needed.

## Non-standard paths

Use `MEDUSAHC_DIR` for a dedicated persistent checkout, `MEDUSAHC_BACKUP_DIR`
for migration backups and `MOONRAKER_CFG` for the active Moonraker configuration.
Use the same overrides on each run. The local `install.sh` uses its own
permanent Git checkout and current revision. Use `install-online.sh` to
fetch stable updates.

```bash
MEDUSAHC_USER=biqu \
KLIPPER_DIR=/home/biqu/klipper \
PRINTER_CONFIG_DIR=/home/biqu/printer_data/config \
bash ./install.sh install
```

`MEDUSAHC_CONFIG_DIR` can override the destination configuration directory.
Keep it inside the printer configuration directory if purge support is needed.
