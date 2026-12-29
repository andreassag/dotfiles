# Dotfiles

Unified, non-destructive, **Debian/Ubuntu** dotfiles managed by **[chezmoi](https://www.chezmoi.io/)** for:

- **Containers** — GitHub Codespaces & VS Code Dev Containers (fast, headless `standard` CLI setup)
- **WSL2** — Ubuntu on Windows Subsystem for Linux (`full` CLI + `uv`/`node` + Windows interop + `wsl-cleanup` + `/etc/wsl.conf`)
- **Desktop** — Native Debian/Ubuntu workstations (`full` CLI + `uv`/`node` + dev snap manifest + Wayland/desktop polish)

## Quick Start

### Bootstrap (recommended — works everywhere)

```bash
git clone https://github.com/andreassag/dotfiles.git ~/repo/dotfiles
cd ~/repo/dotfiles
./install.sh
```

`./install.sh` automatically installs `chezmoi` into `~/.local/bin` (if missing), detects the current environment (`container`, `wsl`, or `desktop`), writes `~/.config/chezmoi/chezmoi.toml`, and runs `chezmoi apply`.

Preview changes safely without modifying `$HOME`:

```bash
./install.sh --dry-run
```

### Day-to-Day `chezmoi` Workflow

```bash
chezmoi diff        # Preview pending changes
chezmoi apply       # Apply dotfiles and re-run changed scripts
chezmoi update      # Pull latest commits and apply
chezmoi edit ~/.tmux.conf
chezmoi status
```

## Installer Flags

| Flag | Description |
|------|-------------|
| `--profile <name>` | Override profile: `minimal`, `standard`, or `full` (default: `standard` in containers, `full` on WSL2/desktop) |
| `--minimal` | Shortcut for `--profile minimal` (configs only, no package/binary/snap installs) |
| `--no-packages` | Skip `apt` package installation |
| `--no-binaries` | Skip GitHub Release binary fallbacks and `uv` installation |
| `--no-snaps` | Skip desktop `snap` package installation |
| `--non-interactive`, `--headless` | Run without prompts (`sudo -v`, Git identity, overwrite prompts) |
| `--upgrade` | Upgrade binaries already managed inside `~/.local/bin` (never shadows `/usr/bin` `apt` packages) |
| `--dry-run` | Preview planned changes using an isolated temp state without modifying `$HOME` |
| `--log-file <path>` | Write timestamped install logs (default: `~/.dotfiles-install.log`) |
| `-h`, `--help` | Show CLI usage |

## Environment × Profile Matrix

| Feature | `minimal` (any env) | `container` (`standard` default) | `wsl` (`full` default) | `desktop` (`full` default) |
|---|:---:|:---:|:---:|:---:|
| Managed dotfiles & non-destructive shell blocks | Yes | Yes | Yes | Yes |
| Shared Git config (`~/.config/git/config`) | Yes | Yes (Codespaces `~/.gitconfig` wins) | Yes (prompted identity if TTY) | Yes (prompted identity if TTY) |
| `apt` CLI packages + distro-available modern tools | No | Yes (`sudo -n`) | Yes (`sudo -v` if TTY) | Yes (`sudo -v` if TTY) |
| GitHub Release binary fallbacks (`~/.local/bin`) | No | Missing / `fzf < 0.48` only | Missing / `fzf < 0.48` only | Missing / `fzf < 0.48` only |
| `build-essential`, `rsync`, `git-lfs`, `gh` | No | Only with `--profile full` | Yes | Yes |
| `uv`/`uvx` (official) & `nodejs`/`npm` (`apt`) | No | **Skipped** (use Dev Container Features) | Yes | Yes |
| Dev snaps (`rustup`, `go`, `docker`, `antigravity`, `code`, `multipass`) | No | **Skipped** | **Skipped** | Yes (if `snapd` available) |
| WSL2 interop, `/etc/wsl.conf`, `~/.local/bin/wsl-cleanup` | Helpers + `wsl-cleanup` | **Skipped** | Yes | **Skipped** |
| Starship prompt & `eza` icons | Env-matched | ASCII / no icons + badge | Nerd Font icons + `[wsl]` | Nerd Font icons |

> **Editor note:** `vim` and `neovim` are intentionally excluded. `$EDITOR`/`$VISUAL` resolves to `code --wait` inside VS Code / Codespaces and falls back to `nano` → `vi` in standalone terminals.

## Safety & Preservation Guarantees

- **Preserves `~/.gitconfig`:** Shared Git config lives at `~/.config/git/config`, which Git reads *before* `~/.gitconfig`. Codespaces/Dev Container `user.*`, `credential.helper`, and `safe.directory` entries are untouched and automatically take precedence.
- **Preserves `~/.bashrc` and `~/.zshrc`:** Chezmoi `modify_` scripts inject/update a single `# >>> dotfiles >>>` … `# <<< dotfiles <<<` block while keeping distro defaults, container `PATH`s, and tool-added lines intact (mode `0644`).
- **Interactive vs. headless `sudo`:** Uses `sudo -n` in containers/CI/headless runs, and prompts once with `sudo -v` on interactive WSL2/desktop TTYs.
- **Skips unnecessary `apt-get update`:** Checks `dpkg-query` and existing binaries first; if everything is satisfied, `apt-get update` is skipped.
- **Native `apt` preferred over static binaries:** On Ubuntu 26.04+, `starship`, `eza`, `zoxide`, and `git-delta` are installed via `apt` so `apt upgrade` keeps them current. Older Debian/Ubuntu releases automatically fall back to `scripts/install-tools.sh`.
- **Tight global `.gitignore`:** `~/.config/git/ignore` only ignores OS and editor swap clutter—never project files like `.vscode/`, `.env`, `vendor/`, `AGENTS.md`, or `CLAUDE.md`.
- **No cross-OS credential copying:** SSH, GPG, and Git credentials remain native per-machine.

## WSL2 Extras

On WSL2 (detected via `/proc/sys/kernel/osrelease` containing `microsoft` or `DOTFILES_ENV=wsl`):

- **Shell interop:** `e` (`explorer.exe`), `clip` (`clip.exe`), `wslopen` (`openwin`), `wslpath_win`, `clipboard_copy`, `clipboard_paste`, and `GALLIUM_DRIVER=d3d12` when `/dev/dxg` exists.
- **`tmux` clipboard:** Mouse selections pipe directly to `clip.exe` (and OSC 52 is enabled everywhere).
- **Git NTFS protection:** Enables `core.protectntfs = true`.
- **`/etc/wsl.conf`:** Idempotently synced from `scripts/wsl.conf` when privilege escalation is available (run `wsl.exe --shutdown` on Windows after changes).
- **`.wslconfig.example`:** Reference config for `%USERPROFILE%\.wslconfig` on Windows (`networkingMode=mirrored`, `dnsTunneling=true`, `autoMemoryReclaim=gradual`, `sparseVhd=true`).
- **Cleanup utility:** `~/.local/bin/wsl-cleanup` safely cleans temp files, caches, and old editor server builds:
  ```bash
  wsl-cleanup --dry-run
  wsl-cleanup --yes --no-sudo
  ```

## Local Overrides

Machine-specific overrides stay untracked:

- **Bash:** `~/.bashrc.local` (and `~/.config/bash/.bashrc.local` if present)
- **Zsh:** `~/.zshrc.local`
- **Git:** `~/.gitconfig.local` (for opt-in commit signing, credential helpers, or per-machine overrides)

## Repository Layout

```text
.
├── .chezmoiroot                          # Points chezmoi source state to home/
├── .wslconfig.example                    # Reference Windows %USERPROFILE%\.wslconfig
├── install.sh                            # Universal bootstrapper (auto-detected by Codespaces)
├── scripts/
│   ├── install-tools.sh                  # Arch-aware GitHub Release fallback/upgrade installer
│   └── wsl.conf                          # Reference /etc/wsl.conf synced on WSL2
├── home/
│   ├── .chezmoi.toml.tmpl                # Env/profile detection & interactive Git identity prompts
│   ├── .chezmoiignore                    # Conditional ignores (.zshrc, wsl-cleanup)
│   ├── .chezmoidata/packages.yaml        # Declarative apt & desktop snap manifest
│   ├── .chezmoiscripts/                  # Ordered run_onchange_ / run_after_ lifecycle scripts
│   ├── modify_dot_bashrc                 # Non-destructive ~/.bashrc managed block script
│   ├── modify_dot_zshrc                  # Non-destructive ~/.zshrc managed block script
│   ├── dot_inputrc                       # Readline Emacs mode & history search
│   ├── dot_wgetrc                        # Hardened wget defaults
│   ├── dot_tmux.conf.tmpl                # Truecolor, OSC 52, WSL2/Wayland clipboard
│   ├── private_dot_local/bin/
│   │   └── executable_wsl-cleanup        # WSL2 disk cleanup utility (deployed on WSL2 only)
│   └── private_dot_config/
│       ├── dotfiles/shell/               # env.sh.tmpl, bashrc.tmpl, zshrc.tmpl, aliases.sh.tmpl, functions.sh
│       ├── git/                          # config.tmpl, ignore, attributes
│       ├── ripgrep/ripgreprc             # Default ripgrep flags
│       └── starship.toml.tmpl            # ASCII in containers; rich icons/modules on WSL2 & desktop
└── tests/
    ├── ci-container.sh                   # End-to-end container test runner
    ├── install.bats                      # Bootstrap, preservation, env-mode, snap & shim tests
    ├── shell.bats                        # Bash/Zsh loading, $EDITOR, helpers, alias guards
    └── test_helper.bash                  # Isolated $HOME test helpers
```

## GitHub Codespaces Setup

1. Go to **GitHub Settings → Codespaces → Dotfiles**
2. Check **Automatically install dotfiles**
3. Select `andreassag/dotfiles`

## Supported Distributions

- **Ubuntu** (`24.04 LTS`, `26.04 LTS`)
- **Debian** (`bookworm` and newer)

## Local Testing, Linting & CI

```bash
pre-commit run --all-files
shellcheck -x install.sh scripts/install-tools.sh home/modify_dot_bashrc home/modify_dot_zshrc home/private_dot_local/bin/executable_wsl-cleanup home/private_dot_config/dotfiles/shell/functions.sh tests/test_helper.bash tests/ci-container.sh tests/install.bats tests/shell.bats
shfmt -d -i 4 -ci install.sh scripts/install-tools.sh home/modify_dot_bashrc home/modify_dot_zshrc home/private_dot_config/dotfiles/shell/functions.sh tests/ci-container.sh
bats tests/install.bats tests/shell.bats
```

CI (`.github/workflows/ci.yml`) runs `shellcheck`, `shfmt`, renders and validates every `.tmpl` file for `container`, `wsl`, and `desktop` (including `tomllib` validation for `starship.toml.tmpl` and `zsh -n` for `zshrc.tmpl`), and runs the full Bats + end-to-end suite across `ubuntu:24.04`, `ubuntu:26.04`, `debian:bookworm`, and `mcr.microsoft.com/devcontainers/base:ubuntu`.

> **Environment overrides for testing:** `DOTFILES_ENV` (`container` | `wsl` | `desktop`), `DOTFILES_PROFILE` (`minimal` | `standard` | `full`), `DOTFILES_NON_INTERACTIVE=true`, `DOTFILES_INSTALL_PACKAGES`, `DOTFILES_INSTALL_BINARIES`, `DOTFILES_INSTALL_SNAPS`, `DOTFILES_UPGRADE_BINARIES`.
