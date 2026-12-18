# shellcheck shell=sh
# Shared environment variables for Bash and Zsh

# Prepend a directory to PATH if it exists and is not already present
dotfiles_prepend_path() {
    [ -d "$1" ] || return 0
    case ":${PATH}:" in
        *":$1:"*) ;;
        *) PATH="$1${PATH:+:$PATH}" ;;
    esac
}

dotfiles_prepend_path "$HOME/.local/bin"
if [ -n "${DOTFILES_DIR:-}" ]; then
    dotfiles_prepend_path "$DOTFILES_DIR/bin"
fi
export PATH

# Detect the best interactive editor for the current environment
_dotfiles_detect_editor() {
    if command -v code >/dev/null 2>&1; then
        if [ "${TERM_PROGRAM:-}" = "vscode" ] || [ -n "${VSCODE_IPC_HOOK_CLI:-}" ] || [ "${CODESPACES:-}" = "true" ]; then
            printf '%s\n' "code --wait"
            return 0
        fi
    fi

    for candidate in nvim vim nano vi; do
        if command -v "$candidate" >/dev/null 2>&1; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    printf '%s\n' "vi"
}

if [ "${DOTFILES_KEEP_EDITOR:-0}" != "1" ]; then
    _detected_editor="$(_dotfiles_detect_editor)"
    export EDITOR="$_detected_editor"
    export VISUAL="$_detected_editor"
    unset _detected_editor
fi

export PAGER="less"
export LESS="-FRX"
export RIPGREP_CONFIG_PATH="$HOME/.config/ripgrep/ripgreprc"
export STARSHIP_CONFIG="$HOME/.config/starship.toml"

# NVM support (if installed)
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
    # shellcheck source=/dev/null
    . "$NVM_DIR/nvm.sh"
fi

# Cargo/Rust support (if installed)
if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck source=/dev/null
    . "$HOME/.cargo/env"
fi
