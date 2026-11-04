#!/usr/bin/env bash
# Builds llama.xcframework (iOS device + iOS simulator + macOS) from the llama.cpp
# sources and installs it to App/FitCoachApp/Frameworks/llama.xcframework.
#
# Requirements: full Xcode (not only Command Line Tools) and cmake
# (`brew install cmake`, or `python3 -m venv v && v/bin/pip install cmake`).
#
# Usage: App/build_llama_xcframework.sh [llama.cpp tag]   (default: b12110)
set -euo pipefail

TAG="${1:-b12110}"
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HERE/FitCoachApp/Frameworks"
WORK="$(mktemp -d)"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

git clone --depth 1 --branch "$TAG" https://github.com/ggml-org/llama.cpp "$WORK/llama.cpp"
(cd "$WORK/llama.cpp" && ./build-xcframework.sh ios-sim ios-device macos)

mkdir -p "$DEST"
rm -rf "$DEST/llama.xcframework"
cp -R "$WORK/llama.cpp/build-apple/llama.xcframework" "$DEST/llama.xcframework"
rm -rf "$WORK"
echo "Installed $DEST/llama.xcframework (llama.cpp $TAG)"
