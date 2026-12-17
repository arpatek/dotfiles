#!/usr/bin/env bash
# =============================================================================
# Script Name: install.sh
# Description: Installs the dotfiles on RHEL 10 and Debian 13. What each tier
#              installs and links is data, in linux/*.conf. macOS is handed to
#              macos/install.sh.
# Author: Juan Garcia (arpatek)
# Created: 2026-05-05
# Version: 6.0
# =============================================================================

# ──[ macOS Handoff ]───────────────────────────────────────────────────────────
# Before the version guard: macOS ships bash 3.2, and that script upgrades it.
if [[ "$(uname -s)" == "Darwin" ]]; then
  exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/macos/install.sh" "$@"
fi

# ──[ Bash Version Check ]──────────────────────────────────────────────────────
if ((BASH_VERSINFO[0] < 4)); then
  printf "install.sh requires bash 4 or higher (detected: %s)\n" "$BASH_VERSION" >&2
  exit 1
fi

# -E so the ERR trap also fires for failures inside functions.
set -Eeo pipefail

# ──[ Paths ]───────────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.local/share/dotfiles_backup/$(date +%Y%m%d_%H%M%S)"
LPU_DIR="/usr/local/lib/dotfiles"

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
  printf "  server          minimal plus fzf, bat, ripgrep and friends (default)\n"
  printf "  workstation     Not built yet\n"
  printf "Options:\n"
  printf "  --bash          Make bash the login shell and skip zsh\n"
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
TIER="${TIER:-server}"

# ──[ Preconditions ]───────────────────────────────────────────────────────────
# Everything that can refuse to run does so here, before the first change.
detect_distro || exit 1
[[ "$TIER" != "workstation" ]] || die "The workstation tier is not built yet. Use server."
((EUID != 0)) || die "Run this as your own user. For root's config: sudo ./root-setup.sh"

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
  # shellcheck disable=SC2059  # the format string comes from the callers below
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
  grep -vE '^[[:space:]]*(#|$)' "$DOTFILES_DIR/linux/$1.conf"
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

link() {
  local src="$1" dst="$2"
  WANTED["$dst"]=1
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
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
  done < <(find "$HOME" -maxdepth 5 \
    \( -path "$DOTFILES_DIR" -o -path "$HOME/.cache" -o -path "$HOME/.local/share" \) -prune \
    -o -type l -path "$HOME/.*" -lname "$DOTFILES_DIR/*" -print 2>/dev/null || true)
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

# ──[ Packages ]────────────────────────────────────────────────────────────────
pkg_installed() {
  local state
  case "$DISTRO" in
    # whatprovides, so curl-minimal counts as curl.
    rhel) rpm -q --whatprovides "$1" >/dev/null 2>&1 ;;
    # Not dpkg -s: it also succeeds for a package that was removed but still has
    # its config files.
    debian)
      state="$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null || true)"
      [[ "$state" == "installed" ]]
      ;;
  esac
}

enable_epel() {
  if rpm -q epel-release >/dev/null 2>&1; then return 0; fi
  printf "%s Enabling EPEL\n" "$(PLUS)"
  # RHEL does not carry epel-release in its own repos.
  run $SUDO dnf install -y \
    "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${DISTRO_VERSION}.noarch.rpm" \
    || return 1
  # EPEL recommends CodeReady Builder, but nothing in packages.conf needs it.
  run $SUDO subscription-manager repos \
    --enable "codeready-builder-for-rhel-${DISTRO_VERSION}-$(uname -m)-rpms" \
    || printf "%s Could not enable CodeReady Builder, continuing\n" "$(PLUS)"
}

