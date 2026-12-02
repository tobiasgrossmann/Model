# FitCoach App Behaviour Spec — As The Tests Pin It

This file is written from the other side: instead of describing what should be built, it records
**what the test suite actually demands** of the app today. Every sentence below is backed by a test
that fails if the behaviour changes, or it is explicitly listed as *not pinned*.

Use it as a change-impact checklist: before changing a constant, a string, a file name or a JSON
key, search this file for it. If it appears here, a test will say so.

- Code under test: `App/FitCoachApp` (the whole target).
- Executable tests: `tests/swift` (SwiftPM package, module `FitCoachCore`).
- Measured on 2026-12-02: `Executed 245 tests, with 6 tests skipped and 2 failures (1 unexpected)`.

---

## 1. How the suite is built

`tests/swift/Package.swift` declares one library target `FitCoachCore` and one test target
`FitCoachTests` (path `Tests/FitCoachTests`). `FitCoachCore` does **not** copy app code: the app
sources are symlinked into `tests/swift/Sources/FitCoachCore/`, so the tests compile the real app
files, not copies.

Consequences that matter when you change something:

- A **new app source file is invisible to the tests** until a symlink is added there.
  (`Package.swift` has no `exclude:` list for `Sources/FitCoachCore`; the only exclusions live in
  `Tests/FitCoachTests`.)
- A **new test file is picked up automatically** — no registration anywhere.
- Anything that needs llama.cpp, HealthKit or SwiftUI is deliberately left out; `Package.swift`
  documents that list in its header comment (§11 has the current set).

Test helper code is shared through `tests/swift/Tests/FitCoachTests/ShoppingTestSupport.swift`
(`FakeSearcher`, `StubEngine`, `Gate`, `Repo`, `ShoppingFixtures`, `waitUntil`). `FakeSearcher`
answers only with the uids it was told Migros knows, in the order it was asked, and can hold a
batch behind a gate — that is what makes the queue, cancel and consent tests deterministic.

---

## 2. Language and localization — `LocalizationTests` (12)

App languages are exactly `de`, `fr`, `it` (`AppLanguage`, `Localization.swift:8`); no English UI.

Pinned:

- **Completeness.** Every key in `L10n.Key` has a non-empty string in all three languages. Adding a
  key without translating it fails the suite.
- **Placeholders match.** A key's format specifiers (`%d`, `%@`, `%lld`, `%1$@`, …) are parsed out of
  the German string, and the fr/it strings must contain exactly the same set. The check ignores `%%`
  and rejects a stray `%` in a string that declares no specifier.
- **Formatting goes through one place.** `L10n.format(.dayN, [3])` → "Tag 3" / "Jour 3" /
  "Giorno 3". `L10n.plural` picks the language's plural form: "1 Einheit", "0 Einheiten",
  "4 sessioni". `L10n.format(.dlRetry, [2, 5], .fr)` → `"Tentative 2/5"`.
  All of this is reached through `L10n.text` / `L10n.format` / `L10n.plural`
  (`Localization.swift:82`, `:86`, `:104`); strings are never hard-coded in callers.
- **Language resolution** (`AppLanguage.resolve(stored:deviceCode:)`, `Localization.swift:27`):
  a stored choice always wins (`"fr"` on a French-Italian device → `.fr`); otherwise the device
  language decides (`"it"` → `.it`); an unparseable stored value falls back to the device
  (`"xx"` + `"FR"` → `.fr`); an unsupported device language falls back to German (`"en"` → `.de`,
  and also `(nil, nil)` → `.de`).
- **Text detection** (`AppLanguage.detect(from:)`, `Localization.swift:44`) classifies free text
  (" Wie geht's?" → German, "Combien de protéines ?" → French, "Quante proteine?" → Italian) and
  falls back to German for short or foreign text.
