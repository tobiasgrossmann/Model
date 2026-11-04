# iOS App (App)

This folder contains an iPhone SwiftUI app scaffold for your local fitness trainer model.

## Features implemented

- Chat interface for model interaction
- Company logo badge (HEICO)
- About Us section
- Model + health data section
- Tool function implementation: `get_user_health_data()` via HealthKit, `save_food_plan()`, `save_training_plan()`
- RAG integration using markdown files in `RAG` (token-overlap scoring + chunking, mirrors `local_rag.mjs`)
- Assistant reference chips that open source `.md` files in-app
- Markdown rendering (formatted, not raw)
- **On-device GGUF inference** via llama.cpp (`LocalGGUFModelEngine`) — the **only** engine (no remote or rule-based fallback)
- **Automatic model download** on first launch (or whenever the model is missing) with progress + resume + retry (`ModelDownloader`)
- **Localized coach system prompts** (DE/FR/IT) with locale-aware loader (`CoachPromptProvider`)

## Project structure

- `FitCoachApp/` Swift source files
- `FitCoachApp/Services/LocalGGUFModelEngine.swift` — on-device GGUF inference (llama.cpp C API), the only engine
- `FitCoachApp/Services/ModelDownloader.swift` — automatic model download (URLSession, streamed to disk, resume support)
- `FitCoachApp/Services/CoachPromptProvider.swift` — localized prompt loader (DE/FR/IT)
- `FitCoachApp/Resources/RAG/` bundled RAG docs
- `FitCoachApp/Resources/prompts/` localized coach system prompts (`system_de.md`, `system_fr.md`, `system_it.md`)
- `FitCoachApp/FitCoachApp.xcodeproj` — ready-to-build Xcode project (iOS 17+)
- `FitCoachApp/FitCoachAppApp-Bridging-Header.h` — llama.cpp bridging header (opt-in, see below)
- `tests/swift/` — standalone SwiftPM test package (54 tests)
- `sync_rag_to_app.sh` helper to sync repository `rag/` documents

## On-device GGUF model (llama.cpp)

`LocalGGUFModelEngine` runs a GGUF model on-device using the llama.cpp C API. It is
the **only** engine — there is no remote engine and no rule-based fallback. When the
engine is not enabled (see below) or the model is not downloaded yet, the chat shows
a clear "model unavailable" message instead of a fallback answer.

### Automatic model download

On first launch (or whenever the model file is missing), `ModelDownloader`
downloads the model from
`https://patientstrength.blob.core.windows.net/b2c/model.gguf` and stores it at
`Application Support/FitCoachApp/model.gguf` — the exact path
`LocalGGUFModelEngine.defaultModelPath()` looks up.

- The download is **streamed to disk** via a delegate-based `URLSessionDownloadTask`
  (never held in memory), with progress reporting.
- **Resume support**: an interrupted download is resumed from `resumeData` on the
  next launch.
- The chat UI shows a download gate (progress bar + percentage) and disables the
  input until the model is ready; a failed download offers a **Retry** button.
- If the model already exists on disk, no download is started.

### Build llama.cpp for iOS

1. Clone llama.cpp: `git clone https://github.com/ggml-org/llama.cpp`
2. Build a static library for iOS (arm64):
   ```bash
   cd llama.cpp
   cmake -B build-ios \
     -DCMAKE_SYSTEM_NAME=iOS \
     -DCMAKE_OSX_ARCHITECTURES=arm64 \
     -DCMAKE_BUILD_TYPE=Release \
     -DGGML_NATIVE=off
   cmake --build build-ios --config Release
   ```
3. The resulting `libllama.a` (and `libggml.a` / `libggml-base.a` if present) are linked into the app target.

### Enable on-device GGUF in the Xcode project (opt-in)

The app **builds and runs without llama.cpp** — in that configuration the model is
still downloaded, but the chat shows a "model unavailable" message because the
inference engine is not compiled in. The GGUF engine is gated behind the
`USE_LLAMA_CPP` compilation condition, and the bridging header
`FitCoachAppApp-Bridging-Header.h` is intentionally **not** wired into the default
project. To enable on-device inference:

1. Place the llama.cpp static libraries and headers somewhere the target can find
   them, e.g. `FitCoachApp/llama/` (`include/` + `lib/`).
2. In the `FitCoachApp` target's **Build Settings**, set:
   - `SWIFT_OBJC_BRIDGING_HEADER = FitCoachAppApp-Bridging-Header.h`
   - `SWIFT_ACTIVE_COMPILATION_CONDITIONS = USE_LLAMA_CPP`
   - `HEADER_SEARCH_PATHS = $(SRCROOT)/llama/include`
   - `LIBRARY_SEARCH_PATHS = $(SRCROOT)/llama/lib`
   - `OTHER_LDFLAGS = -llama -lggml -lggml-base -lggml-metal -lc++`
3. Add the static libraries to **Link Binary With Libraries**.

