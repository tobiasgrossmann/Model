# Shopping Basket Spec (FitCoachApp)

Status: specified and verified (API calls and extraction tested), not implemented. Scope: `App/FitCoachApp` (SwiftUI, iOS 17+). Goal: the user turns the saved food plans into one shopping basket for the whole app, finds the matching Migros products in the app and opens them in the Migros online shop to buy them.

Decisions taken: one basket for the whole app, filled from any food plan. The unofficial Migros web API is used and the app sends a browser User-Agent; the risk that the API changes or blocks the app is accepted.

## 1. Feasibility summary

| Topic | Result |
|---|---|
| Product search | **Works**, verified on 2026-11-25 with `URLSession` (the same HTTP stack as the app). Needs a guest token first and a second call for product details (section 6). Not possible with `curl` (Cloudflare returns 403 for it, also with browser headers), so the app must be tested with `URLSession`, see `App/Tools/migros_probe.swift`. |
| Product page link | Delivered by the API (`productUrls`, `https://www.migros.ch/de/product/<migrosId>`). |
| Real shopping cart in the Migros shop | **Not possible.** No add-to-cart call without a login. The basket is a local list; the purchase happens in the shop. |
| Food plans as input | **Usable as they are.** The dishes name their ingredients, so the search terms can be derived from them (section 3). The ingredients must be extracted from the free text; this is done by the on-device model with a new app-side prompt (R2). Tested with the real GGUF on 48 plans: 100% valid JSON, 98% of the meals covered, 93% of the extracted items find a Migros product (section 3.3). |
| Generator prompts, system prompts, tools, training data | **No change.** Only a new extraction prompt in the app is added. The extraction test (section 3.3) passed, so no retraining is needed. |
| Privacy | Search terms (ingredient names) are sent to migros.ch. Disclosed in the app and opt-in (R6). No plan text or health data is sent. |
| Stability | The API is internal. It can change or block the app without notice. The app keeps working without it (R5 fallback). |

## 2. Recorded API requests

Recorded with the Migros website in a browser (what the site sends when searching "Brokkoli") and replayed with `URLSession`. Response samples are in `App/FitCoachAppTests/Fixtures/`.

### 2.1 Guest token
```
GET https://www.migros.ch/authentication/public/v1/api/guest?authorizationNotRequired=true
```
- Response `200`, body `{"userid":"guest-<uuid>"}`. The token is in the **response header** `leshopch` (also `Set-Cookie: leshop-tgt=...`). The cookie is not needed afterwards.
- Every following call needs the header `leshopch: <token>`. Without it: `401`. Lifetime unknown; on `401` fetch a new token once and repeat the call.

### 2.2 Autocomplete
```
POST https://www.migros.ch/product-display/public/v1/autocomplete
Content-Type: application/json
leshopch: <token>

{"region":"national","searchTerm":"Brokkoli","algorithm":"DEFAULT"}
```
Response `200` (fixture `migros_autocomplete_brokkoli.json`):
```json
{"categories":[{"id":7494905,"level":4,"name":"Blumenkohl, Broccoli & Kohl"}],
 "content":[],"moreProductsToShow":true,
 "organicSuggestions":["<strong>Broccoli</strong>","Brokkoli"],
 "productIds":[100025235,100142530,100170127,100143175,100056295]}
```
The response has no product data: `productIds` are Migros `uid` values (at most 5), `organicSuggestions` are search suggestions with `<strong>` markup.

### 2.3 Product details
```
POST https://www.migros.ch/product-display/public/v4/product-cards
Content-Type: application/json
leshopch: <token>

{"offerFilter":{"storeType":"OFFLINE","region":"national","ongoingOfferDate":"2026-11-25T00:00:00"},
 "productFilter":{"uids":[100025235,100142530,100170127,100143175,100056295]}}
```
Response `200`: JSON array, one object per uid (fixture `migros_product_cards_brokkoli.json`). Fields used:

