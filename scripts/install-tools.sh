#!/usr/bin/env bash

set -euo pipefail

BIN_DIR="${HOME}/.local/bin"
DRY_RUN=false
UPGRADE=false
TOOLS=()

log_info() { printf '[INFO] %s\n' "$1"; }
log_warn() { printf '[WARN] %s\n' "$1" >&2; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS] [TOOL...]

Install or upgrade modern CLI binaries from GitHub Releases into ~/.local/bin
on Debian/Ubuntu Linux (x86_64/aarch64).

Options:
  --bin-dir <dir>   Target binary directory (default: ~/.local/bin)
  --upgrade         Upgrade binaries already managed inside --bin-dir (never
                    shadows system /usr/bin apt packages)
  --dry-run         Print planned actions without downloading or writing files
  -h, --help        Show this help message

Default tools:
  Core:     starship fzf zoxide delta eza
  Fallback: bat fd rg (only if missing from PATH)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --bin-dir)
            [[ $# -ge 2 ]] || {
                log_warn "Missing value for --bin-dir"
                exit 1
            }
            BIN_DIR="$2"
            shift 2
            ;;
        --upgrade)
            UPGRADE=true
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        -*)
            log_warn "Unknown option: $1"
            usage >&2
            exit 1
            ;;
        *)
            TOOLS+=("$1")
            shift
            ;;
    esac
done

if [[ ${#TOOLS[@]} -eq 0 ]]; then
    TOOLS=(starship fzf zoxide delta eza bat fd rg)
fi

detect_os() {
    case "$(uname -s)" in
        Linux) printf '%s\n' "linux" ;;
        *)
            log_warn "Unsupported OS for binary installer: $(uname -s)"
            return 1
            ;;
    esac
}

detect_arch() {
    case "$(uname -m)" in
        x86_64 | amd64) printf '%s\n' "x86_64" ;;
        aarch64 | arm64) printf '%s\n' "aarch64" ;;
        *)
            log_warn "Unsupported architecture for binary installer: $(uname -m)"
            return 1
            ;;
    esac
}

detect_libc() {
    if grep -qi musl < <(ldd --version 2>&1 || true); then
        printf '%s\n' "musl"
    else
        printf '%s\n' "gnu"
    fi
}

is_managed_bin() {
    local bin_path="$1"
    local abs_bin_dir
    if [[ -d "$BIN_DIR" ]]; then
        abs_bin_dir="$(cd -P "$BIN_DIR" && pwd)"
    else
        abs_bin_dir="${BIN_DIR%/}"
    fi
    [[ "$bin_path" == "${abs_bin_dir}/"* ]]
}

should_install_tool() {
    local bin_name="$1"
    local resolved
    resolved="$(command -v "$bin_name" 2>/dev/null || true)"
    if [[ -z "$resolved" ]]; then
        return 0
    fi
    if [[ "$UPGRADE" == "true" ]] && is_managed_bin "$resolved"; then
        return 0
    fi
    return 1
}

github_curl() {
    local url="$1"
    local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
    local -a headers=(
        -H "Accept: application/vnd.github+json"
        -H "User-Agent: dotfiles-installer"
    )
    if [[ -n "$token" ]]; then
        headers+=(-H "Authorization: Bearer ${token}")
    fi
    curl -fsSL --retry 2 --connect-timeout 10 "${headers[@]}" "$url"
}

fetch_release_urls() {
    local repo="$1"
    local json
    json="$(github_curl "https://api.github.com/repos/${repo}/releases/latest")" || return 1
    printf '%s\n' "$json" |
        grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' |
        sed 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/'
}

# Check if installed fzf supports --bash / --zsh (>= 0.48.0)
fzf_needs_install() {
    local resolved
    resolved="$(command -v fzf 2>/dev/null || true)"
    if [[ -z "$resolved" ]]; then
        return 0
    fi
    if [[ "$UPGRADE" == "true" ]] && is_managed_bin "$resolved"; then
        return 0
    fi
    local ver major minor
    ver="$(fzf --version 2>/dev/null | awk '{print $1}')"
    major="${ver%%.*}"
    minor="${ver#*.}"
    minor="${minor%%.*}"
    if [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]]; then
        if ((major > 0 || minor >= 48)); then
            return 1
        fi
    fi
    return 0
}

pick_asset_url() {
    local urls="$1"
    local tool="$2"
    local arch="$3"
    local libc="$4"
    local go_arch="amd64"
    [[ "$arch" == "aarch64" ]] && go_arch="arm64"

    local tar_urls
    tar_urls="$(printf '%s\n' "$urls" | grep -E '\.tar\.gz$' | grep -vE '(sha256|sha512|\.sig|\.asc|musleabihf)' || true)"
    [[ -n "$tar_urls" ]] || return 1

    if [[ "$tool" == "fzf" ]]; then
        printf '%s\n' "$tar_urls" | grep -E "linux_${go_arch}\.tar\.gz$" | head -n 1
        return 0
    fi

    local match=""
    match="$(printf '%s\n' "$tar_urls" | grep -E "${arch}-unknown-linux-musl\.tar\.gz$" | head -n 1 || true)"
    if [[ -n "$match" ]]; then
        printf '%s\n' "$match"
        return 0
    fi

    if [[ "$libc" == "gnu" ]]; then
        match="$(printf '%s\n' "$tar_urls" | grep -E "${arch}-unknown-linux-gnu\.tar\.gz$" | head -n 1 || true)"
        if [[ -n "$match" ]]; then
            printf '%s\n' "$match"
            return 0
        fi
    fi

    return 1
}

