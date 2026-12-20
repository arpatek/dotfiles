#!/usr/bin/env bash
# =============================================================================
# Script Name: linux/steps.sh
# Description: Linux packages, pinned downloads, lpu and the login shell.
#              Sourced by install.sh, which provides need_sudo, table, wants,
#              link and die; lib.sh provides run, ok and login_shell_of.
# Author: Juan Garcia (arpatek)
# Created: 2026-12-17
# Version: 1.0
# =============================================================================

# TIER, DISTRO, DISTRO_VERSION, LOGIN_SHELL, DRY_RUN and DOTFILES_DIR come from
# install.sh; SUDO, BACKUP_ROOT and LOGIN_SHELL_RECORD from lib.sh.
# shellcheck disable=SC2153,SC2154

LPU_DIR="/usr/local/lib/dotfiles"

# Package names this run installs, so a dry run can propose what depends on
# them as the real run will do it.
declare -A INSTALLING=()

# ──[ Packages ]────────────────────────────────────────────────────────────────
pkg_installed() {
  local state
  case "$DISTRO" in
    # whatprovides, so curl-minimal counts as curl.
    rhel | fedora) rpm -q --whatprovides "$1" >/dev/null 2>&1 ;;
    # Not dpkg -s: it also succeeds for a package that was removed but still has
    # its config files.
    debian)
      state="$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null || true)"
      [[ "$state" == "installed" ]]
      ;;
  esac
}

