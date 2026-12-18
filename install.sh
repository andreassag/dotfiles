#!/usr/bin/env bash

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PROFILE="standard"
INSTALL_PACKAGES=true
INSTALL_BINARIES=true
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

Install dotfiles non-destructively for Codespaces, devcontainers, and Linux shells.

Options:
  --profile <name>   Installation profile: minimal, standard (default), full
  --minimal          Shortcut for --profile minimal (configs & symlinks only)
  --no-packages      Skip OS package manager installation
  --no-binaries      Skip prebuilt GitHub Release binary installation
  --dry-run          Preview actions without modifying any files
  --log-file <path>  Write install log to <path> (default: ~/.dotfiles-install.log)
  -h, --help         Show this help message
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
                INSTALL_PACKAGES=false
                shift
                ;;
            --no-binaries)
                INSTALL_BINARIES=false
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

    case "$PROFILE" in
        minimal)
            INSTALL_PACKAGES=false
            INSTALL_BINARIES=false
            ;;
        standard | full) ;;
        *)
            log_error "Invalid profile '$PROFILE'. Expected: minimal, standard, or full."
            exit 1
            ;;
    esac
}

run_step() {
    local step_name="$1"
    shift
    local start_sec=$SECONDS
    "$@"
    local elapsed=$((SECONDS - start_sec))
    log_info "Completed ${step_name} in ${elapsed}s"
}

can_escalate() {
    if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
        return 0
    fi
    if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        return 0
    fi
    return 1
}

run_privileged() {
    if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo -n "$@"
    else
        return 1
    fi
}

detect_package_manager() {
    if command -v apt-get >/dev/null 2>&1; then
        printf '%s\n' "apt"
    elif command -v dnf >/dev/null 2>&1; then
        printf '%s\n' "dnf"
    elif command -v yum >/dev/null 2>&1; then
        printf '%s\n' "yum"
    elif command -v zypper >/dev/null 2>&1; then
        printf '%s\n' "zypper"
    elif command -v apk >/dev/null 2>&1; then
        printf '%s\n' "apk"
    elif command -v pacman >/dev/null 2>&1; then
        printf '%s\n' "pacman"
    else
        printf '%s\n' "unknown"
    fi
}

is_package_installed() {
    local pkg_manager="$1"
    local pkg="$2"

    case "$pkg_manager" in
        apt)
            dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"
            ;;
        dnf | yum | zypper)
            rpm -q "$pkg" >/dev/null 2>&1 || rpm -q --whatprovides "$pkg" >/dev/null 2>&1
            ;;
        apk)
            apk info -e "$pkg" >/dev/null 2>&1
            ;;
        pacman)
            pacman -Q "$pkg" >/dev/null 2>&1
            ;;
        *)
            return 1
            ;;
    esac
}

get_profile_packages() {
    local pkg_manager="$1"
    local -a packages=(
        "git"
        "curl"
        "wget"
        "htop"
        "tree"
        "jq"
        "unzip"
        "tmux"
        "ripgrep"
        "bat"
        "fzf"
        "direnv"
        "bash-completion"
    )

    case "$pkg_manager" in
        apt | dnf | yum)
            packages+=("fd-find")
            ;;
        zypper | apk | pacman)
            packages+=("fd")
            ;;
    esac

    if [[ "$PROFILE" == "full" ]]; then
        case "$pkg_manager" in
            apt)
                packages+=("build-essential" "vim" "neovim")
                ;;
            dnf | yum | zypper)
                packages+=("gcc" "gcc-c++" "make" "vim-enhanced" "neovim")
                ;;
            apk)
                packages+=("build-base" "vim" "neovim")
                ;;
            pacman)
                packages+=("base-devel" "vim" "neovim")
                ;;
        esac
    fi

    printf '%s\n' "${packages[@]}"
}

