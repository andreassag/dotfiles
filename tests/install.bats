#!/usr/bin/env bats

load test_helper
bats_require_minimum_version 1.5.0

setup() {
    setup_test_home
}

teardown() {
    teardown_test_home
}

@test "--help prints usage and exits 0" {
    run "${REPO_ROOT}/install.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--profile"* ]]
    [[ "$output" == *"--minimal"* ]]
    [[ "$output" == *"--no-snaps"* ]]
    [[ "$output" == *"--upgrade"* ]]
    [[ "$output" == *"--dry-run"* ]]
}

@test "unknown option fails with non-zero exit code" {
    run "${REPO_ROOT}/install.sh" --definitely-not-a-flag
    [ "$status" -ne 0 ]
}

@test "--dry-run leaves HOME completely untouched" {
    run "${REPO_ROOT}/install.sh" --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"DRY-RUN"* ]]
    [ -z "$(ls -A "$TEST_HOME")" ]
}

@test "--minimal deploys expected configs without vim/nvim and writes log" {
    run env DOTFILES_ENV=desktop "${REPO_ROOT}/install.sh" --minimal --non-interactive
    [ "$status" -eq 0 ]

    [ -f "${TEST_HOME}/.inputrc" ]
    [ -f "${TEST_HOME}/.wgetrc" ]
    [ -f "${TEST_HOME}/.tmux.conf" ]
    [ -f "${TEST_HOME}/.config/starship.toml" ]
    [ -f "${TEST_HOME}/.config/ripgrep/ripgreprc" ]
    [ -f "${TEST_HOME}/.config/git/config" ]
    [ -f "${TEST_HOME}/.config/git/ignore" ]
    [ -f "${TEST_HOME}/.config/git/attributes" ]
    [ ! -e "${TEST_HOME}/.vimrc" ]
    [ ! -e "${TEST_HOME}/.config/nvim" ]
    [ -f "${TEST_HOME}/.dotfiles-install.log" ]
}

@test "container mode preserves Codespaces ~/.gitconfig and ~/.bashrc (mode 0644) and uses ASCII Starship" {
    cat >"${TEST_HOME}/.gitconfig" <<'EOF'
[user]
    name = Codespaces User
    email = codespaces@example.com
[credential]
    helper = /.codespaces/bin/gitcredential_github.sh
[safe]
    directory = *
EOF
    printf "export PATH=\"/opt/container-tool/bin:\$PATH\"\n" >"${TEST_HOME}/.bashrc"
    chmod 644 "${TEST_HOME}/.bashrc"

    run env CODESPACES=true "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    # Pre-existing container values must remain intact and take precedence over ~/.config/git/config
    [ "$(git config --global user.name)" = "Codespaces User" ]
    [ "$(git config --global user.email)" = "codespaces@example.com" ]
    [ "$(git config --global credential.helper)" = "/.codespaces/bin/gitcredential_github.sh" ]
    [ "$(git config --global safe.directory)" = "*" ]

    # Shared dotfiles git settings must be active via ~/.config/git/config
    [ "$(git config --get pull.rebase)" = "true" ]
    [ "$(git config --get alias.st)" = "status" ]
    [ "$(git config --path core.excludesfile)" = "${TEST_HOME}/.config/git/ignore" ]
    [ "$(git config --path core.attributesfile)" = "${TEST_HOME}/.config/git/attributes" ]

    # ~/.bashrc must preserve container lines, keep mode 0644, and have managed block
    grep -Fq "export PATH=\"/opt/container-tool/bin:\$PATH\"" "${TEST_HOME}/.bashrc"
    grep -Fq "# >>> dotfiles >>>" "${TEST_HOME}/.bashrc"
    grep -Fq "# <<< dotfiles <<<" "${TEST_HOME}/.bashrc"
    [ "$(stat -c '%a' "${TEST_HOME}/.bashrc")" = "644" ]

    # Container Starship must use ASCII symbol and container badges
    grep -Fq 'symbol = "git:"' "${TEST_HOME}/.config/starship.toml"
    grep -Fq 'CODESPACES' "${TEST_HOME}/.config/starship.toml"
    run ! grep -Fq '[python]' "${TEST_HOME}/.config/starship.toml"
}

