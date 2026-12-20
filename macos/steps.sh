#!/usr/bin/env bash
# =============================================================================
# Script Name: macos/steps.sh
# Description: Homebrew, the cleanup after version 5, Dock and menu bar
#              defaults, and VSCodium extensions. Sourced by install.sh, which
#              provides need_sudo, die and backup; lib.sh provides run, ok and
#              remove_v5_brew_links.
# Author: Juan Garcia (arpatek)
# Created: 2026-12-18
# Version: 1.0
# =============================================================================

# DOTFILES_DIR, DRY_RUN and FAILED_STEPS come from install.sh.
# shellcheck disable=SC2153,SC2154

# ──[ Homebrew ]────────────────────────────────────────────────────────────────
# A Homebrew that bootstrap.sh installed a minute ago is not on PATH until a new
# login shell runs brew shellenv. bash is named because shellenv otherwise
# guesses the shell from its parent process, which may be zsh.
load_brew() {
  local brew
  if command -v brew >/dev/null 2>&1; then return 0; fi
  for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$brew" ]]; then
      eval "$("$brew" shellenv bash)"
      return 0
    fi
  done
  printf "%s Homebrew is missing. Run /bin/bash install.sh, which installs it first.\n" \
    "$(FAILED)" >&2
  return 1
}

# What the Brewfile still lacks, one per line: "Formula yq", "Cask zed". Read
# by install_vscodium_extensions, so a dry run knows VSCodium is coming.
BREW_MISSING=()

# One line per package in the check's report: "→ Formula yq needs to be
# installed."
brewfile_missing() {
  sed -n 's/.*→ \(.*\) needs to be .*/\1/p' <<<"$1" || true
}

