#!/usr/bin/env bash
# =============================================================================
# Script Name: lib.sh
# Description: Shared utilities for dotfiles scripts: ANSI colors, status
#              decorations, privilege escalation, OS detection, managed links,
#              backups, prompting and sudo session caching.
# Author: Juan Garcia (arpatek)
# Created: 2026-05-05
# Version: 2.1
# =============================================================================

# ──[ ANSI Color Codes ]────────────────────────────────────────────────────────
declare -A C=(
  [black]=$'\033[0;30m'
  [red]=$'\033[0;31m'
  [green]=$'\033[0;32m'
  [yellow]=$'\033[0;33m'
  [blue]=$'\033[0;34m'
  [purple]=$'\033[0;35m'
  [cyan]=$'\033[0;36m'
  [white]=$'\033[0;37m'
  [reset]=$'\033[0m'
)

# ──[ String Decoration Functions ]─────────────────────────────────────────────
BANNER()   { printf "%s[%s^%s]%s" "${C[yellow]}" "${C[purple]}" "${C[yellow]}" "${C[reset]}"; }
PLUS()     { printf "%s[%s+%s]%s" "${C[yellow]}" "${C[green]}"  "${C[yellow]}" "${C[reset]}"; }
COMPLETE() { printf "%s[%s*%s]%s" "${C[yellow]}" "${C[blue]}"   "${C[yellow]}" "${C[reset]}"; }
FAILED()   { printf "%s[%s!%s]%s" "${C[yellow]}" "${C[red]}"    "${C[yellow]}" "${C[reset]}"; }
# #79be9a — sage green from arpatek.dev, used for environment entry messages
LAMBDA()   { printf "%s[%sλ%s]%s" "${C[yellow]}" $'\033[38;2;121;190;154m' "${C[yellow]}" "${C[reset]}"; }

# ──[ Dry-run Helpers ]─────────────────────────────────────────────────────────
# DRY_RUN is set by the script that sources this file.
# shellcheck disable=SC2154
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

# ──[ Privilege Escalation ]────────────────────────────────────────────────────
# Resolved at source time but only checked on first use, so --help and dry runs
# work on a host without either. Root needs nothing, doas is the Alpine and BSD
# convention, sudo is everywhere else. Callers write "$SUDO cmd" — unquoted and
# empty under root, the variable drops out of the command line entirely.
SUDO=""
if ((EUID != 0)); then
  if command -v sudo >/dev/null 2>&1; then
    SUDO="sudo"
  elif command -v doas >/dev/null 2>&1; then
    SUDO="doas"
  fi
fi

# Explains and returns 1 when there is no way to run a command as root.
check_sudo() {
  if ((EUID == 0)) || [[ -n "$SUDO" ]]; then return 0; fi
  printf "%s No privilege escalation found — install sudo or doas\n" "$(FAILED)" >&2
  return 1
}

