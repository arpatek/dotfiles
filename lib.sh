#!/usr/bin/env bash
# =============================================================================
# Script Name: lib.sh
# Description: Shared utilities for dotfiles scripts: ANSI colors, status
#              decorations, privilege escalation, OS detection, link search,
#              prompting and sudo session caching.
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

# ──[ Home Links ]──────────────────────────────────────────────────────────────
# Prints every link under $HOME whose target matches one of the patterns. Only
# hidden top-level entries are searched, plus the one non-hidden place the
# macOS table links into, so the walk never enters ~/Library or ~/Documents:
# slow, and on macOS a privacy prompt for each protected folder. macOS matches
# without case, as its file system does.
home_links() {
  local pattern test="-lname"
  local -a roots=("$HOME"/.[!.]*) match=()
  local vscodium="$HOME/Library/Application Support/VSCodium/User"
  if [[ -d "$vscodium" ]]; then roots+=("$vscodium"); fi
  if [[ "$(uname -s)" == "Darwin" ]]; then test="-ilname"; fi
  for pattern in "$@"; do match+=(-o "$test" "$pattern"); done
  find "${roots[@]}" -maxdepth 4 \
    \( -path "$HOME/.cache" -o -path "$HOME/.local/share" \) -prune \
    -o -type l \( "${match[@]:1}" \) -print 2>/dev/null || true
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