install_single_package() {
    local pkg_manager="$1"
    local pkg="$2"

    case "$pkg_manager" in
        apt)
            run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
                -o Dpkg::Options::=--force-confdef \
                -o Dpkg::Options::=--force-confold \
                "$pkg"
            ;;
        dnf)
            run_privileged dnf install -y -q "$pkg"
            ;;
        yum)
            run_privileged yum install -y -q "$pkg"
            ;;
        zypper)
            run_privileged zypper --non-interactive install -y "$pkg"
            ;;
        apk)
            run_privileged apk add --no-cache "$pkg"
            ;;
        pacman)
            run_privileged pacman -S --noconfirm --needed "$pkg"
            ;;
    esac
}

install_os_packages() {
    if [[ "$INSTALL_PACKAGES" != "true" ]]; then
        log_info "Skipping OS package installation"
        return 0
    fi

    local pkg_manager
    pkg_manager="$(detect_package_manager)"
    if [[ "$pkg_manager" == "unknown" ]]; then
        log_warn "Could not detect a supported package manager; skipping OS packages"
        return 0
    fi

    local -a desired=()
    local -a missing=()
    local pkg
    while IFS= read -r pkg; do
        [[ -n "$pkg" ]] && desired+=("$pkg")
    done < <(get_profile_packages "$pkg_manager")

    for pkg in "${desired[@]}"; do
        if ! is_package_installed "$pkg_manager" "$pkg"; then
            missing+=("$pkg")
        fi
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
        log_info "All ${#desired[@]} requested ${pkg_manager} packages are already installed; skipping package manager update"
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_dry "Would install missing ${pkg_manager} packages: ${missing[*]}"
        return 0
    fi

    if ! can_escalate; then
        log_warn "Root or passwordless sudo unavailable; skipping ${pkg_manager} install of: ${missing[*]}"
        return 0
    fi

    log_info "Installing ${#missing[@]} missing packages via ${pkg_manager}: ${missing[*]}"

    case "$pkg_manager" in
        apt)
            run_privileged env DEBIAN_FRONTEND=noninteractive apt-get update -qq
            if ! run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
                -o Dpkg::Options::=--force-confdef \
                -o Dpkg::Options::=--force-confold \
                "${missing[@]}"; then
                log_warn "Batch apt install encountered unavailable packages; retrying individually"
                for pkg in "${missing[@]}"; do
                    install_single_package "$pkg_manager" "$pkg" || log_warn "Could not install apt package '${pkg}'; continuing"
                done
            fi
            ;;
        dnf)
            if ! run_privileged dnf install -y -q "${missing[@]}"; then
                log_warn "Batch dnf install encountered errors; retrying individually"
                for pkg in "${missing[@]}"; do
                    install_single_package "$pkg_manager" "$pkg" || log_warn "Could not install dnf package '${pkg}'; continuing"
                done
            fi
            ;;
        yum)
            if ! run_privileged yum install -y -q "${missing[@]}"; then
                log_warn "Batch yum install encountered errors; retrying individually"
                for pkg in "${missing[@]}"; do
                    install_single_package "$pkg_manager" "$pkg" || log_warn "Could not install yum package '${pkg}'; continuing"
                done
            fi
            ;;
        zypper)
            run_privileged zypper --non-interactive refresh -q || true
            if ! run_privileged zypper --non-interactive install -y "${missing[@]}"; then
                for pkg in "${missing[@]}"; do
                    install_single_package "$pkg_manager" "$pkg" || log_warn "Could not install zypper package '${pkg}'; continuing"
                done
            fi
            ;;
        apk)
            run_privileged apk update -q
            if ! run_privileged apk add --no-cache "${missing[@]}"; then
                for pkg in "${missing[@]}"; do
                    install_single_package "$pkg_manager" "$pkg" || log_warn "Could not install apk package '${pkg}'; continuing"
                done
            fi
            ;;
        pacman)
            if ! run_privileged pacman -Sy --noconfirm --needed "${missing[@]}"; then
                for pkg in "${missing[@]}"; do
                    install_single_package "$pkg_manager" "$pkg" || log_warn "Could not install pacman package '${pkg}'; continuing"
                done
            fi
            ;;
    esac
}

