#!/usr/bin/env bash
# =============================================================================
# Script Name: uninstall.sh
# Description: Removes what install.sh linked and puts the original files back.
#              Packages, clones, shell history and backups stay.
# Author: Juan Garcia (arpatek)
# Created: 2026-05-05
# Version: 7.1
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
LPU_DIR="/usr/local/lib/dotfiles"

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$DOTFILES_DIR/lib.sh"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\n%s Uninstall failed at %s line %s. Run it again to continue.\n" "$(FAILED)" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR

# ──[ Argument Parsing ]────────────────────────────────────────────────────────
ASSUME_YES=false
DRY_RUN=false

usage() {
  printf "Usage: uninstall.sh [OPTIONS]\n"
  printf "Options:\n"
  printf "  -y, --yes       Do not ask for confirmation\n"
  printf "  -n, --dry-run   Show what would change without changing anything\n"
  printf "  -h, --help      Show this help message\n"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -y | --yes) ASSUME_YES=true ;;
    -n | --dry-run) DRY_RUN=true ;;
    -h | --help) usage; exit 0 ;;
    *) printf "Unknown option: %s\n" "$1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

OS="linux"
if [[ "$(uname -s)" == "Darwin" ]]; then OS="macos"; fi

if ((EUID == 0)); then
  printf "%s Run this as the user who ran install.sh, not as root\n" "$(FAILED)" >&2
  exit 1
fi

# lpu is one copy for the whole host, so its removal is named before it happens.
question="Remove the dotfiles and restore the original files?"
if [[ "$OS" == "linux" && "$(readlink /usr/local/bin/lpu || true)" == "$LPU_DIR/lpu" ]]; then
  question="Remove the dotfiles, restore the original files, and remove lpu for every user on this host?"
fi
if ! $DRY_RUN && ! $ASSUME_YES && ! confirm "$question"; then
  printf "%s Nothing was changed\n" "$(PLUS)"
  exit 0
fi

# ──[ Login Shell ]─────────────────────────────────────────────────────────────
# First, so an interrupted run never leaves a login shell without its config.
# The shell install.sh recorded before its first change goes back, if it is
# still a valid login shell. Without a record, a version before 7.1 set zsh, so
# zsh goes back to bash as it always did.
reset_login_shell() {
  local user current wanted="/bin/bash" recorded=""
  user="$(id -un)"
  current="$(login_shell_of "$user")"
  if [[ -f "$LOGIN_SHELL_RECORD" ]]; then
    recorded="$(<"$LOGIN_SHELL_RECORD")"
    if grep -qxF "$recorded" /etc/shells; then wanted="$recorded"; fi
  elif [[ "$current" != */zsh ]]; then
    return 0
  fi
  if [[ -n "$current" && "$(readlink -f "$current")" != "$(readlink -f "$wanted")" ]]; then
    $DRY_RUN || check_sudo || exit 1
    run $SUDO usermod --shell "$wanted" "$user"
    ok "Login shell set to %s" "$wanted"
  fi
  if [[ -n "$recorded" ]]; then run rm "$LOGIN_SHELL_RECORD"; fi
}

# ──[ Configs ]─────────────────────────────────────────────────────────────────
# The link is removed before the restore. Copying onto it would write through it
# and overwrite the file in this repo. Only destinations install.sh manages are
# looked at, the same rule its prune uses.
remove_links() {
  local rel dst entry bin name
  while IFS= read -r rel; do
    dst="$HOME/$rel"
    links_into "$dst" || continue
    run rm "$dst"
    ok "Removed ~/%s" "$rel"
    restore "$rel"
  done < <(managed_destinations)
  # The Debian shims point at /usr/bin, so they are matched by their target.
  for entry in batcat:bat fdfind:fd; do
    bin="/usr/bin/${entry%:*}" name=".local/bin/${entry#*:}"
    [[ "$(readlink "$HOME/$name" || true)" == "$bin" ]] || continue
    run rm "$HOME/$name"
    ok "Removed ~/%s" "$name"
    restore "$name"
  done
}

# Left alone if it was edited after the install.
remove_ssh_config() {
  local dst="$HOME/.ssh/config"
  if [[ ! -e "$dst" ]]; then return 0; fi
  if [[ -L "$dst" ]] || ! cmp -s "$DOTFILES_DIR/.ssh/config" "$dst"; then
    printf "%s Keeping ~/.ssh/config, it is not the copy install.sh made\n" "$(PLUS)"
    return 0
  fi
  run rm "$dst"
  ok "Removed ~/.ssh/config"
  restore ".ssh/config"
}

# install.sh creates it empty. Anything git wrote into it since is kept.
remove_gitconfig() {
  local dst="$HOME/.gitconfig"
  if [[ -f "$dst" && ! -L "$dst" && ! -s "$dst" ]]; then
    run rm "$dst"
    ok "Removed the empty ~/.gitconfig"
  fi
}

# ──[ System ]──────────────────────────────────────────────────────────────────
remove_lpu() {
  if [[ "$(readlink /usr/local/bin/lpu || true)" != "$LPU_DIR/lpu" ]]; then return 0; fi
  $DRY_RUN || check_sudo || exit 1
  run $SUDO rm -f /usr/local/bin/lpu "$LPU_DIR/lpu" "$LPU_DIR/lib.sh"
  run $SUDO rmdir "$LPU_DIR"
  ok "Removed lpu"
}

# ──[ Main ]────────────────────────────────────────────────────────────────────
printf "%s Uninstalling\n" "$(BANNER)"
if [[ "$OS" == "linux" ]]; then reset_login_shell; fi
remove_links
remove_ssh_config
remove_gitconfig
case "$OS" in
  linux) remove_lpu ;;
  # Version 5 linked mpu and ipkg into the Homebrew prefix, outside $HOME.
  macos) remove_v5_brew_links ;;
esac

if $DRY_RUN; then
  printf "%s Dry run finished. Nothing was changed.\n" "$(COMPLETE)"
  exit 0
fi
printf "%s Packages, clones, shell history and %s were kept\n" "$(PLUS)" "$BACKUP_ROOT"
# Linux has its login shell back from above. macOS keeps zsh, now without this
# config. The Dock and menu bar defaults stay as install.sh set them.
case "$OS" in
  linux)
    shell="$(login_shell_of "$(id -un)")"
    printf "%s Done. Log in again, or run: exec %s -l\n" "$(LAMBDA)" "$(basename "${shell:-/bin/bash}")"
    ;;
  macos) printf "%s Done. Dock and menu bar keep auto-hide. Log in again, or run: exec zsh -l\n" "$(LAMBDA)" ;;
esac
