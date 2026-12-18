#!/usr/bin/env bats

load test_helper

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

@test "--minimal creates expected symlinks and writes timed log" {
    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    [ -L "${TEST_HOME}/.inputrc" ]
    [ -L "${TEST_HOME}/.tmux.conf" ]
    [ -L "${TEST_HOME}/.vimrc" ]
    [ -L "${TEST_HOME}/.config/starship.toml" ]
    [ -L "${TEST_HOME}/.config/ripgrep/ripgreprc" ]
    [ -L "${TEST_HOME}/.config/git/ignore" ]
    [ -f "${TEST_HOME}/.dotfiles-install.log" ]
    grep -q "Completed tool configs in" "${TEST_HOME}/.dotfiles-install.log"
}

@test "preserves Codespaces/devcontainer ~/.gitconfig values via include.path" {
    cat >"${TEST_HOME}/.gitconfig" <<'EOF'
[user]
    name = Codespaces User
    email = codespaces@example.com
[credential]
    helper = /.codespaces/bin/gitcredential_github.sh
[safe]
    directory = *
EOF

    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    # Pre-existing container values must remain intact
    [ "$(git config --global user.name)" = "Codespaces User" ]
    [ "$(git config --global user.email)" = "codespaces@example.com" ]
    [ "$(git config --global credential.helper)" = "/.codespaces/bin/gitcredential_github.sh" ]
    [ "$(git config --global safe.directory)" = "*" ]

    # Dotfiles git settings must also be active via include.path
    [ "$(git config --global --includes pull.rebase)" = "true" ]
    [ "$(git config --global --includes alias.st)" = "status" ]
    [ "$(git config --global --includes --path core.excludesfile)" = "${TEST_HOME}/.config/git/ignore" ]
}

@test "preserves existing container ~/.bashrc and ~/.zshrc lines" {
    printf "export PATH=\"/opt/container-tool/bin:\$PATH\"\n" >"${TEST_HOME}/.bashrc"
    printf "export PATH=\"/opt/zsh-container-tool/bin:\$PATH\"\n" >"${TEST_HOME}/.zshrc"

    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    grep -Fq "export PATH=\"/opt/container-tool/bin:\$PATH\"" "${TEST_HOME}/.bashrc"
    grep -Fq "# >>> dotfiles >>>" "${TEST_HOME}/.bashrc"
    grep -Fq "# <<< dotfiles <<<" "${TEST_HOME}/.bashrc"

    grep -Fq "export PATH=\"/opt/zsh-container-tool/bin:\$PATH\"" "${TEST_HOME}/.zshrc"
    grep -Fq "# >>> dotfiles >>>" "${TEST_HOME}/.zshrc"
    grep -Fq "# <<< dotfiles <<<" "${TEST_HOME}/.zshrc"
}

@test "running install.sh twice is idempotent and preserves backups" {
    printf '" original vimrc\n' >"${TEST_HOME}/.vimrc"

    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    [ -f "${TEST_HOME}/.vimrc.backup" ]
    grep -Fq '" original vimrc' "${TEST_HOME}/.vimrc.backup"

    local rc_markers
    rc_markers="$(grep -c '# >>> dotfiles >>>' "${TEST_HOME}/.bashrc")"
    [ "$rc_markers" -eq 1 ]

    local include_count
    include_count="$(git config --global --get-all include.path | grep -Fc "${REPO_ROOT}/git/gitconfig")"
    [ "$include_count" -eq 1 ]
}

@test "creates ~/.local/bin/fd and ~/.local/bin/bat shims for fdfind/batcat" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"
    create_stub_bin "$sysbin" "fdfind" "echo fdfind-stub"
    create_stub_bin "$sysbin" "batcat" "echo batcat-stub"

    run env PATH="$sysbin" "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    [ -L "${TEST_HOME}/.local/bin/fd" ]
    [ -L "${TEST_HOME}/.local/bin/bat" ]
    [ "$(readlink "${TEST_HOME}/.local/bin/fd")" = "${sysbin}/fdfind" ]
    [ "$(readlink "${TEST_HOME}/.local/bin/bat")" = "${sysbin}/batcat" ]
}

@test "global gitignore ignores OS/editor clutter without hiding .vscode, vendor, or .env" {
    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    local repo="${TEST_HOME}/sample-repo"
    mkdir -p "${repo}/.vscode" "${repo}/vendor"
    git -C "$repo" init -q
    touch "${repo}/.DS_Store" "${repo}/foo.swp" "${repo}/.vscode/settings.json" "${repo}/vendor/pkg.go" "${repo}/.env"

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
}

@test "dnf package check recognizes RPM virtual provides (e.g. curl-minimal, wget2-wget)" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"
    create_stub_bin "$sysbin" "dnf" "echo \"\$*\" >> \"${TEST_HOME}/dnf.calls\"; exit 0"
    cat >"${sysbin}/rpm" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "-q" ] && [ "${2:-}" = "--whatprovides" ]; then
    case "${3:-}" in
        curl | wget) exit 0 ;;
    esac
    exit 1
fi
if [ "${1:-}" = "-q" ]; then
    case "${2:-}" in
        curl | wget) exit 1 ;;
        *) exit 0 ;;
    esac
fi
exit 1
EOF
    chmod +x "${sysbin}/rpm"

    run env PATH="$sysbin" "${REPO_ROOT}/install.sh" --no-binaries
    [ "$status" -eq 0 ]
    grep -Fq "skipping package manager update" "${TEST_HOME}/.dotfiles-install.log"
    [ ! -e "${TEST_HOME}/dnf.calls" ]
}
