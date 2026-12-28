#!/bin/sh
# Builds Carrier and installs it for this user. Run it again after every change.
set -e
cd "$(dirname "$0")/.."
if ! pkg-config --exists webkitgtk-6.0; then
    echo "WebKitGTK is missing. Install it first:"
    echo "  sudo pacman -S webkitgtk-6.0 gst-plugins-good gst-plugins-bad gst-libav"
    exit 1
fi
cargo build --release
data="${XDG_DATA_HOME:-$HOME/.local/share}"
install -Dm755 target/release/carrier "$HOME/.local/bin/carrier"
install -Dm644 packaging/dev.carrier.Browser.desktop "$data/applications/dev.carrier.Browser.desktop"
install -Dm644 packaging/dev.carrier.Browser.svg "$data/icons/hicolor/scalable/apps/dev.carrier.Browser.svg"
update-desktop-database "$data/applications" 2>/dev/null || true
echo "Installed. Start it with: carrier"
