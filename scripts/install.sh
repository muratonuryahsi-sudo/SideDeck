#!/bin/zsh
# Baut SideDeck im Release-Modus und installiert es nach ~/Applications/SideDeck.app.
# Fester Ort, damit die Bedienungshilfen-Freigabe dauerhaft an derselben App hängt.
set -euo pipefail

cd "${0:A:h}/.."
build_dir="build/install"
target="$HOME/Applications/SideDeck.app"

echo "Baue SideDeck (Release) …"
xcodebuild -project SideDeck.xcodeproj -scheme SideDeck -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$build_dir" build -quiet

pkill -x SideDeck || true
mkdir -p "$HOME/Applications"
rm -rf "$target"
cp -R "$build_dir/Build/Products/Release/SideDeck.app" "$target"
open "$target"
echo "Installiert und gestartet: $target"
