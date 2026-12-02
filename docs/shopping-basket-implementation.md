# Shopping Basket — Implementation Record

Spec: [shopping-basket-spec.md](shopping-basket-spec.md). This file records what was built,
how it maps to the requirement ids of spec §4, what the tests cover, and what was **not**
verified. It is a build log, not a second spec — the spec stays the source of truth.

Last updated: 2026-12-02.

## Status

| Spec §11 step | State |
|---|---|
| 1. Extraction eval with the real model, prompts final | done before this work (spec §3.3) |
| 2. `ShoppingModels`, `ShoppingStore`, tests | done |
| 3. `ShoppingView` with manual items and the R5 search links | done |
| 4. `MigrosService` with fixtures and tests, product sheet, consent | done |
| 5. `IngredientExtractor` and the plan button | done |
| 6. Localization, `App/README.md`, device check | localization and README done; **device check not done** (see “Not verified”) |
| 7. R8: image, price and link for every chosen article | done, including the price refresh |
| 8. R9: picture and price on every row without a tap | done |
| 9. R10: delete button in the row | done |

All of spec §4 (R1–R10) is implemented.

App target builds: `** BUILD SUCCEEDED **` (Debug, iphonesimulator, `FitCoachApp` scheme).
Test package: `Executed 245 tests, with 6 tests skipped and 2 failures (1 unexpected)` — the 2
failures are pre-existing and unrelated to this feature (see “Pre-existing failures”); the 6 skips
are the opt-in live Migros checks (see “Commands”).

Live checks against www.migros.ch were re-run on 2026-12-02 after R9/R10: all 6 green, and the app's
own search returns `Vollmilch · Bio, 3.5% Fett, pasteurisiert 1l CHF 1.90` for `Milch` (fr/it
likewise). They
also found a real defect — deviation 8 — and measured that one product-cards call answers a whole
basket (12 articles, 12 with price and image).

## Commands

```sh
# unit tests (standalone SwiftPM package)
cd tests/swift && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# app build
cd App/FitCoachApp && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project FitCoachApp.xcodeproj -scheme FitCoachApp -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# live checks against www.migros.ch: real requests, no fixtures, opt-in
cd tests/swift && MIGROS_LIVE_TESTS=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  swift test --filter MigrosLiveTests
```

`swift test` alone skips the live checks (`XCTSkipUnless`), so the normal suite stays offline and
deterministic. Run the live filter before a release and whenever the product search misbehaves: the
failure texts name the constant in `MigrosWeb` or the field of `MigrosService.ProductCard` that moved.

`swift test` resolves the new app sources through the symlinks in
`tests/swift/Sources/FitCoachCore/` (8 new links, one per pure shopping file). `ShoppingView`
and the other SwiftUI files stay out of the package; their logic lives in
`ShoppingViewModel`, which is in it.

## Files

New app files (spec §7):

| File | Lines | Content |
|---|---|---|
| `App/FitCoachApp/Models/ShoppingModels.swift` | 61 | `ShoppingItem`, `MigrosProduct`, `ShoppingFormat.price` |
| `App/FitCoachApp/Services/ShoppingStore.swift` | 171 | basket + `shopping-list.json`, merge rules, `updateProduct` |
| `App/FitCoachApp/Services/ShoppingSettings.swift` | 34 | `shopping.searchConsent`, `shopping.autoSearch` |
| `App/FitCoachApp/Services/MigrosService.swift` | 362 | guest token, autocomplete, product cards, article read, mapping, errors |
| `App/FitCoachApp/Services/ShoppingLinks.swift` | 32 | search URL and product URL (R5) |
| `App/FitCoachApp/Services/IngredientExtractor.swift` | 209 | meal lines, chunking, tolerant JSON parse, cleanup |
| `App/FitCoachApp/Services/IngredientPromptProvider.swift` | 27 | loads `Resources/prompts/ingredients_<lang>.md` |
| `App/FitCoachApp/ViewModels/ShoppingViewModel.swift` | 416 | search states, consent, auto search and the basket pass (R9), extraction state, price refresh |
| `App/FitCoachApp/Views/ShoppingView.swift` | 648 | basket with a delete button per row (R10), empty state, add sheet, product sheet, price banner |
| `App/FitCoachApp/Resources/prompts/ingredients_{de,fr,it}.md` | 17 each | byte-identical copies of `tests/extraction_eval/prompts/` |

