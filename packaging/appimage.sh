#!/bin/sh
# Makes the ready-made download, dist/AsheronWeb-x86_64.AppImage. Runs on Arch Linux; .github/workflows/release.yml does it for a release.
set -e
cd "$(dirname "$0")/.."
TOOL=https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage
TOOL_SUM=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
RUNTIME=https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64
RUNTIME_SUM=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
W=$PWD/build-appimage
mkdir -p "$W" dist
get() { [ -e "$W/$3" ] || curl -fsSL --connect-timeout 10 --retry 5 --retry-all-errors -o "$W/$3" "$1"; echo "$2  $W/$3" | sha256sum -c --quiet; }
get $TOOL $TOOL_SUM appimagetool
get $RUNTIME $RUNTIME_SUM runtime
chmod +x "$W/appimagetool"
# No folder names of the PC that builds it in the program.
export RUSTFLAGS="--remap-path-prefix=$PWD=. --remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=cargo"
cmake -G Ninja -S . -B "$W/build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_CXX_FLAGS="-ffile-prefix-map=$PWD=." >/dev/null
cmake --build "$W/build"
QT_QPA_PLATFORM=offscreen "$W/build/test_core"
strip "$W/build/asheronweb"
D=$W/AsheronWeb.AppDir
python3 -I packaging/bundle.py "$W/build/asheronweb" "$D"
install -m755 packaging/AppRun "$D/AppRun"
sed 's#@CMAKE_INSTALL_FULL_BINDIR@/##' packaging/dev.asheron.Web.desktop.in > "$D/dev.asheron.Web.desktop"
cp packaging/dev.asheron.Web.svg "$D/"
ln -sf dev.asheron.Web.svg "$D/.DirIcon"
APPIMAGE_EXTRACT_AND_RUN=1 ARCH=x86_64 "$W/appimagetool" --no-appstream --runtime-file "$W/runtime" --comp zstd --mksquashfs-opt -Xcompression-level --mksquashfs-opt 19 "$D" dist/AsheronWeb-x86_64.AppImage
( cd dist && sha256sum AsheronWeb-x86_64.AppImage > AsheronWeb-x86_64.AppImage.sha256 )
ls -lh dist
