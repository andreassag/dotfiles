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
    grep -Fxq 'antigravity --classic' "${TEST_HOME}/snap.calls"
    grep -Fxq 'multipass' "${TEST_HOME}/snap.calls"
    run ! grep -Fq 'docker' "${TEST_HOME}/snap.calls"
    run ! grep -Fq 'code' "${TEST_HOME}/snap.calls"
}

@test "desktop mode configures official Docker APT repo and installs docker-ce packages" {
    local sysbin="${TEST_HOME}/sysbin"
    local real_tee real_install
    real_tee="$(command -v tee)"
    real_install="$(command -v install)"
    build_isolated_sysbin "$sysbin"

    rm -f "${sysbin}/tee" "${sysbin}/install"

    cat >"${sysbin}/tee" <<EOF
#!/usr/bin/env sh
if [ "\${1:-}" = "/etc/apt/sources.list.d/docker.sources" ]; then
    cat >"${TEST_HOME}/docker.sources.out"
    exit 0
fi
exec "${real_tee}" "\$@"
EOF
    chmod +x "${sysbin}/tee"

    cat >"${sysbin}/install" <<EOF
#!/usr/bin/env sh
for arg in "\$@"; do
    case "\$arg" in
        /etc/apt/keyrings | /etc/apt/keyrings/docker.asc)
            echo "install \$*" >>"${TEST_HOME}/docker.calls"
            exit 0
            ;;
    esac
done
exec "${real_install}" "\$@"
EOF
    chmod +x "${sysbin}/install"

    cat >"${sysbin}/apt-get" <<EOF
#!/usr/bin/env sh
echo "apt-get \$*" >>"${TEST_HOME}/docker.calls"
exit 0
EOF
    chmod +x "${sysbin}/apt-get"

    cat >"${sysbin}/groupadd" <<EOF
#!/usr/bin/env sh
echo "groupadd \$*" >>"${TEST_HOME}/docker.calls"
exit 0
EOF
    chmod +x "${sysbin}/groupadd"

    cat >"${sysbin}/addgroup" <<EOF
#!/usr/bin/env sh
echo "addgroup \$*" >>"${TEST_HOME}/docker.calls"
exit 0
EOF
    chmod +x "${sysbin}/addgroup"

    cat >"${sysbin}/usermod" <<EOF
#!/usr/bin/env sh
echo "usermod \$*" >>"${TEST_HOME}/docker.calls"
exit 0
EOF
    chmod +x "${sysbin}/usermod"

    cat >"${sysbin}/dpkg-query" <<'EOF'
#!/usr/bin/env sh
exit 1
EOF
    chmod +x "${sysbin}/dpkg-query"

    cat >"${sysbin}/dpkg" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "--print-architecture" ]; then
    echo "amd64"
    exit 0
fi
exit 1
EOF
    chmod +x "${sysbin}/dpkg"

    cat >"${sysbin}/curl" <<'EOF'
#!/usr/bin/env sh
out=""
prev=""
for arg in "$@"; do
    if [ "$prev" = "-o" ]; then
        out="$arg"
    fi
    prev="$arg"
done
if [ -n "$out" ]; then
    printf '%s\n' "FAKE-DOCKER-GPG-KEY" >"$out"
fi
exit 0
EOF
    chmod +x "${sysbin}/curl"

    cat >"${sysbin}/snap" <<'EOF'
#!/usr/bin/env sh
exit 1
EOF
    chmod +x "${sysbin}/snap"

    cat >"${sysbin}/sudo" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "-n" ]; then shift; fi
if [ "${1:-}" = "true" ]; then exit 0; fi
if [ "${1:-}" = "env" ]; then
    shift
    while [ "$#" -gt 0 ]; do
        case "$1" in
            *=*) shift ;;
            *) break ;;
        esac
    done
fi
exec "$@"
EOF
    chmod +x "${sysbin}/sudo"

    run env PATH="$sysbin" DOTFILES_ENV=desktop DOTFILES_PROFILE=full \
        DOTFILES_INSTALL_PACKAGES=true DOTFILES_INSTALL_BINARIES=false \
        DOTFILES_INSTALL_SNAPS=false DOTFILES_NON_INTERACTIVE=true \
        "${REPO_ROOT}/install.sh"
    [ "$status" -eq 0 ]

    if [ ! -f /etc/apt/sources.list.d/docker.sources ] && [ ! -f /etc/apt/sources.list.d/docker.list ]; then
        [ -f "${TEST_HOME}/docker.sources.out" ]
        grep -Fq "URIs: https://download.docker.com/linux/" "${TEST_HOME}/docker.sources.out"
        grep -Fq "Architectures: amd64" "${TEST_HOME}/docker.sources.out"
        grep -Fq "Signed-By: /etc/apt/keyrings/docker.asc" "${TEST_HOME}/docker.sources.out"
        grep -Fq "install -m 0644" "${TEST_HOME}/docker.calls"
    fi
    grep -Fq "apt-get install -y -qq" "${TEST_HOME}/docker.calls"
    grep -Fq "docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin" "${TEST_HOME}/docker.calls"
}

