#!/usr/bin/env bash
# Compiles the real LocalGGUFModelEngine for macOS against the macOS slice of
# App/FitCoachApp/Frameworks/llama.xcframework and runs it on a real model.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
APP="$ROOT/App/FitCoachApp"
FW="$APP/Frameworks/llama.xcframework/macos-arm64_x86_64"
OUT="${TMPDIR:-/tmp}/llama_engine_harness"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

mkdir -p "$OUT"
swiftc -O -DUSE_LLAMA_CPP -swift-version 5 \
  -F "$FW" -framework llama -Xlinker -rpath -Xlinker "$FW" \
  "$APP/Models/ChatModels.swift" \
  "$APP/Services/Localization.swift" \
  "$APP/Services/CoachPromptProvider.swift" \
  "$APP/Services/ModelEngine.swift" \
  "$APP/Services/GGUFToolProtocol.swift" \
  "$APP/Services/LocalGGUFModelEngine.swift" \
  "$ROOT/tests/swift/LlamaEngineHarness/main.swift" \
  -o "$OUT/harness"
"$OUT/harness" "$@"
