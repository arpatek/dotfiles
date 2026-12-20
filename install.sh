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

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$DOTFILES_DIR/lib.sh"

# The PID keeps two runs in the same second apart.
BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d_%H%M%S)_$$"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\n%s Installation failed at %s line %s. Aborting.\n" "$(FAILED)" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR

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
# Everything that can refuse to run does so here or at the top of Main, before
# the first change.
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
# Asked for on first use, so a run with nothing to install needs no password.
SUDO_READY=false
need_sudo() {
  if $DRY_RUN || $SUDO_READY; then return 0; fi
  cache_sudo
  SUDO_READY=true
}

table() {
  grep -vE '^[[:space:]]*(#|$)' "$DOTFILES_DIR/$OS/$1.conf" || true
}

# True when a table row applies to the chosen tier and shell.
wants() {
  local tier="$1" shell="$2"
  ((RANK[$tier] <= RANK[$TIER])) && [[ "$shell" == "any" || "$shell" == "$LOGIN_SHELL" ]]
}

# Steps that failed without stopping the run. Main names them at the end.
FAILED_STEPS=()

# ──[ Links ]───────────────────────────────────────────────────────────────────
declare -A WANTED=()
LINKS_CURRENT=0
CLONE_REAL="$(cd "$DOTFILES_DIR" && pwd -P)"

# Dies when the nearest existing folder above a destination is inside the
# clone, as with a ~/.config/zsh that links to the repo's .config/zsh. Backing
# up ~/.config/zsh/.zshrc would then move the repo's own file out of the clone.
check_parent() {
  local dir
  dir="$(dirname "$1")"
  while [[ ! -d "$dir" ]]; do dir="$(dirname "$dir")"; done
  dir="$(cd "$dir" && pwd -P)"
  if [[ "$(path_key "$dir")/" == "$(path_key "$CLONE_REAL")/"* ]]; then
    die "$1 would land inside this repo: $dir is part of the clone. Remove the link that leads there and run this again."
  fi
}

# Moves the file aside under its path relative to $HOME, so git/config and
# ssh/config cannot overwrite each other and uninstall.sh knows where it goes.
backup() {
  local target="$1"
  local dest="$BACKUP_DIR/${target#"$HOME"/}"
  run mkdir -p "$(dirname "$dest")" || return 1
  run mv "$target" "$dest" || return 1
  ok "Backed up ~/%s" "${target#"$HOME"/}"
}

# True when the link already points at the source. macOS compares without case:
# its file system ignores it, so ~/git/dotfiles and ~/Git/dotfiles are one place
# and should not relink everything.
links_to() {
  local dst="$1" src="$2"
  [[ -L "$dst" ]] || return 1
  [[ "$(path_key "$(readlink "$dst")")" == "$(path_key "$src")" ]]
}

# $3 is where a link of ours points, so it is replaced rather than backed up:
# the clone by default, a download folder or a Debian binary for the others.
# Any other link at $2 is the user's and goes to the backup like a file.
link() {
  local src="$1" dst="$2" ours="${3:-$DOTFILES_DIR/}"
  check_parent "$dst"
  WANTED["$(path_key "$dst")"]=1
  if links_to "$dst" "$src"; then
    LINKS_CURRENT=$((LINKS_CURRENT + 1))
    return 0
  fi
  if [[ -e "$dst" || -L "$dst" ]] && ! links_into "$dst" "$ours"; then
    backup "$dst" || return 1
  fi
  run mkdir -p "$(dirname "$dst")" || return 1
  # -n: without it, replacing a link to a directory creates the new link inside
  # that directory and leaves the old one in place.
  run ln -sfn "$src" "$dst" || return 1
  ok "Linked ~/%s" "${dst#"$HOME"/}"
}

link_configs() {
  local tier shell src dst
  # dst is the last field, so it keeps any spaces in the path.
  while read -r tier shell src dst; do
    if wants "$tier" "$shell"; then
      link "$DOTFILES_DIR/$src" "$HOME/$dst" || return 1
    fi
  done < <(table links)
}