@test "running install.sh twice is idempotent" {
    printf 'export CUSTOM_VAR=1\n' >"${TEST_HOME}/.bashrc"

    run env DOTFILES_ENV=container "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]
    run env DOTFILES_ENV=container "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    grep -Fq 'export CUSTOM_VAR=1' "${TEST_HOME}/.bashrc"
    [ "$(grep -c '# >>> dotfiles >>>' "${TEST_HOME}/.bashrc")" -eq 1 ]
    [ "$(grep -c '# <<< dotfiles <<<' "${TEST_HOME}/.bashrc")" -eq 1 ]
}

@test "WSL2 mode deploys wsl-cleanup, sets protectntfs, adds [wsl] badge, and skips snaps" {
    run env DOTFILES_ENV=wsl "${REPO_ROOT}/install.sh" --minimal --non-interactive
    [ "$status" -eq 0 ]

    [ -x "${TEST_HOME}/.local/bin/wsl-cleanup" ]
    [ "$(git config --get core.protectntfs)" = "true" ]
    grep -Fq '[wsl]' "${TEST_HOME}/.config/starship.toml"
    grep -Fq 'clip.exe' "${TEST_HOME}/.tmux.conf"
    grep -Fq 'GALLIUM_DRIVER' "${TEST_HOME}/.config/dotfiles/shell/env.sh"
    grep -Fq "alias wslopen='openwin'" "${TEST_HOME}/.config/dotfiles/shell/aliases.sh"
    grep -Fq 'Skipping snap installation' "${TEST_HOME}/.dotfiles-install.log"
}

@test "desktop mode uses rich Starship, omits wsl-cleanup, and installs dev snaps with --classic" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"

    cat >"${sysbin}/snap" <<EOF
#!/usr/bin/env sh
case "\${1:-}" in
    list)
        if [ "\${2:-}" = "code" ]; then
            echo "code 1.0 latest/stable"
            exit 0
        fi
        if [ -z "\${2:-}" ]; then
            echo "Name Version"
            exit 0
        fi
        exit 1
        ;;
    install)
        shift
        echo "\$*" >> "${TEST_HOME}/snap.calls"
        exit 0
        ;;
esac
exit 1
EOF
    chmod +x "${sysbin}/snap"
    create_stub_bin "$sysbin" "sudo" "if [ \"\$1\" = \"-n\" ]; then shift; fi; if [ \"\$1\" = \"true\" ]; then exit 0; fi; exec \"\$@\""

    run env PATH="$sysbin" DOTFILES_ENV=desktop DOTFILES_PROFILE=full \
        DOTFILES_INSTALL_PACKAGES=false DOTFILES_INSTALL_BINARIES=false \
        DOTFILES_INSTALL_SNAPS=true DOTFILES_NON_INTERACTIVE=true \
        "${REPO_ROOT}/install.sh"
    [ "$status" -eq 0 ]

    [ ! -e "${TEST_HOME}/.local/bin/wsl-cleanup" ]
    grep -Fq '[python]' "${TEST_HOME}/.config/starship.toml"
    grep -Fq '[direnv]' "${TEST_HOME}/.config/starship.toml"
    run ! grep -Fq 'protectntfs' "${TEST_HOME}/.config/git/config"

    [ -f "${TEST_HOME}/snap.calls" ]
    grep -Fxq 'rustup --classic' "${TEST_HOME}/snap.calls"
    grep -Fxq 'go --classic' "${TEST_HOME}/snap.calls"
    grep -Fxq 'docker' "${TEST_HOME}/snap.calls"
    grep -Fxq 'antigravity --classic' "${TEST_HOME}/snap.calls"
    grep -Fxq 'multipass' "${TEST_HOME}/snap.calls"
    run ! grep -Fq 'code' "${TEST_HOME}/snap.calls"
}