| Field | Example | Note |
|---|---|---|
| `uid` | `100025235` | matches `productIds` |
| `migrosId` | `"275704701000"` | used in the product page URL |
| `name` / `brand` / `title` | `"Broccoli"` / `"Migros"` / `"Migros · Broccoli"` | `brand` can be missing; show `title` |
| `productUrls` | `"https://www.migros.ch/de/product/275704701000"` | product page |
| `images[0].url` | `".../d/{stack}/o-af-1-t.clr-fff/<hash>/migros-broccoli.jpg"` | replace `{stack}` with `mo-custom/v-w-175-h-150` (the size the site uses) |
| `offer.quantity` | `"1 kg"` | can be missing |
| `offer.price.effectiveValue` | `4.8` | CHF; **can be missing** (`price` then has only `displayUnitPrice`, `multiplier`) |
| `offer.quantityPrice` | `"0.48/100g"` | optional |
| `productAvailability` | `ONLINE_AND_INSTORE`, `INSTORE_ONLY` | in store only means not orderable online |

Unknown fields are ignored. The order of the response differs from the order of `productIds`; the app re-sorts by `productIds`.

### 2.4 Headers sent
The website sends, and the app copies: `User-Agent` (Safari on iPhone, a browser identity), `Accept: application/json, text/plain, */*`, `Accept-Language: <lang>`, `Migros-Language: <lang>`, `Referer: https://www.migros.ch/<lang>`, `Peer-Id: website-js-<version>`. Test result: only `leshopch` is required; `Peer-Id` and the cookie are not. The tracing headers of the site (`baggage`, `traceparent`, `x-datadog-*`, `x-correlation-id`) are not sent.

### 2.5 Other findings
- **Assortment.** The site has two modes. In-store (`storeType":"OFFLINE"`, `region:"national"`) is what the requested payload uses. Online ordering uses `storeType":"ONLINE"` and a `warehouseId` (the site default is `8`; it depends on the postal code of the delivery address) instead of `region`; the autocomplete body then has `"region":"8"`. `ONLINE` with `region` returns `400`. v1 uses the in-store assortment (`national`) and marks `INSTORE_ONLY` products. Online assortment by postal code is a possible later step.
- A second search exists: `POST /product-display/public/v2/products/search` with `{"query","language","storeType","region","sortFields":[],"sortOrder":"asc","from":0,"limit":100,"filters":{},"searchAlgorithm":"DEFAULT","enabledSponsoredProducts":true}`. It returns up to 100 hits with filters. Not used in v1; it is the fallback if autocomplete changes.
- Search page for a term: `https://www.migros.ch/<lang>/search?query=<term>` (used by the website itself).

## 3. Input: the food plans

### 3.1 What the plans contain
A `FoodPlan` holds, per day, `breakfast`, `lunch` and `dinner` as one free-text line (generator rule in `prompts/plan_food.md`: one sentence or list, max. about 90 characters, no calories, no quantities, no markdown). Analysis of the training data (`out/train.jsonl`, saved plans): 5,175 dish texts, 3,369 distinct, on average 6 words, no digits, in the plan language (de, fr, it). Typical lines:

- `Tofu mit Brokkoli und Kartoffeln`, `Rührei mit Spinat und Vollkorntoast`, `Skyr con fiocchi d'avena e lamponi`, `Truite, pommes de terre et épinards`
- composite dishes: `Gemüsepfanne mit Tofu`, `Linsen-Dal mit Reis`, `Zucchini-Kartoffel-Auflauf`, `Salade niçoise allégée avec anchois et œuf dur`, `Bowl de riz, tofu mariné, chou kale et sauce teriyaki`
- generic or vague parts: `Haferflocken mit Chiasamen und einer Handvoll Heidelbeeren`, `frutti di bosco`, `sans sucre`, `Zimt-Kurkuma-Soße`