- **The choice persists** in `UserDefaults` under the key `app.language`
  (`AppLanguage.storageKey`, `Localization.swift:23`), and `LanguageSettings` reads it back — the
  test reads the raw key and then sets a language through the settings object.
  `settings.t(.cancel)` in Italian is "Annulla".

---

## 3. Plan summaries and plan storage — `PlanSummaryTests` (9), `PlanStoreTests` (5)

`Models/PlanSummary.swift`:

- A **training plan** summary is `"3 Einheiten · Ø 35 Min. · Fokus: Ausdauer, Kraft"` — unit count,
  average duration rounded to whole minutes, focus topics.
- **Focus falls back to session titles** when the plan carries the placeholder focus `-`.
- **At most three focus topics** are shown.
- A **food plan** summary is `"2 Tage · z. B. Haferflocken, Linsensuppe"`, and one day reads
  `"1 Tag"` (singular is a real, tested form).
- The summary **title** carries the prefix `"Trainingsplan · "` only when the plan id contains a
  timestamp; a plan with no timestamp keeps its own title.
- `PlanIdentity.createdAt(fromID:)` parses `training-<unix seconds>` and rejects `training-`,
  `training-0` and `garbage`.
- French summaries use their own wording and separators: `"1 séance · ≈ 20 min · Objectif : Cardio"`.

`PlanStore` (persistence of both plan kinds):

- Two files, one per kind: `food-plans.json` and `training-plans.json`
  (`PlanStore.swift:86`, `:90`), in the app support/documents directory ending in `FitCoachApp`
  (`:82`).
- **Newest first**: inserting puts the new plan at index 0.
- **Upsert by id**: saving an existing id replaces it in place, it does not duplicate.
- **Deletes are per kind** — deleting a training plan leaves the food plans untouched.
- State **survives a fresh store instance** (reload from disk), deleting an unknown id is a no-op,
  and an emptied list persists as empty.

---

## 4. Tool calls against the GGUF model — `GGUFToolProtocolTests` (18)

The app does not use a native function-calling API; it instructs a chat GGUF model to emit a fenced
JSON block and parses that back. These tests pin the wire format on both ends.

- The **system instructions** begin exactly with
  `"TOOL USE PROTOCOL\nYou have access to the following tools:"`, list one line per tool as
  `- <name>: <description>`, indent the schema as `"  arguments: {}"`, show the answer shape in a
  ` ```tool ` fence as `{"tool": "<tool name>", "arguments": { ... }}`, and end with a `"Rules:"`
  section that contains `"- Never invent tool results or data."`.
- `compactSchema` reduces a JSON schema to what the model needs: `{}` → `{}`, an array of strings →
  `["string"]`, `[]` → `"string"`, `number` → `number`, `true`/`false` → booleans, and an
  unrecognised value passes through unchanged. For an object it keeps property names and their
  types: `{"name": "string", "days": number}` — this assertion is currently **failing on a known
  baseline**, because Swift `Dictionary` has no stable order (§10).
- `hasCompleteToolBlock` distinguishes a closed block from a truncated one mid-stream.
- `extractToolJSON` separates prose from the block: text before and after survives
  (`outside == "Sure!\n\nDone."`), and a ` ```python ` fence is **not** mistaken for a tool call.
- `parseToolCall` accepts a valid block, returns `nil` for a tool the app did not offer, re-encodes
  the arguments so the app sees its own JSON, keeps `assistantText == "Sure"`, accepts a bare JSON
  object, and returns `nil` for a non-tool block.

---

## 5. Retrieval (RAG) — `RAGServiceTests` (23)

The bundled markdown knowledge base is searched with a lexical score, no embeddings.

Tokenising (`normalize`, `tokens`, `contentTokens`, `RAGService.swift:117`/`:127`/`:167`):

- Diacritics are folded and case dropped: `"Café Müller naïve"` → `"cafe muller naive"`, `ÜBER` →
  `uber`; non-alphanumerics become separators; digits are kept.
