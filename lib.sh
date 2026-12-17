#!/usr/bin/env bash
# =============================================================================
# Script Name: lib.sh
# Description: Shared utilities for dotfiles scripts — ANSI colors, status
#              decorations, privilege escalation, and sudo session caching.
# Author: Juan Garcia (arpatek)
# Created: 2026-05-05
# Version: 1.0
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
# Resolved once at source time. Root needs nothing, doas is the Alpine and BSD
# convention, sudo is everywhere else. Callers write "$SUDO cmd" — unquoted and
# empty under root, the variable drops out of the command line entirely.
SUDO=""
if ((EUID != 0)); then
  if command -v sudo >/dev/null 2>&1; then
    SUDO="sudo"
  elif command -v doas >/dev/null 2>&1; then
    SUDO="doas"
  else
    printf "%s No privilege escalation found — install sudo or doas\n" "$(FAILED)" >&2
    exit 1
  fi
fi

# ──[ Distro Detection ]────────────────────────────────────────────────────────
# Sets DISTRO and DISTRO_VERSION, or explains why not and returns 1. Versions are
# matched too, because linux/packages.conf was checked against these releases.
#
# os-release is sourced rather than grepped: it is shell syntax and the quoting
# differs per distro (ID="rhel" but ID=debian). The subshell keeps its NAME and
# VERSION out of the caller.
detect_distro() {
  if [[ ! -r /etc/os-release ]]; then
    printf "%s Cannot identify this system: /etc/os-release is missing\n" "$(FAILED)" >&2
    return 1
  fi
  # shellcheck source=/dev/null
  read -r DISTRO DISTRO_VERSION < <(. /etc/os-release && printf "%s %s\n" "$ID" "${VERSION_ID%%.*}")
  case "$DISTRO $DISTRO_VERSION" in
    "rhel 10" | "debian 13") return 0 ;;
  esac
  printf "%s %s %s is not supported. Supported: rhel 10, debian 13\n" \
    "$(FAILED)" "$DISTRO" "$DISTRO_VERSION" >&2
  return 1
}

# ──[ Headless Detection ]──────────────────────────────────────────────────────
# A headless box resolves none of the desktop fastfetch modules (GPU, DE, theme,
# fonts), which collapses the text column and strands the padded logo below it.
# macOS is never headless — it has no DISPLAY unless XQuartz is running.
is_headless() {
  [[ "$(uname -s)" == "Darwin" ]] && return 1
  [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && return 1
  return 0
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
  # Nothing to cache as root, and doas has no credential-refresh equivalent.
  [[ "$SUDO" != "sudo" ]] && return 0
  sudo -v || exit 1
  while true; do
    sudo -n true
    sleep 60
    kill -0 "$$" || exit
  done </dev/null >/dev/null 2>&1 &
}