Changed app files: `FitCoachAppApp.swift` (store/settings/view-model injection, `cart` tab
between Plans and Settings, `AppTab.shopping`), `Views/PlansView.swift` (cart button in the
food plan detail), `Views/SettingsView.swift` (Shopping section + updated privacy text),
`Services/Localization.swift` (31 new keys: 27 for R1–R7, 4 for R8), `Services/ModelEngine.swift` +
`Services/LocalGGUFModelEngine.swift` (optional `temperature` on `chat`),
`ViewModels/ChatViewModel.swift` (exposes the shared engine to the shopping view model),
`FitCoachApp.xcodeproj` (new files and the prompt resources).

Test files (`tests/swift/Tests/FitCoachTests/`, 148 offline tests + 6 live):
`ShoppingViewModelTests` (49), `MigrosServiceTests` (33), `IngredientExtractorTests` (25),
`ShoppingStoreTests` (21), `ShoppingLinkTests` (8), `IngredientPromptTests` (5),
`ShoppingSettingsTests` (5), `ShoppingFormatTests` (2), plus
`ShoppingTestSupport.swift` with `FakeSearcher`, `StubEngine`, `Gate`, `Repo` and the fixtures
helper. `MigrosLiveTests` (6) is the opt-in live probe of the same path against www.migros.ch.

## Requirement coverage

**R1 Entry points** — `Views/PlansView.swift:195-204` adds the cart button
(`cart.badge.plus`, “Add to shopping list”) to `FoodPlanDetailView`: it starts the extraction
and switches to the new tab via `router.tab = .shopping`. The tab itself is
`FitCoachAppApp.swift:58,84-88` (`cart` icon, between Plans and Settings). Training plan
detail has no button. One basket for the whole app: a single `ShoppingStore`
(`FitCoachAppApp.swift:17`) injected as `EnvironmentObject`, merges across plans
(`ShoppingStore.merge(names:sourcePlanID:)`, `ShoppingStore.swift:45`).

**R2 Ingredients from a plan** — `IngredientExtractor.extract(from:language:onChunk:progress:)`
(`IngredientExtractor.swift:44`). Input is the plan's `days` with `-` skipped
(`mealLines`, `:83`); one request per 7 days (`daysPerRequest = 7`, `chunked`, `:15,109`);
two-message conversation with `tools: []` and no chat history (`:60-68`); temperature 0.2
through the new optional `temperature` parameter of `ModelEngine.chat` (`ModelEngine.swift:16`,
`LocalGGUFModelEngine` routes it into `makeSampler`), chat stays at 0.6. Prompts are the
eval files copied unchanged (`diff` clean for de/fr/it), loaded per plan language by
`IngredientPromptProvider`. Reply parsing is tolerant (`parseItems`, `:120`): thinking text
stripped first, first balanced JSON object (string-aware), code fences and prose ignored, a
bare array accepted, a trailing comma repaired, non-string and blank entries dropped; unusable
input gives `parseFailed`, nothing added, and the view model shows `shoppingExtractFailed`.
Cleanup (`clean`, `:193`): trim, strip leading `-`/`*`/`•`, drop blanks and `-`, drop
case-insensitive duplicates, drop generic dish words (`genericDishWords`, `:23` — spec list
plus every dish word the bundled prompts mention, e.g. `Rührei`, `Porridge`, `Frittata`), cap
60. Merge keeps one item per name and records every source plan
(`ShoppingStoreTests.testMergeRecordsEverySourcePlanWithoutDuplicates`). Rename, delete,
manual add and check-off are in `ShoppingViewModel` / `ShoppingView`
(`ItemNameField` commits on Return; `AddItemSheet`).
Refusal while the chat runs: `extractIngredients` guards `isChatBusy()`
(`ShoppingViewModel.swift:327`) and the button is disabled (`PlansView.swift:203`); the engine
is the chat's (`engineProvider: { chat.engine }`, `FitCoachAppApp.swift:29`).