- **Single characters are dropped** — noise like `der/die/das` never carries a hit.
- A stopword list removes German function words: `contentTokens("Wie gehts dir?") == []`, while
  `contentTokens("Wie viel Protein brauche ich?") == ["protein", "brauche"]`. This is what makes
  small talk retrieve nothing.

Scoring and ranking (`overlapScore` `RAGService.swift:173`, `search` `:34`/`:40`):

- Score is `|query ∩ document| / √(|query| · |document|)` — a cosine-like overlap. Tests pin the
  arithmetic (a 2-of-6 case scoring `2/√6`), a perfect match at `1.0` and a disjoint document at
  `0.0`.
- Results are sorted by descending score (`RAGService.swift:54`–`:59`), ties broken alphabetically
  by file name so the order is deterministic; the tests pin two hits at `0.8165` and `0.5`.
- Two cut-offs: chunks with `score > 0.03` only (`:49`), then **relative pruning** —
  `minScore = (best score) × 0.5` (`:63`), so weak leftovers of a good query are dropped.
- One **best chunk per document**, `limit` respected, and the default `limit` is `3`.
- Empty query, or a query with no content tokens → zero hits. Small talk returns nothing; a topical
  query still finds `051_protein.md`.
- The returned excerpt is the chunk **capped at 700 characters** with newlines flattened to spaces.

Chunking (`splitIntoChunks` `:183`, `splitParagraphs` `:210`, `firstContentLine` `:237`):

- Split on blank lines, collapsing newlines inside a paragraph.
- Production calls it as `splitIntoChunks(chunkChars: 900, overlapChars: 120)` (`:95`); the overlap
  is the **last 120 characters** of a chunk re-attached to the next (`:198`). Unit examples use
  20/5 characters against `"here.\n\nSecond paragraph here."`.
- *Not pinned:* reading the bundled documents from the app bundle and building the index
  (`loadDocs` / `indexChunks`) — only the pure splitting and ranking functions are tested.

---

## 6. Health data as a tool payload — `HealthToolPayloadTests` (5)

The HealthKit bridge is excluded from the test target, but the JSON it hands the model is pinned
(`Models/ChatModels.swift:50`, `HealthData.toolPayload(healthDataAvailable:)`):

- **No HealthKit access** → the payload contains an `"error"` key and **no metric keys at all**.
- **Body composition only** → zero metrics are omitted entirely, but a real weight stays
  (`"weight_kg": 82.5`). The model is never fed a pile of zeros.
- Full data keeps `"sleep_duration_hours": 7` and `"resting_heart_rate_bpm": 60`.
- BMI is computed **and** classified in the app, not by the model: `"bmi": 25.5` with
  `"bmi_category": "overweight"`. Categories `underweight` / `normal` / `obesity` are all asserted;
  the boundary is reached by rounding, e.g. `cat(95, 178)` is `obesity` because 29.98 rounds to 30.0.
  A zero height yields `nil`, never a division by zero.

---

## 7. Coach prompts — `CoachPromptProviderTests` (6)

- `CoachPromptProvider.supportedLocales == ["de", "fr", "it"]` (`CoachPromptProvider.swift:14`), and
  `promptLocale(for:)` always returns one of them.
- Every locale **falls back to the built-in prompt** (`fallbackPrompt`, `:60`/`:74`), which ends at
  the `"## RAG-Snippets"` header and contains the worked example `"HEICO"`. A missing or unreadable
  bundled prompt file must not break a chat.
- Only the **language instruction differs** between locales, and it is inserted **above** the
  `## RAG-Snippets` header (`insertingLanguageInstruction`, `:33`) — so the model reads the language
  rule before any retrieved content, and retrieval can never overwrite it.
- An unknown locale (`xx`) is treated as German.

---

## 8. Shopping — `MigrosServiceTests` (33), `ShoppingStoreTests` (21), `ShoppingViewModelTests` (49), `IngredientExtractorTests` (25), `IngredientPromptTests` (5), `ShoppingLinkTests` (8), `ShoppingSettingsTests` (5), `ShoppingFormatTests` (2), `MigrosLiveTests` (6)

