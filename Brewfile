# ┌──────────────────────────────────────────────────────────────┐
# │ arpatek - Brewfile                                           │
# │ Run: brew bundle                                             │
# └──────────────────────────────────────────────────────────────┘

# ──[ Taps ]────────────────────────────────────────────────────────────────────
tap "nikitabobko/tap"
tap "pystardust/ani-cli"

# ──[ Shell ]───────────────────────────────────────────────────────────────────
brew "bash"           # bash 4+ required by dotfiles scripts
brew "zsh"
# zsh plugins. .zshrc looks for them under $(brew --prefix)/share.
brew "zsh-autosuggestions"
brew "zsh-completions"
brew "zsh-history-substring-search"
brew "zsh-fast-syntax-highlighting"
brew "tmux"
brew "starship"

# ──[ Core CLI ]────────────────────────────────────────────────────────────────
brew "git"
brew "wget"
brew "aria2"
brew "tree"
brew "nmap"
brew "make"
brew "dialog"
brew "grep"           # GNU grep — enables grep -oP (Perl regex) on macOS

# ──[ Modern CLI ]──────────────────────────────────────────────────────────────
brew "bat"            # better cat with syntax highlighting
brew "eza"
brew "fastfetch"
brew "btop"
brew "ncdu"
brew "fzf"
brew "ripgrep"       # rg — :grep, grepprg, and fzf-lua live_grep
brew "fd"            # fzf-lua prefers it over BSD find
brew "zoxide"
brew "yq"
brew "lynx"
brew "shellcheck"
brew "shfmt"
brew "lazygit"
brew "yazi"
brew "asciinema"
brew "asciiquarium"

# ──[ Network & Tunnels ]───────────────────────────────────────────────────────
brew "mole"

# ──[ Languages & Runtimes ]────────────────────────────────────────────────────
brew "node"
brew "deno"

# ──[ Infrastructure ]──────────────────────────────────────────────────────────
brew "ansible"
brew "kubernetes-cli"

# ──[ Security ]────────────────────────────────────────────────────────────────
brew "bandit"
brew "gitleaks"
brew "trivy"

# ──[ Media ]───────────────────────────────────────────────────────────────────
brew "ffmpeg"
brew "yt-dlp"
brew "pystardust/ani-cli/ani-cli"

# ──[ Editors ]─────────────────────────────────────────────────────────────────
brew "neovim"

# ──[ Language Servers ]────────────────────────────────────────────────────────
# Neovim's nvim-arpa config declares these via vim.lsp.config and starts
# whichever it finds on PATH. They live here rather than in Mason so that
# provisioning a new machine installs them, and so `which` can see them.
brew "bash-language-server"        # also runs shellcheck
brew "pyright"
brew "ruff"                        # lint + format, replaces black and flake8
brew "terraform-ls"
brew "ansible-language-server"     # also runs ansible-lint
brew "yaml-language-server"
brew "lua-language-server"
brew "vscode-langservers-extracted" # provides vscode-json-language-server

# ──[ Linters & Formatters ]────────────────────────────────────────────────────
# shellcheck and shfmt are already under Modern CLI.
brew "stylua"
brew "hadolint"                    # Dockerfile
brew "markdownlint-cli2"
brew "ansible-lint"
# tree-sitter CLI: nvim-treesitter's main branch shells out to it to compile
# parsers. Without it, :checkhealth passes but no parser ever builds.
brew "tree-sitter-cli"

# ──[ VPN ]─────────────────────────────────────────────────────────────────────
brew "wireguard-tools"   # wg and wg-quick CLI — pulls in wireguard-go as dependency

# ──[ Fonts ]───────────────────────────────────────────────────────────────────
cask "font-jetbrains-mono-nerd-font"   # patched build — terminal, editors
cask "font-jetbrains-mono"             # unpatched — anything asking for "JetBrains Mono"

# ──[ Terminals ]───────────────────────────────────────────────────────────────
cask "ghostty"           # config at .config/ghostty/config, shared with Linux

# ──[ Browsers ]────────────────────────────────────────────────────────────────
cask "zen"

# ──[ Editors & IDEs ]──────────────────────────────────────────────────────────
cask "vscodium"          # VS Code without Microsoft telemetry/branding
cask "zed"
cask "pycharm"

# ──[ AI Tools ]────────────────────────────────────────────────────────────────
cask "claude-code"
cask "chatgpt"

# ──[ Notes & Productivity ]────────────────────────────────────────────────────
cask "obsidian"

# ──[ Window Management ]───────────────────────────────────────────────────────
cask "nikitabobko/tap/aerospace"

# ──[ Media & Entertainment ]───────────────────────────────────────────────────
cask "iina"

# ──[ System Utilities ]────────────────────────────────────────────────────────
cask "keka"
cask "utm"
cask "etcher"
cask "keepingyouawake"

# ──[ Mac App Store ]───────────────────────────────────────────────────────────
brew "mas"
mas "WireGuard",    id: 1451685025
mas "Wipr 2",       id: 1662217862
mas "CleanMyMac",   id: 1339170533
