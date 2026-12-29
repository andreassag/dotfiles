#!/usr/bin/env bash
set -euo pipefail

FONT_DIR="${HOME}/.local/share/fonts/NerdFonts"
DRY_RUN=false
UPGRADE=false

log_info() { printf '[INFO] %s\n' "$1"; }
log_warn() { printf '[WARN] %s\n' "$1" >&2; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Install JetBrainsMono Nerd Font and NerdFontsSymbolsOnly into ~/.local/share/fonts/NerdFonts.

Options:
  --font-dir <dir>   Target font directory (default: ~/.local/share/fonts/NerdFonts)
  --upgrade          Re-download and replace already-installed Nerd Font folders
  --dry-run          Print planned actions without downloading or writing files
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --font-dir)
            [[ $# -ge 2 ]] || {
                log_warn "Missing value for --font-dir"
                exit 1
            }
            FONT_DIR="$2"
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
        *)
            log_warn "Unknown option: $1"
            usage >&2
            exit 1
            ;;
    esac
done

FONTS=(
    "JetBrainsMono"
    "NerdFontsSymbolsOnly"
)

extract_fonts() {
    local zip_file="$1"
    local dest_dir="$2"

    mkdir -p "$dest_dir"
    if command -v unzip >/dev/null 2>&1; then
        unzip -oq "$zip_file" '*.ttf' '*.otf' -d "$dest_dir" 2>/dev/null || unzip -oq "$zip_file" -d "$dest_dir"
        # Clean out non-font files if fallback unzip ran
        find "$dest_dir" -type f ! \( -iname '*.ttf' -o -iname '*.otf' \) -delete
    elif command -v python3 >/dev/null 2>&1; then
        python3 - "$zip_file" "$dest_dir" <<'PY'
import os, sys, zipfile
zip_path, dest = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(zip_path) as zf:
    for info in zf.infolist():
        if info.is_dir():
            continue
        name = os.path.basename(info.filename)
        if name.lower().endswith((".ttf", ".otf")):
            target = os.path.join(dest, name)
            with zf.open(info) as src, open(target, "wb") as dst:
                dst.write(src.read())
PY
    else
        log_warn "Neither unzip nor python3 is available to extract ${zip_file}"
        return 1
    fi
}

install_font() {
    local font_name="$1"
    local dest_dir="${FONT_DIR}/${font_name}"
    local url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${font_name}.zip"

    if [[ "$UPGRADE" != "true" && -d "$dest_dir" ]]; then
        if [[ -n "$(find "$dest_dir" -maxdepth 2 -type f \( -iname '*.ttf' -o -iname '*.otf' \) -print -quit)" ]]; then
            log_info "${font_name} already installed in ${dest_dir}"
            return 0
        fi
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[dry-run] Would download and install ${font_name} from ${url} into ${dest_dir}"
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        log_warn "curl is required to download ${font_name}; skipping"
        return 0
    fi

    local tmpdir
    tmpdir="$(mktemp -d)"
    log_info "Downloading ${font_name} Nerd Font..."
    if ! curl -fsSL --retry 2 --connect-timeout 15 -o "${tmpdir}/${font_name}.zip" "$url"; then
        log_warn "Failed to download ${url}; skipping ${font_name}"
        rm -rf "$tmpdir"
        return 0
    fi

    rm -rf "$dest_dir"
    if ! extract_fonts "${tmpdir}/${font_name}.zip" "$dest_dir"; then
        log_warn "Failed to extract ${font_name}; skipping"
        rm -rf "$tmpdir"
        return 0
    fi
    rm -rf "$tmpdir"
    log_info "Installed ${font_name} into ${dest_dir}"
    installed_any=true
}

installed_any=false
for font in "${FONTS[@]}"; do
    install_font "$font"
done

if [[ "$DRY_RUN" != "true" && "$installed_any" == "true" ]] && command -v fc-cache >/dev/null 2>&1; then
    local_fonts_root="$(dirname "$FONT_DIR")"
    log_info "Refreshing font cache for ${local_fonts_root}"
    fc-cache -f "$local_fonts_root" >/dev/null 2>&1 || true
fi
