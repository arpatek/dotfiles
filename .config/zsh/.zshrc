# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - Zsh Configuration                                  │
# │ Modern, minimal Zsh — no framework, no plugin manager.       │
# └──────────────────────────────────────────────────────────────┘

# ──[ Shared Env Bridge ]───────────────────────────────────────────────────────
# Linux terminal emulators spawn non-login shells, which skip .zprofile. Pull it
# in so PATH and tool roots exist here too. On macOS (login shells) this no-ops;
# typeset -U keeps PATH duplicate-free either way.
[[ -o login ]] || source "$ZDOTDIR/.zprofile"

# ──[ Plugins ]─────────────────────────────────────────────────────────────────
# Clones in ~/.config/zsh/plugins/ win over Homebrew (macOS), which wins over
# distro packages (Debian, Fedora). Every plugin is optional: RHEL has none.
#
# Sets REPLY to the plugin's file and leaves the sourcing to the caller. Sourced
# inside a function, a plugin's plain `typeset` would create locals.
#
# Homebrew is searched through its opt link into the keg, not through share.
# Homebrew makes every share/zsh* a real directory inside share, which is
# group-writable, and compinit calls any fpath entry under a group-writable
# parent insecure. zsh-completions goes on fpath, and fast-syntax-highlighting
# adds its own directory, so both must come from the keg.
_find_plugin() {
  local dir
  for dir in "$ZDOTDIR/plugins/$1" \
    ${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/opt/$1/share/$1} "/usr/share/$1"; do
    REPLY="$dir/$2"
    [[ -r "$REPLY" ]] && return 0
  done
  return 1
}

# zsh-completions must be added to fpath before compinit runs. A clone keeps
# them in src/, Homebrew at the top of its directory. :a drops the trailing /.
# without resolving the opt link, so the path survives a brew upgrade.
if _find_plugin zsh-completions src || _find_plugin zsh-completions .; then
  fpath=("${REPLY:a}" $fpath)
fi
_find_plugin zsh-autosuggestions zsh-autosuggestions.zsh && source "$REPLY"