**R3 Product search per item** — row action and context-menu action “Find products”
(`ShoppingView.swift:284-324`) open `ProductSearchSheet` (`:522`) with image, title, quantity,
price, `INSTORE_ONLY` note and choose (`ProductChoiceRow`, `:605`). Up to 5
(`MigrosService.maxProducts = 5`). One running search per item, a new one cancels the old:
per-item task plus a generation counter, so a late answer of a cancelled task is dropped
(`ShoppingViewModel.searchProducts/search/cancelSearch/owns`, `:158-277`). States loading /
results / no products / error with retry and the search link in the sheet footer
(`ShoppingView.swift:545-580`). Chosen product is stored with the item
(`ShoppingViewModel.choose` → `ShoppingStore.setProduct`); the top hit of a search is attached
automatically as long as the user has not chosen one (`attach`, `ShoppingViewModel.swift:177`).
**Since R9 automatic search is on by default** (`ShoppingSettings.swift:31`, an explicit off
survives a restart), so an added or renamed item searches by itself, and opening the tab passes
over the whole basket once (`fillMissingProducts`, `ShoppingViewModel.swift:147-155`, called from
`ShoppingView.swift:46-49`). Every item of that pass is asked **once per app run**
(`autoAttempted`, `:69`, marked in `autoSearch`, `:217`, cleared by `force: true` on
pull-to-refresh `ShoppingView.swift:206-209` and by delete / clear at `:119`, `:128`, `:138`). In
both cases the queue works off **one item at a time** (`autoSearch`/`runNextAutoSearch`,
`:215-242`); a manual search or a rename takes that item out of the queue
(`stopAutoSearch(of:)`, `:252-260`). Renaming drops the products of the old name and, with
automatic search on, searches the new name again (`rename`, `:107-112`).

**R4 Basket display** — sections “To buy” and “Bought” (`ShoppingView.swift:186-201`), **a trash
button in every row** (R10, `ShoppingView.swift:284-294`: `Button(role: .destructive)` →
`viewModel.delete`, accessibility label `.delete`), swipe to delete (`:304-311`) and the long-press
menu (`:311-324`) do the same, toolbar menu “Refresh prices” / “Clear bought items” / “Clear list”
behind a confirmation dialog (`:50-95`). No price sum. A row shows image, price and link
**whether or not the item has a product** (`BasketRow`, `:250-376`): with a product the image
(`ProductImageView`, `:404-434`), `CHF 3.40` (`ShoppingFormat.price`,
`ShoppingModels.swift:57`) and a link (the product page when Migros gives one, otherwise the
Migros site search for the item name), without one a placeholder in the same frame plus the
search link (`missingProduct`, `:337-358`) — that is also where “Find products” is offered.
`ProductImageView` reserves its frame even without a URL so the rows do not jump.
Deleting an item also drops its search state and a search of it that is still running
(`ShoppingViewModel.delete`, `:116-122`); the row button needs no confirmation.
The chosen articles are kept current by `refreshPrices`
(`ShoppingViewModel.swift:286`): one `product-cards` call for the whole basket (uids in basket
order, `ShoppingStore.swift:124`), started when the tab opens (`ShoppingView.swift:46-49`) together
with the R9 pass, on pull-to-refresh (`:206-209`) and from the menu (`:54`, `canRefreshPrices`
`:321`), at most every 15
minutes (`priceRefreshInterval`, `:46`) and only one at a time; while it runs a banner says
“Preis wird geprüft …” and after a failure it shows the error text and a
“Preise aktualisieren” button (`priceBanner`, `ShoppingView.swift:216-248`). Updated data goes
to the store through
`updateProduct` (`ShoppingStore.swift:90`), which keeps the basket order and writes only on
change; an article Migros no longer answers keeps what it had.

**R5 Links to the shop** — `ShoppingLinks.productURL` accepts only host
`www.migros.ch` and switches the language segment to the app language
(`ShoppingLinkTests.testProductURLIsOfferedOnlyForMigrosPages`,
`testProductURLSwitchesTheLanguageSegment`); `ShoppingLinks.searchURL` builds
`https://www.migros.ch/<lang>/search?query=<encoded name>` and is offered for items without a
product, for a product without product page, and in the error/no-results footer. Both open in
the system browser through SwiftUI `Link`.