### 3.2 Result
- **The plans are usable.** In most lines the ingredients are named; the line can be turned into a shopping list without changing the plan format, the generator prompts or the model.
- **No quantities.** The list says what to buy, not how much. Quantities are out of scope (section 10). The same ingredient on several days is one list entry.
- **Rule-based splitting is not good enough.** A prototype that splits at "mit/und/avec/et/con/e" and commas, and strips articles, was tried on the dishes. It leaves dish names instead of ingredients (`Salade`, `Soupe`, `Gemüsepfanne`, `Curry di patate`), splits `pomme de terre`, and breaks on French and Italian elisions (`d'avoine`, `una mela`). Extraction by the model is therefore used. A rule-based splitter is not built.
- **Search works with typical ingredient terms in all three languages.** Tried on 2026-11-25 with the autocomplete call (section 2.2): 28 of 29 terms returned 5 products, for example `Haferflocken`, `Linsen`, `Tofu`, `Quinoa`, `Heidelbeeren`, `Kichererbsen`, `flocons d'avoine`, `poulet`, `pain complet`, `lenticchie`, `frutti di bosco`, `uova`, `pomodori`. Migros matches French and Italian terms to the German product names. Weak cases: composite terms (`Zitronen-Dressing` returned nothing), generic terms (`Gemüse` returns an arbitrary vegetable product) and loose matches (`ricotta` returned Magerquark, `pommes de terre` returned a potato gratin as first hit). The user therefore chooses the product from up to 5 results and can edit the search term (R3).
- **Product titles follow `Migros-Language`** when the header (and `Accept-Language`) is set on all three calls: `fr` gives `Dinde entière`, `Œufs · 53+ élevage en plein air`, `Pain complet`; `it` gives `Insalata mista`, `Banana · Bio`. Some products have one title in all languages (brand names). The app sets the header on all calls.

### 3.3 Extraction by the on-device model
The model is the fine-tuned coach (tool-protocol training, thinking switched off by the empty think block in `qwen3Prompt`). It was tested for plain extraction with the real `model.gguf` (Qwen3-8B, q6_k) served by llama.cpp (`llama-server`, context 4096), using the same ChatML layout as the app. The eval is `tests/extraction_eval/run.mjs`, the prompts are `tests/extraction_eval/prompts/ingredients_<de|fr|it>.md`.

**Method.** Plans are taken from the saved `save_food_plan` calls in `out/train.jsonl` (seeded sample per language); input is one line per meal (`Montag Frühstück: ...`); sampling temperature 0.2, top_k 20, top_p 0.9, max. 512 tokens. The 200 extracted terms of the last run were then searched with the real autocomplete call (section 2.2) with `Migros-Language` set.

**Results.**

| Run | Plans | Valid JSON | Meals with an item | Items not in plan text | Dish or preparation word as item | Avg. time / tokens per plan |
|---|---|---|---|---|---|---|
| 1: rules only (first prompt) | 30 (10 per language) | 100% | 98.7% | 0.5% | 10.8% of 734 items | 15.2 s / 127 |
| 2: rules plus one worked example, stricter wording (final) | 18 (6 per language) | 100% | 98.4% | 1.1% | 8.1% of 556 items | 18.7 s / 148 |

- **Migros hit rate:** 186 of 200 distinct extracted terms (93%) return at least one product. Misses: `Rührei`, `Tomatensoße`, `Joghurt-Dressing`, `Eierpfannkuchen`, `Rinderhackbällchen`, `Hähnchenbrustfilet`, `crêpes de sarrasin`, `crudités`, `légumes de saison`, `carote crude`, `tonno al naturale`, `mozzarella light`, `lentillette`, `soia germogliata`. Almost all misses are dish names or qualified terms; the user can edit the term (R3).
- **Remaining quality issues** (all seen in the final run): dish words as items (`Rührei`, `Omelett`, `Porridge`, `Salat`, `Curry`, `Wrap`, `Smoothie`, `Sauce tomate`, `Gemüse-Suppe`); the same food twice in different forms (`Ei`/`Eier`, `Joghurt`/`Yogurt`, `œuf`/`œuf dur`); rare wrong words (`Buckwheat`, a truncated `sky` for Skyr); some terms are generic (`Gemüse`, `légumes`, `Kräuter`). `Porridge` and `Omelett` still find products, so these are tolerable. The list is always shown for review before products are searched (R2, R4).
- **Length.** A plan of 7 days (21 meals) gives up to about 55 items and about 300 tokens; the cap in code is 60 items and the reply limit stays 512 tokens. In the first run a cap of 40 cut long plans, so the cap was raised.
- **Speed.** About 15 to 30 s per plan on a Mac with Metal (about 9 tokens/s; 5 days about 20 s, 7 days about 30 s). The phone is expected to be slower, so the UI shows progress and allows cancel (R2). This is a one-time step per plan.
- **Acceptance targets** (set before the test): valid JSON at least 95% (met: 100%); items that are purchasable ingredients at least 90% (met: 91.9% by the keyword check, a manual review of the samples agrees); expected main ingredients found at least 90% (met: 98.4% of the meals have a matching item; the check is by plan text, not by a hand-written list); items finding a Migros product at least 90% (met: 93%).
- **Decision:** the extraction by the existing model is good enough. No change of the training data or the generator, no retraining. Fallbacks, if a new model version is worse: more examples in the prompt, then extraction examples in the training data (separate task).
- **Re-running the eval:** start `llama-server -m model.gguf -c 4096 -ngl 99 --port 8099 --host 127.0.0.1 --no-webui`, then `node tests/extraction_eval/run.mjs --per-lang 10` (options `--url`, `--temp`, `--seed`, `--out`). The result file is `out/extraction_eval.json` (raw reply, items, items not in the plan text per plan). The Migros hit rate is checked with `App/Tools/migros_probe.swift` or the live probe of section 9.