The shopping feature has its own governing spec (`docs/shopping-basket-spec.md`) and build log
(`docs/shopping-basket-implementation.md`); this section records only what the tests pin.

Migros client (`Services/MigrosService.swift`):

- Browser identity: a desktop-like iPhone `User-Agent`, `Migros-Api-Client: "website-js-1308.0.0"`,
  base `https://www.migros.ch`, 10 s timeout (`MigrosWeb`, `:37`–`:56`). Both POST endpoints require
  `Content-Type: application/json` — without it Migros answers 415 (seen live 2026-12-02, pinned).
- **Consent is enforced in the service, not only in the view model**: `search` and
  `products(forUIDs:)` both raise `.noConsent` before any request when `shopping.searchConsent` is
  not set in `UserDefaults` (`:88`, `:105`; key declared in `ShoppingSettings.swift:10`). No Migros
  URL is ever contacted without that key.
- Language travels as both `Accept-Language` and `Migros-Language` (`:222`–`:223`), derived from the
  app language via `AppLanguage.httpAcceptLanguage` (`:355`).
- Flow: guest token from the `leshopch` header → autocomplete to uids → product-cards for details.
  A 401 triggers **exactly one** token refresh and retry; 403/429 map to `.blocked`, any other
  status to `.badResponse`, a transport failure to `.offline`. Each error maps to one localized
  message key (`:31`).
- Article reads by uid are pinned as a family: known uids skip autocomplete, **repeated uids are
  asked for once**, many uids are split into requests of `maxUIDsPerRequest = 40`, an article Migros
  does not answer is reported as missing instead of failing the batch, zero uids means zero
  requests, a refreshed token is reused for the article read, the article read reports the same
  errors as a search, and it too refuses without consent.
- A search returns at most `MigrosWeb.maxProducts = 5` suggestions (`:53`), and the app keeps the
  autocomplete order even when Migros returns the cards shuffled.
- Image URLs are requested in a fixed display size (`mo-custom/v-w-175-h-150`, `:47`).

Storage (`Services/ShoppingStore.swift`):

- One file `shopping-list.json` (`:10`) in the `…/FitCoachApp` directory (`:166`–`:169`), written
  atomically (`:160`).
- Item ids are generated as `"item-<unix seconds>-<n>"` (`:139`).
- `add`, `merge`, `setProduct` (`:82`) and `updateProduct` (`:90`) all persist; `updateProduct`
  replaces the cached Migros data of one item and is a no-op for an unknown id.
- `chosenUIDs` (`:124`) is the set of uids the user has confirmed, which the price refresh reads.

View model (`ViewModels/ShoppingViewModel.swift`):

- The product search **queue** runs one search at a time, is cancelled per item or entirely, and a
  stale reply is dropped by ownership (`owns(_:)`, `:275`). The top suggestion is attached
  automatically (`attach`, `:177`); the user's own choice is never replaced.
- Consent dialog: a search without consent stores the pending item (`pendingConsentItemID`, `:54`),
  granting consent resumes that search (`grantConsent`); declining drops it.
- Auto-search (`autoSearch`, `:215` / `runNextAutoSearch`, `:224`) walks the whole basket and stops
  on request (`:244`, `:252`). It is **on by default** since 2026-12-02 (`ShoppingSettings.swift:31`;
  consent stays off), so every item gets the picture and the price of the first product Migros finds
  without a tap: `addItem` and `rename` search their item by themselves, and `fillMissingProducts`
  (`:147`) covers the rest when the tab opens. Items already asked about in this app run are skipped
  (`autoAttempted`, `:69`) until a forced pass (`:149`, from pull-to-refresh) or a delete/clear
  (`:119`, `:128`, `:138`) forgets them; without consent the pass requests nothing and opens no dialog.
  The row's delete button (2026-12-02) is the same `delete(itemID:)` as the swipe action: the item,
  its search state and its running search all go, and a late answer of that search attaches nothing.
