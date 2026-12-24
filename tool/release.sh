#!/usr/bin/env bash
# Builds the app and puts it on the Desktop as LearnKnock-<version>.apk.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter=$(command -v flutter || echo "$HOME/flutter/bin/flutter")
version=$(sed -nE 's/^version: *([^+ ]+).*/\1/p' pubspec.yaml)
out="$HOME/Desktop/LearnKnock-$version.apk"

# Low priority and one kind of phone (arm64), so the computer stays quiet.
nice -n 19 "$flutter" build apk --release --target-platform android-arm64
cp build/app/outputs/flutter-apk/app-release.apk "$out"
echo "Saved $out"