install_modern_binaries() {
    if [[ "$INSTALL_BINARIES" != "true" ]]; then
        log_info "Skipping modern CLI binary installation"
        return 0
    fi

    local helper="${DOTFILES_DIR}/bin/install-tools.sh"
    if [[ ! -f "$helper" ]]; then
        log_warn "Binary installer not found at ${helper}; skipping"
        return 0
    fi

    local -a args=(--bin-dir "${HOME}/.local/bin")
    [[ "$DRY_RUN" == "true" ]] && args+=(--dry-run)
    bash "$helper" "${args[@]}"
}

create_symlink() {
    local src="$1"
    local dest="$2"

    if [[ ! -e "$src" ]]; then
        log_warn "Source file missing: ${src}; skipping"
        return 0
    fi

    if [[ -L "$dest" ]]; then
        local current_target
        current_target="$(readlink "$dest" 2>/dev/null || true)"
        if [[ "$current_target" == "$src" ]]; then
            log_info "Symlink already up to date: ${dest} -> ${src}"
            return 0
        fi
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        if [[ -e "$dest" && ! -L "$dest" ]]; then
            log_dry "Would back up ${dest} and link ${src} -> ${dest}"
        else
            log_dry "Would link ${src} -> ${dest}"
        fi
        return 0
    fi

    mkdir -p "$(dirname "$dest")"
    if [[ -L "$dest" ]]; then
        rm -f "$dest"
    elif [[ -e "$dest" ]]; then
        local backup="${dest}.backup"
        if [[ -e "$backup" ]]; then
            backup="${dest}.backup.$(date +%Y%m%d%H%M%S)"
        fi
        log_warn "Backing up existing ${dest} to ${backup}"
        mv "$dest" "$backup"
    fi

    ln -s "$src" "$dest"
    log_info "Linked ${src} -> ${dest}"
}

setup_shims() {
    local bin_dir="${HOME}/.local/bin"
    local check_path="${bin_dir}:${PATH}"

    if PATH="$check_path" command -v fdfind >/dev/null 2>&1 && ! PATH="$check_path" command -v fd >/dev/null 2>&1; then
        create_symlink "$(PATH="$check_path" command -v fdfind)" "${bin_dir}/fd"
    fi

    if PATH="$check_path" command -v batcat >/dev/null 2>&1 && ! PATH="$check_path" command -v bat >/dev/null 2>&1; then
        create_symlink "$(PATH="$check_path" command -v batcat)" "${bin_dir}/bat"
    fi
}

setup_configs() {
    create_symlink "${DOTFILES_DIR}/config/inputrc" "${HOME}/.inputrc"
    create_symlink "${DOTFILES_DIR}/config/tmux.conf" "${HOME}/.tmux.conf"
    create_symlink "${DOTFILES_DIR}/config/vimrc" "${HOME}/.vimrc"
    create_symlink "${DOTFILES_DIR}/config/starship.toml" "${HOME}/.config/starship.toml"
    create_symlink "${DOTFILES_DIR}/config/ripgreprc" "${HOME}/.config/ripgrep/ripgreprc"
}