install_from_github() {
    local tool="$1"
    local repo="$2"
    local bin_name="$3"
    local arch="$4"
    local libc="$5"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[dry-run] Would install/update ${bin_name} from ${repo} into ${BIN_DIR}"
        return 0
    fi

    local urls url
    if ! urls="$(fetch_release_urls "$repo")"; then
        log_warn "Failed to query GitHub releases for ${repo}; skipping ${bin_name}"
        return 0
    fi

    url="$(pick_asset_url "$urls" "$tool" "$arch" "$libc" || true)"
    if [[ -z "$url" ]]; then
        log_warn "No compatible release archive found for ${bin_name} (${arch}/${libc}); skipping"
        return 0
    fi

    local tmpdir
    tmpdir="$(mktemp -d)"
    if ! curl -fsSL --retry 2 --connect-timeout 15 -o "${tmpdir}/archive.tar.gz" "$url"; then
        log_warn "Failed to download ${url}; skipping ${bin_name}"
        rm -rf "$tmpdir"
        return 0
    fi

    mkdir -p "${tmpdir}/extract"
    if ! tar -xzf "${tmpdir}/archive.tar.gz" -C "${tmpdir}/extract"; then
        log_warn "Failed to extract ${bin_name} archive; skipping"
        rm -rf "$tmpdir"
        return 0
    fi

    local extracted_bin
    extracted_bin="$(find "${tmpdir}/extract" -type f -name "$bin_name" | head -n 1 || true)"
    if [[ -z "$extracted_bin" ]]; then
        log_warn "Binary '${bin_name}' not found inside archive from ${repo}; skipping"
        rm -rf "$tmpdir"
        return 0
    fi

    mkdir -p "$BIN_DIR"
    install -m 0755 "$extracted_bin" "${BIN_DIR}/${bin_name}"
    rm -rf "$tmpdir"
    log_info "Installed ${bin_name} to ${BIN_DIR}/${bin_name}"
}

main() {
    if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
        log_warn "curl and tar are required to download prebuilt binaries; skipping"
        exit 0
    fi

    local os arch libc
    os="$(detect_os)" || exit 0
    arch="$(detect_arch)" || exit 0
    libc="$(detect_libc)"
    log_info "Detected platform: ${os}/${arch} (${libc})"

    export PATH="${BIN_DIR}:${PATH}"

    local tool
    for tool in "${TOOLS[@]}"; do
        case "$tool" in
            starship)
                if should_install_tool "starship"; then
                    install_from_github "starship" "starship/starship" "starship" "$arch" "$libc"
                else
                    log_info "starship already available at $(command -v starship)"
                fi
                ;;
            fzf)
                if fzf_needs_install; then
                    install_from_github "fzf" "junegunn/fzf" "fzf" "$arch" "$libc"
                else
                    log_info "fzf already available at $(command -v fzf) ($(fzf --version 2>/dev/null || true))"
                fi
                ;;
            zoxide)
                if should_install_tool "zoxide"; then
                    install_from_github "zoxide" "ajeetdsouza/zoxide" "zoxide" "$arch" "$libc"
                else
                    log_info "zoxide already available at $(command -v zoxide)"
                fi
                ;;
            delta)
                if should_install_tool "delta"; then
                    install_from_github "delta" "dandavison/delta" "delta" "$arch" "$libc"
                else
                    log_info "delta already available at $(command -v delta)"
                fi
                ;;
            eza)
                if should_install_tool "eza"; then
                    install_from_github "eza" "eza-community/eza" "eza" "$arch" "$libc"
                else
                    log_info "eza already available at $(command -v eza)"
                fi
                ;;
            bat)
                if command -v batcat >/dev/null 2>&1 && ! is_managed_bin "$(command -v bat 2>/dev/null || true)"; then
                    log_info "bat available via apt (batcat)"
                elif should_install_tool "bat"; then
                    install_from_github "bat" "sharkdp/bat" "bat" "$arch" "$libc"
                else
                    log_info "bat already available at $(command -v bat)"
                fi
                ;;
            fd)
                if command -v fdfind >/dev/null 2>&1 && ! is_managed_bin "$(command -v fd 2>/dev/null || true)"; then
                    log_info "fd available via apt (fdfind)"
                elif should_install_tool "fd"; then
                    install_from_github "fd" "sharkdp/fd" "fd" "$arch" "$libc"
                else
                    log_info "fd already available at $(command -v fd)"
                fi
                ;;
            rg)
                if should_install_tool "rg"; then
                    install_from_github "rg" "BurntSushi/ripgrep" "rg" "$arch" "$libc"
                else
                    log_info "rg already available at $(command -v rg)"
                fi
                ;;
            *)
                log_warn "Unknown tool '${tool}'; skipping"
                ;;
        esac
    done
}

main