# ──[ OS Detection ]────────────────────────────────────────────────────────────
# Sets OS (linux or macos), DISTRO and DISTRO_VERSION, or explains why not and
# returns 1. Linux versions are matched too, because linux/packages.conf was
# checked against these releases.
#
# os-release is sourced rather than grepped: it is shell syntax and the quoting
# differs per distro (ID="rhel" but ID=debian). The subshell keeps its NAME and
# VERSION out of the caller.
# shellcheck disable=SC2034  # OS is read by the scripts that source this
detect_os() {
  local prerelease variant
  if [[ "$(uname -s)" == "Darwin" ]]; then
    OS="macos"
    DISTRO="macos"
    DISTRO_VERSION="$(sw_vers -productVersion)"
    DISTRO_VERSION="${DISTRO_VERSION%%.*}"
    return 0
  fi
  OS="linux"
  if [[ ! -r /etc/os-release ]]; then
    printf "%s Cannot identify this system: /etc/os-release is missing\n" "$(FAILED)" >&2
    return 1
  fi
  # shellcheck source=/dev/null
  read -r DISTRO DISTRO_VERSION prerelease variant < <(
    . /etc/os-release
    case "${REDHAT_SUPPORT_PRODUCT_VERSION:-} ${VERSION:-}" in
      *rawhide* | *Prerelease*) prerelease=yes ;;
      *) prerelease=no ;;
    esac
    printf "%s %s %s %s\n" "${ID:--}" "${VERSION_ID:--}" "$prerelease" "${VARIANT_ID:--}"
  )
  DISTRO_VERSION="${DISTRO_VERSION%%.*}"
  case "$DISTRO" in
    rhel)   [[ "$DISTRO_VERSION" == 10 ]] && return 0 ;;
    debian) [[ "$DISTRO_VERSION" == 13 ]] && return 0 ;;
    # A new Fedora every six months keeps the same package names, so releases
    # after 44 are accepted without a change here. Rawhide and betas are not.
    # The Asahi Remix is Fedora's packages on Apple Silicon.
    fedora | fedora-asahi-remix)
      DISTRO="fedora"
      if [[ "$prerelease" == yes ]]; then
        printf "%s Fedora %s is a prerelease or Rawhide, which is not supported\n" \
          "$(FAILED)" "$DISTRO_VERSION" >&2
        return 1
      fi
      # Image-based Fedora installs packages with rpm-ostree, not dnf.
      if [[ -e /run/ostree-booted || "$variant" =~ ^(silverblue|kinoite|sericea|onyx|coreos|iot|.*-atomic)$ ]]; then
        printf "%s This Fedora %s is image-based, like Silverblue. Packages go through rpm-ostree there, not dnf, so it is not supported.\n" \
          "$(FAILED)" "$DISTRO_VERSION" >&2
        return 1
      fi
      [[ "$DISTRO_VERSION" =~ ^[0-9]+$ ]] && ((DISTRO_VERSION >= 44)) && return 0
      ;;
  esac
  printf "%s %s %s is not supported. Supported: rhel 10, debian 13, fedora 44 or newer\n" \
    "$(FAILED)" "$DISTRO" "$DISTRO_VERSION" >&2
  return 1
}

# Prints the login shell /etc/passwd lists for a user, or nothing for an
# account that lives elsewhere, such as FreeIPA.
login_shell_of() {
  awk -F: -v u="$1" '$1 == u { print $7 }' /etc/passwd
}

# ──[ Managed Links ]───────────────────────────────────────────────────────────
# Shared with cleanup-v5.sh, which leaves alone what these put in place.
# shellcheck disable=SC2034  # read by the scripts that source this
TMUX_THEME_URL="https://github.com/janoamaral/tokyo-night-tmux"
# shellcheck disable=SC2034
TMUX_THEME_COMMIT="fe1faa1aac237d7d7b69d8fdceb55a33222c8cfb"
# shellcheck disable=SC2034
NVIM_CONFIG_URL="https://codeberg.org/arpatek/nvim-arpa.git"

# Paths relative to $HOME that version 5.0.0 or 6.0.0 linked into the clone and
# no links.conf row names any more. Collected from `git show` of v5.0.0's
# install.sh, os/linux.sh and os/darwin.sh, and v6.0.0's linux/links.conf,
# macos/install.sh and os/darwin.sh. Every other destination they linked is
# still a row in linux/links.conf or macos/links.conf.
RETIRED_LINKS=(
  ".config/nvim/init.vim"               # v5 setup_nvim, init.vim fallback
  ".config/VSCodium/User/settings.json" # v5 os/linux.sh os_link
)

# macOS compares paths without case, as its file system does: ~/git/dotfiles
# and ~/Git/dotfiles are one place.
CASE_FOLD=false
if [[ "$(uname -s)" == "Darwin" ]]; then CASE_FOLD=true; fi

path_key() {
  if $CASE_FOLD; then
    printf "%s" "${1,,}"
  else
    printf "%s" "$1"
  fi
}

# Every destination, relative to $HOME, that this repo links or once linked:
# each row of both links.conf tables, any tier or shell, plus RETIRED_LINKS.
# Pruning and uninstalling look only here, so a link the user made into the
# clone anywhere else is left alone. DOTFILES_DIR comes from the caller.
managed_destinations() {
  local conf dst
  {
    for conf in "$DOTFILES_DIR"/linux/links.conf "$DOTFILES_DIR"/macos/links.conf; do
      while read -r _ _ _ dst; do
        printf "%s\n" "$dst"
      done < <(grep -vE '^[[:space:]]*(#|$)' "$conf" || true)
    done
    printf "%s\n" "${RETIRED_LINKS[@]}"
  } | sort -u
}

