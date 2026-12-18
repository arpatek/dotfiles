#!/usr/bin/env bash
# =============================================================================
# Script Name: install.sh
# Description: Installs the dotfiles on RHEL 10, Debian 13, Fedora 44 or newer,
#              and macOS. What each tier links is data, in <os>/links.conf; how
#              packages get there is in <os>/steps.sh.
# Author: Juan Garcia (arpatek)
# Created: 2026-05-05
# Version: 7.0
# =============================================================================

# ──[ Bash Version Check ]──────────────────────────────────────────────────────
# macOS ships bash 3.2. macos/bootstrap.sh, written for 3.2, installs Homebrew
# and a current bash, then runs this script again with it.
if ((BASH_VERSINFO[0] < 4)); then
  if [[ "$(uname -s)" == "Darwin" ]]; then
    exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/macos/bootstrap.sh" "$0" "$@"
  fi
  printf "install.sh requires bash 4 or higher (detected: %s)\n" "$BASH_VERSION" >&2
  exit 1
fi

# -E so the ERR trap also fires for failures inside functions.
set -Eeo pipefail

# ──[ Paths ]───────────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.local/share/dotfiles_backup/$(date +%Y%m%d_%H%M%S)"

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$DOTFILES_DIR/lib.sh"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\n%s Installation failed at line %s. Aborting.\n" "$(FAILED)" "$LINENO" >&2' ERR

die() {
  printf "%s %s\n" "$(FAILED)" "$1" >&2
  exit 1
}

# ──[ Argument Parsing ]────────────────────────────────────────────────────────
declare -A RANK=([minimal]=1 [server]=2 [workstation]=3)
TIER=""
LOGIN_SHELL="zsh"
DRY_RUN=false

usage() {
  printf "Usage: install.sh [TIER] [OPTIONS]\n"
  printf "Tiers, each including the one before it:\n"
  printf "  minimal         Shell, vim, tmux, git, curl and their configs\n"
  printf "  server          minimal plus fzf, bat, ripgrep and friends (Linux default)\n"
  printf "  workstation     server plus Neovim, language servers, fonts and a terminal\n"
  printf "                  (Fedora and macOS; the only tier on macOS)\n"
  printf "Options:\n"
  printf "  --bash          Make bash the login shell and skip zsh (Linux only)\n"
  printf "  -n, --dry-run   Show what would change without changing anything\n"
  printf "  -h, --help      Show this help message\n"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    minimal | server | workstation)
      [[ -z "$TIER" ]] || die "Pick one tier, not both $TIER and $1"
      TIER="$1"
      ;;
    --bash) LOGIN_SHELL="bash" ;;
    -n | --dry-run) DRY_RUN=true ;;
    -h | --help) usage; exit 0 ;;
    *) printf "Unknown option: %s\n" "$1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

# ──[ Preconditions ]───────────────────────────────────────────────────────────
# Everything that can refuse to run does so here, before the first change.
detect_os || exit 1
((EUID != 0)) || die "Run this as your own user. For root's config on Linux: sudo ./root-setup.sh"
case "$OS" in
  macos)
    TIER="${TIER:-workstation}"
    [[ "$TIER" == "workstation" ]] || die "macOS has one tier: workstation"
    [[ "$LOGIN_SHELL" == "zsh" ]] || die "--bash is for Linux. macOS keeps zsh as the login shell."
    ;;
  linux)
    TIER="${TIER:-server}"
    if [[ "$TIER" == "workstation" && "$DISTRO" != "fedora" ]]; then
      die "The workstation tier is for Fedora. Use server on $DISTRO."
    fi
    ;;
esac

# ──[ Helpers ]─────────────────────────────────────────────────────────────────
run() {
  if $DRY_RUN; then
    printf "%s [dry-run] %s\n" "$(PLUS)" "$*"
  else
    "$@"
  fi
}

# Reports a finished change. Silent in a dry run, where nothing was finished.
ok() {
  if $DRY_RUN; then return 0; fi
  # shellcheck disable=SC2059  # the format string comes from the callers
  printf "%s $1\n" "$(COMPLETE)" "${@:2}"
}

# Asked for on first use, so a run with nothing to install needs no password.
SUDO_READY=false
need_sudo() {
  if $DRY_RUN || $SUDO_READY; then return 0; fi
  cache_sudo
  SUDO_READY=true
}

table() {
  grep -vE '^[[:space:]]*(#|$)' "$DOTFILES_DIR/$OS/$1.conf"
}

# True when a table row applies to the chosen tier and shell.
wants() {
  local tier="$1" shell="$2"
  ((RANK[$tier] <= RANK[$TIER])) && [[ "$shell" == "any" || "$shell" == "$LOGIN_SHELL" ]]
}

# ──[ Links ]───────────────────────────────────────────────────────────────────
declare -A WANTED=()
LINKS_CURRENT=0

# Moves the file aside under its path relative to $HOME, so git/config and
# ssh/config cannot overwrite each other and uninstall.sh knows where it goes.
backup() {
  local target="$1"
  local dest="$BACKUP_DIR/${target#"$HOME"/}"
  run mkdir -p "$(dirname "$dest")"
  run mv "$target" "$dest"
  ok "Backed up ~/%s" "${target#"$HOME"/}"
}

