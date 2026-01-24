# Dotfiles

Personal dotfiles for GitHub Codespaces and development environments.

## Quick Install

```bash
git clone https://github.com/YOUR_USERNAME/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./install.sh
```

## What's Included

| File | Description |
|------|-------------|
| `.bashrc` | Bash configuration with custom prompt and settings |
| `.bash_aliases` | Useful shell aliases for git, docker, kubernetes |
| `.gitconfig` | Git configuration with aliases and sensible defaults |
| `.gitignore` | Global gitignore patterns |

## Supported Systems

- **Debian/Ubuntu** (apt)
- **Fedora** (dnf)
- **CentOS/RHEL** (yum)
- **openSUSE** (zypper)

## GitHub Codespaces

This repository is designed to work with [GitHub Codespaces](https://docs.github.com/en/codespaces/customizing-your-codespace/personalizing-codespaces-for-your-account#dotfiles).

To use with Codespaces:
1. Fork this repository
2. Go to GitHub Settings → Codespaces
3. Select your dotfiles repository
4. Enable "Automatically install dotfiles"