# Failures are returned explicitly: this is called with ||, which turns off
# set -e for everything inside.
install_packages() {
  local tier shell tool rhel debian pkg needs_epel=false
  local -a missing=() unsupported=()

  while read -r tier shell tool rhel debian; do
    wants "$tier" "$shell" || continue
    case "$DISTRO" in
      rhel)   pkg="$rhel" ;;
      debian) pkg="$debian" ;;
    esac
    if [[ "$pkg" == "-" ]]; then
      unsupported+=("$tool")
      continue
    fi
    if pkg_installed "${pkg#epel:}"; then continue; fi
    if [[ "$pkg" == epel:* ]]; then needs_epel=true; fi
    missing+=("${pkg#epel:}")
  done < <(table packages)

  if ((${#unsupported[@]} > 0)); then
    printf "%s Not supported on %s %s, skipping: %s\n" \
      "$(PLUS)" "$DISTRO" "$DISTRO_VERSION" "${unsupported[*]}"
  fi
  if ((${#missing[@]} == 0)); then
    printf "%s All packages already installed\n" "$(COMPLETE)"
    return 0
  fi

  printf "%s Installing: %s\n" "$(PLUS)" "${missing[*]}"
  need_sudo
  case "$DISTRO" in
    rhel)
      if $needs_epel; then enable_epel || return 1; fi
      run $SUDO dnf install -y --setopt=install_weak_deps=False "${missing[@]}" || return 1
      ;;
    debian)
      run $SUDO apt-get update || return 1
      run $SUDO env DEBIAN_FRONTEND=noninteractive \
        apt-get install -y --no-install-recommends "${missing[@]}" || return 1
      ;;
  esac
  ok "Packages installed"
}

# Debian renames two binaries to avoid clashes with other packages. The configs
# use the upstream names.
link_debian_names() {
  local pair
  for pair in batcat:bat fdfind:fd; do
    if [[ -x "/usr/bin/${pair%:*}" ]]; then
      link "/usr/bin/${pair%:*}" "$HOME/.local/bin/${pair#*:}"
    fi
  done
}

# ──[ lpu ]─────────────────────────────────────────────────────────────────────
# Copied and owned by root. A link into the clone would let anything running as
# this user change what the next `sudo lpu` executes.
install_lpu() {
  if cmp -s "$DOTFILES_DIR/lpu" "$LPU_DIR/lpu" &&
    cmp -s "$DOTFILES_DIR/lib.sh" "$LPU_DIR/lib.sh" &&
    [[ "$(readlink -f /usr/local/bin/lpu)" == "$LPU_DIR/lpu" ]]; then
    return 0
  fi
  need_sudo
  run $SUDO install -d -m 755 "$LPU_DIR"
  run $SUDO install -m 755 "$DOTFILES_DIR/lpu" "$LPU_DIR/lpu"
  run $SUDO install -m 644 "$DOTFILES_DIR/lib.sh" "$LPU_DIR/lib.sh"
  run $SUDO ln -sfn "$LPU_DIR/lpu" /usr/local/bin/lpu
  ok "Installed lpu"
}

# ──[ Login Shell ]─────────────────────────────────────────────────────────────
set_login_shell() {
  local user current wanted
  # id and passwd, not $USER and $SHELL: the first is unset in containers, the
  # second still holds the old value after a change.
  user="$(id -un)"
  current="$(awk -F: -v u="$user" '$1 == u { print $7 }' /etc/passwd)"
  case "$LOGIN_SHELL" in
    zsh)  wanted="/usr/bin/zsh" ;;
    bash) wanted="/bin/bash" ;;
  esac

  if [[ -z "$current" ]]; then
    printf "%s %s is not a local account, leaving its login shell alone\n" "$(PLUS)" "$user"
    return 0
  fi
  # Compared resolved: /bin and /usr/bin are the same directory on both distros.
  if [[ "$(readlink -f "$current")" == "$(readlink -f "$wanted")" ]]; then return 0; fi
  if ! $DRY_RUN && [[ ! -x "$wanted" ]]; then
    die "$wanted is missing, so the login shell stays $current"
  fi
  need_sudo
  run $SUDO usermod --shell "$wanted" "$user"
  ok "Login shell set to %s" "$wanted"
}

# ──[ Main ]────────────────────────────────────────────────────────────────────
printf "%s Installing the %s tier on %s %s with %s\n" \
  "$(BANNER)" "$TIER" "$DISTRO" "$DISTRO_VERSION" "$LOGIN_SHELL"

# Configs first. Every one of them checks for a tool before using it, so a
# failed download still leaves a working shell.
printf "%s Configs\n" "$(BANNER)"
link_configs
install_ssh_config

printf "%s Packages\n" "$(BANNER)"
install_packages ||
  die "Packages failed, but the configs are in place. Fix the error above and run this again."
if [[ "$DISTRO" == "debian" ]]; then link_debian_names; fi
prune_links
if ((LINKS_CURRENT > 0)); then
  printf "%s %d links already in place\n" "$(COMPLETE)" "$LINKS_CURRENT"
fi

printf "%s System\n" "$(BANNER)"
if ((RANK[$TIER] >= RANK[server])); then install_lpu; fi
set_login_shell

if [[ -d "$BACKUP_DIR" ]]; then
  printf "%s Replaced files are in %s\n" "$(PLUS)" "$BACKUP_DIR"
fi
if $DRY_RUN; then
  printf "%s Dry run finished. Nothing was changed.\n" "$(COMPLETE)"
else
  printf "%s Done. Log in again, or run: exec %s -l\n" "$(LAMBDA)" "$LOGIN_SHELL"
fi