check_destinations() {
  local tier shell src dst
  while read -r tier shell src dst; do
    if wants "$tier" "$shell"; then check_parent "$HOME/$dst"; fi
  done < <(table links)
  # The downloads and Debian's shims link into ~/.local/bin as well.
  check_parent "$HOME/.local/bin/bat"
}

# Removes links into this repo that the chosen tier and shell do not use, such
# as those left by an earlier version or a larger tier, and puts back what they
# replaced. Only destinations this repo manages are looked at.
prune_links() {
  local rel dst
  while IFS= read -r rel; do
    dst="$HOME/$rel"
    [[ -z "${WANTED[$(path_key "$dst")]:-}" ]] || continue
    links_into "$dst" || continue
    run rm "$dst" || return 1
    ok "Removed unused link ~/%s" "$rel"
    restore "$rel" || return 1
  done < <(managed_destinations)
}

install_ssh_config() {
  local src="$DOTFILES_DIR/.ssh/config" dst="$HOME/.ssh/config"
  # A link is replaced even when it reads the same: portal-22's edits must not
  # go through it into the repo.
  if [[ ! -L "$dst" ]] && cmp -s "$src" "$dst"; then return 0; fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    backup "$dst"
  fi
  run install -d -m 700 "$HOME/.ssh"
  run install -m 600 "$src" "$dst"
  ok "Installed ~/.ssh/config"
}

# Without ~/.gitconfig, `git config --global` writes to ~/.config/git/config,
# a link into this repo, and the change lands in a tracked file. git prefers
# an existing ~/.gitconfig for writes.
install_gitconfig() {
  local dst="$HOME/.gitconfig"
  if [[ -e "$dst" || -L "$dst" ]]; then return 0; fi
  run install -m 600 /dev/null "$dst"
  ok "Created an empty ~/.gitconfig for git config --global"
}

# ──[ Workstation ]─────────────────────────────────────────────────────────────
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

# Cloned into a missing or empty folder, then left to its owner: it is a
# separate repo, and pulling it here would overwrite work in progress.
install_nvim_config() {
  local dir="$HOME/.config/nvim"
  if [[ -e "$dir" || -L "$dir" ]] && [[ ! -d "$dir" || -n "$(ls -A "$dir")" ]]; then
    if [[ "$(git -C "$dir" remote get-url origin 2>/dev/null || true)" != *nvim-arpa* ]]; then
      printf "%s ~/.config/nvim holds another config, leaving it alone\n" "$(PLUS)"
    fi
    return 0
  fi
  run git clone --quiet "$NVIM_CONFIG_URL" "$dir" || return 1
  ok "Cloned nvim-arpa into ~/.config/nvim"
}

# ──[ OS Steps ]────────────────────────────────────────────────────────────────
# Defines os_packages and os_system. Sourced after the helpers above, which the
# steps use.
# shellcheck source=/dev/null
source "$DOTFILES_DIR/$OS/steps.sh"

# ──[ Splash ]──────────────────────────────────────────────────────────────────
# The wordmark and gradient from arpatek.dev's curl page, so the installer reads
# as the same author's work. Only on a terminal wide enough for the art: logs,
# pipes and narrow panes go straight to the work. NO_COLOR keeps the art plain.
SPLASH_ART=(
  '         :::     :::::::::  :::::::::     ::: ::::::::::: :::::::::: :::    :::'
  '       :+: :+:   :+:    :+: :+:    :+:  :+: :+:   :+:     :+:        :+:   :+:'
  '     +:+   +:+  +:+    +:+ +:+    +:+ +:+   +:+  +:+     +:+        +:+  +:+'
  '   +#++:++#++: +#++:++#:  +#++:++#+ +#++:++#++: +#+     +#++:++#   +#++:++'
  '  +#+     +#+ +#+    +#+ +#+       +#+     +#+ +#+     +#+        +#+  +#+'
  ' #+#     #+# #+#    #+# #+#       #+#     #+# #+#     #+#        #+#   #+#'
  '###     ### ###    ### ###       ###     ### ###     ########## ###    ###'
)
# Muted red, dusty pink, gold, teal, sage, mint, near-white: the site's 256-color
# steps, so a terminal without truecolor shows the same palette.
SPLASH_GRADIENT=(138 181 180 109 115 151 188)
# %s is the host's short name.
SPLASH_QUIPS=(
  "No future. Only uptime."
  "Do one thing, do it right. Then link it."
  "Same shell on every machine. That's the whole trick."
  "Works on my machine. Now it works on this one."
  "Backups first. Heroics never."
  "If it's repeatable, automate it."
  "Chrome for your shell. No ripperdoc required."
  "Jacking into %s."
)

