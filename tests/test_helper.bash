# Shared Bats test helpers

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

setup_test_home() {
    ORIG_HOME="$HOME"
    ORIG_PATH="$PATH"
    TEST_HOME="$(mktemp -d)"
    export HOME="$TEST_HOME"
    unset CODESPACES REMOTE_CONTAINERS TERM_PROGRAM VSCODE_IPC_HOOK_CLI CI
    unset DOTFILES_ENV DOTFILES_PROFILE DOTFILES_INSTALL_PACKAGES DOTFILES_INSTALL_BINARIES
    unset DOTFILES_INSTALL_SNAPS DOTFILES_NON_INTERACTIVE DOTFILES_UPGRADE_BINARIES DOTFILES_LOG_FILE
    unset DOTFILES_KEEP_EDITOR GALLIUM_DRIVER
}

teardown_test_home() {
    export HOME="$ORIG_HOME"
    export PATH="$ORIG_PATH"
    if [[ -n "${TEST_HOME:-}" && -d "$TEST_HOME" ]]; then
        rm -rf "$TEST_HOME"
    fi
}

create_stub_bin() {
    local dir="$1"
    local name="$2"
    local body="${3:-exit 0}"
    mkdir -p "$dir"
    cat >"${dir}/${name}" <<EOF
#!/usr/bin/env sh
${body}
EOF
    chmod +x "${dir}/${name}"
}

# Build a clean PATH directory containing core utilities without host extras like fd/bat/nvim/docker/kubectl/snap
build_isolated_sysbin() {
    local target_dir="$1"
    mkdir -p "$target_dir"
    local cmd resolved
    for cmd in bash sh env dirname basename mkdir ln rm mv cp cat touch grep sed date readlink id uname git mktemp chmod tr head tail find awk ls cmp stat wc tee install chezmoi getent; do
        resolved="$(command -v "$cmd" 2>/dev/null || true)"
        if [[ -n "$resolved" && ! -e "${target_dir}/${cmd}" ]]; then
            ln -s "$resolved" "${target_dir}/${cmd}"
        fi
    done
}
