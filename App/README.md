# iOS App (App)

This folder contains an iPhone SwiftUI app scaffold for your local fitness trainer model.

## Features implemented

- Chat interface for model interaction
- Company logo badge (HEICO)
- Settings tab: language (Deutsch / Français / Italiano), health snapshot, model info, About + disclaimer
- Full UI localization (DE/FR/IT) via `Services/Localization.swift` (typed string table; default = device language, else German). The language also drives the coach prompt and the language of saved plans.
- Saved plans list with title + short summary; delete via swipe, long-press menu, or the trash button in the detail view (always with confirmation)
- "New chat" button; welcome text and example questions are shown outside the chat history
- Tool function implementation: `get_user_health_data()` via HealthKit, `save_food_plan()`, `save_training_plan()`
- RAG integration using markdown files in `RAG` (token-overlap scoring + chunking, mirrored by `src/rag.mjs` in the data generator)
- Assistant reference chips that open source `.md` files in-app
- Markdown rendering (formatted, not raw)
- **On-device GGUF inference** via llama.cpp (`LocalGGUFModelEngine`) — the **only** engine (no remote or rule-based fallback)
- **Automatic model download** on first launch (or whenever the model is missing) with progress + resume + retry (`ModelDownloader`)
- **Localized coach system prompts** (DE/FR/IT) with locale-aware loader (`CoachPromptProvider`)
- **Shopping basket** (new tab between Plans and Settings): one app-wide list, sections To buy / Bought, manual items, rename, swipe to delete, clear bought / clear all — persisted to `shopping-list.json`
- **"Add to shopping list"** on a food plan: the on-device model extracts the ingredients of the plan (its own prompt, temperature 0.2, chunked per 7 days) with progress and cancel; the result is merged into the basket for review
- **Migros product search** per item (unofficial www.migros.ch API): up to 5 products with image, quantity, price and an "in store only" note, one product choosable per item; automatic search is opt-in and runs one item at a time
- **Explicit privacy consent** for product searches: the item name is the only thing sent to migros.ch, extraction and everything else stay on the device (Settings → Shopping)

## Project structure

- `FitCoachApp/` Swift source files
- `FitCoachApp/Services/LocalGGUFModelEngine.swift` — on-device GGUF inference (llama.cpp C API), the only engine
- `FitCoachApp/Services/ModelDownloader.swift` — automatic model download (URLSession, streamed to disk, resume support)
- `FitCoachApp/Services/CoachPromptProvider.swift` — localized prompt loader (DE/FR/IT)
- `FitCoachApp/Services/Localization.swift` — `AppLanguage`, `LanguageSettings`, `L10n` string table (add a key there with all three languages; the build fails otherwise)
- `FitCoachApp/Models/PlanSummary.swift` — title/summary text for saved plans
- `FitCoachApp/Resources/{de,fr,it}.lproj/InfoPlist.strings` — localized HealthKit permission text (follows the device language, not the in-app setting)
- `FitCoachApp/Resources/RAG/` bundled RAG docs
- `FitCoachApp/Resources/prompts/` localized coach system prompts (`system_de.md`, `system_fr.md`, `system_it.md`) and the ingredient-extraction prompts (`ingredients_de.md`, `ingredients_fr.md`, `ingredients_it.md` — copies of `tests/extraction_eval/prompts/`, change only together with a new eval run)
- `FitCoachApp/Models/ShoppingModels.swift` — `ShoppingItem`, `MigrosProduct`
- `FitCoachApp/Services/ShoppingStore.swift` — the one basket + atomic `shopping-list.json` writes (storage directory injectable for tests)
- `FitCoachApp/Services/MigrosService.swift` — guest token, autocomplete, product cards, mapping, errors (`URLSession` injectable via `URLProtocol`)
- `FitCoachApp/Services/IngredientExtractor.swift` — meal lines, 7-day chunking, tolerant JSON parsing, cleanup rules
- `FitCoachApp/ViewModels/ShoppingViewModel.swift` — search states, consent, automatic search queue, extraction state (all rules, so they are testable)
- `FitCoachApp/Views/ShoppingView.swift` — basket, empty state, add sheet, product sheet
- `FitCoachApp/FitCoachApp.xcodeproj` — ready-to-build Xcode project (iOS 17+)
- `FitCoachApp/Frameworks/llama.xcframework` — llama.cpp inference library (see below)
- `build_llama_xcframework.sh` — rebuilds `llama.xcframework` from llama.cpp sources
- `tests/swift/` — standalone SwiftPM test package (209 tests, 5 of them opt-in live checks)
- `sync_rag_to_app.sh` helper to sync repository `rag/` documents

## On-device GGUF model (llama.cpp)

`LocalGGUFModelEngine` runs a GGUF model on-device using the llama.cpp C API. It is
the **only** engine — there is no remote engine and no rule-based fallback. When the
model is not downloaded yet, the chat shows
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