# True when the link already points at the source. macOS compares without case:
# its file system ignores it, so ~/git/dotfiles and ~/Git/dotfiles are one place
# and should not relink everything.
links_to() {
  local dst="$1" src="$2" current
  [[ -L "$dst" ]] || return 1
  current="$(readlink "$dst")"
  if [[ "$OS" == "macos" ]]; then
    [[ "${current,,}" == "${src,,}" ]]
  else
    [[ "$current" == "$src" ]]
  fi
}

link() {
  local src="$1" dst="$2"
  WANTED["$dst"]=1
  if links_to "$dst" "$src"; then
    LINKS_CURRENT=$((LINKS_CURRENT + 1))
    return 0
  fi
  if [[ -e "$dst" && ! -L "$dst" ]]; then
    backup "$dst"
  fi
  run mkdir -p "$(dirname "$dst")"
  # -n: without it, replacing a link to a directory creates the new link inside
  # that directory and leaves the old one in place.
  run ln -sfn "$src" "$dst"
  ok "Linked ~/%s" "${dst#"$HOME"/}"
}

link_configs() {
  local tier shell src dst
  # dst is the last field, so it keeps any spaces in the path.
  while read -r tier shell src dst; do
    if wants "$tier" "$shell"; then
      link "$DOTFILES_DIR/$src" "$HOME/$dst"
    fi
  done < <(table links)
}

# Removes links into this repo that the chosen tier and shell do not use, such
# as those left by an earlier version or a larger tier. Only links are removed.
prune_links() {
  local dst
  while IFS= read -r dst; do
    [[ -z "${WANTED[$dst]:-}" ]] || continue
    run rm "$dst"
    ok "Removed unused link ~/%s" "${dst#"$HOME"/}"
  done < <(home_links "$DOTFILES_DIR/*")
}

install_ssh_config() {
  local src="$DOTFILES_DIR/.ssh/config" dst="$HOME/.ssh/config"
  if cmp -s "$src" "$dst"; then return 0; fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    backup "$dst"
  fi
  run install -d -m 700 "$HOME/.ssh"
  run install -m 600 "$src" "$dst"
  ok "Installed ~/.ssh/config"
}

# ──[ Workstation ]─────────────────────────────────────────────────────────────
TMUX_THEME_URL="https://github.com/janoamaral/tokyo-night-tmux"
TMUX_THEME_COMMIT="fe1faa1aac237d7d7b69d8fdceb55a33222c8cfb"
NVIM_CONFIG_URL="https://codeberg.org/arpatek/nvim-arpa.git"

# The theme runs inside every tmux server, so it is held at a reviewed commit
# rather than whatever upstream pushed last. A clone that is not a git checkout
# is left alone.
install_tmux_theme() {
  local dir="$HOME/.config/tmux/plugins/tokyo-night-tmux"
  if [[ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" == "$TMUX_THEME_COMMIT" ]]; then
    return 0
  fi
  if [[ -e "$dir" && ! -d "$dir/.git" ]]; then
    printf "%s %s is not a git checkout, leaving it alone\n" "$(PLUS)" "$dir"
    return 0
  fi
  if [[ ! -d "$dir" ]]; then
    run git clone --quiet "$TMUX_THEME_URL" "$dir" || return 1
  else
    run git -C "$dir" fetch --quiet origin || return 1
  fi
  run git -C "$dir" -c advice.detachedHead=false checkout --quiet "$TMUX_THEME_COMMIT" || return 1
  ok "tmux theme at %s" "${TMUX_THEME_COMMIT:0:7}"
}

# Cloned once and then left to its owner: it is a separate repo, and pulling it
# here would overwrite work in progress.
install_nvim_config() {
  local dir="$HOME/.config/nvim"
  if [[ -e "$dir" ]]; then return 0; fi
  run git clone --quiet "$NVIM_CONFIG_URL" "$dir" || return 1
  ok "Cloned nvim-arpa into ~/.config/nvim"
}

# ──[ OS Steps ]────────────────────────────────────────────────────────────────
# Defines os_packages and os_system. Sourced after the helpers above, which the
# steps use.
# shellcheck source=/dev/null
source "$DOTFILES_DIR/$OS/steps.sh"

# ──[ Main ]────────────────────────────────────────────────────────────────────
printf "%s Installing the %s tier on %s %s with %s\n" \
  "$(BANNER)" "$TIER" "$DISTRO" "$DISTRO_VERSION" "$LOGIN_SHELL"

# Configs first. Every one of them checks for a tool before using it, so a
# failed download still leaves a working shell.
printf "%s Configs\n" "$(BANNER)"
link_configs
install_ssh_config

printf "%s Packages\n" "$(BANNER)"
os_packages ||
  die "Packages failed, but the configs are in place. Fix the error above and run this again."
if ((RANK[$TIER] >= RANK[workstation])); then
  install_tmux_theme || die "Could not set up the tmux theme"
  install_nvim_config || die "Could not clone nvim-arpa"
fi
prune_links
if ((LINKS_CURRENT > 0)); then
  printf "%s %d links already in place\n" "$(COMPLETE)" "$LINKS_CURRENT"
fi

printf "%s System\n" "$(BANNER)"
os_system

if [[ -d "$BACKUP_DIR" ]]; then
  printf "%s Replaced files are in %s\n" "$(PLUS)" "$BACKUP_DIR"
fi
if $DRY_RUN; then
  printf "%s Dry run finished. Nothing was changed.\n" "$(COMPLETE)"
else
  printf "%s Done. Log in again, or run: exec %s -l\n" "$(LAMBDA)" "$LOGIN_SHELL"
fi