# True when $1 is a link whose target starts with $2, which defaults to the
# clone.
links_into() {
  local target prefix="${2:-$DOTFILES_DIR/}"
  [[ -L "$1" ]] || return 1
  target="$(readlink "$1")"
  [[ "$(path_key "$target")" == "$(path_key "$prefix")"* ]]
}

# ──[ Backups ]─────────────────────────────────────────────────────────────────
# install.sh moves what it replaces to BACKUP_ROOT/YYYYMMDD_HHMMSS_PID/, under
# its path relative to $HOME.
BACKUP_ROOT="$HOME/.local/share/dotfiles_backup"
# The login shell before install.sh first changed it, for uninstall.sh.
# shellcheck disable=SC2034
LOGIN_SHELL_RECORD="$BACKUP_ROOT/login-shell"

# Prints the backup folders, newest first. Silent when there are none.
backup_dirs() {
  if [[ ! -d "$BACKUP_ROOT" ]]; then return 0; fi
  { find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d 2>/dev/null || true; } | sort -r
}

# Puts back the newest backup of a path relative to $HOME, or the distro's
# default from /etc/skel. The caller has just removed what was there; a path
# that is somehow taken again is left alone. A dry run cannot see the removal,
# so it does not check.
#
# A backup that links into this clone was set aside by a run from another
# clone. Putting it back would undo the removal, so the one before it is used.
restore() {
  local rel="$1" dir
  if ! $DRY_RUN && [[ -e "$HOME/$rel" || -L "$HOME/$rel" ]]; then return 0; fi
  while IFS= read -r dir; do
    if links_into "$dir/$rel"; then continue; fi
    if [[ -e "$dir/$rel" || -L "$dir/$rel" ]]; then
      run cp -a "$dir/$rel" "$HOME/$rel" || return 1
      ok "Restored ~/%s" "$rel"
      return 0
    fi
  done < <(backup_dirs)
  if [[ -f "/etc/skel/$rel" ]]; then
    run cp "/etc/skel/$rel" "$HOME/$rel" || return 1
    ok "Restored ~/%s from /etc/skel" "$rel"
  fi
}

# ──[ Version 5 Homebrew Links ]────────────────────────────────────────────────
# Version 5 linked mpu and ipkg into Homebrew's bin, outside $HOME. Only links
# into this clone go.
remove_v5_brew_links() {
  local bin
  for bin in /opt/homebrew/bin/{mpu,ipkg} /usr/local/bin/{mpu,ipkg}; do
    if links_into "$bin"; then
      run rm "$bin" || return 1
      ok "Removed version 5's %s" "$bin"
    fi
  done
}

# ──[ Prompting ]───────────────────────────────────────────────────────────────
# Shared by install.sh and uninstall.sh. The -t 0 guard matters: without it a
# piped run (curl … | bash, or any non-interactive invocation) has `read`
# consume a line of the pipe instead of asking, and the answer is whatever
# happened to be next in the script.
#
# $1 question, $2 default when there is no TTY ("y" or "n", default "n").
confirm() {
  local default="${2:-n}"
  if [[ ! -t 0 ]]; then
    printf "%s %s [%s, non-interactive]\n" "$(BANNER)" "$1" "$default"
    [[ "$default" == "y" ]]
    return
  fi
  printf "%s %s [y/N] " "$(BANNER)" "$1"
  local reply
  read -r reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

# ──[ Sudo Session Caching ]────────────────────────────────────────────────────
cache_sudo() {
  check_sudo || exit 1
  # Nothing to cache as root, and doas has no credential-refresh equivalent.
  [[ "$SUDO" != "sudo" ]] && return 0
  sudo -v || exit 1
  while true; do
    sudo -n true
    sleep 60
    kill -0 "$$" || exit
  done </dev/null >/dev/null 2>&1 &
}
