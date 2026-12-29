# shellcheck shell=sh
# Shared helper functions for Bash and Zsh (managed by chezmoi)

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
unalias gclean 2>/dev/null || true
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

# Cross-environment open & clipboard helpers (WSL2 + Linux desktop)
wslpath_win() {
    _target="${1:-.}"
    if command -v wslpath >/dev/null 2>&1; then
        wslpath -w "$_target"
    else
        printf '%s\n' "$_target"
    fi
    unset _target
}

openwin() {
    _target="${1:-.}"
    if command -v explorer.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
        explorer.exe "$(wslpath -w "$_target")"
    elif command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
        cmd.exe /c start "" "$(wslpath -w "$_target")"
    elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$_target" >/dev/null 2>&1
    else
        printf '%s\n' "openwin: no opener available (explorer.exe, cmd.exe, or xdg-open)" >&2
        unset _target
        return 1
    fi
    unset _target
}

clipboard_copy() {
    if command -v clip.exe >/dev/null 2>&1; then
        clip.exe
    elif command -v wl-copy >/dev/null 2>&1; then
        wl-copy
    elif command -v xclip >/dev/null 2>&1; then
        xclip -selection clipboard
    else
        printf '%s\n' "clipboard_copy: no clipboard tool available (clip.exe, wl-copy, or xclip)" >&2
        return 1
    fi
}

clipboard_paste() {
    if command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Get-Clipboard" | tr -d '\r'
    elif command -v wl-paste >/dev/null 2>&1; then
        wl-paste --no-newline
    elif command -v xclip >/dev/null 2>&1; then
        xclip -selection clipboard -o
    else
        printf '%s\n' "clipboard_paste: no clipboard tool available (powershell.exe, wl-paste, or xclip)" >&2
        return 1
    fi
}
