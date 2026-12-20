# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - Zsh, Linux                                         │
# │ Only what bash cannot share. Portable Linux bits live in     │
# │ .config/shell/os.d/linux, sourced by .zshrc first.           │
# └──────────────────────────────────────────────────────────────┘

# ──[ Prompt ]──────────────────────────────────────────────────────────────────
# Last, so starship sees STARSHIP_CONFIG from the shared module. Where starship
# is not packaged, or under TERM=dumb where starship only prints an error, the
# same layout and palette built from zsh's own parts.
if (($+commands[starship])) && [[ "$TERM" != dumb ]]; then
  eval "$(starship init zsh)"
else
  autoload -Uz vcs_info add-zsh-hook
  add-zsh-hook precmd vcs_info
  zstyle ':vcs_info:*' enable git
  zstyle ':vcs_info:git:*' formats ' %%B%F{#A89BD4}%b%f%%b'
  zstyle ':vcs_info:git:*' actionformats ' %%B%F{#A89BD4}%b%f%%b %F{#E67E80}%a%f'
  setopt PROMPT_SUBST

  _struct='%F{#4C566A}' _user='%F{#81A1C1}'
  [[ "$USERNAME" == "sysadmin" ]] && _user='%F{#E67E80}'
  PROMPT="${_struct}┌─[%B${_user}%n%b${_struct}@%B%F{#DBBC7F}%m%b${_struct}][%B%F{#85C0B1}%(5~|%4~|%~)%b${_struct}]%f"
  PROMPT+='${vcs_info_msg_0_}'$'\n'
  PROMPT+="${_struct}└─▪%(?.%F{#79be9a}.%F{#E67E80})❯%f "
  unset _struct _user
fi
