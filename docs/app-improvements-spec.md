# App Improvements Spec (FitCoachApp)

Status: draft for implementation. Scope: `App/FitCoachApp` (SwiftUI, iOS 17+).
Out of scope: RAG activation (handled separately, see "Deferred").

## 1. Findings from the app review

| # | Finding | Where | Action |
|---|---------|-------|--------|
| F1 | Saved plans cannot be removed. `PlanStore` only has `save*`. | `PlanStore`, `PlansView` | Add delete (R1) |
| F2 | Plan cards show a raw id (`training-1731923456`) plus three chips (language, `7d`, `7 sessions`). The chips carry no useful information. | `PlansView.PlanCard` | Replace by title + short summary (R2) |
| F3 | All UI text is hard-coded English; the coach prompt follows `Locale.current` only. No user choice. | all views, `CoachPromptProvider` | Language setting (R3) |
| F4 | English artifacts even for DE/FR/IT users: "Saved training plan …", "Day 1" fallback, tool status, download gate, errors, HealthKit permission text, "I am your local fitness coach". | `ChatViewModel`, `ChatView`, `ModelDownloader`, `PlanArgumentParser`, build settings | Full localization sweep (R4) |
| F5 | Plan language is stored from `Locale.current`, not from the language the plan was written in. | `ChatViewModel.handleToolCalls` | Use the selected app language |
| F6 | Assistant answers are rendered as plain text although the README claims markdown. Lists/bold from the model show raw `**`/`-`. | `ChatView.MessageBubble` | Render inline markdown (R5) |
| F7 | No way to start a new conversation. The full history is sent every turn; with a 4096-token context the engine truncates the middle of the prompt (head/tail hack) once chats get long. | `ChatViewModel`, `LocalGGUFModelEngine.tokenize` | "New chat" + history window (R6) |
| F8 | Empty chat gives no hint what to ask. The greeting is stored as a real message and is sent to the model on every turn. | `ChatViewModel.messages` | Welcome header + example questions outside the history (R6) |
| F9 | The "Settings"-like content lives in an "About" tab with developer text ("Context size", tool names). | `AboutView` | Settings tab with language, health data, about; technical details collapsed (R7) |
| F10 | Error text says "delete the model and let it download again" but the app has no such action. | `ChatViewModel` | Reword (R4) |
| F11 | Reference chips only appear if the answer contains the file name stem, so they almost never show. Likely why RAG "looks off". | `ChatViewModel.answerCites` | Deferred (RAG task) |

Reference-chip UI (chat) is left unchanged. "Chips in the navigation" is interpreted as the badges on the plan list entries (F2).

## 2. Requirements

### R1 Delete plans
- `PlanStore.deleteTrainingPlan(id:)` and `deleteFoodPlan(id:)`: remove the plan, persist immediately, no-op for unknown ids.
- UI (Plans tab): swipe-to-delete on a plan row, long-press context menu "Delete", and a trash button in the plan detail screen.
- Every path asks for confirmation ("Delete plan?" / "This plan will be deleted permanently.") with a destructive "Delete" and a "Cancel" button.
- Detail screen pops back to the list after deleting.
- Applies to training AND food plans.

### R2 Plan list: title + short summary instead of chips
- Row layout: icon, title, 1-2 line summary, chevron. No badges.
- Title: localized plan kind + creation date, e.g. "Training plan · 18 Nov 2026". Date is derived from the timestamp in the plan id; if the id has none, show the kind only.
- Training summary: `<n> sessions · Ø <m> min · Focus: <a>, <b>, <c>`.
  - `m` = rounded mean of `duration_minutes` > 0 (omitted if none).
  - focus = up to 3 distinct non-empty, non-placeholder (`-`) `focus` values; falls back to `title` values.
- Food summary: `<n> days · e.g. <breakfast day 1>, <lunch day 1>`; placeholder `-` meals are skipped.
- Singular/plural handled (1 session / 2 sessions).
- Pure function (`PlanSummary`) so it is unit-testable.

