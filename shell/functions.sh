# shellcheck shell=sh
# Shared helper functions for Bash and Zsh

# Create a directory and cd into it
mkcd() {
    if [ "$#" -lt 1 ] || [ -z "$1" ]; then
        printf '%s\n' "Usage: mkcd <directory>" >&2
        return 1
    fi
    mkdir -p "$1" && cd "$1" || return 1
}

# Universal archive extractor
extract() {
    if [ "$#" -lt 1 ] || [ ! -f "$1" ]; then
        printf '%s\n' "Usage: extract <archive-file>" >&2
        return 1
    fi

    case "$1" in
        *.tar.bz2 | *.tbz2) tar xjf "$1" ;;
        *.tar.gz | *.tgz) tar xzf "$1" ;;
        *.tar.xz | *.txz) tar xJf "$1" ;;
        *.tar) tar xf "$1" ;;
        *.bz2) bunzip2 "$1" ;;
        *.gz) gunzip "$1" ;;
        *.xz) unxz "$1" ;;
        *.zip) unzip "$1" ;;
        *.7z) 7z x "$1" ;;
        *)
            printf '%s\n' "extract: '$1' cannot be extracted (unsupported format)" >&2
            return 1
            ;;
    esac
}

# List listening TCP/UDP ports
ports() {
    if command -v ss >/dev/null 2>&1; then
        ss -tulnp
    elif command -v netstat >/dev/null 2>&1; then
        netstat -tulnp
    elif command -v lsof >/dev/null 2>&1; then
        lsof -iTCP -sTCP:LISTEN -n -P
    else
        printf '%s\n' "ports: none of ss, netstat, or lsof are installed" >&2
        return 1
    fi
}

# Prune local git branches already merged into the current branch
gclean() {
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        printf '%s\n' "gclean: not inside a git repository" >&2
        return 1
    fi

    git branch --merged | while IFS= read -r branch; do
        branch="${branch#"${branch%%[![:space:]]*}"}"
        case "$branch" in
            "" | \* | main | master | develop) continue ;;
            *) git branch -d "$branch" ;;
        esac
    done
}

# Attach to an existing tmux session or create a new one
ta() {
    if ! command -v tmux >/dev/null 2>&1; then
        printf '%s\n' "ta: tmux is not installed" >&2
        return 1
    fi

    _session="${1:-main}"
    tmux attach-session -t "$_session" 2>/dev/null || tmux new-session -s "$_session"
    unset _session
}
