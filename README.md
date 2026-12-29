# Dotfiles

Personal Debian/Ubuntu dotfiles managed with [chezmoi](https://www.chezmoi.io/) for desktop, WSL2, and GitHub Codespaces.

## Install

Run this one-liner on a fresh machine (no clone needed—it installs `chezmoi` automatically):

```sh
sh -c "$(curl -fsLS https://raw.githubusercontent.com/andreassag/dotfiles/main/install.sh)"
```

Preview changes first without touching your home directory:

```sh
sh -c "$(curl -fsLS https://raw.githubusercontent.com/andreassag/dotfiles/main/install.sh)" -- --dry-run
```

If you already cloned the repo:

```sh
./install.sh
```

### GitHub Codespaces

1. Open **GitHub Settings → Codespaces → Dotfiles**
2. Enable **Automatically install dotfiles**
3. Select `andreassag/dotfiles`

## What It Sets Up

It detects the environment automatically and adapts accordingly:

- **Containers (Codespaces / Dev Containers):** Lightweight CLI setup (`ripgrep`, `fd`, `bat`, `fzf`, `jq`, `tmux`, `starship`, `eza`, `zoxide`, `delta`, `direnv`) with an ASCII prompt. Leaves container Git and shell settings intact.
- **WSL2:** Full CLI toolchain plus `uv`/`uvx`, `node`/`npm`, GPG signing (when `key.txt` is present), Windows interop shortcuts (`e`, `clip`, `wslopen`, `clipboard_copy`/`clipboard_paste`), `/etc/wsl.conf` sync, and a `wsl-cleanup` command.
- **Desktop (Ubuntu/Debian):** Full CLI toolchain plus `uv`/`uvx`, `node`/`npm`, GPG signing (when `key.txt` is present), JetBrainsMono & Symbols Nerd Fonts (with Fontconfig fallback and GNOME monospace config), Wayland clipboard integration, official Docker Engine APT packages (`docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`), and dev snaps (`rustup`, `go`, `antigravity`, `code`, `multipass`).

`vim` and `neovim` are excluded. The default editor is `code --wait` inside VS Code/Codespaces, falling back to `nano` then `vi`.

## Common Options

Pass options after `--` when using the one-liner, or directly to `./install.sh`:

| Option | Purpose |
|---|---|
| `--profile <minimal\|standard\|full>` | Override the default profile (`standard` in containers, `full` on WSL2/desktop) |
| `--minimal` | Apply configs only—skip all package and tool installs |
| `--dry-run` | Preview changes without modifying `$HOME` |
| `--upgrade` | Update binaries managed inside `~/.local/bin` |
| `--headless` | Run without interactive prompts |
| `--branch <ref>` / `--dir <path>` | Choose a branch or custom source directory for remote installs |

Run `./install.sh --help` for the full list (including `--no-packages`, `--no-binaries`, and `--no-snaps`).

## Daily Use

```sh
chezmoi diff        # Preview pending changes
chezmoi apply       # Apply updates
chezmoi update      # Pull latest changes and apply
```

- **Local overrides** (untracked): `~/.bashrc.local`, `~/.zshrc.local`, and `~/.gitconfig.local`.
- **GPG signing on a new machine:** Copy your backed-up `age` key to `~/.config/chezmoi/key.txt` (`chmod 600`) and run `chezmoi apply` to import your signing key, ownertrust, and enable Git commit signing.
- **WSL2 cleanup & fonts:** Run `wsl-cleanup --dry-run` to inspect reclaimable caches; see `.wslconfig.example` for recommended Windows `%USERPROFILE%\.wslconfig` settings. On WSL2, install a Nerd Font in Windows Terminal for icons.
