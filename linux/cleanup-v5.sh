#!/usr/bin/env bash
# =============================================================================
# Script Name: cleanup-v5.sh
# Description: Removes the tools that version 5 of install.sh downloaded outside
#              the package manager. Lists them by default, removes with --apply.
# Author: Juan Garcia (arpatek)
# Created: 2026-12-17
# Version: 1.2
# =============================================================================
#
# Run it once on a host that had version 5. Nothing updates these copies, and the
# ones in /usr/local/bin hide the packaged versions that install.sh now uses.
#
# Kept: every package, shell history, the zsh plugin clones, which .zshrc
# still loads where they exist, and what version 7 put in the same places: the
# pinned tmux theme and a clone of nvim-arpa.

if ((BASH_VERSINFO[0] < 4)); then
  printf "cleanup-v5.sh requires bash 4 or higher (detected: %s)\n" "$BASH_VERSION" >&2
  exit 1
fi

set -Eeo pipefail

# ──[ Paths ]───────────────────────────────────────────────────────────────────
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

SYSTEM_PATHS=(
  /usr/local/go
  /opt/nvim
  /usr/local/bin/{nvim,fzf,eza,zoxide,starship,lazygit,yazi,ya,tree-sitter,fastfetch,ipkg}
)
USER_PATHS=(
  "$HOME/.local/share/pyenv"
  "$HOME/.local/share/fonts/JetBrainsMono"
  "$HOME/.local/share/nvim"
  "$HOME/.local/state/nvim"
  "$HOME/.cache/nvim"
)
ZSH_PLUGINS="$HOME/.config/zsh/plugins"
TMUX_PLUGINS="$HOME/.config/tmux/plugins"
# Moved to the backup directory instead, since it may hold your own edits.
NVIM_CONFIG="$HOME/.config/nvim"

# ──[ Shared Utilities ]────────────────────────────────────────────────────────
# shellcheck source=/dev/null
source "$DOTFILES_DIR/lib.sh"

BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d_%H%M%S)_$$"

# ──[ Error Trap ]──────────────────────────────────────────────────────────────
trap 'printf "\n%s Cleanup failed at %s line %s\n" "$(FAILED)" "${BASH_SOURCE[0]}" "$LINENO" >&2' ERR

# ──[ Argument Parsing ]────────────────────────────────────────────────────────
APPLY=false

usage() {
  printf "Usage: cleanup-v5.sh [OPTIONS]\n"
  printf "Options:\n"
  printf "  --apply      Remove what is listed, after one confirmation\n"
  printf "  -h, --help   Show this help message\n"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) APPLY=true ;;
    -h | --help) usage; exit 0 ;;
    *) printf "Unknown option: %s\n" "$1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

if [[ "$(uname -s)" != "Linux" ]] || ((EUID == 0)); then
  printf "%s Run this on Linux, as the user who ran install.sh\n" "$(FAILED)" >&2
  exit 1
fi

# ──[ Helpers ]─────────────────────────────────────────────────────────────────
present() {
  local path
  for path in "$@"; do
    if [[ -e "$path" || -L "$path" ]]; then printf "%s\n" "$path"; fi
  done
}

# Version 7 clones its tmux theme into version 5's plugin folder, at a pinned
# commit. With that clone there, only the rest of the folder is version 5's.
tmux_plugin_leftovers() {
  local entry
  if [[ "$(git -C "$TMUX_PLUGINS/tokyo-night-tmux" rev-parse HEAD 2>/dev/null || true)" != "$TMUX_THEME_COMMIT" ]]; then
    present "$TMUX_PLUGINS"
    return 0
  fi
  for entry in "$TMUX_PLUGINS"/* "$TMUX_PLUGINS"/.[!.]*; do
    if [[ "$entry" != "$TMUX_PLUGINS/tokyo-night-tmux" ]]; then present "$entry"; fi
  done
}

# Nothing updates version 5's clones, and .zshrc looks there before the distro's
# packages, so they win while they exist. RHEL has no such packages: there the
# clones are the only copy and stay.
zsh_plugins_packaged() {
  [[ -d /usr/share/zsh-autosuggestions && -d /usr/share/zsh-syntax-highlighting ]]
}

zsh_plugin_leftovers() {
  if zsh_plugins_packaged; then present "$ZSH_PLUGINS"; fi
}

# A clone of nvim-arpa is what version 7 installs there as well.
nvim_config_leftover() {
  if [[ "$(git -C "$NVIM_CONFIG" remote get-url origin 2>/dev/null || true)" == *nvim-arpa* ]]; then
    return 0
  fi
  present "$NVIM_CONFIG"
}

# ──[ Main ]────────────────────────────────────────────────────────────────────
mapfile -t system_found < <(present "${SYSTEM_PATHS[@]}")
mapfile -t user_found < <(present "${USER_PATHS[@]}"; zsh_plugin_leftovers; tmux_plugin_leftovers)
mapfile -t config_found < <(nvim_config_leftover)
all_found=("${system_found[@]}" "${user_found[@]}" "${config_found[@]}")

if [[ -d "$ZSH_PLUGINS" ]] && ! zsh_plugins_packaged; then
  printf "%s Keeping %s: no packaged zsh plugins are installed to replace it\n" "$(PLUS)" "$ZSH_PLUGINS"
fi

if ((${#all_found[@]} == 0)); then
  printf "%s Nothing left over from version 5\n" "$(COMPLETE)"
  exit 0
fi

printf "%s Left over from version 5:\n" "$(BANNER)"
du -shc "${all_found[@]}"
if ((${#config_found[@]} > 0)); then
  printf "%s %s will be moved to the backup directory, not deleted\n" "$(PLUS)" "$NVIM_CONFIG"
fi

if ! $APPLY; then
  printf "%s Nothing was changed. Run again with --apply to remove these.\n" "$(PLUS)"
  exit 0
fi
if ! confirm "Remove everything listed above?"; then
  printf "%s Nothing was changed\n" "$(PLUS)"
  exit 0
fi

if ((${#config_found[@]} > 0)); then
  mkdir -p "$BACKUP_DIR/.config"
  mv "$NVIM_CONFIG" "$BACKUP_DIR/.config/nvim"
  printf "%s Moved %s to %s\n" "$(COMPLETE)" "$NVIM_CONFIG" "$BACKUP_DIR/.config/nvim"
fi
if ((${#user_found[@]} > 0)); then rm -rf "${user_found[@]}"; fi
if ((${#system_found[@]} > 0)); then
  check_sudo || exit 1
  $SUDO rm -rf "${system_found[@]}"
fi
printf "%s Removed\n" "$(COMPLETE)"

# starship's init writes its own full path into the prompt, so the shell this
# ran from keeps calling the removed binary and prints no prompt at all.
if [[ " ${system_found[*]} " == *" /usr/local/bin/starship "* ]]; then
  printf "%s This shell still calls the removed starship for its prompt. Start a new one: exec %s -l\n" \
    "$(LAMBDA)" "${SHELL##*/}"
fi

# dnf recorded ripgrep as neovim's dependency, so removing neovim takes it too
# unless it is marked first.
if command -v rpm >/dev/null 2>&1 && rpm -q neovim >/dev/null 2>&1; then
  printf "%s The neovim package is still installed. To remove it and keep ripgrep:\n" "$(PLUS)"
  printf "    sudo dnf mark install ripgrep && sudo dnf remove neovim\n"
fi