ensure_rc_block() {
    local rc_file="$1"
    local target_file="$2"
    local start_marker="# >>> dotfiles >>>"
    local end_marker="# <<< dotfiles <<<"

    local block
    block=$(
        cat <<EOF
${start_marker}
export DOTFILES_DIR="${DOTFILES_DIR}"
[ -f "${target_file}" ] && . "${target_file}"
${end_marker}
EOF
    )

    if [[ "$DRY_RUN" == "true" ]]; then
        log_dry "Would ensure dotfiles source block in ${rc_file} -> ${target_file}"
        return 0
    fi

    mkdir -p "$(dirname "$rc_file")"
    touch "$rc_file"

    if grep -Fq "$start_marker" "$rc_file" && grep -Fq "$end_marker" "$rc_file"; then
        local existing_block
        existing_block="$(sed -n "/^${start_marker}\$/,/^${end_marker}\$/p" "$rc_file")"
        if [[ "$existing_block" == "$block" ]]; then
            log_info "Shell block already up to date in ${rc_file}"
            return 0
        fi

        local tmpfile line
        local in_block=false
        tmpfile="$(mktemp)"
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" == "$start_marker" ]]; then
                printf '%s\n' "$block"
                in_block=true
                continue
            fi
            if [[ "$in_block" == "true" ]]; then
                [[ "$line" == "$end_marker" ]] && in_block=false
                continue
            fi
            printf '%s\n' "$line"
        done <"$rc_file" >"$tmpfile"
        mv "$tmpfile" "$rc_file"
        log_info "Updated dotfiles source block in ${rc_file}"
    else
        if [[ -s "$rc_file" ]]; then
            printf '\n%s\n' "$block" >>"$rc_file"
        else
            printf '%s\n' "$block" >>"$rc_file"
        fi
        log_info "Added dotfiles source block to ${rc_file}"
    fi
}

setup_shells() {
    ensure_rc_block "${HOME}/.bashrc" "${DOTFILES_DIR}/shell/bashrc"

    if command -v zsh >/dev/null 2>&1 || [[ -f "${HOME}/.zshrc" ]]; then
        ensure_rc_block "${HOME}/.zshrc" "${DOTFILES_DIR}/shell/zshrc"
    fi
}

setup_git() {
    local git_config_dir="${HOME}/.config/git"
    local dotfiles_gitconfig="${DOTFILES_DIR}/git/gitconfig"
    local delta_gitconfig="${git_config_dir}/delta.gitconfig"

    create_symlink "${DOTFILES_DIR}/git/gitignore_global" "${git_config_dir}/ignore"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_dry "Would include ${dotfiles_gitconfig} via git config --global include.path"
        return 0
    fi

    if ! command -v git >/dev/null 2>&1; then
        log_warn "git is not installed; skipping git global include setup"
        return 0
    fi

    local existing_includes
    existing_includes="$(git config --global --get-all include.path 2>/dev/null || true)"
    if printf '%s\n' "$existing_includes" | grep -Fxq "$dotfiles_gitconfig"; then
        log_info "Git include.path already configured for ${dotfiles_gitconfig}"
    else
        git config --global --add include.path "$dotfiles_gitconfig"
        log_info "Added Git include.path -> ${dotfiles_gitconfig} (preserving existing ~/.gitconfig)"
    fi

    mkdir -p "$git_config_dir"
    if PATH="${HOME}/.local/bin:${PATH}" command -v delta >/dev/null 2>&1; then
        cat <<'EOF' >"$delta_gitconfig"
[core]
    pager = delta

[interactive]
    diffFilter = delta --color-only

[delta]
    navigate = true
    line-numbers = true
    dark = true
EOF
        log_info "Configured git-delta integration at ${delta_gitconfig}"
    else
        rm -f "$delta_gitconfig"
    fi
}

main() {
    parse_args "$@"

    log_info "Starting dotfiles installation (profile=${PROFILE}, dry_run=${DRY_RUN})"

    run_step "OS packages" install_os_packages
    run_step "modern binaries" install_modern_binaries
    run_step "distro shims" setup_shims
    run_step "tool configs" setup_configs
    run_step "shell integration" setup_shells
    run_step "git integration" setup_git

    log_info "Dotfiles installation complete!"
    if [[ "$DRY_RUN" != "true" ]]; then
        log_info "Install log written to ${LOG_FILE}"
        log_info "Restart your shell or run: source ~/.bashrc (or ~/.zshrc)"
    fi
}

main "$@"
