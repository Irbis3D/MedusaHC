"""Manage only the four Core links and our Moonraker section."""
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

BEGIN = "# >>> MEDUSAHC CORE UPDATE MANAGER >>>"
END = "# <<< MEDUSAHC CORE UPDATE MANAGER <<<"
HEADER = re.compile(r"^\s*\[update_manager\s+medusahc-core\]", re.M | re.I)
MODULES = ("medusahc.py", "pin_watch.py", "medusahc_dock_teach.py")


def pairs(repo, extras, config):
    for name in MODULES:
        yield repo / "klippy/extras" / name, extras / name
    yield repo / "config/MedusaHC/MHC_macros.cfg", config / "MHC_macros.cfg"


def linked(target, source):
    return target.is_symlink() and os.path.abspath(
        target.parent / os.readlink(target)) == str(source)


def install_links(repo, extras, config, backups):
    changes = []
    saved = None
    for source, target in pairs(repo, extras, config):
        if not source.is_file() or source.is_symlink():
            raise ValueError(f"Missing or invalid file: {source}")
        if linked(target, source):
            continue
        if target.is_symlink() and not target.exists():
            raise ValueError(f"Broken third-party link: {target}")
        if target.exists() and not target.is_file():
            raise ValueError(f"Expected a file: {target}")
        if target.exists() and target.read_bytes() != source.read_bytes():
            if saved is None:
                backups.mkdir(mode=0o700, parents=True, exist_ok=True)
                saved = Path(tempfile.mkdtemp(prefix="migration-", dir=backups))
            copy = saved / target.name
            shutil.copy2(target, copy)
            print(f"Different file saved: {target} -> {copy}", flush=True)
        changes.append((source, target))

    # A temporary hard link keeps the original inode available for rollback.
    # Identical files never get a separate copy, even during migration.
    with tempfile.TemporaryDirectory(dir=extras) as py_tmp, \
            tempfile.TemporaryDirectory(dir=config) as cfg_tmp:
        undo = []
        try:
            for source, target in changes:
                tmp = Path(py_tmp if target.parent == extras else cfg_tmp)
                old = tmp / target.name
                new = tmp / (target.name + ".link")
                new.symlink_to(source)
                if target.is_symlink():
                    old.symlink_to(os.readlink(target))
                elif target.exists():
                    os.link(target, old)
                os.replace(new, target)
                undo.append((target, old))
        except BaseException:
            for target, old in reversed(undo):
                if old.is_symlink() or old.exists():
                    os.replace(old, target)
                else:
                    target.unlink()
            raise
    print(f"Core links created: {len(changes)}. Already linked: {4-len(changes)}.")
    if saved:
        print("Review the saved differences before restarting Klipper. The linked files are now active.")


def uninstall_links(repo, extras, config):
    for source, target in pairs(repo, extras, config):
        if not linked(target, source):
            if target.is_symlink():
                print(f"Other link kept: {target}")
            elif target.suffix == ".py" and target.is_file():
                # Prior versions installed regular files. Keep custom modules.
                if source.is_file() and target.read_bytes() == source.read_bytes():
                    target.unlink()
                else:
                    print(f"Unrecognized local file kept: {target}")
            continue
        if target.suffix == ".cfg" and source.is_file():
            # Normal removal retains the editable configuration as a snapshot.
            with tempfile.TemporaryDirectory(dir=config) as folder:
                copy = Path(folder) / target.name
                shutil.copy2(source, copy)
                os.replace(copy, target)
        else:
            target.unlink()


def updater(path, repo, remove):
    if not path.is_file():
        print(f"No Moonraker configuration at {path}. Skipping registration.")
        return
    path = path.resolve()
    raw = path.read_bytes().decode()
    if BEGIN in raw or END in raw:
        if raw.count(BEGIN) != 1 or raw.count(END) != 1:
            raise ValueError("Duplicate or incomplete Core updater markers")
        start = raw.index(BEGIN)
        end = raw.index(END, start)
        sections = re.findall(r"(?m)^[ \t]*\[([^\]]+)\]", raw[start:end])
        if sections != ["update_manager medusahc-core"]:
            raise ValueError("Unexpected sections between Core updater markers")
        if not remove:
            print("Core updater already registered. Existing settings kept.")
            return
        tail = raw[end + len(END):]
        updated = raw[:start] + re.sub(r"^\r?\n", "", tail)
    elif remove:
        return
    elif HEADER.search(raw):
        print("Existing user-managed Core updater kept.")
        return
    else:
        origin = subprocess.check_output(
            ["git", "-C", str(repo), "config", "--get", "remote.origin.url"], text=True
        ).strip()
        if not re.fullmatch(r"https://github\.com/[\w.-]+/[\w.-]+", origin):
            raise ValueError("Expected a public GitHub origin for Moonraker")
        if "\n" in str(repo) or "\r" in str(repo):
            raise ValueError("Invalid checkout path")
        block = f"""{BEGIN}
[update_manager medusahc-core]
type: git_repo
channel: stable
path: {repo}
origin: {origin}
primary_branch: main
managed_services: klipper
info_tags:
    desc=MedusaHC Core
{END}
"""
        updated = raw + ("" if not raw or raw.endswith("\n") else "\n") + block
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        tmp = Path(folder) / path.name
        tmp.write_bytes(updated.encode())
        tmp.chmod(stat.S_IMODE(path.stat().st_mode))
        if path.read_bytes().decode() != raw:
            raise ValueError("Moonraker config changed concurrently")
        os.replace(tmp, path)
    print("Core updater " + ("removed." if remove else "registered.") +
          " Restart Moonraker when idle.")


if __name__ == "__main__":
    action, checkout, extra_dir, cfg_dir, backup_dir, moon = sys.argv[1:]
    repo = Path(checkout).resolve()
    try:
        if action == "link":
            install_links(repo, Path(extra_dir), Path(cfg_dir), Path(backup_dir))
        elif action == "unlink":
            uninstall_links(repo, Path(extra_dir), Path(cfg_dir))
        elif action in ("register", "unregister"):
            updater(Path(moon), repo, action == "unregister")
        else:
            raise ValueError(f"Unknown action {action}")
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Core {action}: {exc}")