# $1 is name@version. Read from the package rather than asked of npm, which a
# dry run on a new host does not have yet.
npm_installed() {
  local manifest="$HOME/.local/lib/node_modules/${1%@*}/package.json" version
  [[ -f "$manifest" ]] || return 1
  version="$(jq -r .version "$manifest" 2>/dev/null || true)"
  [[ "$version" == "${1##*@}" ]]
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

# dnf5 keeps the copr command in dnf5-plugins, which a minimal install lacks.
# $1 is OWNER/PROJECT, $2 the packages packages.conf takes from it. A COPR can
# ship any package name, Fedora's own included, so dnf may take only those
# from it.
#
# dnf5 5.4 also writes a vendor policy that lets the COPR replace Fedora's
# packages and Fedora's replace the COPR's. A new package needs neither, and on
# a host that turned allow_vendor_change off the policy would override that, so
# it goes. Removed rather than declined with --vendor-change, which older dnf5
# does not know.
enable_copr() {
  local repo_id="copr:copr.fedorainfracloud.org:${1/\//:}"
  if ! rpm -q dnf5-plugins >/dev/null 2>&1; then
    run $SUDO dnf install -y --setopt=install_weak_deps=False dnf5-plugins || return 1
  fi
  printf "%s Enabling COPR %s for %s\n" "$(PLUS)" "$1" "$2"
  run $SUDO dnf copr enable -y "$1" || return 1
  run $SUDO rm -f "/etc/dnf/vendors.d/i_$repo_id.conf" "/etc/dnf/vendors.d/o_$repo_id.conf" || return 1
  run $SUDO dnf config-manager setopt "$repo_id.includepkgs=$2" || return 1
}

# Failures are returned explicitly: this is called with ||, which turns off
# set -e for everything inside.
install_packages() {
  local tier shell tool rhel debian fedora pkg name repo needs_epel=false
  local -a missing=() unsupported=() swaps=() npm_missing=()
  local -A coprs=()

  while read -r tier shell tool rhel debian fedora; do
    wants "$tier" "$shell" || continue
    case "$DISTRO" in
      rhel)   pkg="$rhel" ;;
      debian) pkg="$debian" ;;
      fedora) pkg="$fedora" ;;
    esac
    if [[ "$pkg" == "-" ]]; then
      unsupported+=("$tool")
      continue
    fi
    if [[ "$pkg" == npm:* ]]; then
      npm_installed "${pkg#npm:}" || npm_missing+=("${pkg#npm:}")
      continue
    fi
    name="${pkg##*:}"
    if pkg_installed "$name"; then continue; fi
    case "$pkg" in
      epel:*) needs_epel=true ;;
      copr:*)
        repo="${pkg#copr:}"
        coprs["${repo%:*}"]+="${coprs[${repo%:*}]:+,}$name"
        ;;
      swap:*)
        swaps+=("$name")
        continue
        ;;
    esac
    missing+=("$name")
    INSTALLING["$name"]=1
  done < <(table packages)

  if ((${#unsupported[@]} > 0)); then
    printf "%s Not supported on %s %s, skipping: %s\n" \
      "$(PLUS)" "$DISTRO" "$DISTRO_VERSION" "${unsupported[*]}"
  fi
  if ((${#missing[@]} + ${#swaps[@]} + ${#npm_missing[@]} == 0)); then
    printf "%s All packages already installed\n" "$(COMPLETE)"
    return 0
  fi

  # Alone, so --allowerasing can only remove what conflicts with these.
  if ((${#swaps[@]} > 0)); then
    printf "%s Installing with --allowerasing: %s\n" "$(PLUS)" "${swaps[*]}"
    need_sudo
    run $SUDO dnf install -y --allowerasing --setopt=install_weak_deps=False "${swaps[@]}" || return 1
  fi
  if ((${#missing[@]} > 0)); then
    printf "%s Installing: %s\n" "$(PLUS)" "${missing[*]}"
    need_sudo
    case "$DISTRO" in
      rhel | fedora)
        if $needs_epel; then enable_epel || return 1; fi
        for repo in "${!coprs[@]}"; do
          enable_copr "$repo" "${coprs[$repo]}" || return 1
        done
        run $SUDO dnf install -y --setopt=install_weak_deps=False "${missing[@]}" || return 1
        ;;
      debian)
        run $SUDO apt-get update || return 1
        run $SUDO env DEBIAN_FRONTEND=noninteractive \
          apt-get install -y --no-install-recommends "${missing[@]}" || return 1
        ;;
    esac
  fi
  if ((${#npm_missing[@]} > 0)); then
    printf "%s Installing from npm: %s\n" "$(PLUS)" "${npm_missing[*]}"
    # Install scripts would run code from every dependency as this user, and
    # none of these packages builds anything.
    run npm install --global --prefix "$HOME/.local" --ignore-scripts --no-audit --no-fund \
      "${npm_missing[@]}" || return 1
  fi
  ok "Packages installed"
}

# Debian renames two binaries to avoid clashes with other packages. The configs
# use the upstream names. Each entry is binary:link:package; a dry run counts
# the package this run installs as there.
link_debian_names() {
  local entry bin name pkg
  for entry in batcat:bat:bat fdfind:fd:fd-find; do
    IFS=: read -r bin name pkg <<<"$entry"
    if [[ -x "/usr/bin/$bin" ]] || { $DRY_RUN && [[ -n "${INSTALLING[$pkg]:-}" ]]; }; then
      link "/usr/bin/$bin" "$HOME/.local/bin/$name" "/usr/bin/$bin" || return 1
    fi
  done
}

# ──[ Downloads ]───────────────────────────────────────────────────────────────
# The only way into the system for a pinned download. A file whose SHA-256
# differs from the recorded one is deleted before anything unpacks it.
fetch_verified() {
  local url="$1" sha256="$2" file="$3" actual
  # -q has to come first. It skips curlrc, so ~/.config/curlrc cannot change
  # what is fetched here.
  if ! curl -q -fsSL --retry 3 -o "$file" "$url"; then
    printf "%s Could not download %s\n" "$(FAILED)" "$url" >&2
    return 1
  fi
  actual="$(sha256sum <"$file")"
  actual="${actual%% *}"
  if [[ "$actual" != "$sha256" ]]; then
    rm -f "$file"
    printf "%s SHA-256 mismatch for %s, so nothing was installed from it\n" \
      "$(FAILED)" "$url" >&2
    printf "    expected %s\n    received %s\n" "$sha256" "$actual" >&2
    return 1
  fi
}

# One row of downloads.conf. The download is unpacked next to its destination
# and renamed into place, so an interrupted run cannot leave a partial version
# that the next run takes for installed. lua-language-server works through the
# link: it finds its own files from where the binary really is.
install_download() {
  local tool="$1" version="$2" install="$3" sha256="$4" url="${5//\{version\}/$2}"
  local kind="${install%%:*}" pattern="${install#*:}" dest tmp_dir file tree old fresh=false
  case "$kind" in
    bin) dest="$HOME/.local/lib/$tool-$version" ;;
    font) dest="$HOME/.local/share/fonts/$tool-$version" ;;
    *)
      printf "%s %s: unknown install type %s in downloads.conf\n" "$(FAILED)" "$tool" "$kind" >&2
      return 1
      ;;
  esac

  # Left by a run that was interrupted before its RETURN trap could clean up.
  for old in "${dest%/*}/.$tool."*; do
    if [[ -d "$old" ]]; then run rm -rf "$old" || return 1; fi
  done

  if [[ ! -d "$dest" ]]; then
    fresh=true
    if $DRY_RUN; then
      printf "%s [dry-run] install %s %s from %s\n" "$(PLUS)" "$tool" "$version" "$url"
    else
      mkdir -p "${dest%/*}" || return 1
      tmp_dir="$(mktemp -d "${dest%/*}/.$tool.XXXXXX")" || return 1
      # The trap clears itself. Left set, it fires again when the caller returns.
      trap 'rm -rf "$tmp_dir"; trap - RETURN' RETURN
      file="$tmp_dir/${url##*/}"
      tree="$tmp_dir/tree"
      fetch_verified "$url" "$sha256" "$file" || return 1
      mkdir "$tree" || return 1
      case "$kind:$url" in
        font:*) tar -xf "$file" -C "$tree" --wildcards "$pattern" ;;
        *.tar.*) tar -xf "$file" -C "$tree" ;;
        *.zip) unzip -q "$file" -d "$tree" ;;
        *) mv "$file" "$tree/$tool" && chmod +x "$tree/$tool" ;;
      esac || return 1
      if [[ "$kind" == bin && ! -x "$tree/$pattern" ]]; then
        printf "%s %s %s has no %s\n" "$(FAILED)" "$tool" "$version" "$pattern" >&2
        return 1
      fi
      mv "$tree" "$dest" || return 1
      ok "Installed %s %s" "$tool" "$version"
    fi
  fi

  if [[ "$kind" == bin ]]; then
    link "$dest/$pattern" "$HOME/.local/bin/$tool" "${dest%/*}/$tool-" || return 1
  fi
  for old in "${dest%/*}/$tool-"[0-9]*; do
    if [[ "$old" == "$dest" || ! -d "$old" ]]; then continue; fi
    run rm -rf "$old" || return 1
    ok "Removed ~/%s" "${old#"$HOME"/}"
  done
  if [[ "$kind" == font ]] && $fresh; then
    run fc-cache "${dest%/*}" || return 1
  fi
}

install_downloads() {
  local tool version arch install sha256 url machine
  case "$(uname -m)" in
    x86_64) machine="x86_64" ;;
    aarch64) machine="aarch64" ;;
    *)
      printf "%s Nothing in downloads.conf is pinned for %s, skipping it\n" "$(PLUS)" "$(uname -m)"
      return 0
      ;;
  esac
  while read -r tool version arch install sha256 url; do
    if [[ "$arch" != "$machine" && "$arch" != "any" ]]; then continue; fi
    install_download "$tool" "$version" "$install" "$sha256" "$url" || return 1
  done < <(table downloads)
}

# ──[ lpu ]─────────────────────────────────────────────────────────────────────
# Copied and owned by root. A link into the clone would let anything running as
# this user change what the next `sudo lpu` executes. A source that is itself a
# link is refused: install would copy, as root, whatever file it points at.
install_lpu() {
  if [[ -L "$DOTFILES_DIR/lpu" || -L "$DOTFILES_DIR/lib.sh" ]]; then
    die "lpu or lib.sh in $DOTFILES_DIR is a link. Root copies what a link points at, so restore the files from git."
  fi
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
# Only the first change is recorded: after a later switch, the shell to go back
# to is still the one from before the dotfiles.
record_login_shell() {
  if [[ -e "$LOGIN_SHELL_RECORD" ]]; then return 0; fi
  if $DRY_RUN; then
    printf "%s [dry-run] record %s as the login shell to restore, in %s\n" \
      "$(PLUS)" "$1" "$LOGIN_SHELL_RECORD"
    return 0
  fi
  mkdir -p "$BACKUP_ROOT"
  printf "%s\n" "$1" >"$LOGIN_SHELL_RECORD"
}

set_login_shell() {
  local user current wanted
  # id and passwd, not $USER and $SHELL: the first is unset in containers, the
  # second still holds the old value after a change.
  user="$(id -un)"
  current="$(login_shell_of "$user")"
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
  record_login_shell "$current"
  run $SUDO usermod --shell "$wanted" "$user"
  ok "Login shell set to %s" "$wanted"
}

# ──[ Entry Points ]────────────────────────────────────────────────────────────
os_packages() {
  install_packages || return 1
  if [[ "$DISTRO" == "debian" ]]; then link_debian_names || return 1; fi
  if wants workstation any; then install_downloads || return 1; fi
}

os_system() {
  if [[ "$TIER" != "minimal" ]]; then install_lpu; fi
  set_login_shell
}
