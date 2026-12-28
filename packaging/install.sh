#!/bin/sh
# Builds AsheronWeb and installs it for this user, without sudo. Run it again after every change.
set -e
cd "$(dirname "$0")/.."
for program in cmake ninja cargo pkg-config; do command -v $program >/dev/null || { echo "This needs $program. The README has the list of packages." >&2; exit 1; }; done
fc-list 2>/dev/null | grep -q "Material Symbols Rounded" || echo "The font Material Symbols is missing, so buttons will show words instead of icons: sudo pacman -S ttf-material-symbols-variable" >&2
cmake -G Ninja -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local" >/dev/null
cmake --build build
cmake --install build >/dev/null
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
[ -e "${XDG_DATA_HOME:-$HOME/.local/share}/asheronweb-search/current/ready" ] || { echo "Getting the search part (once)"; search/get.sh || echo "Search is not set up. Try again from a search page." >&2; }
echo "Installed. Start it from the Start menu, or with: asheronweb"