@test "creates ~/.local/bin/fd and ~/.local/bin/bat shims for fdfind/batcat" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"
    create_stub_bin "$sysbin" "fdfind" "echo fdfind-stub"
    create_stub_bin "$sysbin" "batcat" "echo batcat-stub"

    run env PATH="$sysbin" DOTFILES_ENV=container "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    [ -L "${TEST_HOME}/.local/bin/fd" ]
    [ -L "${TEST_HOME}/.local/bin/bat" ]
    [ "$(readlink "${TEST_HOME}/.local/bin/fd")" = "${sysbin}/fdfind" ]
    [ "$(readlink "${TEST_HOME}/.local/bin/bat")" = "${sysbin}/batcat" ]
}

@test "global gitignore ignores OS/editor clutter without hiding .vscode, vendor, .env, or AGENTS.md" {
    run env DOTFILES_ENV=container "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    local repo="${TEST_HOME}/sample-repo"
    mkdir -p "${repo}/.vscode" "${repo}/vendor"
    git -C "$repo" init -q
    touch "${repo}/.DS_Store" "${repo}/foo.swp" "${repo}/.vscode/settings.json" \
        "${repo}/vendor/pkg.go" "${repo}/.env" "${repo}/AGENTS.md"

    run git -C "$repo" check-ignore -q .DS_Store
    [ "$status" -eq 0 ]
    run git -C "$repo" check-ignore -q foo.swp
    [ "$status" -eq 0 ]

    run git -C "$repo" check-ignore -q .vscode/settings.json
    [ "$status" -ne 0 ]
    run git -C "$repo" check-ignore -q vendor/pkg.go
    [ "$status" -ne 0 ]
    run git -C "$repo" check-ignore -q .env
    [ "$status" -ne 0 ]
    run git -C "$repo" check-ignore -q AGENTS.md
    [ "$status" -ne 0 ]
}

@test "fresh chezmoi install via curl does not corrupt CHEZMOI_BIN with log output" {
    local real_chezmoi
    real_chezmoi="$(command -v chezmoi)"

    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"
    rm -f "${sysbin}/chezmoi"

    cat >"${sysbin}/curl" <<EOF
#!/bin/sh
cat <<'SCRIPT'
#!/bin/sh
echo "info installing fake chezmoi"
if [ "\$1" = "-b" ] && [ -n "\$2" ]; then
    mkdir -p "\$2"
    ln -sfn "${real_chezmoi}" "\$2/chezmoi"
fi
SCRIPT
EOF
    chmod +x "${sysbin}/curl"

    run env PATH="$sysbin" DOTFILES_ENV=container "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]
    [ -L "${TEST_HOME}/.local/bin/chezmoi" ]
    [ -f "${TEST_HOME}/.config/git/config" ]
    [ -f "${TEST_HOME}/.bashrc" ]
}

@test "install.sh runs cleanly under POSIX /bin/sh" {
    run sh "${REPO_ROOT}/install.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--repo"* ]]
    [[ "$output" == *"--branch"* ]]
    [[ "$output" == *"--dir"* ]]

    run sh "${REPO_ROOT}/install.sh" --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"DRY-RUN"* ]]
    [ -z "$(ls -A "$TEST_HOME")" ]
}

@test "remote sh -c one-liner clones into ~/.local/share/chezmoi and applies dotfiles" {
    local script_body
    script_body="$(cat "${REPO_ROOT}/install.sh")"

    run env DOTFILES_ENV=container sh -c "$script_body" -- \
        --repo "file://${REPO_ROOT}" \
        --branch feat/chezmoi-unified \
        --minimal \
        --non-interactive
    [ "$status" -eq 0 ]
    [ -d "${TEST_HOME}/.local/share/chezmoi/.git" ]
    [ -f "${TEST_HOME}/.config/git/config" ]
    [ -f "${TEST_HOME}/.bashrc" ]
}
