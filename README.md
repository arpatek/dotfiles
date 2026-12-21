# dotfiles

[![built by arpatek](.assets/badge.svg)](https://arpatek.dev)

Personal dotfiles for zsh, bash, tmux, Vim, Git and SSH on RHEL 10, Debian 13, Fedora 44 or
newer, and macOS. Configs are symlinked from this repo, and the installer detects the OS to
decide what it can install.

---

## Installation

```bash
git clone https://codeberg.org/arpatek/dotfiles.git ~/git/dotfiles
cd ~/git/dotfiles
./install.sh --dry-run    # show what would change
./install.sh              # server tier on Linux, workstation on macOS, zsh
./install.sh workstation  # a tier by name, see Tiers
```

Run it as your own user. It asks for `sudo` only when there is something to install. A second
run changes nothing.

On a terminal at least 80 columns wide it opens with the arpatek wordmark and its tagline. Logs,
pipes and narrow panes get the plain output.

Anything in the way of a link, a file or a link that points somewhere else, is moved to
`~/.local/share/dotfiles_backup/` first. If a folder on the way to a link resolves into the
clone, as a `~/.config/zsh` that links to the repo's `.config/zsh` would, it stops before the
first change. Without a `~/.gitconfig` it creates an empty one, mode 600, so that
`git config --global` writes there and not through the link into the repo's
`.config/git/config`.

### Tiers

Each tier includes the one before it. Pick one:

| Tier | Installs |
|---|---|
| `minimal` | zsh, Vim, tmux, Git, curl and their configs |
| `server` (default) | adds fzf, bat, ripgrep, fd, jq, rsync, btop, ncdu, eza, zoxide, starship, zsh plugins, `lpu` |
| `workstation` | Fedora and macOS: adds Neovim, nvim-arpa and its language servers, linters and formatters, Ghostty, lazygit, JetBrains Mono Nerd Font, `ipkg` |

| Option | Effect |
|---|---|
| `--bash` | bash becomes the login shell, and zsh is skipped. Linux only |
| `--dry-run` | prints every command instead of running it |

Switching tier or shell is another run. Links into this repo that the new choice does not use
are removed, and the newest backup of each comes back. Only destinations named by a row of
`linux/links.conf` or `macos/links.conf` are touched, plus two that version 5 linked and no
table has now: `~/.config/nvim/init.vim` and `~/.config/VSCodium/User/settings.json`. A link
you made into the clone anywhere else stays. Packages stay.

### What each distro supports

Anything other than RHEL 10, Debian 13 or Fedora 44 and newer is refused before the first change,
and so are Rawhide and Fedora's betas. So is image-based Fedora, such as Silverblue, Kinoite and
the other Atomic desktops, CoreOS and IoT, where dnf cannot install packages. Fedora Asahi Remix
counts as Fedora.

| | RHEL 10 | Debian 13 | Fedora |
|---|---|---|---|
| `minimal` | Red Hat repos only | all packaged | all packaged |
| `server` | EPEL, enabled when needed | all packaged | all packaged but starship |
| eza, zoxide, starship, zsh plugins | not packaged, skipped | packaged | starship skipped |
| `workstation` | refused | refused | Fedora repos, Ghostty's COPR, npm, pinned downloads |

`minimal` and `server` download nothing from outside the package repos. Every config checks for
a tool before using it, so a skipped one costs a feature and not an error: without starship, for
example, both shells draw the same prompt themselves.

On Fedora, `workstation` installs four language servers from npm at exact versions into
`~/.local`, and lua-language-server, StyLua, shfmt, terraform-ls and the font from
`linux/downloads.conf`, each checked against a SHA-256 kept in the repo. A mismatch stops the
install before anything is unpacked. The npm pin covers the named package only: its
dependencies resolve at install time, within the ranges that package allows. Node is
`nodejs24`, because ansible-language-server needs 24 or newer; it replaces Fedora's default
`nodejs` and `nodejs-npm` if they are installed.

Ghostty comes from the `scottames/ghostty` COPR. dnf may take only `ghostty` from it
(`includepkgs`), and the COPR gets no vendor-change policy, so it cannot replace a Fedora
package such as `gtk4-layer-shell`.

### macOS

macOS has one tier, `workstation`, and keeps zsh as the login shell. On a Mac that only has
Apple's bash 3.2, `macos/bootstrap.sh` installs the Command Line Tools, Homebrew and Homebrew's
bash first, then runs `install.sh` again with that bash. It accepts only `workstation`,
`--dry-run` and `--help`, and checks them before it installs anything. With `--dry-run` or
`--help` it installs nothing and lists what it would.

| Part | How |
|---|---|
| Links | `macos/links.conf`. `mpu` and `ipkg` go in `~/.local/bin` |
| Packages | The `Brewfile`, installed only when `brew bundle check` finds something missing, and never upgraded: that is `mpu`'s job. If `brew bundle` fails, the run lists what is still missing, finishes the other steps, and exits 1 naming the failure |
| zsh plugins | From Homebrew. Version 5's clones are moved into the backup once the formula is in place |
| tmux theme | Cloned and held at a pinned commit |
| [nvim-arpa](https://codeberg.org/arpatek/nvim-arpa) | Cloned into `~/.config/nvim` when that is missing or empty, then left to its own repo |
| Dock and menu bar | Set to auto-hide, written only when the value differs |
| VSCodium | Extensions from `.config/vscodium/extensions.txt`, only the missing ones |

`ipkg` installs and removes outside the `Brewfile`, so after a run it prints the `Brewfile`
lines to add or remove. The file is sorted by hand and stays that way.

### root

```bash
sudo ./root-setup.sh
```

Linux only. Copies the bash and Vim config for root instead of linking it. A link into a user's
clone would let anything running as that user edit what root executes. The vimrc also goes to
`~/.virc`, which is what `vi` reads on RHEL and Fedora, where it is vim-minimal. Where zsh is
installed, root also gets a short `~/.zshrc`, so `sudo -s` from a zsh user gets umask 022 and
the red root prompt. Run it again after changing the shell config.

On macOS it refuses: root's shell is `/bin/sh`, which reads none of this, and `sudo -s` keeps
your `HOME`, so it already runs your own config.

### Uninstall

```bash
./uninstall.sh --dry-run    # show what would change
./uninstall.sh
```

Asks first, then removes the links and puts back the files they replaced, from the newest
backup or else `/etc/skel`. It looks only where `install.sh` links, the same rule switching
uses. The empty `~/.gitconfig` the installer created goes too, unless something has been
written to it.

On Linux it puts back the login shell from before the first install, or bash when that shell is
no longer in `/etc/shells`. After version 6, which kept no record, zsh becomes bash.
It also removes `lpu`, which every user on the host shares, and the prompt says so. Packages,
downloads, clones, shell history and backups stay.

### Upgrading a host from version 5

Version 5 downloaded tools into `/usr/local` and `/opt`, where nothing updates them and where
they hide the packaged versions. Its zsh plugin clones in `~/.config/zsh/plugins` load ahead of
the distro's packages and never update, so they go too, except where those packages are not
installed: RHEL 10 has none, and there the clones are the only copy. The cleanup also keeps what
version 7 put in the same places: the pinned tmux theme and a clone of nvim-arpa in
`~/.config/nvim`.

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
| `linux/downloads.conf` | Workstation tools pinned by version and SHA-256 |
| `linux/cleanup-v5.sh` | One-time cleanup after version 5 |
| `linux/steps.sh`, `macos/steps.sh` | How each OS installs packages and sets itself up |
| `macos/links.conf`, `Brewfile` | What macOS links and installs |
| `macos/bootstrap.sh` | Gets a bash 4 on a new Mac, then runs `install.sh` with it |
| `lib.sh` | Shared by every script: output, dry runs, `sudo`, OS detection, managed links, backups |
| `tests/container.sh` | Install, rerun and uninstall checks in a throwaway container |
| `root-setup.sh` | Config for root, as copies |
| `lpu`, `mpu` | Package updaters for Linux and macOS |
| `ipkg-linux`, `ipkg-macos` | Package browser. On Linux it belongs to the workstation tier |
| `.config/shell/` | Environment and aliases shared by zsh and bash |
| `.config/zsh/`, `.zshenv` | zsh |
| `.config/bash/`, `.bashrc`, `.bash_profile` | bash. The two files in `~` only load the real ones |
| `.config/tmux/`, `.config/vim/`, `.config/git/`, `.ssh/` | One tool each |
| `.config/starship*.toml` | Prompt, with a variant for `sysadmin` |
| `.config/{ghostty,lazygit}/`, `.config/curlrc`, `.editorconfig` | Workstation configs, Fedora and macOS |
| `.config/{zed,vscodium,fastfetch}/`, `.aerospace.toml` | Workstation configs, macOS only |

To add a tool, add a row to `linux/packages.conf`. Use `-` for a distro that does not package
it, `epel:` for a RHEL package from EPEL, and on Fedora `copr:OWNER/PROJECT:PACKAGE`,
`swap:PACKAGE` or `npm:PACKAGE@VERSION`. Pinned downloads go in `linux/downloads.conf`. On
macOS, add it to the `Brewfile`.

Test a change on a lab host with podman, not on a machine whose home holds real dotfiles:

```bash
./tests/container.sh registry.fedoraproject.org/fedora:45 workstation
./tests/container.sh docker.io/library/debian:13 server --bash
```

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
| `l` / `ll` / `lll` | eza, or `ls` where it is missing. `lll` lists largest first. `ls` itself is the system `ls` |
| `bcat` | bat, or `cat` where it is missing. `cat` itself is the system `cat` |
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
bar, and so does the Fedora workstation tier. Servers get a plain bar that needs only tmux.

---

## `lpu`

Updates, upgrades and cleans up with `nala`, `apt-get`, `dnf` or `apk`.

```
Usage: lpu [OPTIONS]
Options:
  -h, --help      Show this help message
  -V, --version   Show version
  -n, --dry-run   Print commands without executing them
```

It is installed as a copy owned by root in `/usr/local/lib/dotfiles`. Run `install.sh` again
after changing it.

---

## SSH keys

`~/.ssh/config` is copied, not linked, because
[portal-22](https://codeberg.org/arpatek/portal-22) writes to it. `install.sh` replaces the
copy, after a backup, whenever it differs from the repo, so nothing added to it lasts. Hosts go
in `~/.ssh/config.local`, which portal-22 writes and the config includes. Keys are not in this
repo:

```bash
portal-22 -g                   # this machine's key, {hostname}.key
portal-22 -t git -p codeberg   # git.codeberg.key
portal-22 -H netrunner         # one host's key and its config.local entry
```

`-g` is only for the key. The `Host *` block it also appends to `~/.ssh/config` repeats what
the config already does, offering `~/.ssh/{hostname}.key` to every host, and the next
`install.sh` drops it. A host without an entry in `config.local` is offered only that key.

---

## Gotchas

**New files are private.** `umask 027` means other users cannot read what you create. `sudo`
keeps it, so `sudo tee /etc/example.conf` can write a file its service cannot read. On a host that
runs services, give `sudo` its own 022 with a sudoers drop-in. Files you create yourself stay
private:

```bash
printf 'Defaults umask = 0022\nDefaults umask_override\n' > /tmp/umask &&
  sudo visudo -cf /tmp/umask &&
  sudo install -m 440 -o root -g root /tmp/umask /etc/sudoers.d/umask
rm -f /tmp/umask
```

Without it, set the mode with `sudo install -m 644`, or work in `sudo -i`, which uses the normal
022 once `root-setup.sh` has run. Only interactive shells set it: `scp`, `sftp`, `rsync` and
`ssh host cmd` keep the system's umask, normally 022, so files deployed that way stay readable to
services.

**A broken repo is not "unsupported".** Support is written down in `linux/packages.conf`. If
`dnf` or `apt` fails, the installer stops and says so. The configs are already linked by then,
so fix the repo and run it again.

**macOS host name.** Without a `HostName`, macOS names itself after whatever the network calls
it, so `%L` in `~/.ssh/config`, and with it the default key, changes with the network. Pin it
once with `sudo scutil --set HostName "$(scutil --get LocalHostName)"`.

**macOS PATH order.** `/etc/zprofile` runs `path_helper`, which reorders PATH at login. PATH is
built in `.zprofile` because that runs afterwards. Moving it to `.zshenv` would put `/usr/bin`
first. `path_helper` also adds Homebrew from `/etc/paths.d/homebrew`, behind `/usr/local/bin`,
and `brew shellenv` runs only once per session, so a nested login shell skips it. Both shells
move Homebrew's bin to the front themselves.