> **API version note:** `LocalGGUFModelEngine` uses the current master API names
> (`llama_model_load_from_file`, `llama_init_from_model`, `llama_vocab_is_eog`).
> If you link an older llama.cpp release, replace them with the deprecated names
> (`llama_load_model_from_file`, `llama_new_context_with_model`, `llama_token_is_eog`).

### Model file location

`LocalGGUFModelEngine` looks for `model.gguf` in two locations (in order):

1. **App bundle** — add `model.gguf` to the app target's **Copy Bundle Resources**.
2. **Application Support** — `Application Support/FitCoachApp/model.gguf` — this is
   where `ModelDownloader` stores the automatically downloaded model.

Recommended model size for iPhone: a quantized model in the **1–4 GB** range
(e.g. Q4_K_M of a 3B–8B parameter model). Larger models will be slow on CPU.

## Open and run

The Xcode project is complete and ready to build:

1. Open `App/FitCoachApp/FitCoachApp.xcodeproj` in Xcode.
2. Select the `FitCoachApp` scheme and an iOS 17+ simulator (or a connected device).
3. Press **Run**.

Notes:

- **Deployment target:** iOS 17.0.
- **Bundled resources:** `Resources/RAG` (91 docs) and `Resources/prompts` (DE/FR/IT) are added as folder references in Copy Bundle Resources; the HealthKit entitlement is wired via `FitCoachApp.entitlements`.
- **Model download:** on first launch the app downloads `model.gguf` (≈4.7 GB) from the configured URL into `Application Support/FitCoachApp/`. The chat input stays disabled until the download finishes; an interrupted download resumes automatically.
- **Engine:** the on-device GGUF model is the only engine. Without llama.cpp enabled (see above), the chat shows a "model unavailable" message.
- **App icon** is currently blank (empty asset catalog). Add a 1024×1024 PNG to `Assets.xcassets/AppIcon.appiconset/` if desired.

## Tests

A standalone SwiftPM test package covers the platform-independent core (RAG scoring,
prompt loading, tool-call protocol, models):

```bash
cd tests/swift
swift test
```

54 tests. The package symlinks the testable sources from `FitCoachApp/` (see
`tests/swift/Sources/FitCoachCore/`); iOS-only files (HealthKit, SwiftUI views,
llama.cpp engine, model downloader) are excluded.

## Local RAG sync

Run from repo root:

```bash
bash App/sync_rag_to_app.sh
```




# Best smoke tests
The most reliable way is to test the exact code paths the app uses:

ChatViewModel.send() builds the prompt and runs the tool loop in ChatViewModel.swift:38-99
handleToolCalls() invokes get_user_health_data, save_food_plan, and save_training_plan in ChatViewModel.swift:204-252
HealthDataService.get_user_health_data() reads Apple Health data in HealthDataService.swift:9-109
PlanStore persists generated plans to disk in PlanStore.swift:1-58
1) Test the model
Use the app in the simulator and ask a normal question that does not need health data:

“Give me a 3-day training plan for recovery.”
“What should I eat before a workout?”
“Explain the difference between HIIT and strength training.”
What you want to see:

the app does not say “local model is not available”
it produces a real assistant answer
the chat shows references from the RAG docs if retrieval is working
This hits the normal inference path in ChatViewModel.swift:57-80 and the GGUF engine in LocalGGUFModelEngine.swift:22-201.

If USE_LLAMA_CPP is not enabled, the app intentionally shows a “model unavailable” message instead of running the local model.

2) Test the health-data tool
The easiest built-in check is the About screen:

Open the About tab
Tap “Refresh Health Data”
That call runs HealthDataService.shared.get_user_health_data() directly, as shown in AboutView.swift:32-49.

What to expect:

values such as age, height, weight, sleep, HRV, resting heart rate appear
if the user has no Health data, the app returns fallback values like age 30 / weight 70 kg / height 175 cm
Then test the chat integration:

Ask: “Based on my health data, what’s a sensible daily protein target?”
Ask: “What should I adjust based on my sleep and exercise minutes?”
The model should call get_user_health_data automatically via the tool loop, and the app appends the returned JSON as a tool result in ChatViewModel.swift:204-221.

3) Test saving plans
Ask the assistant to create a plan, for example:

“Create a 3-day nutrition plan”
“Create a 2-day workout plan”
The app will call save_food_plan or save_training_plan from ChatViewModel.swift:205-252, which then persists to:

food-plans.json
training-plans.json
via PlanStore.swift:15-58.

Then check:

the Plans tab shows the saved entries
the JSON files exist under the app’s Application Support directory for FitCoachApp
4) Best practical workflow
For a real verification, do this in order:

Build the app with the local GGUF engine enabled
Let the model download
Open About → “Refresh Health Data”
Ask a plain coaching question
Ask a health-data-dependent question
Ask the app to save a plan
Open the Plans tab and confirm persistence
This is the minimum end-to-end check that proves:

the model is actually loading
the local tool loop is firing
HealthKit access works
saved plans persist