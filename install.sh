#!/bin/sh
set -eu

DEFAULT_REPO_URL="https://github.com/andreassag/dotfiles.git"

REPO_URL="${DOTFILES_REPO:-$DEFAULT_REPO_URL}"
BRANCH="${DOTFILES_BRANCH:-}"
TARGET_DIR="${DOTFILES_SOURCE_DIR:-}"
FORCE_REMOTE=false

PROFILE=""
INSTALL_PACKAGES=""
INSTALL_BINARIES=""
INSTALL_SNAPS=""
NON_INTERACTIVE=""
UPGRADE_BINARIES=""
DRY_RUN=false
LOG_FILE="${HOME}/.dotfiles-install.log"

LOCAL_REPO_DIR=""
CHEZMOI_BIN=""
_DRY_TMPDIR=""

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_write() {
    _level="$1"
    _color="$2"
    _msg="$3"
    _ts="$(date '+%Y-%m-%d %H:%M:%S')"

    if [ "$_level" = "ERROR" ] || [ "$_level" = "WARN" ]; then
        printf '%b[%s]%b %s\n' "$_color" "$_level" "$NC" "$_msg" >&2
    else
        printf '%b[%s]%b %s\n' "$_color" "$_level" "$NC" "$_msg"
    fi

    if [ "$DRY_RUN" != "true" ]; then
        mkdir -p "$(dirname -- "$LOG_FILE")" 2>/dev/null || true
        printf '[%s] [%s] %s\n' "$_ts" "$_level" "$_msg" >>"$LOG_FILE" 2>/dev/null || true
    fi
}

log_info() { log_write "INFO" "$GREEN" "$1"; }
log_warn() { log_write "WARN" "$YELLOW" "$1"; }
log_error() { log_write "ERROR" "$RED" "$1"; }
log_dry() { log_write "DRY-RUN" "$BLUE" "$1"; }

usage() {
    cat <<EOF
Usage: install.sh [OPTIONS]

Install and apply Debian/Ubuntu dotfiles via chezmoi for Codespaces,
Dev Containers, WSL2, and native desktop machines.

Works both from a local clone (./install.sh) and remotely:
  sh -c "\$(curl -fsLS https://raw.githubusercontent.com/andreassag/dotfiles/main/install.sh)" -- [OPTIONS]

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
  --repo <url>         Git repo URL for remote bootstrap (default: andreassag/dotfiles)
  --branch <ref>       Branch or tag to checkout during remote bootstrap
  --dir <path>         Target source directory for remote bootstrap (default: ~/.local/share/chezmoi)
  --dry-run            Preview planned actions without modifying \$HOME
  --log-file <path>    Write install log to <path> (default: ~/.dotfiles-install.log)
  -h, --help           Show this help message
EOF
}

require_arg() {
    if [ "$2" -lt 2 ]; then
        log_error "Missing value for $1"
        exit 1
    fi
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --profile)
                require_arg "$1" "$#"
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
            --repo)
                require_arg "$1" "$#"
                REPO_URL="$2"
                FORCE_REMOTE=true
                shift 2
                ;;
            --branch)
                require_arg "$1" "$#"
                BRANCH="$2"
                shift 2
                ;;
            --dir)
                require_arg "$1" "$#"
                TARGET_DIR="$2"
                shift 2
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --log-file)
                require_arg "$1" "$#"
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

    if [ -n "$PROFILE" ]; then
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
    [ -n "$PROFILE" ] && export DOTFILES_PROFILE="$PROFILE"
    [ -n "$INSTALL_PACKAGES" ] && export DOTFILES_INSTALL_PACKAGES="$INSTALL_PACKAGES"
    [ -n "$INSTALL_BINARIES" ] && export DOTFILES_INSTALL_BINARIES="$INSTALL_BINARIES"
    [ -n "$INSTALL_SNAPS" ] && export DOTFILES_INSTALL_SNAPS="$INSTALL_SNAPS"
    [ -n "$NON_INTERACTIVE" ] && export DOTFILES_NON_INTERACTIVE="$NON_INTERACTIVE"
    [ -n "$UPGRADE_BINARIES" ] && export DOTFILES_UPGRADE_BINARIES="$UPGRADE_BINARIES"
    export DOTFILES_LOG_FILE="$LOG_FILE"
}