# ──[ Completion System ]───────────────────────────────────────────────────────
ZSH_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
[[ -d "$ZSH_CACHE" ]] || mkdir -p "$ZSH_CACHE"
autoload -Uz compinit
# Rebuild the completion dump only if older than 24h; otherwise load from cache
# with -C, which skips the security check and full scan.
#
# The glob runs in an array assignment because [[ ]] does not expand globs
# without EXTENDED_GLOB, which made this test always true. The touch matters
# too: compinit leaves a dump that is still valid alone, so its age would never
# reset.
#
# L+0 makes an empty dump stale: -C sources the dump unchecked, so an empty one
# would mean no completion at all for a day. Touching only after compinit
# succeeds keeps an aborted compinit from leaving one behind.
_fresh_dump=("$ZSH_CACHE/.zcompdump"(N.mh-24L+0))
if ((${#_fresh_dump})); then
    compinit -C -d "$ZSH_CACHE/.zcompdump"
else
    compinit -d "$ZSH_CACHE/.zcompdump" && touch "$ZSH_CACHE/.zcompdump"
fi
unset _fresh_dump
zmodload zsh/complist

zstyle ':completion:*' menu select
zstyle ':completion:*' verbose yes
zstyle ':completion:*:descriptions' format '%F{blue}-- %d --%f'
zstyle ':completion:*' matcher-list 'm:{[:lower:][:upper:]}={[:upper:][:lower:]}'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' rehash true

# ──[ Autosuggestions ]─────────────────────────────────────────────────────────
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
# No suggestion once the typed line passes 20 characters. Without a cap, pasting
# a long command makes autosuggestions search history for the whole paste.
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20

# ──[ Keymap ]──────────────────────────────────────────────────────────────────
# zsh links viins to main at startup when VISUAL or EDITOR contains the string
# "vi" — a naive substring match, so 'nvim' triggers it. That leaves ^A on
# self-insert, printing a literal ^A instead of jumping to column 0. Force the
# choice instead of inheriting it (zshzle(1) recommends exactly this).
#
# Must stay above every bindkey call below: bindings made before this line land
# in viins and then disappear when main flips to emacs.
bindkey -e

# ──[ History Substring Search ]────────────────────────────────────────────────
# Type any part of a previous command, then Up/Down to cycle matches. Complements
# the inline autosuggestion. Its README asks for syntax highlighting first, but
# this order works too: the highlighter loaded below replaces the stand-in
# _zsh_highlight the plugin defines, and the match is still highlighted.
# Without the plugin, zsh's own widgets match on the start of the line instead.
if _find_plugin zsh-history-substring-search zsh-history-substring-search.zsh; then
  source "$REPLY"
  _up=history-substring-search-up _down=history-substring-search-down
else
  _up=up-line-or-beginning-search _down=down-line-or-beginning-search
  autoload -Uz $_up $_down
  zle -N $_up
  zle -N $_down
fi
# Both arrow encodings: Debian's /etc/zsh/zshrc switches the terminal to
# application mode, where the arrows send ^[O instead of ^[[.
for _map in emacs viins; do
  bindkey -M $_map '^[[A' $_up   '^[OA' $_up
  bindkey -M $_map '^[[B' $_down '^[OB' $_down
done
unset _up _down _map

# ──[ Home, End, Delete ]───────────────────────────────────────────────────────
# RHEL and Fedora bind none of these, and macOS binds only the keypad-mode codes
# its terminfo lists, while zsh leaves the terminal in normal mode. So each key
# gets every encoding: normal mode (^[[H), keypad mode (^[OH), and tmux (^[[1~).
for _map in emacs viins; do
  bindkey -M $_map '^[[H' beginning-of-line '^[OH' beginning-of-line \
    '^[[1~' beginning-of-line
  bindkey -M $_map '^[[F' end-of-line '^[OF' end-of-line '^[[4~' end-of-line
  bindkey -M $_map '^[[3~' delete-char
done
unset _map

# ──[ Vi Mode Toggle ]──────────────────────────────────────────────────────────
# Emacs mode by default. Double Esc enters vi command mode; double Esc again
# returns to emacs. Single Esc inside vi insert still goes to vi command (normal
# vi behavior). Starship's vimcmd_symbol updates on each toggle.
#
# bindkey only relinks main for the next line. zle -K switches the line being
# edited, in both directions.
_toggle_vi_mode() {
  if [[ "$KEYMAP" == vicmd ]] || [[ "$KEYMAP" == viins ]]; then
    bindkey -e
    zle -K emacs
  else
    bindkey -v
    zle -K vicmd
  fi
  zle reset-prompt
}
zle -N _toggle_vi_mode
bindkey          '\e\e' _toggle_vi_mode
bindkey -M vicmd '\e\e' _toggle_vi_mode
bindkey -M viins '\e\e' _toggle_vi_mode

# 50ms — short enough to feel instant, long enough to catch the second Esc.
KEYTIMEOUT=5

# ──[ Syntax Highlighting ]─────────────────────────────────────────────────────
# Loads after the plugins above so it wraps their widgets. fzf's widgets,
# registered below, are not wrapped. Homebrew's formula adds a zsh- prefix that
# the clone's directory does not have.
if _find_plugin fast-syntax-highlighting fast-syntax-highlighting.plugin.zsh ||
  _find_plugin zsh-fast-syntax-highlighting fast-syntax-highlighting.plugin.zsh ||
  _find_plugin zsh-syntax-highlighting zsh-syntax-highlighting.zsh; then
  source "$REPLY"
fi
unfunction _find_plugin

# ──[ Fuzzy Finder (fzf) ]──────────────────────────────────────────────────────
# Ctrl+R history · Ctrl+T files · Alt+C cd. Border style is set per-OS in os.d/.
# Only on a terminal: fzf's script restores every option it saved, zle
# included, which zsh refuses without one, and its keys need one anyway.
(($+commands[fzf])) && [[ -t 0 ]] && eval "$(fzf --zsh)"

# ──[ Smart Directory Jump (zoxide) ]───────────────────────────────────────────
# z <query> jumps to the most-frecent match; zi is an fzf picker.
(($+commands[zoxide])) && eval "$(zoxide init zsh)"

# ──[ User Aliases ]────────────────────────────────────────────────────────────
# Shared with bash; see .config/shell/aliases. Sourced first so a zsh-specific
# alias of the same name wins.
#
# $HOME/.config, not $XDG_CONFIG_HOME, for the repo's own files here and below:
# the installer always links them there, and ZDOTDIR already points there.
[[ -f "$HOME/.config/shell/aliases" ]] && source "$HOME/.config/shell/aliases"
[[ -f "$ZDOTDIR/.zsh_aliases" ]] && source "$ZDOTDIR/.zsh_aliases"

# ──[ Shared Environment ]──────────────────────────────────────────────────────
# Editor, umask, pager, manpages and GPG_TTY, shared with bash. POSIX only, so both
# shells can read the same file. The MANPAGER reasoning lives there: bat does not
# understand groff's backspace overstrike, so col strips it first, and
# MANROFFOPT=-c forces the legacy format that col can actually strip.
[[ -r "$HOME/.config/shell/env" ]] && source "$HOME/.config/shell/env"

# ──[ History ]─────────────────────────────────────────────────────────────────
HISTFILE="$ZDOTDIR/.zsh_history"
HISTSIZE=50000
SAVEHIST=50000
setopt EXTENDED_HISTORY       # record : <timestamp>:<elapsed>;<cmd> per entry
setopt HIST_IGNORE_ALL_DUPS   # drop older duplicate anywhere before recording
setopt HIST_IGNORE_SPACE      # skip commands prefixed with a space
setopt SHARE_HISTORY          # share history across sessions in real time
setopt HIST_VERIFY            # expand !! in place before executing

# ──[ Shell Behavior ]──────────────────────────────────────────────────────────
setopt AUTO_CD    # type a directory name alone to cd into it
setopt NO_BEEP    # disable terminal bell on errors or no match

# ──[ Platform Module ]─────────────────────────────────────────────────────────
# OS-specific interactive bits — keybinds, fzf border, OS aliases, and the prompt.
# The prompt must be set last, so each module ends with it.
# The shared module carries the portable half and must run first: the zsh module
# ends with the prompt, and starship needs STARSHIP_CONFIG already exported.
_shell_os_d="$HOME/.config/shell/os.d"
case "$OSTYPE" in
  darwin*)
    [[ -r "$_shell_os_d/darwin" ]] && source "$_shell_os_d/darwin"
    source "$ZDOTDIR/os.d/darwin.zsh"
    ;;
  linux*)
    [[ -r "$_shell_os_d/linux" ]] && source "$_shell_os_d/linux"
    source "$ZDOTDIR/os.d/linux.zsh"
    ;;
esac
unset _shell_os_d
