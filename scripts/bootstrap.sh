#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v flutter >/dev/null || { echo 'Install Flutter stable and add it to PATH first.'; exit 1; }
# Generate version-matched platform runners in a temporary directory, preserving all source.
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
if [[ ! -d android || ! -d ios ]]; then
  flutter create --platforms=android,ios --org io.snackflow --project-name snackflow "$temp/snackflow"
  for platform in android ios; do
    [[ -d "$platform" ]] || cp -R "$temp/snackflow/$platform" "$platform"
  done
  [[ -f .metadata ]] || cp "$temp/snackflow/.metadata" .metadata
fi
python3 scripts/configure_platforms.py
flutter pub get
dart run build_runner build --delete-conflicting-outputs
dart format lib test
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
echo 'Setup complete. Start with flutter run'
