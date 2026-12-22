#!/usr/bin/env bash
set -euo pipefail

# Run Git as the printer account, including when invoked through sudo.
if [[ "$(id -u)" == 0 && -n "${SUDO_USER:-}" && "${SUDO_USER}" != root ]]; then
  if [[ -f "$0" ]]; then
    exec runuser -u "$SUDO_USER" -- bash -c "$(cat "$0")" -- "$@"
  fi
  exec runuser -u "$SUDO_USER" -- bash -c "$BASH_EXECUTION_STRING" -- "$@"
fi
repo="${MEDUSAHC_REPOSITORY:-Irbis3D/MedusaHC}"
origin="https://github.com/${repo}.git"
dest="${MEDUSAHC_DIR:-${HOME}/medusahc}"
action="${1:-install}"
fail() { echo "[MedusaHC Core] $*" >&2; exit 1; }
temporary=""
cleanup() { if [[ -n "$temporary" ]]; then rm -rf -- "$temporary"; fi; }
trap cleanup EXIT

case "$action" in
  install|update) ;;
  status|uninstall|remove)
    # Old archive-based installations have no checkout. Never clone or update
    # the active checkout merely to inspect it or remove the integration.
    if [[ ! -d "$dest/.git" ]]; then
      temporary="$(mktemp -d)"
      curl -fsSL --retry 3 "https://api.github.com/repos/${repo}/tarball/main" -o "$temporary/source.tar.gz"
      tar -xzf "$temporary/source.tar.gz" -C "$temporary" --strip-components=1
      MEDUSAHC_DIR="$dest" bash "$temporary/install.sh" "$@"
      exit
    fi ;;
  *) fail "Expected install, update, status or uninstall." ;;
esac

if [[ -e "$dest" || -L "$dest" ]]; then
  [[ -d "$dest/.git" && ! -L "$dest" ]] || fail "Existing path is not a Core checkout: $dest"
  [[ "$(git -C "$dest" config --get remote.origin.url)" == "$origin" ]] || fail "Unexpected Git origin at $dest"
  if [[ "$action" != install && "$action" != update ]]; then
    exec bash "$dest/install.sh" "$@"
  fi
  [[ "$(git -C "$dest" symbolic-ref --short HEAD)" == main ]] || fail "Expected branch main at $dest"
  [[ -z "$(git -C "$dest" status --porcelain)" ]] || fail "Local changes in $dest. Keep them safe before updating."
  checkout="$dest"
else
  mkdir -p "$(dirname "$dest")"
  temporary="$(mktemp -d "${dest}.install.XXXXXXXX")"
  checkout="$temporary/source"
  git init -q "$checkout"
  git -C "$checkout" remote add -t main origin "$origin"
fi

git -C "$checkout" fetch --tags origin
ref="${MEDUSAHC_REF:-main}"
if [[ "$ref" == main ]]; then
  ref="$(git -C "$checkout" tag --merged origin/main --sort=-version:refname |
         awk '/^v[0-9]+\.[0-9]+\.[0-9]+$/ && !found {print; found=1}')"
  [[ -n "$ref" ]] || fail "No stable Core tag found on main."
  ref="refs/tags/$ref"
fi
commit="$(git -C "$checkout" rev-parse --verify --end-of-options "$ref^{commit}")"
git -C "$checkout" merge-base --is-ancestor "$commit" origin/main || fail "Release is outside main."
for path in install.sh core_files.py klippy/extras/{medusahc,pin_watch,medusahc_dock_teach}.py config/MedusaHC/MHC_macros.cfg; do
  git -C "$checkout" cat-file -e "$commit:$path" || fail "Incomplete Core release: $path"
done
if [[ "$checkout" != "$dest" ]]; then
  git -C "$checkout" checkout -q -b main "$commit"
  git -C "$checkout" branch --set-upstream-to=origin/main main
  git -C "$checkout" remote set-head origin main
  mv -T -- "$checkout" "$dest"
else
  git -C "$checkout" merge-base --is-ancestor HEAD "$commit" || fail "Checkout is ahead or diverged. No reset performed."
  git -C "$checkout" merge --ff-only "$commit"
fi
bash "$dest/install.sh" "$@"