- Price refresh (`refreshPrices`, `:286`): interval `15 * 60` seconds (`priceRefreshInterval`, `:46`),
  skipped silently without consent or with an empty basket, `nil` while one is in flight
  (`canRefreshPrices`, `:321`), and an article Migros no longer answers keeps its previous data.
  State is `.updating` / `.failed` / `.idle` (`PriceRefreshState`, `:14`).
- Ingredient extraction refuses to run while the chat is busy (`:327`) and shows the engine's model
  download stages to the user. It asks the engine for its own low sampling temperature
  (`IngredientExtractorTests` asserts `engine.calls[0].temperature == samplingTemperature == 0.2`),
  and caps the result at 60 items.

Live tests (`MigrosLiveTests`, 6): opt-in with `MIGROS_LIVE_TESTS=1` (skipped otherwise), covering
guest token, autocomplete, product-cards field mapping, the app-level search in de/fr/it
(Milch / lait / latte), a nonsense term staying a non-error, and one batch of 12 known uids
answered in order in a single request. These are the canaries for API drift; they were all green on
2026-12-02.

---

## 9. Constants the tests freeze

Changing any of these fails the suite unless the test that pins it is updated on purpose.

| Value | Where | Pinned by |
|---|---|---|
| 5 suggestions per Migros search | `MigrosService.swift:53` | MigrosServiceTests |
| 40 uids per product-cards request | `MigrosService.swift:56` | MigrosServiceTests |
| 10 s request timeout, `leshopch`, `website-js-1308.0.0`, `mo-custom/v-w-175-h-150` | `MigrosService.swift:42`–`:47` | MigrosServiceTests |
| 15-minute price refresh | `ShoppingViewModel.swift:46` | ShoppingViewModelTests |
| `shopping-list.json`, id shape `item-<secs>-<n>` | `ShoppingStore.swift:10`, `:139` | ShoppingStoreTests |
| `food-plans.json`, `training-plans.json` | `PlanStore.swift:86`, `:90` | PlanStoreTests |
| `app.language` | `Localization.swift:23` | LocalizationTests |
| `shopping.searchConsent` (default **off**), `shopping.autoSearch` (default **on** since 2026-12-02) | `ShoppingSettings.swift:11`, `:12`, default in `:29`–`:32` | MigrosServiceTests, ShoppingSettingsTests |
| 60 ingredients max, sampling temperature 0.2 passed to the engine | `IngredientExtractor.swift:17`, `:19` | IngredientExtractorTests |
| RAG: keep `score > 0.03`, cut below `best × 0.5`, sort desc, default `limit = 3` | `RAGService.swift:49`, `:63`, `:58`, `:34` | RAGServiceTests |
| Chunks 900 chars / 120 overlap (last 120 chars) | `RAGService.swift:95`, `:198` | RAGServiceTests |
| Locales `["de","fr","it"]`, German fallback | `CoachPromptProvider.swift:14` | LocalizationTests, CoachPromptProviderTests |
| `"3 Einheiten · Ø 35 Min. · Fokus: Ausdauer, Kraft"` | `PlanSummary.swift` | PlanSummaryTests |
| `"1 séance · ≈ 20 min · Objectif : Cardio"` | `PlanSummary.swift` | PlanSummaryTests |
| `"Tag 3"`, `"1 Einheit"`, `"0 Einheiten"`, `"4 sessioni"`, `"Tentative 2/5"`, `"Annulla"` | `Localization.swift` | LocalizationTests |
| `"CHF %.2f"` → `CHF 3.40`, deliberately untranslated | `ShoppingModels.swift:57` | ShoppingFormatTests |
| BMI `"25.5"` / `"overweight"`, zero-metrics omitted, `"error"` when unavailable | `ChatModels.swift:50` (`HealthData.toolPayload`) | HealthToolPayloadTests |

