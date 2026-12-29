#!/usr/bin/env sh
set -eu

# Bootstrap minimal prerequisites inside fresh Debian/Ubuntu CI containers
if command -v apt-get >/dev/null 2>&1; then
    SUDO=""
    if [ "$(id -u)" -ne 0 ]; then
        SUDO="sudo"
    fi
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq bats bash git curl tar ca-certificates
fi

if ! command -v chezmoi >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/chezmoi" ]; then
    mkdir -p "$HOME/.local/bin"
    sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$HOME/.local/bin" >/dev/null
fi

exec bash -euo pipefail -c '
    export PATH="$HOME/.local/bin:$PATH"

    echo "=== Running Bats test suite ==="
    bats /dotfiles/tests/install.bats /dotfiles/tests/shell.bats

    echo "=== Preparing simulated Codespaces/devcontainer HOME ==="
    rm -rf "$HOME/.config/chezmoi" "$HOME/.local/share/chezmoi" "$HOME/.dotfiles-install.log"
    cat >"$HOME/.gitconfig" <<EOF
[user]
    name = CI Codespace
    email = ci@example.com
[credential]
    helper = /.codespaces/bin/gitcredential_github.sh
EOF
    printf "export PATH=\"/opt/ci-tool/bin:\$PATH\"\n" >>"$HOME/.bashrc"
    chmod 644 "$HOME/.bashrc"

    echo "=== Running default container install.sh (CODESPACES=true) ==="
    CODESPACES=true /dotfiles/install.sh

    echo "=== Verifying preservation & installed tools ==="
    [ "$(git config --global user.name)" = "CI Codespace" ]
    [ "$(git config --global credential.helper)" = "/.codespaces/bin/gitcredential_github.sh" ]
    [ "$(git config --get pull.rebase)" = "true" ]
    grep -Fq "/opt/ci-tool/bin" "$HOME/.bashrc"
    [ "$(stat -c "%a" "$HOME/.bashrc")" = "644" ]

    for cmd in git curl jq tmux rg fzf starship; do
        command -v "$cmd" >/dev/null 2>&1 || { echo "Missing expected command: $cmd"; exit 1; }
    done

    for removed in vim nvim; do
        if dpkg-query -W -f="\${Status}" "$removed" 2>/dev/null | grep -q "install ok installed"; then
            echo "Unexpected removed package installed: $removed"
            exit 1
        fi
    done

    echo "=== Verifying interactive bash & zsh ==="
    bash -ic "alias gs >/dev/null && declare -F mkcd >/dev/null && declare -F gclean >/dev/null"
    if command -v zsh >/dev/null 2>&1; then
        zsh -ic "alias gs >/dev/null && whence -f mkcd >/dev/null && whence -f gclean >/dev/null && whence -f ta >/dev/null"
    fi

    echo "=== Verifying idempotency & skipped apt-get update on 2nd run ==="
    : >"$HOME/.dotfiles-install.log"
    # Clear chezmoi persistent state for the apt run_onchange script so the 2nd run actually re-checks
    chezmoi state delete --bucket=entryState --key="$HOME/.chezmoiscripts/10-install-apt-packages.sh" >/dev/null 2>&1 || true
    chezmoi state delete-bucket --bucket=scriptState >/dev/null 2>&1 || true
    CODESPACES=true /dotfiles/install.sh
    grep -Fq "skipping apt-get update" "$HOME/.dotfiles-install.log"
    [ "$(grep -c "# >>> dotfiles >>>" "$HOME/.bashrc")" -eq 1 ]
'
