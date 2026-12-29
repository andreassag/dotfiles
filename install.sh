#!/usr/bin/env bash

set -euo pipefail

DOTFILES_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

PROFILE=""
INSTALL_PACKAGES=""
INSTALL_BINARIES=""
INSTALL_SNAPS=""
NON_INTERACTIVE=""
UPGRADE_BINARIES=""
DRY_RUN=false
LOG_FILE="${HOME}/.dotfiles-install.log"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_write() {
    local level="$1"
    local color="$2"
    local msg="$3"
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"

    if [[ "$level" == "ERROR" || "$level" == "WARN" ]]; then
        printf '%b[%s]%b %s\n' "$color" "$level" "$NC" "$msg" >&2
    else
        printf '%b[%s]%b %s\n' "$color" "$level" "$NC" "$msg"
    fi

    if [[ "$DRY_RUN" != "true" ]]; then
        mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
        printf '[%s] [%s] %s\n' "$ts" "$level" "$msg" >>"$LOG_FILE" 2>/dev/null || true
    fi
}

log_info() { log_write "INFO" "$GREEN" "$1"; }
log_warn() { log_write "WARN" "$YELLOW" "$1"; }
log_error() { log_write "ERROR" "$RED" "$1"; }
log_dry() { log_write "DRY-RUN" "$BLUE" "$1"; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Bootstrap and apply unified Debian/Ubuntu dotfiles via chezmoi for
Codespaces, Dev Containers, WSL2, and native desktop machines.

Options:
  --profile <name>     Profile override: minimal, standard, or full
                       (default: standard in containers, full on WSL2/desktop)
  --minimal            Shortcut for --profile minimal (configs only, no installs)
  --no-packages        Skip apt package installation
  --no-binaries        Skip GitHub Release binary fallbacks and uv installation
  --no-snaps           Skip desktop snap installation
  --non-interactive    Run headlessly without interactive prompts
  --headless           Alias for --non-interactive
  --upgrade            Upgrade binaries already managed inside ~/.local/bin
  --dry-run            Preview planned actions without modifying \$HOME
  --log-file <path>    Write install log to <path> (default: ~/.dotfiles-install.log)
  -h, --help           Show this help message
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --profile)
                [[ $# -ge 2 ]] || {
                    log_error "Missing value for --profile"
                    exit 1
                }
                PROFILE="$2"
                shift 2
                ;;
            --minimal)
                PROFILE="minimal"
                shift
                ;;
            --no-packages)
                INSTALL_PACKAGES="false"
                shift
                ;;
            --no-binaries)
                INSTALL_BINARIES="false"
                shift
                ;;
            --no-snaps)
                INSTALL_SNAPS="false"
                shift
                ;;
            --non-interactive | --headless)
                NON_INTERACTIVE="true"
                shift
                ;;
            --upgrade)
                UPGRADE_BINARIES="true"
                shift
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --log-file)
                [[ $# -ge 2 ]] || {
                    log_error "Missing value for --log-file"
                    exit 1
                }
                LOG_FILE="$2"
                shift 2
                ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                usage >&2
                exit 1
                ;;
        esac
    done

    if [[ -n "$PROFILE" ]]; then
        case "$PROFILE" in
            minimal | standard | full) ;;
            *)
                log_error "Invalid profile '$PROFILE'. Expected: minimal, standard, or full."
                exit 1
                ;;
        esac
    fi
}

export_overrides() {
    [[ -n "$PROFILE" ]] && export DOTFILES_PROFILE="$PROFILE"
    [[ -n "$INSTALL_PACKAGES" ]] && export DOTFILES_INSTALL_PACKAGES="$INSTALL_PACKAGES"
    [[ -n "$INSTALL_BINARIES" ]] && export DOTFILES_INSTALL_BINARIES="$INSTALL_BINARIES"
    [[ -n "$INSTALL_SNAPS" ]] && export DOTFILES_INSTALL_SNAPS="$INSTALL_SNAPS"
    [[ -n "$NON_INTERACTIVE" ]] && export DOTFILES_NON_INTERACTIVE="$NON_INTERACTIVE"
    [[ -n "$UPGRADE_BINARIES" ]] && export DOTFILES_UPGRADE_BINARIES="$UPGRADE_BINARIES"
    export DOTFILES_LOG_FILE="$LOG_FILE"
}