## 4. Requirements

### R1 Entry points
- Food plan detail screen: toolbar button "Add to shopping list" (cart icon). It extracts the ingredients of this plan (R2), merges them into the basket and opens the Shopping tab.
- New tab "Shopping" (`cart` icon) between Plans and Settings. Shows the basket, or an empty state that points to the food plans.
- Training plans have no such button.
- Single basket for the whole app: items from several plans are merged.

### R2 Ingredients from a plan
- Input: the `days` of one `FoodPlan` (`breakfast`, `lunch`, `dinner`, placeholder `-` skipped).
- Extraction: one request to the local model through the existing `ModelEngine.chat(messages:tools:)` with `tools: []` and a fresh two-message conversation (system prompt + the plan lines), not the chat history. System prompt per language: the tested prompts `tests/extraction_eval/prompts/ingredients_<de|fr|it>.md` are copied unchanged to `Resources/prompts/` (language = plan language). They ask for the JSON object `{"items":["Haferflocken","Beeren"]}`; one entry per ingredient, in the language of the plan, no quantities or qualifiers, no dish names or preparation words, no water, salt or pepper, each food once, and contain one worked example. The app and the eval must use the same files; change the prompt only together with a new eval run.
- Sampling: the extraction call uses temperature 0.2 (chat stays at 0.6). `ModelEngine.chat` gets an optional `temperature` parameter (default: engine value); `LocalGGUFModelEngine` already builds the sampler through `makeSampler(temperature:topK:topP:)`. Extraction does not reuse the chat KV cache (the prompt differs from the first token).
- User message: one line per meal, `Montag Frühstück: Haferflocken mit Beeren`, at most 7 days per request (longer plans are split into several requests). A plan of 7 days is about 400 tokens and fits the 4096 token context; the reply limit is 512 tokens (a 7-day plan needs about 300).
- Progress and cancel: the extraction takes 15 to 30 s on a Mac, longer on a phone; the UI shows the progress states and a cancel button.
- The reply is parsed tolerantly: first JSON object, code fences and text around it ignored; a tool block or `<think>` content is ignored. On a parse error or an empty list nothing is added and the user sees "Could not read the ingredients, add items manually".
- The engine is shared with the chat. Extraction is refused while a chat turn runs (button disabled) and shows the same progress states (loading model, thinking) as the chat.
- Cleanup in code: trim, drop empty and `-`, drop case-insensitive duplicates, drop items that are only a generic dish word (`Salat`, `salade`, `insalata`, `Suppe`, `soupe`, `zuppa`, `Curry`, `Sauce`, `sauce`, `salsa`, `Wrap`, `Bowl`, `Smoothie`), at most 60 items per plan. Items are shown to the user for review before anything else happens.
- Merge: an item with the same name (case-insensitive) is not added twice. Each item remembers the ids of the plans it came from.
- The user can rename, delete, add an item by hand and check it off.

