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
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
  # brew shellenv leaves PATH alone when Homebrew is already on it, and
  # /etc/paths.d/homebrew puts it there, behind /usr/local/bin. With typeset -U
  # this moves it to the front.
  [[ -n "$HOMEBREW_PREFIX" ]] && path=("$HOMEBREW_PREFIX/bin" "$HOMEBREW_PREFIX/sbin" $path)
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