find_chezmoi() {
    if command -v chezmoi >/dev/null 2>&1; then
        command -v chezmoi
        return 0
    fi
    if [[ -x "${HOME}/.local/bin/chezmoi" ]]; then
        printf '%s\n' "${HOME}/.local/bin/chezmoi"
        return 0
    fi
    return 1
}

ensure_chezmoi() {
    local bin
    if bin="$(find_chezmoi)"; then
        printf '%s\n' "$bin"
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        log_error "curl is required to install chezmoi."
        exit 1
    fi

    local bin_dir="${HOME}/.local/bin"
    log_info "Installing chezmoi into ${bin_dir}"
    mkdir -p "$bin_dir"
    sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$bin_dir" >/dev/null
    printf '%s\n' "${bin_dir}/chezmoi"
}

is_headless() {
    if [[ "${DOTFILES_NON_INTERACTIVE:-}" == "true" || "${DOTFILES_NON_INTERACTIVE:-}" == "1" ]]; then
        return 0
    fi
    if [[ "${CODESPACES:-}" == "true" || "${REMOTE_CONTAINERS:-}" == "true" || -n "${CI:-}" ]]; then
        return 0
    fi
    if [[ ! -t 0 ]]; then
        return 0
    fi
    return 1
}

run_dry() {
    local chezmoi_bin
    export DOTFILES_NON_INTERACTIVE="true"

    if ! chezmoi_bin="$(find_chezmoi)"; then
        log_dry "Would install chezmoi into ${HOME}/.local/bin"
        log_dry "Would run: chezmoi init --source=${DOTFILES_DIR} --apply"
        log_dry "Profile override: ${DOTFILES_PROFILE:-auto}"
        log_dry "No files in ${HOME} were modified."
        return 0
    fi

    local tmpdir
    tmpdir="$(mktemp -d)"
    # shellcheck disable=SC2064
    trap "rm -rf '${tmpdir}'" EXIT

    local -a state_args=(
        --config "${tmpdir}/chezmoi.toml"
        --persistent-state "${tmpdir}/chezmoistate.boltdb"
        --cache "${tmpdir}/cache"
        --source "$DOTFILES_DIR"
    )

    log_dry "Initializing isolated chezmoi preview from ${DOTFILES_DIR}"
    "$chezmoi_bin" init "${state_args[@]}"
    log_dry "Previewing chezmoi apply changes (no files in ${HOME} will be modified):"
    "$chezmoi_bin" apply --dry-run --verbose --force "${state_args[@]}"
    log_dry "Dry run complete; ${HOME} was left untouched."
}

main() {
    parse_args "$@"
    export_overrides

    if [[ "$DRY_RUN" == "true" ]]; then
        run_dry
        return 0
    fi

    local start_sec=$SECONDS
    log_info "Starting dotfiles bootstrap via chezmoi (source=${DOTFILES_DIR}, profile=${DOTFILES_PROFILE:-auto})"

    local chezmoi_bin
    chezmoi_bin="$(ensure_chezmoi)"
    log_info "Using chezmoi: ${chezmoi_bin} ($("$chezmoi_bin" --version 2>/dev/null | head -n 1 || true))"

    local -a init_args=(--source="$DOTFILES_DIR" --apply)
    if is_headless; then
        init_args+=(--force)
    fi

    "$chezmoi_bin" init "${init_args[@]}"

    local elapsed=$((SECONDS - start_sec))
    log_info "Completed chezmoi bootstrap in ${elapsed}s"
    log_info "Install log written to ${LOG_FILE}"
    log_info "Restart your shell or run: source ~/.bashrc (or ~/.zshrc)"
}

main "$@"