**R6 Privacy and consent** — first search on an item shows the one-time dialog and requests
nothing until it is answered (`ShoppingViewModel.searchProducts` sets
`pendingConsentItemID`, `:161`; dialog in `ShoppingView.swift:98-110`; grant stores the switch
and retries the interrupted search). The service has the same guard as a backstop for **both**
calls (`MigrosService.swift:88,105` → `.noConsent`). Consent is also the only gate of the R9 basket
pass: without it `fillMissingProducts` (`ShoppingViewModel.swift:148`) requests nothing and opens no
dialog. Price refresh does not start without
consent (`refreshPrices`, `ShoppingViewModel.swift:287`). Settings section “Shopping” with both
switches, auto-search disabled while consent is off (`SettingsView.swift:44-50`), plus the
consent text and the updated `modelPrivacy` string
(`Localization.swift:424-427`). Extraction is on-device and needs no consent — no consent
check anywhere in `IngredientExtractor` or the extraction path.

**R7 Localization** — all new strings go through `lang.t(.key)` / `L10n` with de/fr/it; the
existing completeness test in `LocalizationTests` covers the 31 new keys. The only untranslated
literal is `CHF` in `ShoppingFormat.price`, deliberately, because Migros shows it that way.
`Migros-Language` and `Accept-Language` follow the app language (`MigrosService.swift:222-223`,
`:355`, `testAcceptLanguageMatchesEveryAppLanguage`). The search term is the item name as
written; the article read sends no text at all.

## Test coverage (spec §9)

- `ShoppingStoreTests` — add/trim/blank, unique ids including the documented
  `item-<unix time>-<n>` shape (also after a restart), case-insensitive
  merge with the first spelling kept, several source plans, merge keeps bought flag and chosen
  product, rename drops the chosen product, toggle, delete / clearBought / clearAll, unknown
  ids are no-ops, round trip through a restart, the file is written under the spec name
  `shopping-list.json`, corrupt or missing file starts an empty basket, `updateProduct` replaces the
  article of the same uid and ignores an unknown one, a refreshed article survives a restart, and
  `chosenUIDs` lists every chosen article once in basket order.
- `IngredientExtractorTests` — localized meal lines (incl. the `-` skip and a missing day
  name), 7-day chunking, tolerant parsing (items object, fences + prose, `<think>` with a JSON
  decoy, trailing comma, bare array, dangling object, non-string entries, unusable replies),
  cleanup (bullets, duplicates, dish words, cap at 60), one request per 7 days merged, stop
  when the basket is full, missing prompt / empty plan / non-list answer / only dish names /
  engine errors, cancellation between chunks, and that `genericDishWords` covers the spec list
  plus the prompt vocabulary.
- `MigrosServiceTests` — the three calls in order with method, URL, headers (`leshopch`,
  `Migros-Language`, `Accept-Language`, Safari UA, `Peer-Id`) and body shape against the
  recorded fixtures in `App/FitCoachAppTests/Fixtures/`; mapping of price/quantity/`INSTORE_ONLY`/
  image `{stack}`; order by autocomplete `productIds` even when the cards come shuffled;
  `maxProducts` limit; empty suggestions → no card request; token fetched once and reused;
  401 → exactly one refresh, then `.unauthorized`; 403 and 429 → `.blocked` (in both calls);
  unexpected status and unusable bodies → `.badResponse`; transport failure → `.offline`;
  no request at all without consent; blank terms not requested; every error has a message key;
  both POSTs send `Content-Type: application/json`, and the stub answers 415 without it exactly as
  www.migros.ch does, so a regression fails offline and not only in the live run. The article read
  (`products(forUIDs:language:)`) is covered by eight more: a known article is read **without** any
  autocomplete call (one product-cards call, one guest call, uids as asked, requested order, price
  and image mapped); repeated uids are asked for once; 45 uids come back in two requests of
  `maxUIDsPerRequest` + the rest, all in order; an uid Migros does not answer is simply missing
  instead of failing the batch; no uids means no request at all; a token refreshed after 401 is also
  used for the article read; 403 gives `.blocked` here too; without consent it throws `.noConsent`
  and sends nothing.
