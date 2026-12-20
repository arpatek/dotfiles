# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - Zsh Environment                                    │
# │ Read by every shell — keep it cheap, no slow evals.          │
# └──────────────────────────────────────────────────────────────┘

# ──[ zsh Config Home ]─────────────────────────────────────────────────────────
# Exported, so a zsh started from this one looks for $ZDOTDIR/.zshenv and never
# reads this file. Only exports belong here: those are inherited, options and
# typeset flags are not.
export ZDOTDIR="$HOME/.config/zsh"

# ──[ Tool Roots ]──────────────────────────────────────────────────────────────
# Pure string exports: cheap, script-safe, and unaffected by macOS path_helper
# (they carry no PATH ordering). Actual PATH additions live in .zprofile.
export CARGO_HOME="$HOME/.local/share/cargo"
export RUSTUP_HOME="$HOME/.local/share/rustup"
export KUBECONFIG="$HOME/.config/kube/config"
export KUBECACHEDIR="$HOME/.cache/kube"
export NPM_CONFIG_USERCONFIG="$HOME/.config/npm/npmrc"
export NPM_CONFIG_CACHE="$HOME/.cache/npm"

# ──[ Remote Commands ]─────────────────────────────────────────────────────────
# The one PATH entry set here. `ssh host cmd` runs a zsh that reads only this
# file, and ~/.local/bin holds Debian's bat and fd links and the pinned
# downloads. Login shells prepend it again in .zprofile, after path_helper, so
# their order is unchanged.
[[ -d "$HOME/.local/bin" && ":$PATH:" != *":$HOME/.local/bin:"* ]] &&
  export PATH="$HOME/.local/bin:$PATH"
