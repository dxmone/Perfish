#!/bin/bash
# Perfish-installer: bygger appen från källkod och installerar den i /Applications.
#
#   ./install.sh               bygg och installera (från en klon av repot)
#   ./install.sh --uninstall   ta bort appen och dess inställningar
#
# Körs skriptet utanför repot klonas det först till en temporär katalog.
set -euo pipefail

REPO="dxmone/Perfish"
APP_NAME="Perfish"
BUNDLE_ID="se.local.perfish"

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
info() { printf '  → %s\n' "$*"; }
fail() { printf '\033[31mFel:\033[0m %s\n' "$*" >&2; exit 1; }

# Installera i /Applications om vi får skriva där, annars i ~/Applications.
if [[ -w /Applications ]]; then
    DEST_DIR="/Applications"
else
    DEST_DIR="$HOME/Applications"
fi

uninstall() {
    bold "Avinstallerar $APP_NAME"
    pkill -x "$APP_NAME" 2>/dev/null || true
    for dir in /Applications "$HOME/Applications"; do
        if [[ -d "$dir/$APP_NAME.app" ]]; then
            rm -rf "$dir/$APP_NAME.app"
            info "Tog bort $dir/$APP_NAME.app"
        fi
    done
    defaults delete "$BUNDLE_ID" 2>/dev/null && info "Tog bort inställningar" || true
    bold "Klart."
}

if [[ "${1:-}" == "--uninstall" ]]; then
    uninstall
    exit 0
fi

bold "Installerar $APP_NAME"

# 1. Kontrollera systemet
[[ "$(uname -s)" == "Darwin" ]] || fail "$APP_NAME fungerar bara på macOS."
macos_major="$(sw_vers -productVersion | cut -d. -f1)"
(( macos_major >= 14 )) || fail "$APP_NAME kräver macOS 14 (Sonoma) eller senare."

if ! xcode-select -p >/dev/null 2>&1 || ! command -v swift >/dev/null 2>&1; then
    info "Swift saknas. Startar installationen av Xcode Command Line Tools…"
    xcode-select --install 2>/dev/null || true
    fail "Kör installern igen när Command Line Tools är installerade."
fi
info "Swift: $(swift --version 2>/dev/null | head -1)"

# 2. Hitta källkoden: använd repot skriptet ligger i, annars klona det
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/Package.swift" && -f "$SCRIPT_DIR/build.sh" ]]; then
    SRC="$SCRIPT_DIR"
    info "Bygger från $SRC"
else
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    SRC="$WORK/$APP_NAME"
    info "Hämtar källkoden från github.com/$REPO"
    if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
        gh repo clone "$REPO" "$SRC" -- --depth 1 --quiet
    else
        git clone --depth 1 --quiet "https://github.com/$REPO.git" "$SRC"
    fi
fi

# 3. Bygg
info "Bygger (det kan ta en minut första gången)…"
zsh "$SRC/build.sh" >/dev/null
BUILT="$SRC/build/$APP_NAME.app"
[[ -d "$BUILT" ]] || fail "Bygget gav ingen $APP_NAME.app."

# 4. Installera
pkill -x "$APP_NAME" 2>/dev/null || true
mkdir -p "$DEST_DIR"
rm -rf "$DEST_DIR/$APP_NAME.app"
cp -R "$BUILT" "$DEST_DIR/"
xattr -dr com.apple.quarantine "$DEST_DIR/$APP_NAME.app" 2>/dev/null || true
info "Installerad i $DEST_DIR/$APP_NAME.app"

open "$DEST_DIR/$APP_NAME.app"
bold "Klart! $APP_NAME ligger nu i menyraden."