- `MigrosLiveTests` (opt-in, `MIGROS_LIVE_TESTS=1`) — real requests to www.migros.ch with the app's
  own request identity: the guest endpoint still hands out the `leshopch` token; autocomplete still
  answers with positive `productIds`; product-cards still decode into `MigrosService.ProductCard`
  **and** still carry `uid`, `migrosId`, `title` and `productUrls` as raw JSON keys (those decoder
  fields are optional, so a rename would otherwise stay invisible); at least one mapped product
  carries a price, a quantity, an image URL built from the `{stack}` template, and a
  `www.migros.ch` URL that `ShoppingLinks.productURL` accepts; `MigrosService.search` returns usable
  products for `Milch` / `lait` / `latte` in the three app languages; an unknown term stays in the
  empty state instead of becoming an error. The sixth test is R8's premise: it collects uids from
  eight ordinary terms and reads them back through `products(forUIDs:)`, so a Migros that answers a
  batch only partially — which the basket would silently show as stale prices — fails. Measured
  2026-12-02: 12 uids in one request, 12 articles, 12 priced, 12 with image. No specific article is
  asserted, so only an API change turns them red.
- `ShoppingLinkTests` — search URL per language and query parameter, percent-encoding
  (`Äpfel rot`), trimming and empty names, product URL language segment, HTTPS forcing,
  paths that do not start with a language, host check.
- `ShoppingViewModelTests` — consent dialog instead of a request, grant retries, decline
  requests nothing; results / no results / service error / unknown error → `.badResponse`;
  unknown item ignored; choose, toggle; rename cancels a running search and its answer never
  arrives; delete and clear drop search state; auto search only with both switches on and only
  one item at a time; extraction merges into the basket, adds nothing new for known items,
  refuses while the chat is busy, reports `.noModel` (no engine, or `modelNotFound` mid-run)
  and `.notRead` (unreadable answer, missing prompt), one extraction at a time, cancel clears
  the status and discards the answer, the model stages (loading model, generating) are shown
  like the chat shows them, auto search runs for the newly added items and keeps going after a
  manual search interrupts the item it is working on. R8 adds two groups: the article an item
  shows (a successful search sets the top hit on an item that has none, the automatic search does
  the same, a later search never replaces the article the user chose, renaming with automatic search
  on searches the new name again), and the price refresh (a refresh reads the chosen articles and
  their price changes from 1.95 to 2.45 in the store; every chosen uid is asked once, in basket
  order, in one request; it is skipped without consent and while nothing is chosen; it runs once per
  interval and immediately when forced, which also pins the 15 minutes; a failure keeps the stored
  article and shows its message; an article Migros no longer answers keeps its data; the state is
  `.updating` while the call runs; a second refresh while one runs is refused with `nil`). R9 adds the
basket pass: opening the tab searches every item that has no article, in basket order, and its first
hit becomes the row's article with price and image; a row that already has an article is not searched
and keeps it; without consent nothing is requested and no consent dialog opens; an item Migros
answered with nothing is asked again only when forced, which pins the once-per-app-run rule; the pass
works off one item at a time; with consent only — no other switch touched — a newly added item is
searched by itself and shows the first hit. R10 adds the delete case: removing an item while its
automatic search is still running keeps the item out of the basket, leaves it without a search state
and attaches nothing from the late answer.
- `ShoppingFormatTests` — every price is shown with two decimals, including whole numbers
  (`CHF 5.00`) and zero, and the text is identical in all three app languages and without a
  thousands separator.
- `IngredientPromptTests` — the bundled `ingredients_<lang>.md` are byte-identical to
  `tests/extraction_eval/prompts/` for all three languages, every `AppLanguage` has its own
  file, and the text asks for the `{"items": …}` object and excludes water and salt (the rules
  the extraction parser and cleanup rely on).
- `ShoppingSettingsTests` — consent defaults to **off** and automatic search defaults to **on**
  (R9), both are stored under the spec keys `shopping.searchConsent` and `shopping.autoSearch`, they
  survive a restart, an automatic search the user turned off **stays** off after a restart (the
  default must not overwrite an explicit off), and turning one switch off leaves the other.

Manual checks of spec §9 were **not** run (see “Not verified”). The live checks were run on
2026-12-02, all 6 green.

## Decisions and deviations

1. **Item cap 60.** Spec §4 R2 says “at most 60 items per plan”, spec §9 says “limit of 40”.
   Followed the requirement (60); the test pins it with a comment
   (`IngredientExtractor.maxItems`, `testCleanCapsTheBasket`).
2. **Progress states.** R2 wants the extraction to show the same stages as the chat. The
   engine's existing `GenerationProgress` is forwarded from the extraction (`progress:` on the
   chat call) and mapped in the view model: `loadingModel` → `.loadingModel`,
   `readingPrompt`/`generating` → `.generating(current:total:)`, while `onChunk` drives
   `.reading(current:total:)`. The banner shows the chunk progress bar, the `n/m` counter and a
   cancel button (`ShoppingView.extractionBanner`, `:116-145`).
