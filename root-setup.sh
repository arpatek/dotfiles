#!/usr/bin/env bash
# =============================================================================
# Script Name: root-setup.sh
# Description: Installs the shell and editor config for root on Linux, as
#              copies rather than symlinks. Run with sudo from a user's clone.
# Author: Juan Garcia (arpatek)
# Created: 2026-10-01
# Version: 1.2
# =============================================================================
#
# Why a separate script, and why copies.
#
# install.sh configures whoever runs it, out of a clone in that user's home.
# Pointing root's config at such a clone would be a privilege escalation: any
# process running as that user could append a line to root's .bashrc and own
# root on the next `sudo -i`. Copies cannot be edited by a non-root user, and a
# static root config is the right behavior anyway — root's shell should not
# change because somebody pulled a repo.
#
# The cost is that copies do not track the repo. After changing the shell
# config, re-run this. It is idempotent.
#
# Usage:
#   sudo ./root-setup.sh
#
# Removal (~root is root's home, usually /root):
#   sudo rm -rf ~root/.bashrc ~root/.bash_profile ~root/.config/bash \
#               ~root/.config/shell ~root/.vim/vimrc ~root/.virc ~root/.zshrc

# ──[ Bash Version Check ]──────────────────────────────────────────────────────
if ((BASH_VERSINFO[0] < 4)); then
  printf "root-setup.sh requires bash 4 or higher (detected: %s)\n" "$BASH_VERSION" >&2
  exit 1
fi

# -E so the ERR trap also fires for failures inside functions.
set -Eeo pipefail

# ──[ Paths ]───────────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$DOTFILES_DIR/lib.sh"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\n%s root setup failed at %s line %s. Aborting.\n" "$(FAILED)" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR

# ──[ Argument Parsing ]────────────────────────────────────────────────────────
usage() {
  printf "Usage: sudo ./root-setup.sh [OPTIONS]\n"
  printf "Copies the bash and vim config into root's home.\n"
  printf "Options:\n"
  printf "  -h, --help      Show this help message\n"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    *) printf "Unknown option: %s\n" "$1" >&2; usage >&2; exit 1 ;;
  esac
  # shellcheck disable=SC2317  # every option exits for now
  shift
done

# ──[ Preconditions ]───────────────────────────────────────────────────────────
if [[ "$(uname -s)" == "Darwin" ]]; then
  printf "%s Linux only: macOS root runs /bin/sh, which reads none of this, and sudo -s keeps your HOME and your own config\n" "$(FAILED)" >&2
  exit 1
fi
if ((EUID != 0)); then
  printf "%s Must run as root: sudo %s\n" "$(FAILED)" "$0" >&2
  exit 1
fi

# Read root's home from passwd rather than assuming /root — it is usually /root
# but need not be. awk over /etc/passwd, not getent: on musl that lives in
# musl-utils and may be absent.
ROOT_HOME="$(awk -F: '$1 == "root" { print $6 }' /etc/passwd)"
if [[ -z "$ROOT_HOME" || ! -d "$ROOT_HOME" ]]; then
  printf "%s Could not resolve root's home directory\n" "$(FAILED)" >&2
  exit 1
fi

BACKUP_DIR="$ROOT_HOME/.local/share/dotfiles_backup/$(date +%Y%m%d_%H%M%S)"

# ──[ Copy With Backup ]────────────────────────────────────────────────────────
# Skips when the destination is already identical, so a re-run is quiet. Backs
# up anything it is about to replace, including the distro's own .bashrc.
copy() {
  local src="$1" dst="$2"

  if [[ ! -r "$src" ]]; then
    printf "%s Missing source, skipping: %s\n" "$(PLUS)" "${src#"$DOTFILES_DIR"/}"
    return
  fi

  # A link is replaced even when it reads the same: root's config must not
  # follow a file someone else can edit.
  if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst"; then
    printf "%s Already current: %s\n" "$(COMPLETE)" "${dst#"$ROOT_HOME"/}"
    return
  fi

  if [[ -e "$dst" || -L "$dst" ]]; then
    mkdir -p "$BACKUP_DIR"
    mv "$dst" "$BACKUP_DIR/$(basename "$dst")"
    printf "%s Backed up %s\n" "$(PLUS)" "${dst#"$ROOT_HOME"/}"
  fi

  # mkdir + cp + chmod rather than `install -D`: -D creates leading directories
  # on GNU but takes a destdir argument on BSD, so the GNU form misparses on
  # macOS. The result is also checked — an unchecked install that fails still
  # prints a success line, which is worse than the failure.
  mkdir -p "$(dirname "$dst")"
  if ! cp "$src" "$dst"; then
    printf "%s Failed to install %s\n" "$(FAILED)" "${dst#"$ROOT_HOME"/}" >&2
    return 1
  fi
  chmod 0644 "$dst"
  printf "%s Installed %s\n" "$(COMPLETE)" "${dst#"$ROOT_HOME"/}"
}