# --no-upgrade on both: upgrades are mpu's job, and without it every outdated
# package fails the check and shows up as missing.
#
# One entry that cannot install, such as an App Store app before signing in,
# must not stop everything after it. The run goes on, and install.sh reports
# the failure at the end.
#
# Failures are returned explicitly: this is called with ||, which turns off
# set -e for everything inside.
install_brewfile() {
  local brewfile="$DOTFILES_DIR/Brewfile" report list
  if report="$(brew bundle check --verbose --no-upgrade --file="$brewfile" 2>&1)"; then
    printf "%s All Brewfile packages already installed\n" "$(COMPLETE)"
    return 0
  fi

  mapfile -t BREW_MISSING < <(brewfile_missing "$report")
  if ((${#BREW_MISSING[@]} == 0)); then
    printf "%s\n" "$report" >&2
    return 1
  fi
  printf -v list "%s, " "${BREW_MISSING[@]}"
  printf "%s Installing: %s\n" "$(PLUS)" "${list%, }"

  # Some casks run installers that ask for sudo partway through. Formulae never
  # do, so a run that only adds formulae asks for no password.
  if [[ "${BREW_MISSING[*]}" == *Cask* ]]; then need_sudo; fi
  if ! run brew bundle install --no-upgrade --file="$brewfile"; then
    report="$(brew bundle check --verbose --no-upgrade --file="$brewfile" 2>&1 || true)"
    mapfile -t BREW_MISSING < <(brewfile_missing "$report")
    printf -v list "%s, " "${BREW_MISSING[@]}"
    printf "%s brew bundle failed. Still missing: %s\n" "$(FAILED)" "${list%, }" >&2
    FAILED_STEPS+=("Brewfile")
    return 0
  fi
  ok "Brewfile installed"
}

# ──[ Version 5 Cleanup ]───────────────────────────────────────────────────────
# Each step does nothing once it has run.

# Version 5 cloned the zsh plugins. Homebrew keeps them current now, and a clone
# still wins in .zshrc's search order, so each clone moves aside once the
# formula that replaces it is installed. Clone name:formula.
ZSH_PLUGIN_CLONES=(
  zsh-autosuggestions:zsh-autosuggestions
  zsh-completions:zsh-completions
  zsh-history-substring-search:zsh-history-substring-search
  fast-syntax-highlighting:zsh-fast-syntax-highlighting
)

retire_zsh_plugin_clones() {
  local prefix pair clone entry plugins="$HOME/.config/zsh/plugins"
  local -A moved=()
  if [[ ! -d "$plugins" ]]; then return 0; fi
  prefix="$(brew --prefix)"
  for pair in "${ZSH_PLUGIN_CLONES[@]}"; do
    clone="$plugins/${pair%%:*}"
    if [[ -d "$clone" && -d "$prefix/share/${pair#*:}" ]]; then
      printf "%s %s comes from Homebrew now, moving the clone aside\n" \
        "$(PLUS)" "${pair%%:*}"
      backup "$clone" || return 1
      moved["$clone"]=1
    fi
  done
  # Only version 5 put anything there. Anything else keeps the folder. Counted
  # from what was moved rather than from the folder, so a dry run, which moves
  # nothing, proposes the same rmdir as the real run.
  for entry in "$plugins"/* "$plugins"/.[!.]*; do
    if [[ (-e "$entry" || -L "$entry") && -z "${moved[$entry]:-}" ]]; then return 0; fi
  done
  run rmdir "$plugins"
  ok "Removed the empty ~/.config/zsh/plugins"
}

# ──[ Desktop Defaults ]────────────────────────────────────────────────────────
# AeroSpace tiles with zero gaps, so a single window fills everything the Dock
# and menu bar do not occupy. Auto-hiding both makes every tiled window
# effectively fullscreen and removes the need for Ghostty's fullscreen, whose
# non-native mode leaves a dead strip at the top and crops the bottom row.

# True when it wrote. A value already in place is left alone, so a second run
# does not restart the Dock. $5 is the value as defaults read prints it, which
# for a bool is 1 or 0.
write_default() {
  local domain="$1" key="$2" type="$3" value="$4" shown="$5"
  if [[ "$(defaults read "$domain" "$key" 2>/dev/null || true)" == "$shown" ]]; then
    return 1
  fi
  run defaults write "$domain" "$key" "$type" "$value" || die "Could not write $domain $key"
}

apply_desktop_defaults() {
  local dock_changed=false
  if write_default com.apple.dock autohide -bool true 1; then
    dock_changed=true
  fi
  if write_default com.apple.dock autohide-delay -float 0 0; then
    dock_changed=true
  fi
  if write_default com.apple.dock autohide-time-modifier -float 0.15 0.15; then
    dock_changed=true
  fi
  if $dock_changed; then
    run killall Dock || true
    ok "Dock set to auto-hide"
  fi

  # Only read at login: killall SystemUIServer does not apply it.
  if write_default NSGlobalDomain _HIHideMenuBar -bool true 1; then
    ok "Menu bar set to auto-hide, from the next login"
  fi
}

# ──[ VSCodium Extensions ]─────────────────────────────────────────────────────
# Installed from a list rather than by copying ~/.vscode-oss/extensions, so each
# resolves to a current version. Only the missing ones: version 5 reinstalled
# every one with --force on every run. IDs are compared without case, as
# VSCodium compares them.
#
# What is installed comes from VSCodium's own index, not codium
# --list-extensions, which writes logs and a device ID under ~/Library on every
# call, dry runs included.
#
# A dry run on a Mac whose VSCodium this run's Brewfile installs proposes the
# extensions too, as the real run will install them.
install_vscodium_extensions() {
  local list="$DOTFILES_DIR/.config/vscodium/extensions.txt" ext
  local index="$HOME/.vscode-oss/extensions/extensions.json"
  local -A installed=()
  if [[ ! -f "$list" ]]; then return 0; fi
  if ! command -v codium >/dev/null 2>&1; then
    if ! $DRY_RUN || [[ " ${BREW_MISSING[*]} " != *" Cask vscodium "* ]]; then return 0; fi
  fi

  if [[ -f "$index" ]]; then
    while IFS= read -r ext; do
      installed["${ext,,}"]=1
    done < <({ grep -o '"identifier":{"id":"[^"]*"' "$index" || true; } | cut -d'"' -f6)
  fi

  while read -r ext; do
    if [[ -z "$ext" || "$ext" == \#* ]]; then continue; fi
    if [[ -n "${installed[${ext,,}]:-}" ]]; then continue; fi
    if run codium --install-extension "$ext"; then
      ok "VSCodium extension %s" "$ext"
    else
      printf "%s %s did not install. Is it on Open VSX?\n" "$(FAILED)" "$ext"
    fi
  done <"$list"
}

# ──[ Entry Points ]────────────────────────────────────────────────────────────
os_packages() {
  load_brew || return 1
  install_brewfile || return 1
}

# The version 5 cleanup runs here rather than in os_packages, where the || in
# install.sh would hide a failed move.
os_system() {
  retire_zsh_plugin_clones
  remove_v5_brew_links
  apply_desktop_defaults
  install_vscodium_extensions
}
