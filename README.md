# Dotfiles

Non-destructive, multi-shell, cross-distro dotfiles designed as a default setup for **GitHub Codespaces** and **VS Code Dev Containers**.

## Quick Install

```bash
git clone https://github.com/andreassag/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./install.sh
```

## Installer Flags & Profiles

| Flag | Description |
|------|-------------|
| `--profile <name>` | `minimal`, `standard` (default), or `full` |
| `--minimal` | Shortcut for `--profile minimal` (symlinks & shell/git wiring only, zero installs) |
| `--no-packages` | Skip OS package manager installation |
| `--no-binaries` | Skip prebuilt GitHub Release binary installation (`~/.local/bin`) |
| `--dry-run` | Preview every action without modifying any files |
| `--log-file <path>` | Write timestamped install & step-timing logs (default: `~/.dotfiles-install.log`) |
| `-h`, `--help` | Show CLI usage |

### Profiles

- **`minimal`**: Symlinks tool configs (`inputrc`, `tmux.conf`, `vimrc`, `starship.toml`, `ripgreprc`), creates `fd`/`bat` shims if `fdfind`/`batcat` exist, wires `~/.bashrc`/`~/.zshrc` via an idempotent `# >>> dotfiles >>>` block, and includes `git/gitconfig` via `git config --global include.path`.
- **`standard`** *(default)*: Installs essential CLI packages (`git`, `curl`, `wget`, `htop`, `tree`, `jq`, `unzip`, `tmux`, `ripgrep`, `fd`, `bat`, `fzf`, `direnv`, `bash-completion`) skipping any already-installed packages (no unnecessary `apt-get update`), plus installs arch-aware prebuilt binaries (`starship`, `fzf`, `zoxide`, `delta`, `eza`) into `~/.local/bin`.
- **`full`**: Everything in `standard`, plus compiler toolchain (`build-essential` / `gcc`, `g++`, `make` / `build-base`) and `vim`/`neovim`.

## Devcontainer & Codespaces Safety

- **Preserves container `~/.gitconfig`:** Never overwrites `user.name`, `user.email`, `credential.helper`, `gpg.*`, or `safe.directory`. Uses `git config --global include.path` instead.
- **Preserves image `PATH`s:** Appends a managed `# >>> dotfiles >>>` source block to existing `~/.bashrc` and `~/.zshrc` files instead of replacing them.
- **Privilege & headless safe:** Detects `root` (`EUID -eq 0`) or passwordless `sudo -n`, runs `apt-get` with `DEBIAN_FRONTEND=noninteractive`, and skips OS packages gracefully if escalation is unavailable.
- **Smart `$EDITOR` detection:** Uses `code --wait` inside VS Code / Codespaces, falling back to `nvim` → `vim` → `nano` → `vi`.
- **Safe global `.gitignore`:** `git/gitignore_global` only ignores OS and editor swap clutter (never project files like `.vscode/`, `.env`, or `vendor/`).

## Repository Layout

```text
.
├── bin/
│   └── install-tools.sh      # Arch/libc-aware GitHub Release binary installer
├── config/
│   ├── inputrc               # Readline case-insensitive completion & history search
│   ├── ripgreprc             # Default ripgrep flags
│   ├── starship.toml         # ASCII/Nerd-Font-free prompt with container badge
│   ├── tmux.conf             # Mouse, 50k scrollback, intuitive splits
│   └── vimrc                 # Minimal zero-plugin Vim defaults
├── git/
│   ├── gitconfig             # Shared Git defaults & aliases (safe for include.path)
│   └── gitignore_global      # Tight global gitignore
├── shell/
│   ├── aliases.sh            # Shared Bash/Zsh aliases (eza, git, guarded docker/k8s)
│   ├── bashrc                # Interactive Bash entrypoint
│   ├── env.sh                # Shared PATH, smart $EDITOR, tool env vars
│   ├── functions.sh          # mkcd, extract, ports, gclean, ta
│   └── zshrc                 # Interactive Zsh entrypoint
├── tests/
│   ├── install.bats          # Installer, idempotency, preservation, shim tests
│   ├── shell.bats            # Bash/Zsh loading, $EDITOR, functions, alias guards
│   └── test_helper.bash      # Isolated $HOME test helpers
└── install.sh                # Root entrypoint (auto-detected by GitHub Codespaces)
```

## Supported Distros

- **Debian / Ubuntu** (`apt`)
- **Fedora** (`dnf`)
- **CentOS / RHEL** (`yum`)
- **openSUSE** (`zypper`)
- **Alpine** (`apk` — requires `bash`)
- **Arch** (`pacman`)

## GitHub Codespaces Setup

1. Go to **GitHub Settings → Codespaces → Dotfiles**
2. Check **Automatically install dotfiles**
3. Select this repository (`andreassag/dotfiles`)

## Local Testing, Linting & Pre-Commit

The devcontainer installs `shellcheck`, `shfmt`, `bats`, `zsh`, and `pre-commit` (with hooks automatically installed via `pre-commit install`).

```bash
pre-commit run --all-files
shellcheck -x install.sh bin/install-tools.sh shell/bashrc shell/env.sh shell/aliases.sh shell/functions.sh tests/test_helper.bash tests/ci-container.sh
shfmt -d -i 4 -ci install.sh bin/install-tools.sh shell/bashrc shell/env.sh shell/aliases.sh shell/functions.sh tests/ci-container.sh
zsh -n shell/zshrc
bats tests/install.bats tests/shell.bats
```

## CI, Pre-Commit, Dependabot Auto-Merge & Keepalive

- **CI (`.github/workflows/ci.yml`)**: Path-filtered to run only when `install.sh`, `bin/**`, `shell/**`, `git/**`, `config/**`, `tests/**`, or `ci.yml` change. Runs `shellcheck`, `shfmt`, `zsh -n`, and executes the Bats suite plus full `standard` install & idempotency checks across `ubuntu:24.04`, `debian:bookworm`, `fedora:41`, `alpine:3.21`, and `mcr.microsoft.com/devcontainers/base:ubuntu`.
- **Pre-Commit (`.github/workflows/pre-commit.yml`)**: Path-filtered workflow running `pre-commit run --all-files` (formatting, YAML/JSON validation, shebang checks, ShellCheck, `shfmt`, and `zsh -n`).
- **Dependabot Auto-Merge (`.github/workflows/dependabot-auto-merge.yml`)**: Path-filtered to `.github/**`, `.devcontainer/**`, and `.pre-commit-config.yaml`. Automatically approves and enables squash auto-merge on `patch` and `minor` Dependabot updates once CI passes (`major` updates stay manual).
  - Requires **Settings → General → Pull Requests → Allow auto-merge** and **Settings → Actions → General → Allow GitHub Actions to create and approve pull requests**.
- **Keepalive (`.github/workflows/keepalive.yml`)**: Runs twice a month and creates an empty `[skip ci]` commit if the repository has had no commits in `>= 50` days, preventing GitHub from disabling scheduled workflows after 60 days of inactivity.
