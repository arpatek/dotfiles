# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - .bashrc stub                                       │
# └──────────────────────────────────────────────────────────────┘
# Bash has no ZDOTDIR, so this path cannot be moved. The real config lives at
# ~/.config/bash/bashrc, where the installer links it whatever
# $XDG_CONFIG_HOME says; this exists only to reach it.
_rc="$HOME/.config/bash/bashrc"
[ -r "$_rc" ] && . "$_rc"
unset _rc
