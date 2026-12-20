# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - Zsh, macOS                                         │
# │ Only what bash cannot share. Portable macOS bits live in     │
# │ .config/shell/os.d/darwin, sourced by .zshrc first.          │
# └──────────────────────────────────────────────────────────────┘

# Last, so it sees anything the shared module exported. Without starship, or
# under TERM=dumb where starship only prints an error, /etc/zshrc's plain
# prompt stays.
if (($+commands[starship])) && [[ "$TERM" != dumb ]]; then
  eval "$(starship init zsh)"
fi
