# dotfiles

[![built by arpatek](.assets/badge.svg)](https://arpatek.dev)

Personal dotfiles for zsh, bash, tmux, Vim, Git and SSH on RHEL 10, Debian 13 and macOS.
Configs are symlinked from this repo, and the installer detects the OS to decide what it can
install.

---

## Installation

```bash
git clone https://codeberg.org/arpatek/dotfiles.git ~/git/dotfiles
cd ~/git/dotfiles
./install.sh --dry-run    # show what would change
./install.sh              # server tier, zsh
```

Run it as your own user. It asks for `sudo` only when there is something to install. A second
run changes nothing.

### Tiers

Each tier includes the one before it. Pick one:

| Tier | Installs |
|---|---|
| `minimal` | zsh, Vim, tmux, Git, curl and their configs |
| `server` (default) | adds fzf, bat, ripgrep, fd, jq, rsync, btop, ncdu, eza, zoxide, starship, zsh plugins, `lpu` |
| `workstation` | not built yet |

| Option | Effect |
|---|---|
| `--bash` | bash becomes the login shell, and zsh is skipped |
| `--dry-run` | prints every command instead of running it |

Switching tier or shell is another run. Links the new choice does not use are removed, and
packages stay.

### What each distro supports

Anything other than RHEL 10 or Debian 13 is refused before the first change.

| | RHEL 10 | Debian 13 |
|---|---|---|
| `minimal` | Red Hat repos only | all packaged |
| `server` | EPEL, enabled when needed | all packaged |
| eza, zoxide, starship, zsh plugins | not packaged, skipped | packaged |

Nothing is downloaded from outside the package repos. Every config checks for a tool before
using it, so a skipped one costs a feature and not an error: without starship, for example,
both shells draw the same prompt themselves.

### macOS

`install.sh` hands over to `macos/install.sh`, which installs Homebrew, the `Brewfile`, the zsh
and tmux plugins and [nvim-arpa](https://codeberg.org/arpatek/nvim-arpa). The tiers do not
apply there.

### root

```bash
sudo ./root-setup.sh
```

Copies the bash and Vim config for root instead of linking it. A link into a user's clone would
let anything running as that user edit what root executes. Run it again after changing the
shell config.

### Uninstall

```bash
./uninstall.sh
```

Asks first, then resets the login shell to bash, removes the links and puts back the files they
replaced. Packages and shell history stay.

### Upgrading a host from version 5

Version 5 downloaded tools into `/usr/local` and `/opt`, where nothing updates them and where
they hide the packaged versions.

```bash
./install.sh
./linux/cleanup-v5.sh            # list what is left over
./linux/cleanup-v5.sh --apply    # remove it, after one confirmation
```

Do not run version 5's own `uninstall.sh`. It deletes shell history and can overwrite files in
the clone.

---

## Layout

| Path | Description |
|---|---|
| `install.sh`, `uninstall.sh` | Entry points for every OS |
| `linux/packages.conf` | What each tier installs, with the package name per distro |
| `linux/links.conf` | What each tier links |
| `linux/cleanup-v5.sh` | One-time cleanup after version 5 |
| `macos/`, `os/darwin.sh`, `Brewfile` | macOS installer |
| `lib.sh` | Shared by every script: output, `sudo`, distro detection |
| `root-setup.sh` | Config for root, as copies |
| `lpu`, `mpu` | Package updaters for Linux and macOS |
| `ipkg-linux`, `ipkg-macos` | Package browser. On Linux it belongs to the workstation tier |
| `.config/shell/` | Environment and aliases shared by zsh and bash |
| `.config/zsh/`, `.zshenv` | zsh |
| `.config/bash/`, `.bashrc`, `.bash_profile` | bash. The two files in `~` only load the real ones |
| `.config/tmux/`, `.config/vim/`, `.config/git/`, `.ssh/` | One tool each |
| `.config/starship*.toml` | Prompt, with a variant for `sysadmin` |
| `.config/{ghostty,zed,vscodium,nvim,lazygit,fastfetch}/`, `.config/curlrc`, `.aerospace.toml` | Workstation configs, linked on macOS |

To add a tool, add a row to `linux/packages.conf`. Use `-` for a distro that does not package
it, and `epel:` for a RHEL package from EPEL.

---

## Shells

### Load order

```
zsh    .zshenv     first zsh only    ZDOTDIR and exported variables
       .zprofile   every shell*      PATH
       .zshrc      interactive       completion, plugins, keys, then os.d/ and the prompt

bash   .bash_profile   login         exported variables and PATH, then .bashrc
       .bashrc         interactive   completion, keys, then the prompt

both   .config/shell/env        editor, umask, pager, man
       .config/shell/aliases    aliases
       .config/shell/os.d/      per-OS aliases
```

\* `.zshrc` loads `.zprofile` itself when the shell is not a login shell.

### Prompts

| User | Prompt |
|---|---|
| root | red, ends in `#`, never runs starship |
| `sysadmin` | red username |
| anyone else | blue username |

### Keys

| Key | Action |
|---|---|
| Up / Down | Search history for what is already typed |
| `Ctrl-R` / `Ctrl-T` / `Alt-C` | fzf: history, files, directories |
| `Esc Esc` | Switch between emacs and vi editing |

### Aliases

| Alias | Command |
|---|---|
| `ls` / `l` / `ll` / `lll` | eza, or plain `ls` where it is missing |
| `gs` / `ga` / `gc` / `gp` / `gl` / `gd` / `gco` | Git shortcuts |
| `ports` | `ss -tulpn` on Linux, `lsof` on macOS |
| `reload` | Restart the current shell |
| `ssh` | Sets `TERM=xterm-256color`, since servers do not know Ghostty's |

---

## tmux

| Key | Action |
|---|---|
| `C-a` | Prefix, replacing `C-b` |
| `Prefix \|` / `Prefix -` | Split |
| `Prefix h/j/k/l` | Move between panes. Capitals resize |
| `Prefix b` | Last window |
| `Prefix r` | Reload config |
| `v` / `y` in copy mode | Select / copy |

macOS uses [tokyo-night-tmux](https://github.com/janoamaral/tokyo-night-tmux) for the status
bar. Servers get a plain bar in the same colors.

---

## `lpu`

Updates, upgrades and cleans up with `nala`, `apt`, `dnf` or `apk`.

```
Usage: lpu [OPTIONS]
  -h, --help      Show this help message
  -V, --version   Show version
  -n, --dry-run   Print commands without executing them
```

It is installed as a copy owned by root in `/usr/local/lib/dotfiles`. Run `install.sh` again
after changing it.

---

## SSH keys

`~/.ssh/config` is copied, not linked, because
[portal-22](https://codeberg.org/arpatek/portal-22) writes to it. Keys are not in this repo:

```bash
portal-22 -g                   # this machine's key, {hostname}.key
portal-22 -t git -p codeberg   # git.codeberg.key
portal-22 -H netrunner         # one host's key
```

Hosts go in `~/.ssh/config.local`. A host without an entry there is offered only
`{hostname}.key`.

---

## Gotchas

**New files are private.** `umask 027` means other users cannot read what you create. `sudo`
keeps it, so `sudo tee /etc/example.conf` can write a file its service cannot read. Set the mode
with `sudo install -m 644`, or work in `sudo -i`, which uses the normal 022 once `root-setup.sh`
has run.

**A broken repo is not "unsupported".** Support is written down in `linux/packages.conf`. If
`dnf` or `apt` fails, the installer stops and says so. The configs are already linked by then,
so fix the repo and run it again.

**macOS PATH order.** `/etc/zprofile` runs `path_helper`, which reorders PATH at login. PATH is
built in `.zprofile` because that runs afterwards. Moving it to `.zshenv` would put `/usr/bin`
first.
