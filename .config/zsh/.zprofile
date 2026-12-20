# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - Zsh Profile                                        │
# │ Login shells. Builds PATH after macOS path_helper runs.      │
# └──────────────────────────────────────────────────────────────┘

# ──[ PATH Uniqueness Guard ]───────────────────────────────────────────────────
# -U collapses duplicate path entries: later prepends replace, never stack. Set
# here rather than in .zshenv, which nested shells such as tmux panes skip.
typeset -U path fpath

# ──[ Homebrew (macOS) ]────────────────────────────────────────────────────────
# Must run before the PATH block. Apple Silicon uses /opt/homebrew; Intel /usr/local.
if [[ "$OSTYPE" == darwin* ]]; then
  # Once per session: a nested shell inherits everything shellenv exports, and
  # running it again would add Homebrew's info dir to INFOPATH once per level.
  if [[ -z "$HOMEBREW_PREFIX" ]]; then
    if [[ -x /opt/homebrew/bin/brew ]]; then
      eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -x /usr/local/bin/brew ]]; then
      eval "$(/usr/local/bin/brew shellenv)"
    fi
  fi
  # A nested login shell skips shellenv, and path_helper in /etc/zprofile has
  # put Homebrew back behind /usr/local/bin, from /etc/paths.d/homebrew. With
  # typeset -U this moves it to the front. site-functions is added again for a
  # zsh started from bash, whose shellenv sets no fpath.
  if [[ -n "$HOMEBREW_PREFIX" ]]; then
    path=("$HOMEBREW_PREFIX/bin" "$HOMEBREW_PREFIX/sbin" $path)
    fpath=("$HOMEBREW_PREFIX/share/zsh/site-functions" $fpath)
  fi
fi

# ──[ PATH ]────────────────────────────────────────────────────────────────────
# Prepend low-to-high priority; typeset -U (above) keeps entries deduped. Each
# is dir-guarded, so tools absent on a given host are skipped cleanly.
#
# /usr/local/bin is appended: it is already on PATH everywhere, and prepending
# it would put it ahead of Homebrew's bin on Apple Silicon. typeset -U keeps an
# existing entry where it is.
[ -d "/usr/local/bin" ]    && path=($path "/usr/local/bin")
[ -d "$HOME/bin" ]         && path=("$HOME/bin" $path)
[ -d "$HOME/.local/bin" ]  && path=("$HOME/.local/bin" $path)
[ -d "$CARGO_HOME/bin" ]   && path=("$CARGO_HOME/bin" $path)
[ -d "/usr/local/go/bin" ] && path=("/usr/local/go/bin" $path)
[ -d "$HOME/go/bin" ]      && path=("$HOME/go/bin" $path)
export PATH