detect_local_repo() {
    LOCAL_REPO_DIR=""
    if [ "$FORCE_REMOTE" = "true" ]; then
        return 0
    fi
    if [ -n "${0:-}" ] && [ -f "$0" ]; then
        _script_dir="$(CDPATH='' cd -P -- "$(dirname -- "$0")" && pwd -P)"
        if [ -f "${_script_dir}/.chezmoiroot" ]; then
            LOCAL_REPO_DIR="$_script_dir"
        fi
    fi
}

is_headless() {
    if [ "${DOTFILES_NON_INTERACTIVE:-}" = "true" ] || [ "${DOTFILES_NON_INTERACTIVE:-}" = "1" ]; then
        return 0
    fi
    if [ "${CODESPACES:-}" = "true" ] || [ "${REMOTE_CONTAINERS:-}" = "true" ] || [ -n "${CI:-}" ]; then
        return 0
    fi
    if [ ! -t 0 ]; then
        return 0
    fi
    return 1
}

ensure_downloader() {
    if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
        return 0
    fi
    if ! command -v apt-get >/dev/null 2>&1; then
        log_error "Neither curl nor wget is installed, and apt-get is unavailable."
        exit 1
    fi

    if [ "$(id -u)" -eq 0 ]; then
        log_info "Installing curl and ca-certificates via apt-get"
        env DEBIAN_FRONTEND=noninteractive apt-get update -qq
        env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        log_info "Installing curl and ca-certificates via apt-get"
        sudo -n env DEBIAN_FRONTEND=noninteractive apt-get update -qq
        sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates
    elif command -v sudo >/dev/null 2>&1 && ! is_headless; then
        log_info "Installing curl and ca-certificates via apt-get"
        sudo env DEBIAN_FRONTEND=noninteractive apt-get update -qq
        sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates
    else
        log_error "Neither curl nor wget is installed, and privilege escalation is unavailable."
        exit 1
    fi
}

download_stdout() {
    _url="$1"
    if command -v curl >/dev/null 2>&1; then
        curl -fsLS "$_url"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO- "$_url"
    else
        log_error "No download tool available (curl or wget)."
        exit 1
    fi
}

find_chezmoi() {
    CHEZMOI_BIN=""
    if command -v chezmoi >/dev/null 2>&1; then
        CHEZMOI_BIN="$(command -v chezmoi)"
        return 0
    fi
    if [ -x "${HOME}/.local/bin/chezmoi" ]; then
        CHEZMOI_BIN="${HOME}/.local/bin/chezmoi"
        return 0
    fi
    return 1
}

prepend_local_bin_path() {
    case ":${PATH}:" in
        *":${HOME}/.local/bin:"*) ;;
        *)
            PATH="${HOME}/.local/bin:${PATH}"
            export PATH
            ;;
    esac
}

ensure_chezmoi() {
    if find_chezmoi; then
        prepend_local_bin_path
        return 0
    fi

    ensure_downloader
    _bin_dir="${HOME}/.local/bin"
    log_info "Installing chezmoi into ${_bin_dir}"
    mkdir -p "$_bin_dir"
    download_stdout "https://get.chezmoi.io" | sh -s -- -b "$_bin_dir" >/dev/null
    CHEZMOI_BIN="${_bin_dir}/chezmoi"
    prepend_local_bin_path

    if [ ! -x "$CHEZMOI_BIN" ]; then
        log_error "Failed to install chezmoi into ${_bin_dir}."
        exit 1
    fi
}

cleanup_dry_tmpdir() {
    if [ -n "${_DRY_TMPDIR:-}" ] && [ -d "$_DRY_TMPDIR" ]; then
        rm -rf "$_DRY_TMPDIR"
    fi
}