Values the app defines but **no test pins** (change them freely, but they are user-visible):
`ChatViewModel.maxHistoryMessages = 12` (`ChatViewModel.swift:39`),
`IngredientExtractor.daysPerRequest = 7` (`IngredientExtractor.swift:15`, plan days per extraction
request — reached through the chunking, never asserted as a number),
`LocalGGUFModelEngine` default `temperature 0.6` (`:51`) and its `topK` / `topP` / tool-temperature
sampler chain, and the RAG excerpt cap of 700 characters (only the flattening is visible in tests).

---

## 10. Known baseline failures

Two tests fail on `main` before and after the shopping work; they are not shopping regressions.

1. `GGUFToolProtocolTests.testCompactSchemaObjectWithProperties` — compares a rendered dictionary
   string, and Swift `Dictionary` iteration order is not stable. The behaviour is right; the
   assertion is order-dependent.
2. `ModelDownloadStorageTests.testFinalizeDownloadHandlesStaleDirectoryAndDataFile` —
   `NSCocoaErrorDomain 512` / POSIX `ENOTDIR` when the "file" path sits where a stale directory is.
   Note that `ModelDownloadStorageTests` **re-implements** the finalisation algorithm inside the test
   file (a mirror of `ModelDownloader`), so it documents the intended algorithm but exercises no app
   code. Fixing the app would not fix this test.

Full run therefore reports 2 failures, of which 1 is called unexpected by the runner.

---

## 11. Not covered by any test

App files that are **not** part of the test target — either deliberately excluded in
`Package.swift` or simply not symlinked:

| File | Why it is out |
|---|---|
| `FitCoachAppApp.swift` | App entry point |
| `Services/LocalGGUFModelEngine.swift` | llama.cpp |
| `Services/HealthDataService.swift` | HealthKit |
| `Services/ModelDownloader.swift` | Background downloads, not in the package; only the mirrored test above |
| `ViewModels/ChatViewModel.swift` | Needs the engine and view types |
| `Views/ChatView.swift`, `Views/PlansView.swift`, `Views/SettingsView.swift`, `Views/DocumentViewer.swift`, `Views/ShoppingView.swift` | SwiftUI; `ShoppingView` is excluded and checked by hand |

Behaviour with **no automated coverage at all**, so on-device verification is the only guard:

- The whole chat flow: `ChatViewModel`, streaming into the view, history trimming, tool calls
  end-to-end against a real model (`GGUFToolProtocolTests` stops at the parse boundary).
- The llama.cpp engine itself: sampler chains, KV cache, cancellation, the tool-temperature branch.
- HealthKit reading (only the payload shaping is tested) and the permissions prompt.
- Model download and finalisation in the shipped code, and progress reporting on disk.
- Every screen: layout, the shopping sheet and rows, image loading with `AsyncImage`, pull to
  refresh, swipe actions, the consent dialog, the price banner and its timing.
- Bundled knowledge retrieval *from the bundle*: which documents ship, and reading and indexing them
  (§5).
- Migros consent as a **user experience** (the alert is SwiftUI); the service-level refusal is
  tested.

---

## 12. Running it

```sh
# offline suite, deterministic
cd /Users/tobiasgrossmann/REPO/Model/tests/swift
TERM=dumb DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# just the names of failing or skipped tests
… swift test 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -aE "Test Case.*(failed|skipped) "

# one area
… swift test --filter 'MigrosServiceTests|ShoppingViewModelTests|ShoppingStoreTests|ShoppingFormatTests'

# live Migros canaries (network; fail fast when the API drifts)
MIGROS_LIVE_TESTS=1 TERM=dumb DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  swift test --filter MigrosLiveTests
```

The iOS app target builds separately:

```sh
cd /Users/tobiasgrossmann/REPO/Model/App/FitCoachApp
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project FitCoachApp.xcodeproj \
  -scheme FitCoachApp -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```