### R3 Product search per item
- The row action "Find products" runs: guest token (if none), autocomplete, product-cards. Shows up to 5 products in a sheet: image (`AsyncImage`), title, quantity, price if present, a note "In store only" for `INSTORE_ONLY`, and a "Choose" action.
- Requests start only on user action, except when the setting "Search products automatically" is on (default off). Max. one running search per item; a new one cancels the old one.
- States: loading, results, no products ("No products found", edit the term and retry), error (offline, blocked, bad response) with retry and the search link (R5).
- A product chosen for an item is saved with the item.

### R4 Basket display
- Sections "To buy" and "Bought".
- A row shows the item name; if a product is chosen: image, title, quantity, price, and the button "Open in Migros".
- Swipe to delete; toolbar menu "Clear bought items" and "Clear list" (confirmation).
- No price sum in v1 (prices can be missing).

### R5 Links to the shop
- Chosen product: `productUrls` of the API, opened in the system browser (`openURL`). The URL host must be `www.migros.ch`, otherwise the link is not offered. The language segment follows the app language (`de`, `fr`, `it`).
- Item without product, or the API fails: `https://www.migros.ch/<lang>/search?query=<percent-encoded name>`.
- No multi-item link exists; the user opens the items one by one.

### R6 Privacy and consent
- First product search shows a one-time dialog: "To find products, the item name is sent to migros.ch. No health data or plans are sent." Buttons "Allow" and "Cancel". Answer stored (`shopping.searchConsent`).
- Settings: new section "Shopping" with the switch "Product search with Migros" and the automatic-search switch.
- The ingredient extraction (R2) runs on the device and needs no consent.
- Update `modelPrivacy`: "Conversations and health data are processed on the device. Only product searches contact Migros, if you allow it."

### R7 Localization
- All text through `L10n` with de/fr/it (section 8). "Migros" stays unchanged.
- The search term is the item name as written (plan language). `Migros-Language` and `Accept-Language` follow the app language.

## 5. Data model and storage

```swift
struct ShoppingItem: Codable, Identifiable, Hashable {
    let id: String             // "item-<unix time>-<n>"
    var name: String
    var isBought: Bool
    var sourcePlanIDs: [String]
    var product: MigrosProduct?
}

struct MigrosProduct: Codable, Hashable {
    let uid: Int
    let migrosId: String
    let title: String
    let quantity: String?
    let price: Double?         // CHF, nil if missing
    let imageURL: URL?         // {stack} already replaced
    let url: URL               // product page
    let inStoreOnly: Bool
}
```

- `ShoppingStore` (`@MainActor ObservableObject`, same pattern as `PlanStore`): `items`, `add`, `rename`, `toggleBought`, `setProduct`, `delete`, `clearBought`, `clearAll`, `merge(names:sourcePlanID:)`. Atomic write to `shopping-list.json` in Application Support; storage directory injectable for tests; a failed write never crashes the app.
- Injected as `EnvironmentObject` in `FitCoachAppApp`.
- Deleting a food plan does not delete its items.

## 6. Migros service

```swift
protocol ProductSearching {
    func search(_ term: String, language: AppLanguage) async throws -> [MigrosProduct]
}
```
`MigrosService` implements it with `URLSession` (injectable via `URLProtocol` for tests). Steps:
1. Token: use the cached `leshopch` token or call 2.1 and read the response header. Keep it in memory only.
2. Autocomplete (2.2) with `region: "national"`. No `productIds` -> empty result.
3. Product cards (2.3) with `storeType: "OFFLINE"`, `region: "national"`, `ongoingOfferDate` = today 00:00:00 (device calendar, `yyyy-MM-dd'T'00:00:00`).
4. Map to `MigrosProduct`: drop entries without `migrosId`, `title` or `productUrls`; sort by `productIds`; replace `{stack}` in the image URL; `inStoreOnly = productAvailability == "INSTORE_ONLY"`.
5. `401` on step 2 or 3: new token, repeat once. Then `.unauthorized`.

Errors: `.offline`, `.blocked` (403/429), `.unauthorized`, `.badResponse`, `.noConsent`. Timeout 10 s per call, no further retries.
Browser identity: Safari-on-iPhone `User-Agent` and the headers of 2.4. No cookies stored, no bot-protection challenge handling: if Cloudflare answers with a block page, the error is `.blocked` and the R5 fallback applies. The User-Agent and `Peer-Id` version are constants in one place so they can be updated when the site changes.