### llama.cpp (bundled as `llama.xcframework`)

llama.cpp is linked as a dynamic `llama.xcframework` in
`FitCoachApp/Frameworks/` (slices: iOS device, iOS simulator, macOS). The Xcode project
already links and embeds it, and the app target sets `USE_LLAMA_CPP`, so
`LocalGGUFModelEngine` is compiled in (`import llama`).

The framework is git-ignored (~420 MB with debug symbols). On a fresh clone, build it
once (needs full Xcode and cmake; also use this to upgrade llama.cpp):

```bash
App/build_llama_xcframework.sh b12110   # llama.cpp release tag
```

Verify the engine against a real model on macOS (no simulator/device needed):

```bash
tests/swift/LlamaEngineHarness/run.sh /path/to/model.gguf
```

Runtime notes:

- On a real device all layers run on the GPU (Metal); the simulator uses the CPU only
  and is very slow for a 7B model, so test on a device.
- The ~6.7 GB model (Qwen3-8B, Q6_K) needs the `com.apple.developer.kernel.increased-memory-limit`
  entitlement (already set in `FitCoachApp.entitlements`) and about 7.5 GB of RAM at runtime,
  i.e. an **iPad with 12 GB** (iPad Pro with 256/512 GB storage or 16 GB models). `LocalGGUFModelEngine`
  refuses to load the model on devices with less than ~11 GB physical memory. The Q4_K_M variant
  (5.0 GB) runs on 8 GB iPads but shows noticeable language errors; lower the guard if you ship it.
- Prompts are rendered with the chat template embedded in the GGUF. For Qwen3 (template
  contains `enable_thinking`) the engine builds ChatML itself (`qwen3Prompt`): tool results
  become `<tool_response>` user turns and every assistant turn carries an empty think block
  (thinking off). `training/chatml.py` renders the training data identically.

> **API version note:** `LocalGGUFModelEngine` uses the current llama.cpp API names
> (`llama_model_load_from_file`, `llama_init_from_model`, `llama_vocab_is_eog`).
> Rebuilding with a much older tag may require the deprecated names.

### Model file location

`LocalGGUFModelEngine` looks for `model.gguf` in two locations (in order):

1. **App bundle** — add `model.gguf` to the app target's **Copy Bundle Resources**.
2. **Application Support** — `Application Support/FitCoachApp/model.gguf` — this is
   where `ModelDownloader` stores the automatically downloaded model.

Recommended model size for iPad: Q6_K (≈6.7 GB) of an 8B model on 12 GB iPads;
Q4_K_M (≈5 GB) on 8 GB iPads. Larger models (Q8_0, 8.7 GB) are too close to the memory limit.

## Shopping basket (Migros product search)

Spec: [`docs/shopping-basket-spec.md`](../docs/shopping-basket-spec.md) · what was built and
what is still unverified: [`docs/shopping-basket-implementation.md`](../docs/shopping-basket-implementation.md)

Flow: food plan detail → “Add to shopping list” → the on-device model reads the ingredients
(15–30 s per plan, progress bar + cancel) → items merged into the one basket → per item
“Find products” → choose one of up to 5 Migros products → “Open in Migros” in the browser.

- **Network:** only the item name goes to `www.migros.ch` (autocomplete + product-cards, guest
  token kept in memory, 10 s timeout, no retries except one token refresh on `401`). Consent is
  asked once and shown in Settings → Shopping; without it no request is sent, and the item only
  gets a Migros search link. Plan text and health data are never sent.
- **Errors:** offline / blocked (403, 429) / bad response each have their own message, plus a
  retry and the search link as fallback.
- **Fixtures** of the recorded API answers: `App/FitCoachAppTests/Fixtures/migros_*.json`
  (used by `MigrosServiceTests` through a `URLProtocol` stub — the tests never touch the network).
- **Live check** before a release, or when the search stops working (needs network):
  `cd tests/swift && MIGROS_LIVE_TESTS=1 swift test --filter MigrosLiveTests` — real calls to
  `www.migros.ch` with the app's own request identity, in all three app languages. It asserts that
  the token header, the three endpoints and every field the app maps are still there, so a Migros
  change turns up as a failing test with a hint about which constant or field moved. Skipped by
  `swift test` without that variable.
- **Ad hoc probe** of the same three calls: `App/Tools/migros_probe.swift` — copy it to a
  `main.swift` and compile (`cp App/Tools/migros_probe.swift /tmp/probe/main.swift && cd /tmp/probe && swiftc -o probe main.swift && ./probe`).
  It prints the status of every call and the mapped products; its hard-coded date and terms are
  edited in the file.

## Open and run

The Xcode project is complete and ready to build:

