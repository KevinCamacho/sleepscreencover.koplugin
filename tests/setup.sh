#!/bin/bash
# Prepares tests/.cache: KOReader and the plugins users run next to ours.
# Only downloads what is missing. macOS only (it uses KOReader's macOS build).
#
#   KOREADER_VERSION  KOReader tag to test against
#   PLUGINS           space separated list of other plugins: owner/repo@tag (or @branch)
set -euo pipefail

KOREADER_VERSION="${KOREADER_VERSION:-v2026.07.2}"
PLUGINS="${PLUGINS-doctorhetfield-cmd/simpleui.koplugin@3.2.1}"

[ "$(uname)" = Darwin ] || { echo "Only macOS is supported" >&2; exit 1; }
cache="$(cd "$(dirname "$0")" && pwd)/.cache"
mkdir -p "$cache/plugins"

# KOReader source, also useful to read
src="$cache/koreader-$KOREADER_VERSION"
if [ ! -f "$src/reader.lua" ]; then
    echo "Fetching KOReader $KOREADER_VERSION source"
    rm -rf "$src"
    git -c advice.detachedHead=false clone -q --depth 1 --branch "$KOREADER_VERSION" https://github.com/koreader/koreader.git "$src"
fi

# Other plugins
for plugin in $PLUGINS; do
    repo="${plugin%@*}" ref="${plugin##*@}"
    name="$(basename "$repo" .koplugin)"
    if [ ! -d "$cache/plugins/$name@$ref" ]; then
        echo "Fetching $plugin"
        git -c advice.detachedHead=false clone -q --depth 1 --branch "$ref" "https://github.com/$repo.git" "$cache/plugins/$name@$ref"
    fi
done

# Binaries: KOReader only publishes macOS builds as nightlies, so we take the native
# libraries from the latest one, and replace its Lua code with the wanted version.
if [ ! -d "$cache/build/KOReader.app" ]; then
    case "$(uname -m)" in arm64) arch=arm64 ;; *) arch=x86_64 ;; esac
    read -r url digest < <(curl -fsSL https://api.github.com/repos/koreader/koreader/releases/tags/ota | python3 -I -c '
import json, sys
assets = [a for a in json.load(sys.stdin)["assets"]
          if a["name"].startswith("koreader-macos-") and "-%s-" % sys.argv[1] in a["name"]]
asset = max(assets, key=lambda a: a["created_at"])
print(asset["browser_download_url"], asset["digest"].split(":")[1])' "$arch")
    echo "Fetching $(basename "$url")"
    curl -fsSL -o "$cache/koreader.7z" "$url"
    echo "$digest  $cache/koreader.7z" | shasum -a 256 -c - > /dev/null
    rm -rf "$cache/build" && mkdir "$cache/build"
    tar -xf "$cache/koreader.7z" -C "$cache/build"
    rm "$cache/koreader.7z"
fi

# Assemble
ko="$cache/ko"
rm -rf "$ko"
cp -Rc "$cache/build/KOReader.app/Contents/koreader" "$ko"
rm -rf "$ko/frontend" "$ko/plugins"
cp -Rc "$src/frontend" "$src/plugins" "$ko/"
cp "$src"/{reader,setupkoenv,datastorage,defaults}.lua "$ko/"
echo "$KOREADER_VERSION" > "$ko/git-rev"
for plugin in $PLUGINS; do
    name="$(basename "${plugin%@*}" .koplugin)"
    cp -Rc "$cache/plugins/$name@${plugin##*@}" "$ko/plugins/$name.koplugin"
    rm -rf "$ko/plugins/$name.koplugin/.git"
done
python3 "$(dirname "$0")/make_book.py" "$cache/omnibus.epub"
echo "Ready: KOReader $KOREADER_VERSION with: ${PLUGINS:-no other plugin}"