3. **Auto search is a queue.** The first version cancelled the running search whenever the next
   item was queued, which dropped searches for items the user never touched. It is now a FIFO
   queue with one running task (`runNextAutoSearch`), and a manual search on an item removes
   only that item (`stopAutoSearch(of:)`). Removing the item **in flight** also has to restart
   the queue: the cancelled task hands the queue over to whoever cancelled it, so without that
   restart every item behind it waited forever. `testManualSearchOfTheRunningAutomaticItemKeepsTheQueueMoving`
   failed on exactly this before the fix and now pins it together with
   `testAutomaticSearchWorksOffOneItemAtATime`. The interrupted item briefly has two requests of
   the same term in flight; the automatic answer is dropped by the generation check in `search`,
   and only the manual one reaches the sheet.
4. **Product cards are filtered.** The `product-cards` response can contain cards beyond the
   requested uids; they are filtered out and the result is sorted into the suggestion order
   (`MigrosService.search`, `testProductsKeepTheAutocompleteOrderEvenIfTheCardsComeShuffled`).
5. **Cancelled extraction never fills the basket.** After the last `await`, the view model
   re-checks `isExtracting` before merging, so a cancel that races the final chunk adds nothing
   (`testCancelExtractionClearsTheStatusAndDiscardsTheAnswer`).
6. **Consent in two places.** The view model shows the dialog; `MigrosService` also refuses
   without consent so a future caller cannot bypass it. `.noConsent` maps to the generic
   bad-response text because the UI opens the dialog instead of showing it.
7. **Prompts are read-only copies.** `Resources/prompts/ingredients_<lang>.md` are byte-identical
   to `tests/extraction_eval/prompts/`. Per spec, change them only together with a new eval run.
8. **Live tests, because fixtures cannot fail.** `MigrosServiceTests` replays recorded answers, so it
   stays green when Migros renames a field, moves the token header or starts refusing the request.
   `MigrosLiveTests` asks the live service instead, and its first run (2026-12-02) caught exactly
   that class of bug: the two POSTs of `MigrosService` sent no `Content-Type`, www.migros.ch answered
   **415 Unsupported Media Type**, and every search ended in `.badResponse` — the app could never
   have shown products. The fixtures had been recorded with `App/Tools/migros_probe.swift`, which
   does send the header, so the offline suite could not see it. Fixed with `MigrosWeb.jsonContentType`
   on both POSTs, pinned offline by a stub that answers 415 without the header
   (`testAPostWithoutTheJSONContentTypeFailsAsItDoesLive`), and watched live from now on.
9. **Price text is written, not localized.** R4 shows `CHF 3.40`. `ShoppingFormat.price`
   (`ShoppingModels.swift:57`) formats `"CHF %.2f"` and is deliberately **not** a `NumberFormatter`:
   the Swiss locale would move the code and use `’` as thousands separator, and de/fr/it show the
   price the same way. `ShoppingFormatTests` pins the two decimals, whole numbers and the missing
   separator. It lives in `ShoppingModels.swift` rather than a new file because new app files need a
   `project.pbxproj` edit and the helper has no state.
10. **The top hit is attached by itself.** A row can only show image, price and link once the item
    has an article, so a successful search sets the first result when the item has none
    (`attach`, `ShoppingViewModel.swift:158`). That is one auto-selection the spec's R3 left open;
    the sheet still offers the other four, and a search never replaces an article the user chose
    (`testANewSearchNeverReplacesAnArticleTheUserChose`).
11. **Automatic search is on by default, not removed.** R9 asks for picture and price on every row
    without a tap. The switch `shopping.autoSearch` could have been dropped, but that would have
    taken away the way to stop the app from searching on its own. Instead its **default** is now on
    (`ShoppingSettings.swift:31`: the key is read with `object(forKey:) == nil || bool(...)`, so a
    first launch gets on and an explicit off survives). Consent (`shopping.searchConsent`, still off
    by default) remains the only hard gate: without it neither the queue nor the basket pass sends a
    request, and opening the tab opens no dialog either — a row simply keeps its placeholder.