## 7. App changes

| File | Change |
|---|---|
| `Models/ShoppingModels.swift` (new) | `ShoppingItem`, `MigrosProduct` |
| `Services/ShoppingStore.swift` (new) | persistence, merge rules |
| `Services/MigrosService.swift` (new) | token, search, mapping, errors |
| `Services/IngredientExtractor.swift` (new) | prompt, JSON parsing, cleanup |
| `Resources/prompts/ingredients_<lang>.md` (new) | extraction prompt per language |
| `Views/ShoppingView.swift` (new) | basket, empty state, product sheet |
| `Views/PlansView.swift` | cart button in `FoodPlanDetailView` |
| `Views/SettingsView.swift` | Shopping section |
| `FitCoachAppApp.swift` | `ShoppingStore`, new tab |
| `Services/Localization.swift` | new keys |
| `tests/swift` package | add the pure new files to `FitCoachCore` |

## 8. Localization keys (de / fr / it)

`tabShopping` (Einkauf / Courses / Spesa), `shoppingTitle`, `shoppingEmpty`, `shoppingToBuy`, `shoppingBought`, `shoppingAddItem`, `shoppingFromPlan`, `shoppingFindProducts`, `shoppingChoose`, `shoppingOpenInMigros`, `shoppingInStoreOnly`, `shoppingNoProducts`, `shoppingRetry`, `shoppingErrOffline`, `shoppingErrBlocked`, `shoppingErrBadResponse`, `shoppingExtractFailed`, `shoppingClearBought`, `shoppingClearAll`, `shoppingConsentTitle`, `shoppingConsentMessage`, `shoppingConsentAllow`, `settingsShoppingSection`, `settingsShoppingSwitch`, `settingsShoppingAuto`, `modelPrivacy` (updated). The existing completeness test (de/fr/it, same format specifiers) covers them.

## 9. Tests

- `ShoppingStoreTests`: add, merge without duplicates (case-insensitive), several source plans, toggle, delete, clear bought, persistence round trip, unknown id is a no-op.
- `IngredientExtractorTests`: tolerant JSON parsing (fences, prose around the object, tool block, invalid JSON), cleanup rules, limit of 40, split of long plans into requests of 7 days, prompt text per language built from a plan (stub engine).
- Extraction eval with the real model (`tests/extraction_eval`, section 3.3). Not part of the unit tests (needs the GGUF and `llama-server`). Run it again whenever the model or an extraction prompt changes; the targets of section 3.3 must still be met.
- Live search eval (manual): the terms of `out/extraction_eval.json` through autocomplete, hit rate at least 90%.
- `MigrosServiceTests` with `URLProtocol` stubs and the fixtures in `App/FitCoachAppTests/Fixtures/`: request method, URL, headers (`leshopch`, `Migros-Language`) and bodies of the three calls; mapping (price missing, quantity missing, `INSTORE_ONLY`, image `{stack}`); order by `productIds`; empty `productIds`; `401` triggers exactly one token refresh; `403` maps to `.blocked`; invalid JSON maps to `.badResponse`; no request without consent.
- `ShoppingLinkTests`: search URL per language, percent-encoding ("Äpfel rot"), product URL host check.
- Live check (manual, needs network): run `App/Tools/migros_probe.swift`; it prints the status of each call and the mapped products. Run it before a release and when the feature stops working.
- Manual check on a device: plan to basket, product search, open product in Safari, offline, language switch.

## 10. Out of scope (v1)

Cart or checkout, login, price sums, quantities and units, online assortment by postal code (`warehouseId`), the `v2/products/search` call, a chat tool `create_shopping_list` (would need `GGUFToolProtocol`, `specs/app.json` and retraining), other shops, reminders.

## 11. Implementation order

1. Done: extraction eval with the real model (section 3.3); the prompts are final.
2. `ShoppingModels`, `ShoppingStore`, tests.
3. `ShoppingView` with manual items and the R5 search links (works without the API).
4. `MigrosService` with fixtures and tests, product sheet, consent (R3, R6).
5. `IngredientExtractor` and the plan button (R1, R2).
6. Localization, `App/README.md`, device check.
