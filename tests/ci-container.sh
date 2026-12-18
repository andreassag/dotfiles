#!/usr/bin/env sh
set -eu

# Bootstrap minimal prerequisites inside fresh CI containers
if command -v apt-get >/dev/null 2>&1; then
    SUDO=""
    if [ "$(id -u)" -ne 0 ]; then
        SUDO="sudo"
    fi
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq bats bash git curl tar ca-certificates
elif command -v dnf >/dev/null 2>&1; then
    DNF_PKGS="bats bash git tar ca-certificates"
    command -v curl >/dev/null 2>&1 || DNF_PKGS="$DNF_PKGS curl"
    # shellcheck disable=SC2086
    dnf install -y -q $DNF_PKGS
elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache bats bash git curl tar ca-certificates ncurses
fi

exec bash -euo pipefail -c '
    echo "=== Running Bats test suite ==="
    bats /dotfiles/tests/install.bats /dotfiles/tests/shell.bats

    echo "=== Preparing simulated Codespaces/devcontainer HOME ==="
    cat >"$HOME/.gitconfig" <<EOF
[user]
    name = CI Codespace
    email = ci@example.com
[credential]
    helper = /.codespaces/bin/gitcredential_github.sh
EOF
    printf "export PATH=\"/opt/ci-tool/bin:\$PATH\"\n" >>"$HOME/.bashrc"

    echo "=== Running default standard install.sh ==="
    /dotfiles/install.sh

    echo "=== Verifying preservation & installed tools ==="
    [ "$(git config --global user.name)" = "CI Codespace" ]
    [ "$(git config --global credential.helper)" = "/.codespaces/bin/gitcredential_github.sh" ]
    [ "$(git config --global --includes pull.rebase)" = "true" ]
    grep -Fq "/opt/ci-tool/bin" "$HOME/.bashrc"

    export PATH="$HOME/.local/bin:$PATH"
    for cmd in git curl jq tmux rg fzf starship; do
        command -v "$cmd" >/dev/null 2>&1 || { echo "Missing expected command: $cmd"; exit 1; }
    done

    echo "=== Verifying interactive bash & zsh ==="
    bash -ic "alias gs >/dev/null && declare -F mkcd >/dev/null"
    if command -v zsh >/dev/null 2>&1; then
        zsh -ic "alias gs >/dev/null && whence -f mkcd >/dev/null"
    fi

    echo "=== Verifying idempotency & skipped package update on 2nd run ==="
    : >"$HOME/.dotfiles-install.log"
    /dotfiles/install.sh
    grep -Fq "skipping package manager update" "$HOME/.dotfiles-install.log"
    [ "$(grep -c "# >>> dotfiles >>>" "$HOME/.bashrc")" -eq 1 ]
    [ "$(git config --global --get-all include.path | grep -Fc "/dotfiles/git/gitconfig")" -eq 1 ]
'
