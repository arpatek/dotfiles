#!/usr/bin/env bash
# =============================================================================
# Script Name: uninstall.sh
# Description: Removes what install.sh linked and puts the original files back.
#              Packages, clones, shell history and backups stay.
# Author: Juan Garcia (arpatek)
# Created: 2026-05-05
# Version: 7.0
# =============================================================================

# ──[ Bash Version Check ]──────────────────────────────────────────────────────
# macOS ships bash 3.2. install.sh left Homebrew's bash behind, so use it.
if ((BASH_VERSINFO[0] < 4)); then
  for brew_bash in /opt/homebrew/bin/bash /usr/local/bin/bash; do
    if [[ -x "$brew_bash" ]]; then exec "$brew_bash" "$0" "$@"; fi
  done
  printf "uninstall.sh requires bash 4 or higher (detected: %s)\n" "$BASH_VERSION" >&2
  exit 1
fi

set -Eeo pipefail

# ──[ Paths ]───────────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_ROOT="$HOME/.local/share/dotfiles_backup"
LPU_DIR="/usr/local/lib/dotfiles"

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$DOTFILES_DIR/lib.sh"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\n%s Uninstall failed at line %s. Run it again to continue.\n" "$(FAILED)" "$LINENO" >&2' ERR

# ──[ Argument Parsing ]────────────────────────────────────────────────────────
ASSUME_YES=false

usage() {
  printf "Usage: uninstall.sh [OPTIONS]\n"
  printf "Options:\n"
  printf "  -y, --yes    Do not ask for confirmation\n"
  printf "  -h, --help   Show this help message\n"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -y | --yes) ASSUME_YES=true ;;
    -h | --help) usage; exit 0 ;;
    *) printf "Unknown option: %s\n" "$1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

if ! $ASSUME_YES && ! confirm "Remove the dotfiles and restore the original files?"; then
  printf "%s Nothing was changed\n" "$(PLUS)"
  exit 0
fi

OS="linux"
if [[ "$(uname -s)" == "Darwin" ]]; then OS="macos"; fi

if ((EUID == 0)); then
  printf "%s Run this as the user who ran install.sh, not as root\n" "$(FAILED)" >&2
  exit 1
fi

# ──[ Login Shell ]─────────────────────────────────────────────────────────────
# First, so an interrupted run never leaves a login shell without its config.
reset_login_shell() {
  local user current
  user="$(id -un)"
  current="$(awk -F: -v u="$user" '$1 == u { print $7 }' /etc/passwd)"
  if [[ "$current" != */zsh ]]; then return 0; fi
  $SUDO usermod --shell /bin/bash "$user"
  printf "%s Login shell set to /bin/bash\n" "$(COMPLETE)"
}

# ──[ Configs ]─────────────────────────────────────────────────────────────────
# Puts back the newest backup of a path, or the distro's default from /etc/skel.
restore() {
  local rel="$1" dir
  while IFS= read -r dir; do
    if [[ -e "$dir/$rel" ]]; then
      cp -a "$dir/$rel" "$HOME/$rel"
      printf "%s Restored ~/%s\n" "$(COMPLETE)" "$rel"
      return 0
    fi
  done < <(find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -r)
  if [[ -f "/etc/skel/$rel" ]]; then
    cp "/etc/skel/$rel" "$HOME/$rel"
    printf "%s Restored ~/%s from /etc/skel\n" "$(COMPLETE)" "$rel"
  fi
}

# The link is removed before the restore. Copying onto it would write through it
# and overwrite the file in this repo. The Debian shims are links install.sh
# made, so they go too.
remove_links() {
  local dst
  while IFS= read -r dst; do
    rm "$dst"
    printf "%s Removed ~/%s\n" "$(COMPLETE)" "${dst#"$HOME"/}"
    restore "${dst#"$HOME"/}"
  done < <(home_links "$DOTFILES_DIR/*" /usr/bin/batcat /usr/bin/fdfind)
}

# Left alone if it was edited after the install.
remove_ssh_config() {
  if ! cmp -s "$DOTFILES_DIR/.ssh/config" "$HOME/.ssh/config"; then
    printf "%s Keeping ~/.ssh/config, it differs from the repo's copy\n" "$(PLUS)"
    return 0
  fi
  rm "$HOME/.ssh/config"
  printf "%s Removed ~/.ssh/config\n" "$(COMPLETE)"
  restore ".ssh/config"
}

# ──[ System ]──────────────────────────────────────────────────────────────────
remove_lpu() {
  if [[ "$(readlink /usr/local/bin/lpu || true)" != "$LPU_DIR/lpu" ]]; then return 0; fi
  $SUDO rm -f /usr/local/bin/lpu "$LPU_DIR/lpu" "$LPU_DIR/lib.sh"
  $SUDO rmdir "$LPU_DIR"
  printf "%s Removed lpu\n" "$(COMPLETE)"
}

# Version 5 linked mpu and ipkg into the Homebrew prefix, outside $HOME, where
# remove_links does not look. Only links into this repo are removed.
remove_brew_links() {
  local bin target
  for bin in /opt/homebrew/bin/{mpu,ipkg} /usr/local/bin/{mpu,ipkg}; do
    target="$(readlink "$bin" || true)"
    if [[ "${target,,}" == "${DOTFILES_DIR,,}"/* ]]; then
      rm "$bin"
      printf "%s Removed %s\n" "$(COMPLETE)" "$bin"
    fi
  done
}

# ──[ Main ]────────────────────────────────────────────────────────────────────
printf "%s Uninstalling\n" "$(BANNER)"
if [[ "$OS" == "linux" ]]; then reset_login_shell; fi
remove_links
remove_ssh_config
case "$OS" in
  linux) remove_lpu ;;
  macos) remove_brew_links ;;
esac

printf "%s Packages, clones, shell history and %s were kept\n" "$(PLUS)" "$BACKUP_ROOT"
# Linux was switched to bash above. macOS keeps zsh, now without this config.
case "$OS" in
  linux) printf "%s Done. Log in again, or run: exec bash -l\n" "$(LAMBDA)" ;;
  macos) printf "%s Done. Log in again, or run: exec zsh -l\n" "$(LAMBDA)" ;;
esac