run_dry() {
    export DOTFILES_NON_INTERACTIVE="true"

    if ! find_chezmoi; then
        log_dry "Would install chezmoi into ${HOME}/.local/bin"
        if [ -n "$LOCAL_REPO_DIR" ]; then
            log_dry "Would run: chezmoi init --source=${LOCAL_REPO_DIR} --apply"
        else
            log_dry "Would run: chezmoi init --apply ${REPO_URL}${BRANCH:+ (branch=${BRANCH})}${TARGET_DIR:+ (dir=${TARGET_DIR})}"
        fi
        log_dry "Profile override: ${DOTFILES_PROFILE:-auto}"
        log_dry "No files in ${HOME} were modified."
        return 0
    fi

    prepend_local_bin_path
    _DRY_TMPDIR="$(mktemp -d)"
    trap cleanup_dry_tmpdir EXIT

    _cfg="${_DRY_TMPDIR}/chezmoi.toml"
    _state="${_DRY_TMPDIR}/chezmoistate.boltdb"
    _cache="${_DRY_TMPDIR}/cache"

    if [ -n "$LOCAL_REPO_DIR" ]; then
        _source_dir="$LOCAL_REPO_DIR"
        log_dry "Initializing isolated chezmoi preview from ${_source_dir}"
        "$CHEZMOI_BIN" init \
            --config "$_cfg" \
            --persistent-state "$_state" \
            --cache "$_cache" \
            --source "$_source_dir"
    else
        _source_dir="${_DRY_TMPDIR}/source"
        log_dry "Initializing isolated chezmoi preview from ${REPO_URL}${BRANCH:+ (branch=${BRANCH})}"
        set -- init \
            --config "$_cfg" \
            --persistent-state "$_state" \
            --cache "$_cache" \
            --source "$_source_dir"
        if [ -n "$BRANCH" ]; then
            set -- "$@" --branch "$BRANCH"
        fi
        set -- "$@" "$REPO_URL"
        "$CHEZMOI_BIN" "$@"
    fi

    log_dry "Previewing chezmoi apply changes (no files in ${HOME} will be modified):"
    "$CHEZMOI_BIN" apply --dry-run --verbose --force \
        --config "$_cfg" \
        --persistent-state "$_state" \
        --cache "$_cache" \
        --source "$_source_dir"
    log_dry "Dry run complete; ${HOME} was left untouched."
}

main() {
    parse_args "$@"
    export_overrides
    detect_local_repo

    if [ "$DRY_RUN" = "true" ]; then
        run_dry
        return 0
    fi

    _start_sec="$(date +%s)"
    if [ -n "$LOCAL_REPO_DIR" ]; then
        log_info "Starting dotfiles bootstrap via chezmoi (source=${LOCAL_REPO_DIR}, profile=${DOTFILES_PROFILE:-auto})"
    else
        log_info "Starting remote dotfiles bootstrap via chezmoi (repo=${REPO_URL}${BRANCH:+, branch=${BRANCH}}, profile=${DOTFILES_PROFILE:-auto})"
    fi

    ensure_chezmoi
    _version="$("$CHEZMOI_BIN" --version 2>/dev/null | head -n 1 || true)"
    log_info "Using chezmoi: ${CHEZMOI_BIN} (${_version})"

    if [ -n "$LOCAL_REPO_DIR" ]; then
        set -- init --source "$LOCAL_REPO_DIR" --apply
    else
        set -- init --apply
        if [ -n "$TARGET_DIR" ]; then
            set -- "$@" --source "$TARGET_DIR"
        fi
        if [ -n "$BRANCH" ]; then
            set -- "$@" --branch "$BRANCH"
        fi
    fi

    if is_headless; then
        set -- "$@" --force
    fi

    if [ -z "$LOCAL_REPO_DIR" ]; then
        set -- "$@" "$REPO_URL"
    fi

    "$CHEZMOI_BIN" "$@"

    _elapsed=$(($(date +%s) - _start_sec))
    log_info "Completed chezmoi bootstrap in ${_elapsed}s"
    log_info "Install log written to ${LOG_FILE}"
    log_info "Restart your shell or run: source ~/.bashrc (or ~/.zshrc)"
}

main "$@"