splash() {
  local cols host quip mode="" i
  [[ -t 1 ]] || return 0
  # An exported COLUMNS wins; otherwise ask the terminal itself.
  cols="${COLUMNS:-}"
  if [[ -z "$cols" ]]; then
    read -r _ cols < <(stty size </dev/tty 2>/dev/null) || true
  fi
  if ((${cols:-0} < 80)); then return 0; fi

  host="$(uname -n)"
  host="${host%%.*}"
  if $DRY_RUN; then mode=" (dry run)"; fi
  if ((10#$(date +%H) < 5)); then
    quip="Past midnight. Prod is asleep, so keep it quiet."
  else
    # shellcheck disable=SC2059  # the quips are the format strings
    printf -v quip "${SPLASH_QUIPS[RANDOM % ${#SPLASH_QUIPS[@]}]}" "$host"
  fi

  printf "\n"
  for i in "${!SPLASH_ART[@]}"; do
    if [[ -n "${NO_COLOR:-}" ]]; then
      printf "%s\n" "${SPLASH_ART[i]}"
    else
      printf "\033[38;5;%sm%s%s\n" "${SPLASH_GRADIENT[i]}" "${SPLASH_ART[i]}" "${C[reset]}"
    fi
  done
  if [[ -n "${NO_COLOR:-}" ]]; then
    printf "\n  dotfiles for %s%s\n  \"%s\"\n\n" "$host" "$mode" "$quip"
  else
    printf "\n  \033[1mdotfiles for %s%s%s\n  \033[2m\"%s\"%s\n\n" \
      "$host" "$mode" "${C[reset]}" "$quip" "${C[reset]}"
  fi
}

# ──[ Main ]────────────────────────────────────────────────────────────────────
splash
check_destinations

printf "%s Installing the %s tier on %s %s with %s\n" \
  "$(BANNER)" "$TIER" "$DISTRO" "$DISTRO_VERSION" "$LOGIN_SHELL"

# Configs first. Every one of them checks for a tool before using it, so a
# failed download still leaves a working shell.
printf "%s Configs\n" "$(BANNER)"
link_configs
install_ssh_config
install_gitconfig

printf "%s Packages\n" "$(BANNER)"
os_packages ||
  die "Packages failed, but the configs are in place. Fix the error above and run this again."
prune_links
if ((RANK[$TIER] >= RANK[workstation])); then
  install_tmux_theme || die "Could not set up the tmux theme"
  install_nvim_config || die "Could not clone nvim-arpa"
fi
if ((LINKS_CURRENT > 0)); then
  printf "%s %d links already in place\n" "$(COMPLETE)" "$LINKS_CURRENT"
fi

printf "%s System\n" "$(BANNER)"
os_system

if [[ -d "$BACKUP_DIR" ]]; then
  printf "%s Replaced files are in %s\n" "$(PLUS)" "$BACKUP_DIR"
fi
if ((${#FAILED_STEPS[@]} > 0)); then
  printf "%s Finished, but these failed: %s. Fix them and run this again.\n" \
    "$(FAILED)" "${FAILED_STEPS[*]}" >&2
  exit 1
fi
if $DRY_RUN; then
  printf "%s Dry run finished. Nothing was changed.\n" "$(COMPLETE)"
else
  printf "%s Done. Log in again, or run: exec %s -l\n" "$(LAMBDA)" "$LOGIN_SHELL"
fi
