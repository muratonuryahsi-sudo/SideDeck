#!/bin/zsh
# Baut WingDeck im Release-Modus und installiert es nach ~/Applications/WingDeck.app.
# Fester Ort, damit die Bedienungshilfen-Freigabe dauerhaft an derselben App hängt.
set -euo pipefail

cd "${0:A:h}/.."
build_dir="build/install"
target="$HOME/Applications/WingDeck.app"

echo "Baue WingDeck (Release) …"
xcodebuild -project WingDeck.xcodeproj -scheme WingDeck -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$build_dir" build -quiet

pkill -x WingDeck || true
# Alte Installation aus der Zeit vor der Umbenennung entfernen.
pkill -x SideDeck || true
rm -rf "$HOME/Applications/SideDeck.app"
mkdir -p "$HOME/Applications"
rm -rf "$target"
cp -R "$build_dir/Build/Products/Release/WingDeck.app" "$target"
open "$target"
echo "Installiert und gestartet: $target"