### R3 Language setting
- Supported: German (`de`), French (`fr`), Italian (`it`). Names shown in their own language: Deutsch, Français, Italiano.
- Default on first launch: device language if supported, otherwise `de` (source language per `coach_behavior_spec.json`).
- Stored in `UserDefaults` (`app.language`). Takes effect immediately, no restart.
- Affects: all UI text, coach system prompt (`system_<lang>.md`), tool notices, plan fallback labels, `language` field of newly saved plans, date format in plan titles.
- Setting lives in the new Settings tab (R7), picker with the three languages.
- Existing chat messages and saved plans are NOT translated.
- `CoachPromptProvider.promptLocale` reads the setting (single source of truth).

### R4 Localization sweep
- All user-visible strings go through `L10n` (typed keys, three translations each). No string literals in views for user text.
- Views read the language through an `EnvironmentObject` (`LanguageSettings`) so they refresh on change.
- Non-view code (`ChatViewModel`, `ModelDownloader`, `PlanArgumentParser`) uses `L10n.string(_:)` with the current language.
- Swiss spelling (ss instead of ß), informal address (du / tu), matching the coach prompts.
- HealthKit usage description localized via `InfoPlist.strings` (de, fr, it; en stays the base value). Follows the device language (system dialog), not the in-app setting. Documented limitation.
- Tests enforce: every key has non-empty de/fr/it text and identical format specifiers across languages.
- Model-facing text (tool protocol, retry system message) stays unchanged.

### R5 Markdown in chat
- Assistant text rendered with inline markdown (bold, italic, code, links) preserving line breaks; text selectable. User bubbles stay plain.
- Fallback to plain text if parsing fails.

### R6 Chat quality of life
- "New chat" toolbar button; confirmation when the chat is not empty; clears messages and live state. Saved plans are kept.
- Welcome text and three tappable example questions are shown above the messages while the chat is empty. They are not part of `messages` (not sent to the model).
- History sent to the model is capped to the last 12 messages (keeps the prompt inside the 4096-token context and avoids mid-prompt truncation).
- Keyboard dismisses on scroll.

### R7 Settings tab (replaces About)
- Tab "Settings" (gear icon) with sections: Language, Health data (snapshot + refresh), Model (runtime + privacy line), About (tagline, text, "does not replace medical advice"), collapsed "Technical details" (context size, tools).
- `AboutView.swift` is renamed to `SettingsView.swift`.

## 3. Design

```
Services/Localization.swift   AppLanguage, L10n (keys + table), LanguageSettings
Models/PlanSummary.swift      title/summary builders (pure)
Models/ChatModels.swift       + createdAt on plans, localized day fallback
Services/PlanStore.swift      + delete*, injectable storage directory
Views/PlansView.swift        List + swipe/context/confirm, summary rows
Views/SettingsView.swift     (was AboutView)
Views/ChatView.swift         markdown, welcome, suggestions, new chat
ViewModels/ChatViewModel.swift  localized strings, history cap, reset()
```

- `AppLanguage.resolve(stored:deviceCode:)` is pure and tested; `AppLanguage.current` reads `UserDefaults`.
- `L10n.Key` is an enum; the table is an exhaustive `switch`, so a missing translation is a compile error.
- New files must be added to `project.pbxproj` and (for pure files) symlinked into `tests/swift/Sources/FitCoachCore`.
- `ModelDownloader.swift` now depends on `Localization.swift`; the race harness command includes both files.

## 4. Acceptance criteria
1. Swipe left on a training or food plan shows Delete; confirming removes it and it stays gone after relaunch; cancelling keeps it.
2. Plan rows show no chips; each shows a title with date and a one/two-line summary in the selected language.
3. Switching language to Français changes tab labels, chat placeholder, plans screens, settings and download text immediately; the next model answer uses `system_fr.md`.
4. Saving a plan via chat shows a localized notice and the plan is stored with the selected language code.
5. No English text remains with language set to de/fr/it (except model name/technical details and the model's own answers).
6. New chat clears the conversation and shows the welcome + examples; plans remain.
7. `cd tests/swift && swift test` passes, including new tests for localization, summaries and `PlanStore` deletion.
8. App target builds (`xcodebuild`, iOS Simulator).

## 5. Deferred / backlog
- RAG re-activation: citation gating (F11), human readable reference titles, per-language retrieval.
- Stop button for generation (needs cancellation support in `LocalGGUFModelEngine`).
- Persist chat history across launches.
- Undo after deleting a plan; export/share a plan.
- In-app "re-download model" action in Settings.
- Localize `InfoPlist` strings by in-app language (not possible; system dialog follows device language).