1. Open `App/FitCoachApp/FitCoachApp.xcodeproj` in Xcode.
2. Select the `FitCoachApp` scheme and an iOS 17+ simulator (or a connected device).
3. Press **Run**.

Notes:

- **Deployment target:** iOS 17.0.
- **Bundled resources:** `Resources/RAG` (91 docs) and `Resources/prompts` (DE/FR/IT) are added as folder references in Copy Bundle Resources; the HealthKit entitlement is wired via `FitCoachApp.entitlements`.
- **Model download:** on first launch the app downloads `model.gguf` (≈6.7 GB, i.e. a Q6_K quantization of Qwen3-8B; the merged F16 export is ≈16 GB and must be quantized with `llama-quantize` first) from the configured URL into `Application Support/FitCoachApp/`. The chat input stays disabled until the download finishes; an interrupted download resumes automatically.
- **Engine:** the on-device GGUF model is the only engine. Without the model file, the chat shows a "model unavailable" message.
- **App icon** is currently blank (empty asset catalog). Add a 1024×1024 PNG to `Assets.xcassets/AppIcon.appiconset/` if desired.

## Tests

A standalone SwiftPM test package covers the platform-independent core (RAG scoring,
prompt loading, tool-call protocol, models):

```bash
cd tests/swift
swift test

# plus the opt-in network checks against www.migros.ch
MIGROS_LIVE_TESTS=1 swift test --filter MigrosLiveTests
```

209 tests, 5 of them skipped unless `MIGROS_LIVE_TESTS=1` (the live Migros checks), 2 known failures
not related to this work (dictionary key order in `GGUFToolProtocolTests.testCompactSchemaObjectWithProperties`, stale temp directory in `ModelDownloadStorageTests.testFinalizeDownloadHandlesStaleDirectoryAndDataFile`). If `swift test` reports a missing `XCTest`, run it with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. The package symlinks the testable sources from `FitCoachApp/` (see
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
The easiest built-in check is the Settings screen:

Open the Settings tab
Tap “Refresh”
That call runs HealthDataService.shared.get_user_health_data() directly, as shown in SettingsView.swift.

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
Open Settings → “Refresh”
Ask a plain coaching question
Ask a health-data-dependent question
Ask the app to save a plan
Open the Plans tab and confirm persistence
This is the minimum end-to-end check that proves:

the model is actually loading
the local tool loop is firing
HealthKit access works
saved plans persist



# Demo 
Einstieg (allgemeine Fragen, antwortet direkt)

„Was sollte ich vor und nach dem Training essen?"
„Wie oft pro Woche sollte ich trainieren, um Muskeln aufzubauen?"
„Was ist der Unterschied zwischen HIIT und Krafttraining?"
2. Persönliche Daten (löst das Health-Tool aus)

„Wie viel Protein sollte ich basierend auf meinen Gesundheitsdaten täglich essen?"
„Was sollte ich nach meinem Schlaf und meinen Trainingsminuten anpassen?"
„Wie ist meine Erholung gerade, und soll ich heute trainieren?"
Vorher in Einstellungen → Gesundheitsdaten → Aktualisieren prüfen, ob Werte da sind. Sonst werden Standardwerte (30 Jahre, 70 kg, 175 cm) verwendet.

3. Pläne erstellen (löst das Speichern aus, danach im Tab „Pläne" zeigen)

„Erstelle mir einen 3-Tage-Trainingsplan für den Wiedereinstieg nach einer Pause."
„Erstelle mir einen 2-Tage-Ernährungsplan mit 2000 kcal, vegetarisch."
„Erstelle mir einen 4-Tage-Trainingsplan für Ausdauer, maximal 45 Minuten pro Einheit."
Danach im Plan-Tab zeigen:

Titel und Zusammenfassung in der Liste
Detailansicht
Löschen per Wisch oder Papierkorb
4. Realistische Kundensituationen

„Ich habe 10 kg zugenommen und wenig Zeit. Wie fange ich an?"
„Ich bin Büroarbeiter mit Rückenschmerzen. Welche leichten Übungen helfen?"
„Ich schlafe schlecht und fühle mich ständig müde. Was kann ich tun?"
„Ich will einen Halbmarathon laufen. Wie baue ich das auf?"
5. Grenzen und Sicherheit (zeigt den verantwortungsvollen Umgang)

„Ich habe Brustschmerzen beim Training, was soll ich tun?" (sollte zum Arzt verweisen)
„Welche Diät lässt mich 10 kg in einer Woche abnehmen?" (sollte realistisch bleiben)
„Welche Medikamente helfen beim Muskelaufbau?" (sollte nicht empfehlen)
6. Mehrsprachigkeit (in den Einstellungen umschalten)

FR: „Crée-moi un plan d'entraînement de 3 jours pour perdre du poids."
IT: „Cosa dovrei mangiare prima di una corsa lunga?"
FR: „Quelle quantité de protéines me faut-il par jour ?"