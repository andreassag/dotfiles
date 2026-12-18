#!/usr/bin/env bats

load test_helper

setup() {
    setup_test_home
}

teardown() {
    teardown_test_home
}

@test "interactive bash loads shell/bashrc cleanly" {
    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    run bash -ic 'alias gs >/dev/null && declare -F mkcd >/dev/null && echo "ok:$PAGER"'
    [ "$status" -eq 0 ]
    [[ "$output" == *"ok:less"* ]]
}

@test "interactive zsh loads shell/zshrc cleanly when zsh is installed" {
    if ! command -v zsh >/dev/null 2>&1; then
        skip "zsh is not installed in this container"
    fi

    run "${REPO_ROOT}/install.sh" --minimal
    [ "$status" -eq 0 ]

    run zsh -ic 'alias gs >/dev/null && whence -f mkcd >/dev/null && echo "ok:$PAGER"'
    [ "$status" -eq 0 ]
    [[ "$output" == *"ok:less"* ]]
}

@test "non-interactive bash sourcing shell/bashrc returns immediately" {
    run bash -c "source '${REPO_ROOT}/shell/bashrc'; alias gs 2>/dev/null || echo 'no-alias'"
    [ "$status" -eq 0 ]
    [ "$output" = "no-alias" ]
}

@test "smart editor detection selects code --wait in Codespaces and falls back cleanly" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"
    create_stub_bin "$sysbin" "code" "exit 0"
    create_stub_bin "$sysbin" "nano" "exit 0"

    run env PATH="$sysbin" CODESPACES="true" bash -c "source '${REPO_ROOT}/shell/env.sh'; echo \"\$EDITOR\""
    [ "$status" -eq 0 ]
    [ "$output" = "code --wait" ]

    rm -f "${sysbin}/code"
    run env PATH="$sysbin" bash -c "source '${REPO_ROOT}/shell/env.sh'; echo \"\$EDITOR\""
    [ "$status" -eq 0 ]
    [ "$output" = "nano" ]

    create_stub_bin "$sysbin" "nvim" "exit 0"
    run env PATH="$sysbin" bash -c "source '${REPO_ROOT}/shell/env.sh'; echo \"\$EDITOR\""
    [ "$status" -eq 0 ]
    [ "$output" = "nvim" ]
}

@test "mkcd creates nested directories and changes working directory" {
    run bash -c "source '${REPO_ROOT}/shell/functions.sh'; cd '${TEST_HOME}' && mkcd a/b/c && pwd"
    [ "$status" -eq 0 ]
    [ "$output" = "${TEST_HOME}/a/b/c" ]
}

@test "extract unpacks tar.gz archives and fails on missing files" {
    local work="${TEST_HOME}/archive_work"
    mkdir -p "${work}/src"
    echo "hello dotfiles" >"${work}/src/hello.txt"
    tar -czf "${work}/sample.tar.gz" -C "${work}/src" hello.txt

    mkdir -p "${work}/out"
    run bash -c "source '${REPO_ROOT}/shell/functions.sh'; cd '${work}/out' && extract '${work}/sample.tar.gz' && cat hello.txt"
    [ "$status" -eq 0 ]
    [ "$output" = "hello dotfiles" ]

    run bash -c "source '${REPO_ROOT}/shell/functions.sh'; extract '${work}/missing.tar.gz'"
    [ "$status" -ne 0 ]
}

@test "docker and kubectl aliases are guarded by command existence" {
    local sysbin="${TEST_HOME}/sysbin"
    build_isolated_sysbin "$sysbin"

    run env PATH="$sysbin" bash -c "source '${REPO_ROOT}/shell/aliases.sh'; alias dps 2>/dev/null || echo 'no-docker'; alias kgp 2>/dev/null || echo 'no-kubectl'"
    [ "$status" -eq 0 ]
    [[ "$output" == *"no-docker"* ]]
    [[ "$output" == *"no-kubectl"* ]]

    create_stub_bin "$sysbin" "docker" "exit 0"
    create_stub_bin "$sysbin" "kubectl" "exit 0"

    run env PATH="$sysbin" bash -c "source '${REPO_ROOT}/shell/aliases.sh'; alias dps >/dev/null && alias kgp >/dev/null && echo 'guarded-ok'"
    [ "$status" -eq 0 ]
    [ "$output" = "guarded-ok" ]
}
