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
export PYENV_ROOT="$HOME/.local/share/pyenv"
export CARGO_HOME="$HOME/.local/share/cargo"
export RUSTUP_HOME="$HOME/.local/share/rustup"
export KUBECONFIG="$HOME/.config/kube/config"
export KUBECACHEDIR="$HOME/.cache/kube"
export NPM_CONFIG_USERCONFIG="$HOME/.config/npm/npmrc"
export NPM_CONFIG_CACHE="$HOME/.cache/npm"
