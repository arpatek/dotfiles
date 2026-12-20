#!/usr/bin/env bash
# =============================================================================
# Script Name: macos/bootstrap.sh
# Description: Gives install.sh a bash it can run. macOS ships 3.2, so this
#              installs the Command Line Tools, Homebrew and Homebrew's bash,
#              then runs install.sh again with that bash.
# Author: Juan Garcia (arpatek)
# Created: 2026-12-18
# Version: 1.0
# =============================================================================
#
# install.sh runs this as: macos/bootstrap.sh INSTALL_SH [ARGUMENTS...]
# Run directly, without INSTALL_SH, it uses the install.sh one folder up.
#
# Written for bash 3.2: no associative arrays, no ${var,,}, no mapfile. lib.sh
# needs bash 4, so the output here is plain.

set -eo pipefail

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\nbootstrap.sh failed at %s line %s. Aborting.\n" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR

# ──[ Arguments ]───────────────────────────────────────────────────────────────
case "${1:-}" in
  *install.sh)
    INSTALL_SH="$1"
    shift
    ;;
  *) INSTALL_SH="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/install.sh" ;;
esac

# Checked here, before anything is installed: install.sh would refuse anything
# else on macOS, after Homebrew and bash were already in place. A dry run
# installs nothing, and neither does --help: asking how the installer works
# should not open the Xcode installer.
LOOK_ONLY=false
for arg in "$@"; do
  case "$arg" in
    workstation) ;;
    -n | --dry-run | -h | --help) LOOK_ONLY=true ;;
    *)
      printf "Unknown option for macOS: %s\n" "$arg" >&2
      printf "Usage: install.sh [workstation] [-n|--dry-run] [-h|--help]\n" >&2
      exit 1
      ;;
  esac
done

HOMEBREW_INSTALLER="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

# ──[ Functions ]───────────────────────────────────────────────────────────────
# Apple Silicon puts Homebrew in /opt/homebrew, Intel in /usr/local.
find_brew() {
  local brew
  for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$brew" ]]; then
      printf "%s\n" "$brew"
      return 0
    fi
  done
  return 1
}

find_brew_bash() {
  local bash
  for bash in /opt/homebrew/bin/bash /usr/local/bin/bash; do
    if [[ -x "$bash" ]] && "$bash" -c '((BASH_VERSINFO[0] >= 4))'; then
      printf "%s\n" "$bash"
      return 0
    fi
  done
  return 1
}

# ──[ Main ]────────────────────────────────────────────────────────────────────
if brew_bash="$(find_brew_bash)"; then
  exec "$brew_bash" "$INSTALL_SH" "$@"
fi

has_clt=true
xcode-select -p >/dev/null 2>&1 || has_clt=false
brew="$(find_brew || true)"

if $LOOK_ONLY; then
  printf "install.sh needs bash 4 or newer, and this Mac has bash %s.\n" "$BASH_VERSION"
  printf "Without --dry-run or --help, it installs:\n"
  if ! $has_clt; then printf "  Xcode Command Line Tools\n"; fi
  if [[ -z "$brew" ]]; then printf "  Homebrew, with its official installer\n"; fi
  printf "  bash, from Homebrew\n"
  printf "and then runs again with that bash. Nothing was changed.\n"
  exit 0
fi

# The installer is a dialog that returns at once. Version 5 waited for it in a
# loop that never ended if the dialog was canceled.
if ! $has_clt; then
  xcode-select --install
  printf "Finish the Command Line Tools installer that just opened, then run install.sh again.\n"
  exit 1
fi

if [[ -z "$brew" ]]; then
  printf "Installing Homebrew\n"
  # Downloaded first: /bin/bash -c "$(curl ...)" runs an empty script, and
  # succeeds, when the download fails.
  installer="$(curl -fsSL "$HOMEBREW_INSTALLER")"
  /bin/bash -c "$installer"
  if ! brew="$(find_brew)"; then
    printf "Homebrew installed, but brew is in neither /opt/homebrew nor /usr/local.\n" >&2
    exit 1
  fi
fi

printf "Installing bash\n"
"$brew" install bash
if ! brew_bash="$(find_brew_bash)"; then
  printf "brew install bash finished, but no bash 4 or newer is in Homebrew's bin.\n" >&2
  exit 1
fi

printf "Running install.sh again with %s\n" "$brew_bash"
exec "$brew_bash" "$INSTALL_SH" "$@"