@test "desktop mode skips docker-ce APT install when docker snap is present" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"

    cat >"${sysbin}/apt-get" <<EOF
#!/usr/bin/env sh
echo "apt-get \$*" >>"${TEST_HOME}/docker.calls"
exit 0
EOF
    chmod +x "${sysbin}/apt-get"

    cat >"${sysbin}/dpkg-query" <<'EOF'
#!/usr/bin/env sh
exit 1
EOF
    chmod +x "${sysbin}/dpkg-query"

    cat >"${sysbin}/dpkg" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "--print-architecture" ]; then
    echo "amd64"
    exit 0
fi
exit 1
EOF
    chmod +x "${sysbin}/dpkg"

    cat >"${sysbin}/snap" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "list" ] && [ "${2:-}" = "docker" ]; then
    echo "docker 29.0 latest/stable"
    exit 0
fi
exit 1
EOF
    chmod +x "${sysbin}/snap"

    cat >"${sysbin}/sudo" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "-n" ]; then shift; fi
if [ "${1:-}" = "true" ]; then exit 0; fi
if [ "${1:-}" = "env" ]; then
    shift
    while [ "$#" -gt 0 ]; do
        case "$1" in
            *=*) shift ;;
            *) break ;;
        esac
    done
fi
exec "$@"
EOF
    chmod +x "${sysbin}/sudo"

    run env PATH="$sysbin" DOTFILES_ENV=desktop DOTFILES_PROFILE=full \
        DOTFILES_INSTALL_PACKAGES=true DOTFILES_INSTALL_BINARIES=false \
        DOTFILES_INSTALL_SNAPS=false DOTFILES_NON_INTERACTIVE=true \
        "${REPO_ROOT}/install.sh"
    [ "$status" -eq 0 ]

    grep -Fq "Docker snap is currently installed" "${TEST_HOME}/.dotfiles-install.log"
    run ! grep -Fq "docker-ce" "${TEST_HOME}/docker.calls"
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
    local fake_origin="${TEST_HOME}/remote_origin"
    mkdir -p "$fake_origin"
    cp "${REPO_ROOT}/.chezmoiroot" "$fake_origin/"
    cp -R "${REPO_ROOT}/home" "$fake_origin/"
    cp -R "${REPO_ROOT}/scripts" "$fake_origin/"
    git -C "$fake_origin" init -q -b test-branch
    git -C "$fake_origin" config user.name "Test User"
    git -C "$fake_origin" config user.email "test@example.com"
    git -C "$fake_origin" add -A
    git -C "$fake_origin" commit -q -m "test snapshot"

    local script_body
    script_body="$(cat "${REPO_ROOT}/install.sh")"

    run env DOTFILES_ENV=container sh -c "$script_body" -- \
        --repo "file://${fake_origin}" \
        --branch test-branch \
        --minimal \
        --non-interactive
    [ "$status" -eq 0 ]
    [ -d "${TEST_HOME}/.local/share/chezmoi/.git" ]
    [ -f "${TEST_HOME}/.config/git/config" ]
    [ -f "${TEST_HOME}/.bashrc" ]
}

@test "local install.sh persists sourceDir so chezmoi works without --source" {
    run env DOTFILES_ENV=container "${REPO_ROOT}/install.sh" --minimal --non-interactive
    [ "$status" -eq 0 ]

    run chezmoi source-path
    [ "$status" -eq 0 ]
    [ "$output" = "${REPO_ROOT}/home" ]

    run chezmoi diff
    [ "$status" -eq 0 ]
}

@test "container mode omits ~/.gnupg, ~/.config/fontconfig, and gpg.gitconfig" {
    run env CODESPACES=true "${REPO_ROOT}/install.sh" --profile standard --no-packages --no-binaries
    [ "$status" -eq 0 ]
    [ ! -e "${TEST_HOME}/.gnupg" ]
    [ ! -e "${TEST_HOME}/.config/fontconfig" ]
    [ ! -e "${TEST_HOME}/.config/git/gpg.gitconfig" ]
}

@test "desktop mode deploys fontconfig fallback and install-fonts.sh dry-run succeeds" {
    run env DOTFILES_ENV=desktop "${REPO_ROOT}/install.sh" --minimal --non-interactive
    [ "$status" -eq 0 ]
    [ -f "${TEST_HOME}/.config/fontconfig/conf.d/10-nerd-font-symbols.conf" ]
    grep -Fq "Symbols Nerd Font Mono" "${TEST_HOME}/.config/fontconfig/conf.d/10-nerd-font-symbols.conf"

    run bash "${REPO_ROOT}/scripts/install-fonts.sh" --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"JetBrainsMono"* ]]
    [[ "$output" == *"NerdFontsSymbolsOnly"* ]]
}

@test "desktop mode without key.txt skips GPG import cleanly" {
    run env DOTFILES_ENV=desktop "${REPO_ROOT}/install.sh" --profile full --no-packages --no-binaries --no-snaps --non-interactive
    [ "$status" -eq 0 ]
    [ ! -e "${TEST_HOME}/.config/git/gpg.gitconfig" ]
    if command -v gpg >/dev/null 2>&1; then
        grep -Fq "Age identity not found" "${TEST_HOME}/.dotfiles-install.log"
    else
        grep -Fq "gpg not found" "${TEST_HOME}/.dotfiles-install.log"
    fi
}