# ──[ Install ]─────────────────────────────────────────────────────────────────
printf "%s Installing root config into %s\n" "$(BANNER)" "$ROOT_HOME"

# bash. The stubs cannot move — bash has no ZDOTDIR — so they are what reaches
# the XDG location below.
copy "$DOTFILES_DIR/.bashrc" "$ROOT_HOME/.bashrc"
copy "$DOTFILES_DIR/.bash_profile" "$ROOT_HOME/.bash_profile"
copy "$DOTFILES_DIR/.config/bash/bashrc" "$ROOT_HOME/.config/bash/bashrc"
copy "$DOTFILES_DIR/.config/bash/bash_profile" "$ROOT_HOME/.config/bash/bash_profile"
copy "$DOTFILES_DIR/.config/bash/bash_aliases" "$ROOT_HOME/.config/bash/bash_aliases"

# Shared with zsh in a user's config. root's zsh reads only its .zshrc below.
copy "$DOTFILES_DIR/.config/shell/env" "$ROOT_HOME/.config/shell/env"
copy "$DOTFILES_DIR/.config/shell/aliases" "$ROOT_HOME/.config/shell/aliases"
copy "$DOTFILES_DIR/.config/shell/os.d/linux" "$ROOT_HOME/.config/shell/os.d/linux"

# vim's config. .config/shell/env makes nvim root's EDITOR wherever nvim is
# installed, as on a Fedora workstation, and nvim does not read this file; vim
# and vi are what servers and rescue shells have. On RHEL and Fedora `vi` is
# vim-minimal, which reads ~/.virc instead.
copy "$DOTFILES_DIR/.config/vim/vimrc" "$ROOT_HOME/.vim/vimrc"
copy "$DOTFILES_DIR/.config/vim/vimrc" "$ROOT_HOME/.virc"

# `sudo -s` from a zsh user starts zsh as root with HOME set to root's, where
# it finds no config: no red prompt, and the user's umask 027. This gives it
# both, and the same prompt shape as bashrc's root prompt.
if command -v zsh >/dev/null 2>&1; then
  root_zshrc="$(mktemp)"
  trap 'rm -f "$root_zshrc"' EXIT
  cat >"$root_zshrc" <<'ZSHRC'
# root's zsh, for `sudo -s` from a zsh user. A copy made by root-setup.sh in
# the dotfiles repo; change it there.
umask 022
PROMPT=$'%F{#4C566A}┌─[%B%F{#E67E80}%n%b%F{#4C566A}@%B%F{#E67E80}%m%b%F{#4C566A}][%B%F{#85C0B1}%~%b%F{#4C566A}]\n└─▪%F{#E67E80}%#%f '
ZSHRC
  copy "$root_zshrc" "$ROOT_HOME/.zshrc"
fi

# ──[ Deliberately Absent ]─────────────────────────────────────────────────────
# No zsh config past the prompt and umask, no plugins, no starship config, no
# fonts, no packages, and no chsh. root's prompt is the plain red PS1 in
# bashrc's EUID branch, which evaluates no third-party tooling — starship, fzf
# and zoxide would each run as root on every prompt. root's login shell stays
# the system default so a rescue boot lands somewhere that exists.

printf "\n%s root config installed\n" "$(COMPLETE)"
if [[ -d "$BACKUP_DIR" ]]; then
  printf "%s Replaced files are in %s\n" "$(PLUS)" "$BACKUP_DIR"
fi
printf "%s Re-run after changing the shell config — these are copies, not links\n" "$(PLUS)"
