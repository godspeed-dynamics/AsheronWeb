#!/bin/sh
# Gets or renews SearXNG for asheron://search, for this user only. The old copy stays until the new one has proved that it starts.
#   get.sh           the version that was tried with this browser
#   get.sh --latest  the newest one, for when engines have changed and results stop coming
set -e
TRIED=34c191342322802232b0769e07c3bf5c48e22a93
HOME_FOLDER="${XDG_DATA_HOME:-$HOME/.local/share}/asheronweb-search"
command -v uv >/dev/null || { echo "This needs the program uv: sudo pacman -S uv" >&2; exit 1; }
command -v git >/dev/null || { echo "This needs git" >&2; exit 1; }
NEW="$HOME_FOLDER/new-$$"
mkdir -p "$HOME_FOLDER"
trap 'rm -rf "$NEW"' EXIT
git init -q "$NEW/searxng"
cd "$NEW/searxng"
git fetch -q --depth 1 https://github.com/searxng/searxng "$([ "$1" = --latest ] && echo HEAD || echo $TRIED)"
git checkout -q FETCH_HEAD
VERSION=$(git log -1 --format=%cs-%h)
if [ -e "$HOME_FOLDER/$VERSION/ready" ]; then
    ln -sfn "$VERSION" "$HOME_FOLDER/current"
    echo "$VERSION"
    exit 0
fi
cd /
# Not moved afterwards: programs in it hold its full path, so only python itself is used.
uv venv -q --python 3.12 --managed-python "$NEW/python"
uv pip install -q --python "$NEW/python/bin/python" -r "$NEW/searxng/requirements.txt"
printf 'use_default_settings: true\nserver: {secret_key: "check"}\n' > "$NEW/check.yml"
SEARXNG_SETTINGS_PATH="$NEW/check.yml" "$NEW/python/bin/python" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import flask, searx.search' "$NEW/searxng" 2>/dev/null
touch "$NEW/ready"
rm -rf "$HOME_FOLDER/$VERSION"
mv "$NEW" "$HOME_FOLDER/$VERSION"
OLD=$(readlink "$HOME_FOLDER/current" || true)
ln -sfn "$VERSION" "$HOME_FOLDER/current"
[ -z "$OLD" ] || [ "$OLD" = "$VERSION" ] || rm -rf "${HOME_FOLDER:?}/$OLD"
echo "$VERSION"
