#!/bin/bash

set -e

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OSH_INSTALL_DIR="$HOME/.oh-my-bash"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Detect package manager
detect_package_manager() {
    if command -v apt-get &> /dev/null; then
        echo "apt"
    elif command -v dnf &> /dev/null; then
        echo "dnf"
    elif command -v yum &> /dev/null; then
        echo "yum"
    elif command -v zypper &> /dev/null; then
        echo "zypper"
    else
        echo "unknown"
    fi
}

# Install packages based on package manager
install_packages() {
    local pkg_manager="$1"
    shift
    local packages=("$@")

    log_info "Installing packages using $pkg_manager..."

    case "$pkg_manager" in
        apt)
            sudo apt-get update
            sudo apt-get install -y "${packages[@]}"
            ;;
        dnf)
            sudo dnf install -y "${packages[@]}"
            ;;
        yum)
            sudo yum install -y "${packages[@]}"
            ;;
        zypper)
            sudo zypper install -y "${packages[@]}"
            ;;
        *)
            log_error "Unsupported package manager"
            return 1
            ;;
    esac
}

# Common packages to install
get_common_packages() {
    local pkg_manager="$1"
    local packages=(
        "git"
        "curl"
        "wget"
        "htop"
        "tree"
        "jq"
        "unzip"
    )

    # Package name differences
    case "$pkg_manager" in
        apt)
            packages+=("build-essential" "fd-find" "ripgrep")
            ;;
        dnf|yum)
            packages+=("gcc" "gcc-c++" "make" "fd-find" "ripgrep")
            ;;
        zypper)
            packages+=("gcc" "gcc-c++" "make" "fd" "ripgrep")
            ;;
    esac

    echo "${packages[@]}"
}

# Install oh-my-bash
install_oh_my_bash() {
    log_info "Installing oh-my-bash..."

    if [[ -d "$OSH_INSTALL_DIR" ]]; then
        log_warn "oh-my-bash is already installed at $OSH_INSTALL_DIR"
        log_info "Updating oh-my-bash..."
        (cd "$OSH_INSTALL_DIR" && git pull)
        return 0
    fi

    # Clone oh-my-bash
    git clone --depth=1 https://github.com/ohmybash/oh-my-bash.git "$OSH_INSTALL_DIR"

    if [[ $? -eq 0 ]]; then
        log_info "oh-my-bash installed successfully"
    else
        log_error "Failed to install oh-my-bash"
        return 1
    fi
}

# Create symlink with backup
create_symlink() {
    local src="$1"
    local dest="$2"

    if [[ -e "$dest" && ! -L "$dest" ]]; then
        log_warn "Backing up existing $dest to ${dest}.backup"
        mv "$dest" "${dest}.backup"
    elif [[ -L "$dest" ]]; then
        rm "$dest"
    fi

    ln -s "$src" "$dest"
    log_info "Linked $src -> $dest"
}

# Setup dotfiles
setup_dotfiles() {
    log_info "Setting up dotfiles..."

    local dotfiles=(
        ".bashrc"
        ".bash_aliases"
        ".gitconfig"
    )

    for dotfile in "${dotfiles[@]}"; do
        if [[ -f "$DOTFILES_DIR/$dotfile" ]]; then
            create_symlink "$DOTFILES_DIR/$dotfile" "$HOME/$dotfile"
        fi
    done

    mkdir -p "$HOME/git"

    # Link global gitignore
    if [[ -f "$DOTFILES_DIR/.gitignore" ]]; then
        create_symlink "$DOTFILES_DIR/.gitignore" "$HOME/git/.gitignore"
    fi
}

# Main installation
main() {
    log_info "Starting dotfiles installation..."

    local pkg_manager
    pkg_manager=$(detect_package_manager)

    if [[ "$pkg_manager" == "unknown" ]]; then
        log_error "Could not detect a supported package manager"
        log_warn "Skipping package installation, only setting up dotfiles..."
    else
        log_info "Detected package manager: $pkg_manager"
        
        # Get and install packages
        local packages
        read -ra packages <<< "$(get_common_packages "$pkg_manager")"
        install_packages "$pkg_manager" "${packages[@]}" || log_warn "Some packages may have failed to install"
    fi

    # Install oh-my-bash
    install_oh_my_bash || log_warn "oh-my-bash installation failed, continuing..."

    setup_dotfiles

    log_info "Dotfiles installation complete!"
    log_info "Please restart your shell or run: source ~/.bashrc"
}

main "$@"