@test "isolated age+gpg round-trip imports key in memory and enables git signing without plaintext files" {
    if ! command -v gpg >/dev/null 2>&1; then
        skip "gpg not installed"
    fi

    local work="${TEST_HOME}/gpg_work"
    local src_gnupg="${work}/src_gnupg"
    local dst_gnupg="${TEST_HOME}/.gnupg"
    local fake_repo="${work}/repo"
    mkdir -p "$src_gnupg" "$dst_gnupg" "$fake_repo"
    chmod 700 "$src_gnupg" "$dst_gnupg"

    # Generate a throwaway GPG keypair (no passphrase) and export pub/priv/ownertrust
    GNUPGHOME="$src_gnupg" gpg --batch --passphrase '' --quick-generate-key "Test User <test@example.com>" rsa2048 sign 0
    local test_fpr test_keyid
    test_fpr="$(GNUPGHOME="$src_gnupg" gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/{print $10; exit}')"
    test_keyid="${test_fpr: -16}"
    GNUPGHOME="$src_gnupg" gpg --armor --export "$test_fpr" >"${work}/pub.asc"
    GNUPGHOME="$src_gnupg" gpg --batch --armor --export-secret-keys "$test_fpr" >"${work}/priv.asc"
    GNUPGHOME="$src_gnupg" gpg --export-ownertrust >"${work}/trust.txt"

    # Generate a throwaway age keypair
    mkdir -p "${TEST_HOME}/.config/chezmoi"
    chmod 700 "${TEST_HOME}/.config/chezmoi"
    chezmoi age-keygen -o "${TEST_HOME}/.config/chezmoi/key.txt" >/dev/null
    chmod 600 "${TEST_HOME}/.config/chezmoi/key.txt"
    local recipient
    recipient="$(grep -o 'age1[0-9a-z]*' "${TEST_HOME}/.config/chezmoi/key.txt" | head -n 1)"

    # Build a minimal temp repo using our real run_after_55-setup-gpg.sh.tmpl
    mkdir -p "${fake_repo}/home/.chezmoiscripts" "${fake_repo}/secrets/gpg"
    printf 'home\n' >"${fake_repo}/.chezmoiroot"
    cp "${REPO_ROOT}/home/.chezmoiscripts/run_after_55-setup-gpg.sh.tmpl" "${fake_repo}/home/.chezmoiscripts/"
    cat >"${fake_repo}/home/.chezmoi.toml.tmpl" <<EOF
encryption = "age"
[age]
    identity = "{{ joinPath .chezmoi.homeDir ".config/chezmoi/key.txt" }}"
    recipient = "${recipient}"
[data]
    env = "desktop"
    is_container = false
    is_wsl = false
    is_desktop = true
    profile = "full"
    gpg_key_id = "${test_keyid}"
    log_file = "{{ joinPath .chezmoi.homeDir ".dotfiles-install.log" }}"
EOF

    local enc_cfg="${work}/enc.toml"
    cat >"$enc_cfg" <<EOF
encryption = "age"
[age]
    identity = "${TEST_HOME}/.config/chezmoi/key.txt"
    recipient = "${recipient}"
EOF
    chezmoi encrypt --config "$enc_cfg" -o "${fake_repo}/secrets/gpg/public_key.asc.age" "${work}/pub.asc"
    chezmoi encrypt --config "$enc_cfg" -o "${fake_repo}/secrets/gpg/private_key.asc.age" "${work}/priv.asc"
    chezmoi encrypt --config "$enc_cfg" -o "${fake_repo}/secrets/gpg/ownertrust.txt.age" "${work}/trust.txt"
    rm -f "${work}/pub.asc" "${work}/priv.asc" "${work}/trust.txt"

    run env GNUPGHOME="$dst_gnupg" chezmoi init --source "$fake_repo" --apply --force
    [ "$status" -eq 0 ]

    # Secret key imported with ultimate trust and git signing enabled
    run env GNUPGHOME="$dst_gnupg" gpg --list-secret-keys "$test_keyid"
    [ "$status" -eq 0 ]
    run env GNUPGHOME="$dst_gnupg" gpg --check-trustdb
    run env GNUPGHOME="$dst_gnupg" gpg --list-keys --with-colons "$test_keyid"
    [[ "$output" == *"u:"* ]]
    [ -f "${TEST_HOME}/.config/git/gpg.gitconfig" ]
    grep -Fq "signingkey = ${test_keyid}" "${TEST_HOME}/.config/git/gpg.gitconfig"
    grep -Fq "gpgsign = true" "${TEST_HOME}/.config/git/gpg.gitconfig"

    # Zero plaintext .asc files anywhere under TEST_HOME
    run find "$TEST_HOME" -maxdepth 4 -name '*.asc'
    [ -z "$output" ]
}
