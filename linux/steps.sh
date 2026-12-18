#!/usr/bin/env bash
# =============================================================================
# Script Name: linux/steps.sh
# Description: Linux packages, lpu and the login shell. Sourced by install.sh,
#              which provides run, ok, need_sudo, table, wants and link.
# Author: Juan Garcia (arpatek)
# Created: 2026-12-17
# Version: 1.0
# =============================================================================

# TIER, DISTRO, LOGIN_SHELL, DRY_RUN and SUDO come from install.sh and lib.sh.
# shellcheck disable=SC2153,SC2154

LPU_DIR="/usr/local/lib/dotfiles"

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
  # Compared resolved: /bin and /usr/bin are the same directory on these distros.
  if [[ "$(readlink -f "$current")" == "$(readlink -f "$wanted")" ]]; then return 0; fi
  if ! $DRY_RUN && [[ ! -x "$wanted" ]]; then
    die "$wanted is missing, so the login shell stays $current"
  fi
  need_sudo
  run $SUDO usermod --shell "$wanted" "$user"
  ok "Login shell set to %s" "$wanted"
}

# ──[ Entry Points ]────────────────────────────────────────────────────────────
os_packages() {
  install_packages || return 1
  if [[ "$DISTRO" == "debian" ]]; then link_debian_names; fi
}

os_system() {
  if [[ "$TIER" != "minimal" ]]; then install_lpu; fi
  set_login_shell
}
