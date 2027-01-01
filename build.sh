#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
source scripts/install.sh

if [[ "$#" -gt 1 || ( "$#" -eq 1 && "$1" != --install ) ]]; then
    echo "Usage: ./build.sh [--install]" >&2
    exit 2
fi

swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
bundle=./dist/ClipboardTyper.app
mkdir -p ./dist
scratch=$(mktemp -d ./dist/.package.XXXXXXXX)
trap 'rm -rf "$scratch"' EXIT
app="$scratch/ClipboardTyper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/ClipboardTyper" "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp AppIcon.icns AppIcon.png "$app/Contents/Resources/"
printf 'APPL????' > "$app/Contents/PkgInfo"

# Local ad-hoc signature. A rebuild may require fresh macOS permissions.
codesign --force --sign - --entitlements ClipboardTyper.entitlements "$app"
install_bundle "$app" "$bundle" package
echo "Built $bundle"

if [[ "$#" -eq 1 ]]; then
    install_bundle "$app" /Applications/ClipboardTyper.app
    echo "Installed. Launch requested."
fi