12. **The basket pass asks once per item and app run.** Visiting the tab re-runs the pass, and
    Migros answers many ordinary basket words (brands, precise product names) with nothing. Without a
    memory of what was already tried, every tab visit would repeat those empty calls for every old
    item. `autoAttempted` (`ShoppingViewModel.swift:69`) holds the ids asked about since launch, so a
    revisit only touches items that are new; pull-to-refresh (`force: true`) and delete / clear empty
    the set, so an explicit request always retries. The set is in memory only: after a restart the
    tab tries again, which is the direction the user can see.
13. **R10 is a button, not a new confirmation.** The row's trash button calls the same
    `viewModel.delete` as the swipe action and the menu; there is no "really delete?" dialog, because
    an accidental tap deletes one grocery line and not the basket (the menu's “Clear list” still asks).
    A list-wide delete button was **not** added: “Clear bought items” and “Clear list” already exist.

14. **How the refresh is scheduled.** The 15 minutes (`priceRefreshInterval`) are kept in memory and
    are not persisted: after a restart the first basket visit refreshes again, which is the safer
    direction for a price. No consent or an empty basket skips **silently** (no banner, no error),
    because in both cases the user has asked for nothing. A second refresh while one runs returns
    `nil` instead of starting a parallel call, which also ends pull-to-refresh immediately. An uid
    Migros does not answer keeps the article the basket already has; showing nothing there would
    look like the article disappeared. One `product-cards` call per basket was chosen after
    measuring that Migros answers a batch in full (see “Not verified”); requests are nevertheless
    chunked at `maxUIDsPerRequest = 40` so a basket bigger than one request cannot fail silently.

## Not verified

- **Live Migros checks: run 2026-12-02, all 6 green** (`MIGROS_LIVE_TESTS=1 swift test --filter
  MigrosLiveTests`, de/fr/it). They found the 415 defect of deviation 8 and measured the batch size
  for R8: 12 uids collected from eight terms, one `product-cards` request, 12 articles back in the
  requested order, 12 with a price and 12 with an image (an earlier probe with 60 uids was answered
  in full too). They stay opt-in because
  they depend on a service we do not control; the rest of the network behaviour is still tested only
  against `URLProtocol` stubs and the recorded fixtures.
- `App/Tools/migros_probe.swift` was not re-run — the live tests now cover the same requests, with
  assertions.
- **The extraction eval was not re-run.** Only a copy of the existing prompts was added
  (`diff` clean for all three languages), so the §3.3 targets still describe the current state.
  It must be re-run whenever the model or a prompt changes.
- **No simulator/device run** of the new tab and no walkthrough of spec §9 (plan → basket → product
  search → Safari → offline → language switch): the UI was only verified by compiling it. The
  real-model timing of R2 (15–30 s per plan on a Mac, slower on a phone) is unmeasured here.
- **R9 and R10 are not walked through on a device either.** The basket pass, its once-per-run rule
  and the row's trash button are pinned in `ShoppingViewModelTests` (7 new tests) and compile in
  `ShoppingView`, but nobody has watched a basket fill itself with pictures on a phone: not how long
  N sequential Migros searches take there, not how the rows look while they arrive one by one, and not
  whether the trash button crowds the row on a small screen.
- **R8's screen behaviour is not walked through either.** The row with image, price and link, the
  placeholder for an item without an article, the “Preis wird geprüft …” banner, the failure banner
  with its retry button and pull-to-refresh are pinned in the view model and compiled in the view,
  but nobody has watched them on a device — in particular not how the images load over the network
  (`AsyncImage`) or how long a refresh of a full basket takes there.

## Pre-existing failures (not touched by this work)

Both fail on files that this change does not modify (`git status` shows them unchanged):

- `GGUFToolProtocolTests.testCompactSchemaObjectWithProperties` — expects
  `{"name": "string", "days": number}` but gets the same schema with the properties in the
  other order: `JSONSerialization` dictionary ordering, not shopping.
- `ModelDownloadStorageTests.testFinalizeDownloadHandlesStaleDirectoryAndDataFile` —
  `NSCocoaErrorDomain 512` / POSIX `ENOTDIR` when writing
  `…/T/FitCoachModelDownloadTests/<uuid>/FitCoachApp/model.gguf`, i.e. the stale-directory
  fixture of the model download tests, not shopping.
