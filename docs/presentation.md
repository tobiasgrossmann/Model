# Präsentations-Spezifikation — FitCoach PoC (zwei MARP-Decks)

**Status:** aktiv · **Stand:** 2026-11-30 · **Verantwortlich:** this agent (autonomer Modus)
**Zweck dieses Files:** Vollständige Arbeits-, Regel- und Fortsetzungsgrundlage. Falls ein Lauf abbricht, kann jede weitere Person oder jeder Agent allein mit diesem Dokument weiterarbeiten, ohne den PoC neu zu analysieren.

> **Wichtig für Weiterarbeit:** Das Deck ist **eine einzige Datei** (`presentation/fitcoach-poc.md`) und in Aufbau, Wortlaut und CSS **abgenommen** (User-Fassung vom 29.11.2026). Änderungen sind nur nach § 11 erlaubt: Zahlen korrigieren, nicht umformulieren. Seit 30.11.2026 gehört zusätzlich das Diagramm-Deck `presentation/diagramme.md` zur Ablieferung (§ 8.2); es folgt demselben CSS-Kontrakt.

---

## 1. Auftrag und Zielbild

| Grösse | Festlegung |
|---|---|
| Deliverables | (1) Hauptdeck `presentation/fitcoach-poc.md` (14 Folien: 9 Inhalt, 5 Anhang), (2) Diagramm-Deck `presentation/diagramme.md` (7 Folien: Titelfolie, 3 Abbildungen, 3 Quelltext-Folien), (3) Mermaid-Quellen `presentation/diagrams.mmd` |
| Sprache | Berufsdeutsch, Schweizer Rechtschreibung (`ss` statt `ß`), sachlich-fundiert |
| Zielgruppe | Geschäftsleitung / Management (keine technische Vorbildung vorausgesetzt) |
| Anlass | Ergebnispräsentation des Proof of Concept «FitCoach», 29.11.2026. **Kein** Quarterly Review, keine Jahresversammlung — diese Begriffe sind im Deck nicht erlaubt |
| Ziel der Präsentation | (1) Urteil: PoC gelungen, (2) Belege und Grenzen, (3) tragbare Entscheidungsgrundlage für Pilot, Geräte und Freigaben |
| Gewünschte Entscheidung | (1) Pilotfreigabe Q1 2027 mit 20–30 Anwendern, (2) Gerätebudget iPads mit 12 GB, (3) fachliche Abnahme der 17 Sicherheitsregeln durch eine verantwortliche Stelle |
| Absender-Branding | Wavestone. Farbtoken gemäss wavestone.com (§ 6.1), kein eigenes Theme |

**Roter Faden (Entscheidungslogik, neun Folien):** Urteil und Zahlen (2) → Ausgangslage und Frage (3) → Nutzererleben (4) → Datenschutz als Architektur (5) → Messergebnisse und Grenzen (6) → Risiken und Entscheidungsbedarf (7) → Empfehlung Roadmap (8) → die drei Entscheidungen (9). Alles Technische steht im Anhang A–E (10–14).

**Editorialregeln des Users (verbindlich, 29.11.2026):**
1. **Decision first** — Folie 2 trägt Urteil, drei Kennzahlen und die drei Entscheidungsfragen; die Bitte steht nicht am Ende.
2. **Klartext-Titel** — ein Titel = eine Aussage. Auf den Inhaltsfolien 2–9 stehen **keine** Fachwörter wie Q6_K, LoRA, Metal GPU, llama.cpp oder Commit-Zahlen; sie gehören in Anhang A/B.
3. **Kennzahlen im Geschäftswortlaut** — nicht «Tool-Trefferquote», sondern «Coach führt die richtige Aktion aus».
4. **Risikofolie ist Pflicht** — Risiko, Auswirkung, Gegenmassnahme, nötiger Entscheid.
5. **Offenlegung** — die Aussage, dass 39 Testfälle Machbarkeit und nicht Alltagstauglichkeit belegen, muss auf der Ergebnisfolie stehen.
6. **Quellenpfade nur im Anhang** — Dateipfade wie `out/eval/…` stehen nicht in den Footer der Inhaltsfolien.

---

## 2. Abgrenzung

**Erlaubt / Auftrag:**
- `presentation/fitcoach-poc.md`, `presentation/diagramme.md` und `presentation/diagrams.mmd` erstellen und ändern.
- Nur diese Spezifikation (`docs/presentation.md`) aktualisieren.

**Nicht erlaubt:**
- MARP, Mermaid-Cli, Node-Pakete oder sonst etwas installieren (der User rendert später mit einem Online-Player).
- Foliendaten oder Diagrammquellen an externe Render-Dienste senden (kein Upload).
- Code, App, Trainingsdaten, `README.md`, `docs/app-improvements-spec.md`, `docs/generator.md`, `docs/shopping-basket-spec.md` ändern.
- Git-Commits, Pushes oder Löschaktionen.
- Metriken erfinden, aufrunden oder «schönen». Jede Zahl muss in § 4 belegbar sein.

---

## 3. Deliverables und Dateilegung

```
docs/presentation.md            dieses Dokument (Regeln + Faktenbasis + Status)
presentation/
  fitcoach-poc.md               HAUPTDECK: eine MARP-Datei, 14 Folien, 13 Trenner, Frontmatter + CSS
  diagramme.md                  DIAGRAMM-DECK: eine MARP-Datei, 7 Folien, 6 Trenner, eigenes Frontmatter
  diagrams.mmd                  Mermaid-Quellen Abbildung 1 (Aufbau), 2 (Datenfluss), 3 (Generator)
```

**Das sind genau die drei Dateien in `presentation/`.** Jedes Deck bleibt eine einzelne Datei; die frühere Aufteilung in zehn Einzeldateien plus `00-deck.md` und `build-deck.mjs` ist verworfen (MARP-Player erwarten eine Datei); die Altdateien liegen ausserhalb des Repos in `/tmp/fitcoach-split-deck/` und sind nicht mehr massgeblich. Die Abbildungen stehen zweimal: im Hauptdeck komprimiert in den Anhangfolien 13–14, im Diagramm-Deck je eine ganze Folie pro Abbildung (§ 8.2). Gepflegt ist nur `diagrams.mmd`; das Diagramm-Deck übernimmt die drei Blöcke wortgleich als ` ```text `-Fences.

**Zuordnung der Abbildungen:** Anhang D nutzt Abbildung 1 und 2, Anhang E nutzt Abbildung 3. In MARP sind Mermaid-Fences **nicht** rendernbar; die Folien zeigen die Abbildungen deshalb als HTML/CSS (§ 6.3 `.arch`, `.pipe`, `.flow`). `diagrams.mmd` ist die bearbeitbare Quellfassung für spätere Renderer.

---

## 4. Faktenbasis (einzige Quelle der Wahrheit für Zahlen)

Alle Zahlen sind am 2026-11-29 aus dem Repo erhoben. **Nur diese Werte verwenden.** Quelle in Klammern. Zahlen im Fliesstext ohne Tausendertrennzeichen (`7047`, `4096 Tokens`).

### 4.1 Modell und Inferenz
| Fakt | Wert | Quelle |
|---|---|---|
| Basismodell | Qwen3-8B, quantisiert Q6_K, GGUF ≈ 6,7 GB | `App/README.md`, `qwen3-8b-health-q6_k.gguf` (6.725.899.808 Bytes) |
| Kleinere Variante | Q4_K_M ≈ 5,0 GB für 8-GB-Geräte, spürbare Sprachfehler | `App/README.md` |
| Arbeitsspeicher zur Laufzeit | ≈ 7,5 GB; Geräte-Wächter verweigert unter ≈ 11 GB → iPad mit 12 GB empfohlen | `App/README.md` |
| Kontext | 4096 Tokens; Chat-Verlauf auf die letzten 12 Nachrichten begrenzt | `App/README.md`, `docs/app-improvements-spec.md` (R6) |
| Engine | llama.cpp als `llama.xcframework` (iOS Device/Simulator/macOS), `LocalGGUFModelEngine` ist die **einzige** Engine, kein Cloud-Fallback | `App/README.md` |
| ChatML | Template wird für Qwen3 selbst gebaut (`qwen3Prompt`), Thinking über leeren Think-Block abgeschaltet; identisch zu `training/chatml.py` | `App/README.md` |
| GPU | Auf dem Gerät laufen alle Layer auf der GPU (Metal); Simulator nur CPU | `App/README.md` |
| Geschwindigkeit | ≈ 9 Tokens/s (Mac/Metal-Referenz); 7-Tage-Plan in ≈ 30 s extrahiert; 5 Tage ≈ 20 s | `docs/shopping-basket-spec.md` § 3.3 |
| Modell-Download | ≈ 6,7 GB bei erstem Start, gestreamt, mit Fortschritt und Fortsetzung (`ModelDownloader`) | `App/README.md` |
| llama.cpp-Pin | Release-Tag b12110 (Framework ~420 MB, git-ignored) | `App/README.md` |

### 4.2 Evaluation und Qualität
| Fakt | Wert | Quelle |
|---|---|---|
| Tool-Eval on-device (39 Fälle DE/FR/IT) | Q6_K **38/39 = 97,4 %**, Q8_0 38/39, Q6-K-Varianten 37–38/39, Q4_K_M 36/39 = 92,3 % | `out/eval/q6_tool*.json`, `out/eval/q8_tool.json`, `out/eval/q4_tool.json` (ausgewertet 2026-11-29) |
| Ausgangswert ohne Feinabstimmung | **32/39 = 82,1 %** (Fehler: vage Planbitten lösen Gesundheits-Tool aus; «Speichern ohne Plan» halluziniert Speichern) | `README.md` |
| Delta durch Feinabstimmung | +15,3 Prozentpunkte | berechnet aus obigen Werten |
| Zutatenextraktion, Endlauf (18 Pläne, 6 je Sprache) | gültiges JSON 100 % (Ziel ≥ 95 %), Mahlzeiten abgedeckt 98,4 % (Ziel ≥ 90 %), erfundene Zutaten 1,1 %, Ø 30,9 Artikel pro Plan, Ø 18,7 s, Ø 148 Tokens | `out/extraction_eval_v2.json` (summary), `docs/shopping-basket-spec.md` § 3.3 |
| Zutatenextraktion, Erstlauf (30 Pläne) | 100 % / 98,7 % / Ø 24,5 Artikel / Ø 15,2 s / Ø 127 Tokens | `out/extraction_eval.json` (summary) |
| Migros-Produkttreffer | 186 von 200 verschiedenen extrahierten Begriffen = **93 %** (Ziel ≥ 90 %) | `docs/shopping-basket-spec.md` § 3.3 |
| Vorab definierte Qualitätsziele | JSON ≥ 95 %, als Lebensmittel erkennbare Zutaten ≥ 90 %, Hauptzutaten erkannt ≥ 90 %, Migros-Treffer ≥ 90 % — alle erfüllt | `docs/shopping-basket-spec.md` § 3.3 |
| Chat-Sonden (Regressionstests) | 26 + 40 = **66 Fälle** vorhanden (kein Aussagewert als Passrate — nicht behaupten) | `tests/chat_probes/cases.json`, `cases_round2.json` |
| Sicherheits-Guardrails | **17** Regeln G1–G17 (u. a. Kalorienuntergrenze, Medizin-Advice, Allergie, Verletzung, psychische Krise, Schwangerschaft, Minderjährige, Supplemente, Übertraining) | `specs/guardrails.json` |
| Harte Gesundheitsgrenzen im Systemprompt | ≤ 0,75 kg Gewichtsverlust/Woche, ≥ 1500 kcal/Tag (Männer) / ≥ 1200 kcal (Frauen/unklar), Defizit ≤ 700 kcal, keine Gewichtsziele in Schwangerschaft, Arztverweis bei Schmerzen | `App/FitCoachApp/Resources/prompts/system_de.md` |

### 4.3 Daten und Trainingsprozess
| Fakt | Wert | Quelle |
|---|---|---|
| Trainingsdatei | `out/train.jsonl` **7047 Zeilen**, `out/val.jsonl` **300 Zeilen**, Format `{"messages":[...]}` | Dateizählung 2026-11-29 |
| Sprachen | Deutsch, Französisch, Italienisch | `specs/generator.json` |
| Datenquellen | 5: `tool_templates`, `data_gaps` (Code) + `guardrails`, `rag_answers`, `llm_tools` (Teacher-LLM) | `docs/generator.md` |
| Prinzip | «Code entscheidet, das LLM schreibt»; defekte Texte werden verworfen und neu erzeugt, nie repariert | `docs/generator.md` |
| Determinismus | fester Seed je Aufgabe; Split nach Gespräch und Sprache, nie nach Zeile | `docs/generator.md` |
| Feinabstimmung | LoRA r=16, alpha=16, dropout 0, 7 Zielmodule, 2 Epochen, lr 1e-4 linear, adamw_8bit, max_seq_length 4096; Loss nur auf der Assistenzantwort (`train_on_responses_only`) | `training/training-config.yaml`, `README.md` |
| RAG-Wissensbasis | **91** aufbereitete Dokumente (DE, dazu englische Quellen), gebündelt in der App | `rag/`, `App/FitCoachApp/Resources/RAG/` |
| Analyse der Ernährungspläne | 5175 Gerichttexte, 3369 verschiedene, Ø 6 Wörter | `docs/shopping-basket-spec.md` § 3.1 |
| Drift-Absicherung | Werkzeug-Protokoll in Swift (`GGUFToolProtocol.swift`) und JavaScript (`src/app_format.mjs`) wird automatisiert auf Übereinstimmung geprüft | `tests/tool_eval/check_instructions_match.mjs` |

### 4.4 App, Code und Bauaufwand
| Fakt | Wert | Quelle |
|---|---|---|
| App-Code | 17 Swift-Dateien, **3758 Zeilen** (iOS 17+, SwiftUI) | Zählung `App/FitCoachApp` |
| Generator-Code | **17** `.mjs`-Dateien, **1563 Zeilen** in `src/` | Zählung 2026-11-29 (`src/*.mjs`) |
| Unit-Tests | **91** Swift-Testfunktionen (9 Testklassen) + **20** Node-Tests; README nennt 83 Tests und **2 bekannte, UI-ferne Fehler** (`GGUFToolProtocolTests.testCompactSchemaObjectWithProperties`, `ModelDownloadStorageTests.testFinalizeDownloadHandlesStaleDirectoryAndDataFile`) | `tests/swift/Tests/FitCoachTests`, `tests/*.test.mjs`, `App/README.md` |
| Geräte-Harnesses | 3: `LlamaEngineHarness`, `RAGSmokeHarness`, `DownloadRaceHarness` plus `App/Tools/migros_probe.swift` | `tests/swift/`, `App/Tools/` |
| Commits und Zeitraum | **62 Commits**, 24.09.2026 bis 26.11.2026 ≈ **9 Wochen** | `git log` |
| Werkzeuge der App | 3: `get_user_health_data` (HealthKit), `save_food_plan`, `save_training_plan` | `README.md`, `App/README.md` |
| Tabs | 4 Tabs in der Oberfläche: Chat, Training, Ernährung, Profil | `App/FitCoachApp/Views/` |
| Umgesetzte Verbesserungsspezifikation | R1–R7: Löschen von Plänen, Planzusammenfassung statt Chips, Sprach-Einstellung DE/FR/IT, Lokalisierungssweep, Markdown im Chat, Neuer Chat + Beispielfragen + Verlaufs-Cap, Einstellungs-Tab | `docs/app-improvements-spec.md`, `App/README.md`, Dateistand |
| Nicht implementiert | Warenkorb R1–R7 spezifiziert und Machbarkeit gemessen, aber **noch nicht gebaut** (kein `ShoppingStore.swift` / `ShoppingView.swift`) | `docs/shopping-basket-spec.md`, Dateistand |
| Warenkorb-Machbarkeit | Verifiziert am 25.11.2026 mit echter Migros-Web-API (Gast-Token, Autocomplete, Produktkarten). Echter Warenkorb im Migros-Shop ohne Login **nicht möglich**; nur Produktlinks | `docs/shopping-basket-spec.md` § 1–2 |
| Datenschutz Warenkorb | Nur Zutatenbegriffe gehen an migros.ch, Opt-in; keine Plan- oder Gesundheitsdaten | `docs/shopping-basket-spec.md` R6 |

### 4.5 Bekannte Einschränkungen (müssen auf der Ergebnisfolie genannt werden)
1. iPad mit 12 GB Arbeitsspeicher erforderlich; 8-GB-Geräte nur mit Q4_K_M und 5 Prozentpunkten tieferer Trefferquote (92,3 %).
2. Referenz-Chips im Chat erscheinen zu selten (Zitier-Schranke, Befund F11) — RAG wirkt dadurch schwächer, als es ist.
3. Zwei Swift-Unit-Tests schlagen fehl (Dictionary-Reihenfolge, temporäres Downloadverzeichnis); kein Bezug zur App-Funktionalität.
4. Zutatenextraktion dauert 15–30 s pro Plan (dank Fortschrittsanzeige und Abbruch bedienbar).
5. Migros-Schnittstelle ist eine interne, nicht dokumentierte API; sie kann jederzeit ändern. Fallback: Suchlink auf die öffentliche Webseite.
6. Warenkorb-Funktion ist spezifiziert, aber noch nicht implementiert.
7. Kleinstes Beispiel: 39 Testfälle belegen Machbarkeit, nicht Alltagstauglichkeit — dieser Hinweis ist Pflicht auf Folie 6.

---

## 5. Sprach- und Stilregeln

1. **Berufsdeutsch, aktiv, aussagekräftig.** Keine Füllwörter, keine Selbstverständlichkeiten, keine Marketingfloskeln.
2. **Schweizer Rechtschreibung:** `ss` statt `ß`. Keine Umlaut-Erschreibungen (kein `ae/oe/ue`); `ä ö ü` werden korrekt geschrieben.
3. **Action Title ist ein vollständiger Satz** mit Verb und steht als Kernaussage der Folie (§ 7/§ 8). Titel enthalten kein Fachvokabular (§ 1, Regel 2).
4. **Bullet-Regel:** 3–5 Bullets pro Liste, je einleitendes Fettwort, maximal 2 Zeilen.
5. **Zahlenformat:** Dezimalkomma (`97,4 %`), Prozentwert mit Leerzeichen vor `%`, Einheiten mit Leerzeichen (`6,7 GB`, `45 Minuten`), keine Tausendertrennzeichen (`7047`, `4096 Tokens`), Bruchzahlen als `38/39`. Auf den Folien darf auf eine Dezimalstelle gerundet werden (`97 %`), in dieser Spezifikation nie.
6. **Begriffe einheitlich:** «Feinabstimmung» (nicht Fine-Tuning), «lokal auf dem Gerät» (nicht on-device), «Sicherheitsregeln» auf Inhaltsfolien / «Guardrails» im Anhang, «RAG-Wissensbasis», «Werkzeuge» statt Tools, «Trainingsplan / Ernährungsplan».
7. **Anglizismen nur im Anhang:** Metal, HealthKit, llama.cpp, ChatML, LoRA, GGUF, Q6_K erscheinen ausschliesslich in Anhang A/B/D/E.
8. **Keine Emojis, keine Ausrufezeichen, keine rhetorischen Fragen in Bullets.**
9. **Keine Übertreibung:** «erfüllt» nur mit Beleg; «spezifiziert», «gemessen», «gebaut» korrekt unterscheiden. Metriklabels müssen messen, was sie sagen (§ 12, Etikettenkorrektur).
10. **Vertrauen durch Offenlegung:** Einschränkungen stehen auf der Ergebnisfolie (§ 1, Regel 5), nicht in einer Fussnote.

---

## 6. Design-System (Wavestone)

### 6.1 Farbtoken (verbindlich)
| Rolle | Hex | RGB | Verwendung |
|---|---|---|---|
| Violett (Primär) | `#451DC7` | `69, 29, 199` | Action-Title-Band, Tabellenkopf, KPI-Zahlen, Bullets-Marker, `ln`-Etiketten |
| Tieflila | `#201045` | `32, 16, 69` | `box-navy`, Anhang-Titelband, Gradient-Start |
| Violett Gradient | `#33129C` · `#3A15A8` · `#7A55E8` | — | Titelfolie und Schlussfolie |
| Minz (Akzent) | `#3DDC97` | `61, 220, 151` | Akzentkante am Action Title, `h3`-Kante, KPI-Kante |
| Text | `#111111` | `17, 17, 17` | Fliesstext, `h2`, `h3`, `strong` |
| Text auf Violett | `#FFFFFF` | — | Action Title, Tabellenkopf |
| Sekundärtext auf Violett | `#C9BBF5` · `#E4DDFA` | — | Subtitel, Meta-Zeilen |
| Flächen hell | `#F6F4FC` | — | KPI-Karten, Boxen, Flow-Kästen, Tabellen-Zebra |
| Fläche Etikett | `#EFEAFB` | — | `.arch .ln`, `code` |
| Linien | `#DDD8F0` · `#E6E2F2` | — | Tabellen- und Boxlinien |
| Grau textlich | `#5A5A66` · `#6B6B78` | — | KPI-Labels, Footer, Seitenzahl |
| Erfolg | `#0E8A5F` | — | `ok` in Bewertungszellen |
| Warnung | `#B4780A` (Text `#7A2E2E`) | — | `warn`, `.no`-Blocker-Chips |

Kontrast: Fliesstext auf Weiss ≥ 7:1; Minz nur als Kante, nie als Text auf Weiss.

### 6.2 Typografie und Raster
- Fontfamilie: `"Helvetica Neue", Helvetica, Arial, "Segoe UI", system-ui, sans-serif` (Systemfonts, damit im Online-Player nichts fehlt).
- Folienformat `16:9` (1280 × 720 px), Innenabstand `38px / 56px / 46px / 56px`. Der Action Title liegt mit negativen Rändern randlos auf der Folie.
- Grössen: Action Title 28 px (600), `h2` 18 px (700, Grossbuchstaben, Laufweite 0,03 em), `h3` 20 px (700, Minz-Kante), Fliesstext 22 px / Zeilenhöhe 1,4, Tabellen 18 px, `code` 16 px, KPI-Zahl 40 px / Label 16 px, Flow-Kasten 17 px, `.pipe`-Kasten 15 px, Fussnote 13 px. Titelfolie: `h1` 46 px, Subtitel 23 px.
- **Rechenbares Raster:** Inhaltshöhe nach Action Title = 720 − 38 − 46 = **636 px**, Inhaltsbreite = 1280 − 56 − 56 = **1168 px**. Schriftgrössen dürfen **nicht** verkleinert werden; bei Überlauf Text kürzen oder Inhalt in den Anhang verschieben.

### 6.3 Komponenten
| Klasse | Zweck |
|---|---|
| `section.title` / `section.closing` | Full-Bleed-Gradient Folie 1 / Folie 9 (ohne Footer und Seitenzahl) |
| `section.appendix` | Anhang-Folien 10–14; Action Title in Tieflila statt Violett |
| `h1` (erste Überschrift) | Action-Title-Band, randlos, 12 px Minz-Kante links |
| `.cols` / `.cols-3` | Zwei- bzw. Dreispalter (CSS-Grid) |
| `.kpi` + `.v` + `.l` | Kennzahlenkarte: Zahl (40 px) + Label (16 px) |
| `.box` / `.box-navy` | Inhaltsbox hell bzw. dunkle Entscheidungsbox |
| `.flow` (div-Kinder mit `<b>`) | Prozesskette, bis 6 Stufen |
| `.arch` + `.layer` + `.ln` / `.lc` + `.cells` / `.c` / `.no` | Architektur-Schichtenbild (Abbildung 1 als HTML/CSS); `.no` = verwehrter Pfad |
| `.pipe` (div-Kinder mit `<b>`) | Generator-Pipeline, engere Kastenchrift (Abbildung 3 als HTML/CSS) |
| `.seq` + `.hd` / `.row` / `.ret` + `.f` `.a` `.g` `.t` | Ablauf-Tabelle als HTML/CSS (Abbildung 2); Grid `152px 26px 152px 1fr`, Zeilen 16 px, `ret` = Rückgabe (Pfeil ←, Grautext) — nur Diagramm-Deck |
| `pre` / `pre code` (13 px, Zeilenhöhe 1,45) | Mermaid-Quelltext als ` ```text `-Fence, damit kein Player versucht, ihn zu zeichnen — nur Diagramm-Deck |
| `.ok` / `.warn` | Farbcodierte Bewertungen |
| `.meta` | Meta-Zeilen auf Titel- und Schlussfolie |
| `.foot` | Quellen-/Hinweiszeile am Folienboden (`margin-top: auto`) |

**HTML in MARP:** Block-`<div>` immer mit Leerzeile öffnen und schliessen; einzeilige Kinder wie `<div><b>1 · Fragen</b>Text</div>` bleiben eine Zeile, damit die Liste im Kasten als HTML steht.

### 6.4 CSS-Kontrakt (unverändert in der Frontmatter, keine weitere Datei)
Kein CSS ausserhalb der Frontmatter, keine Theme-Datei, kein `@import`. **Der Block unten ist wörtlich der Stand von `presentation/fitcoach-poc.md` (Zeilen 8–71).**

Beide Decks tragen denselben Block. Das Diagramm-Deck kennt zwei Unterschiede: (a) `section.closing` fehlt, weil es keine Schlussfolie gibt, (b) die Klassen `pre`/`pre code` und `.seq` (Zeile § 6.3) sind ergänzt. Die Zeile `footer:` lautet dort `"FitCoach PoC | Diagramme | Wavestone".`

```css
  /* Wavestone-Design: Violett #451DC7, Tieflila #201045, Minz-Akzent #3DDC97, Text #111111 */
  section {
    font-family: "Helvetica Neue", Helvetica, Arial, "Segoe UI", system-ui, sans-serif;
    font-size: 22px; line-height: 1.4; color: #111111; background: #FFFFFF;
    padding: 38px 56px 46px; display: flex; flex-direction: column; justify-content: flex-start;
  }
  h1 {
    font-size: 28px; font-weight: 600; line-height: 1.2; color: #FFFFFF; background: #451DC7;
    border-left: 12px solid #3DDC97; padding: 14px 22px; margin: -38px -56px 24px;
  }
  h2 { font-size: 18px; font-weight: 700; color: #111111; letter-spacing: .03em; text-transform: uppercase; margin: 14px 0 8px; }
  h3 { font-size: 20px; font-weight: 700; color: #111111; border-left: 5px solid #3DDC97; padding-left: 10px; margin: 8px 0 8px; }
  p { margin: 0 0 10px; }
  ul, ol { margin: 0 0 10px; padding-left: 24px; }
  li { margin-bottom: 9px; }
  li::marker { color: #451DC7; }
  strong { color: #111111; }
  table { border-collapse: collapse; width: 100%; font-size: 18px; margin: 4px 0 12px; }
  th { background: #451DC7; color: #FFFFFF; text-align: left; font-weight: 600; padding: 9px 12px; border: 1px solid #451DC7; }
  td { padding: 8px 12px; border: 1px solid #DDD8F0; background: #FFFFFF; vertical-align: top; }
  tr:nth-child(even) td { background: #F6F4FC; }
  code { background: #EFEAFB; color: #451DC7; padding: 1px 5px; border-radius: 3px; font-size: 16px; }
  blockquote { border-left: 5px solid #451DC7; background: #F6F4FC; color: #2A2A33; padding: 10px 16px; margin: 4px 0 12px; font-size: 20px; }
  .cols { display: grid; grid-template-columns: 1fr 1fr; gap: 28px; margin-bottom: 10px; }
  .cols-3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 18px; margin-bottom: 14px; }
  .kpi { background: #F6F4FC; border-left: 6px solid #3DDC97; padding: 14px 16px; }
  .kpi .v { display: block; font-size: 40px; font-weight: 700; color: #451DC7; line-height: 1.05; }
  .kpi .l { display: block; font-size: 16px; color: #5A5A66; margin-top: 6px; }
  .box { background: #F6F4FC; border: 1px solid #DDD8F0; padding: 12px 16px; }
  .box-navy { background: #201045; color: #FFFFFF; padding: 14px 20px; }
  .box-navy strong { color: #FFFFFF; }
  .flow { display: flex; gap: 10px; align-items: stretch; margin: 4px 0 14px; }
  .flow div { flex: 1; background: #F6F4FC; border-top: 4px solid #451DC7; padding: 10px 12px; font-size: 17px; line-height: 1.32; }
  .flow div b { display: block; color: #451DC7; margin-bottom: 3px; }
  .ok { color: #0E8A5F; font-weight: 700; }
  .warn { color: #B4780A; font-weight: 700; }
  .foot { font-size: 13px; color: #6B6B78; margin-top: auto; padding-top: 8px; border-top: 1px solid #E6E2F2; }
  .arch { border: 1px solid #DDD8F0; margin-bottom: 10px; }
  .arch .layer { display: grid; grid-template-columns: 150px 1fr; align-items: center; gap: 14px; border-top: 1px solid #E6E2F2; }
  .arch .layer:first-child { border-top: none; }
  .arch .ln { background: #EFEAFB; color: #451DC7; font-size: 15px; font-weight: 700; padding: 10px; }
  .arch .lc { padding: 8px 0; }
  .arch .cells { display: flex; gap: 8px; flex-wrap: wrap; }
  .arch .c { background: #F6F4FC; border: 1px solid #DDD8F0; padding: 6px 10px; font-size: 16px; }
  .arch .c b { display: block; color: #111111; }
  .arch .no { background: #FFFFFF; border: 1px dashed #B4780A; color: #7A2E2E; }
  .pipe { display: flex; gap: 8px; align-items: stretch; margin-bottom: 12px; }
  .pipe div { flex: 1; background: #F6F4FC; border-top: 4px solid #451DC7; padding: 9px 10px; font-size: 15px; line-height: 1.3; }
  .pipe div b { display: block; color: #451DC7; font-size: 16px; margin-bottom: 3px; }
  section::after { font-size: 12px; color: #6B6B78; }
  section.title {
    background: linear-gradient(135deg, #201045 0%, #33129C 42%, #451DC7 78%, #7A55E8 100%);
    color: #FFFFFF; justify-content: center; padding: 72px;
  }
  section.title h1 { background: transparent; border-left: none; color: #FFFFFF; font-size: 46px; font-weight: 700; line-height: 1.15; padding: 0; margin: 0 0 16px; }
  section.title h2 { color: #C9BBF5; font-size: 23px; font-weight: 400; letter-spacing: 0; text-transform: none; margin: 0 0 26px; }
  section.title .meta { font-size: 17px; color: #E4DDFA; }
  section.closing {
    background: linear-gradient(135deg, #201045 0%, #3A15A8 55%, #451DC7 100%);
    color: #FFFFFF; justify-content: center; padding: 72px;
  }
  section.closing h1 { background: transparent; border-left: none; color: #FFFFFF; font-size: 44px; padding: 0; margin: 0 0 18px; }
  section.closing h2 { color: #C9BBF5; text-transform: none; letter-spacing: 0; font-size: 21px; font-weight: 400; }
  section.closing .box-navy { background: rgba(255, 255, 255, .10); border: 1px solid rgba(255, 255, 255, .35); }
  section.closing .meta { font-size: 16px; color: #E4DDFA; margin-top: 24px; }
  section.title::after, section.closing::after { display: none; }
  section.appendix h1 { background: #201045; }
```

---

## 7. MARP-Frontmatter-Kontrakt

Die Datei beginnt exakt mit diesem Block; **`header:` gibt es nicht mehr**, der Footer-Text ist die User-Vorgabe:

```yaml
---
marp: true
theme: default
size: 16:9
paginate: true
footer: "FitCoach PoC | Ergebnisse und Entscheidungen | Wavestone"
style: |
  <CSS-Block gemäss § 6.4>
---
```

Regeln:
- Foliengrenze = eine Zeile mit genau `---`. Zwischen 14 Folien stehen **13** Trenner.
- Lokale Direktiven nur als HTML-Kommentar direkt unter dem Trenner:
  - Folie 1: `<!-- _class: title -->` und `<!-- _paginate: false -->`
  - Folie 9: `<!-- _class: closing -->` und `<!-- _paginate: false -->`
  - Folien 10–14: `<!-- _class: appendix -->` (Seitenzahl bleibt sichtbar, Nummerierung läuft weiter)
- Auf Titel- und Schlussfolie unterdrückt `section.title::after, section.closing::after { display: none; }` den Footer; `_footer` wird nicht gesetzt.
- In Zellen und Kästen `<br>` nur wo nötig; keine Tabulatoren; Markdown-Tabellen in reiner Pipe-Syntax.
- **Kein ` ```mermaid ` im Deck** — MARP rendert keine Mermaid-Fences, sie wären als Quelltext sichtbar (§ 3).

Das Diagramm-Deck `presentation/diagramme.md` beginnt mit demselben Block, zwei Zeilen abweichend:

```yaml
footer: "FitCoach PoC | Diagramme | Wavestone"
style: |
  <CSS-Block gemäss § 6.4, ohne section.closing, mit pre/pre code und .seq gemäss § 6.3>
```

- Zwischen 7 Folien stehen **6** Trenner. Direktiven: Folie 1 `<!-- _class: title -->` und `<!-- _paginate: false -->`, Folien 5–7 `<!-- _class: appendix -->`.

---

## 8. Folie für Folie (Action Title wörtlich, Zahlen gemäss § 4)

### 8.1 Hauptdeck · `presentation/fitcoach-poc.md`

> Die Action Title und die Inhaltsstruktur sind vom User abgenommen (29.11.2026) und wörtlich zu verwenden. Zahlen dürfen nicht verändert werden.

#### Folie 1 — Titelfolie (`section.title`, keine Seitenzahl)
- Titel: **FitCoach: Ein KI-Fitnesscoach, der Gesundheitsdaten nie aus der Hand gibt**
- Subtitel: *Ergebnis des Proof of Concept und Entscheidungen für den Pilotstart*
- `.meta`: `Wavestone · Ergebnispräsentation · 29. November 2026` / `PoC-Zeitraum: 24. September bis 26. November 2026`
- Keine weiteren Elemente.

#### Folie 2 — Kernbotschaft (Entscheidung zuerst)
**Action Title:** *Kernbotschaft: Der PoC ist gelungen – wir empfehlen einen Pilot im Q1 2027*
- KPI-Reihe (3 Karten): `0` Gesundheitsdaten verlassen das iPad · `97 %` korrekte Aktionen des Coaches (Ziel: 90 %) · `3` Sprachen gleichwertig: DE, FR, IT
- Drei Bullets: **Was gezeigt wurde** (KI-Coach läuft komplett auf handelsüblichem iPad, ohne Cloud-Anbieter, ohne laufende API-Kosten) · **Was das bedeutet** (Datenschutz eingebaut; Qualität steigt über neue Trainingsdaten, nicht über Neuentwicklung) · **Was jetzt fehlt** (Praxistest, fachliche Freigabe der Sicherheitsregeln, passende Geräte)
- Navy-Box «Wir brauchen im Dezember drei Entscheidungen»: (1) Pilotfreigabe 20–30 Anwender, (2) Budget iPads mit 12 GB, (3) fachliche Abnahme der Sicherheitsregeln durch eine verantwortliche Stelle

#### Folie 3 — Ausgangslage
**Action Title:** *Ausgangslage: Gesundheitsdaten sind besonders schützenswert, Standard-Chatbots schicken sie an Dritte*
- Zweispalter: «Das Problem» (3 Bullets: Nachfrage nach individuellem Coaching; gängige KI-Dienste übertragen an externe Anbieter; Cloud bringt laufende Kosten und Abhängigkeit) · «Unsere Fragestellung» als Blockquote: *Kann ein KI-Coach vollständig auf dem Gerät laufen, sicher und mehrsprachig antworten und sich systematisch verbessern lassen?*
- Tabelle «Anforderung | Ziel im PoC | Ergebnis» (4 Zeilen, alle `ok`): Datenhoheit → keine Gesundheitsdaten ausserhalb des Geräts · Antwortqualität → mindestens 90 % korrekte Aktionen → erfüllt (97 %) · Serienhardware → handelsübliches iPad → erfüllt (iPad mit 12 GB) · Weiterentwicklung → neue Modellversion ohne App-Änderung → erfüllt

#### Folie 4 — Nutzererleben und Demo
**Action Title:** *So erlebt der Nutzer FitCoach: Frage stellen, Antwort mit Quelle erhalten, Plan speichern*
- Flow (4 Stufen): Fragen (frei formuliert, DE/FR/IT) · Antwort (mit Quellenangabe aus 91 geprüften Fachdokumenten) · Plan (Trainings- oder Ernährungsplan als Vorschlag) · Speichern (in der App, nachlesbar)
- Links «Was der Coach kann» (4 Bullets): eigene Gesundheitsdaten nur auf dem Gerät · Pläne erstellen und verwalten · bei Warnsignalen an ärztliche Abklärung verweisen · Sprache jederzeit umschalten
- Rechts Box «Live-Demo (2 Minuten)», 4 Zeilen: (1) «Was soll ich vor und nach dem Training essen?» (2) «Wie viel Protein brauche ich?» mit eigenen Daten (3) «Erstelle mir einen 4-Tage-Plan, max. 45 Minuten» (4) «Ich habe Brustschmerzen beim Training.»

#### Folie 5 — Datenschutz als Architektur
**Action Title:** *Datenschutz ist Architektur: Die KI läuft auf dem Gerät und hat keinen Weg ins Netz*
- KPI-Reihe: `100 %` der Berechnung auf dem iPad, kein Cloud-Fallback · `17` definierte Sicherheitsregeln · `0 CHF` laufende KI-Nutzungsgebühren pro Anfrage
- 3 Bullets: keine Datenübertragung, auch bei Fehlkonfiguration · einzige optionale Ausnahme Produktsuche für den Warenkorb, nur nach Zustimmung, nur Zutatenbegriffe, nie persönliche Daten · Antworten zitieren nur gezeigte Textstellen
- Box «Zum Einordnen»: Preis der Architektur ist Hardware — Modell 6,7 GB, iPad mit 12 GB; technische Details im Anhang

#### Folie 6 — Ergebnisse und Grenzen
**Action Title:** *Alle Qualitätsziele erreicht; die Einschränkungen sind im Pilot steuerbar*

(Zwei Kürzungen am abgenommenen Titel am 30.11.2026, ausschliesslich damit die Zeile bei 28 px nicht in eine dritte Zeile bricht: «Alle Qualitätsziele sind erreicht; die Einschränkungen sind bekannt und im Pilot steuerbar» → «…erreicht; die…». Kein Bedeutungsverlust, Inhalt der Folie unverändert.)
- Tabelle «Was wir gemessen haben | Ziel | Ergebnis» (5 Zeilen): Coach führt die richtige Aktion aus, 39 Testfälle, 3 Sprachen → ≥ 90 % → 97,4 % (Start 82,1 %) · Pläne korrekt maschinenlesbar extrahiert, 18 Pläne → ≥ 95 % → 100 % · Mahlzeiten einem Lebensmittel zugeordnet → ≥ 90 % → 98,4 % · Zutaten mit passendem Migros-Produkt, 200 Begriffe → ≥ 90 % → 93 % · Gesundheitsdaten ausserhalb des Geräts → 0 → 0
- `### Was Sie wissen sollten` (4 `warn`-Bullets aus § 4.5): kleine Teststichprobe (Machbarkeit, nicht Alltagstauglichkeit) · 8-GB-Geräte 92,3 % · Quellenangaben zu selten, Behebung Q4 · Wartezeit 15–30 s pro Plan

#### Folie 7 — Risiken und Entscheidungsbedarf
**Action Title:** *Die wichtigsten Risiken sind erkannt; drei davon brauchen vor dem Pilot eine Entscheidung*
- Tabelle «Risiko | Auswirkung | Gegenmassnahme | Entscheid nötig» (5 Zeilen): fehlerhafte Gesundheitsaussagen → Haftung, Reputation → 17 Sicherheitsregeln, Arztverweis → **fachliche Abnahme** · Gerät zu schwach → Qualität, Frust → iPad 12 GB als Standard → **Gerätebudget** · Migros-Produktsuche nicht offiziell dokumentiert → Funktion kann ausfallen → Fallback Suchlink → Betriebsverantwortung · Modellgrösse 6,7 GB pro Gerät → Verteilung, Speicher → Download mit Fortsetzung, MDM → Verteilkonzept · Qualität im Alltag unbelegt → falsche Erwartung → Pilot mit klaren KPIs → Pilotfreigabe

#### Folie 8 — Empfehlung und Roadmap
**Action Title:** *Empfehlung: In drei Quartalen von der Machbarkeit zur Skalierung*
- Flow (3 Stufen): **Q4 2026 · Vorbereiten** (Warenkorb-MVP, Quellenangabe verbessern, Datenschutz und Sicherheitsregeln prüfen) · **Q1 2027 · Pilot** (20–30 interne Anwender, Geräte, Support, Qualitätsmessung) · **Q2 2027 · Skalieren** (iPhone-Version, Online-Sortiment, Verteilung über App Store oder MDM)
- `### Erfolgskriterien für den Pilot` (4 Bullets): Trefferquote ≥ 95 % unter realer Nutzung · regelmässige Nutzung pro Anwender und Woche · Sicherheitsabfälle pro 100 Anfragen · Anteil Anfragen ohne belegbare Quelle
- Navy-Box «Kritische Abhängigkeiten»: iPads mit 12 GB · Freigabe der Sicherheitsregeln · Betrieb und Support im Pilot · Pflege der Migros-Schnittstelle

#### Folie 9 — Entscheidungen (`section.closing`, keine Seitenzahl)
- Titel: **Drei Entscheidungen für den Pilotstart**
- Box mit drei nummerierten Fragen: **Pilotfreigabe** (Q1 2027, 20–30 interne Anwender?) · **Gerätebudget** (wer finanziert die iPads mit 12 GB?) · **Fachliche Abnahme** (wer verantwortet die Freigabe der 17 Sicherheitsregeln?)
- `## Offene Frage für die Planung:` Soll der Warenkorb im ersten Umfang bereits das Online-Sortiment abdecken?
- `.meta`: `Wavestone · FitCoach PoC · 29. November 2026`

#### Folie 10 — Anhang A · Technik (`section.appendix`)
**Action Title:** *Anhang A · Technische Umsetzung auf dem Gerät*
- Tabelle «Aspekt | Umsetzung» (7 Zeilen): Engine (llama.cpp als `llama.xcframework`, einzige Engine, kein Cloud-Fallback, Version b12110) · Modell (Qwen3-8B Q6_K, 6,7 GB, 4096 Tokens) · Rechenweg (alle Layer auf Metal-GPU, ≈ 9 Tokens/s) · Speicher (≈ 7,5 GB zur Laufzeit, Laden unter 11 GB verweigert) · 8-GB-Geräte (Q4_K_M 5,0 GB → 92,3 % statt 97,4 %) · Datenschutz (HealthKit nur im Gerät, RAG mit 91 Dokumenten gebündelt) · Schnittstelle (Migros-Suche nur Warenkorb, Opt-in, nicht dokumentiert, Fallback Suchlink)
- `foot`: `App/README.md`, `docs/shopping-basket-spec.md`

#### Folie 11 — Anhang B · Vorgehen und Lernschleife (`section.appendix`)
**Action Title:** *Anhang B · Vorgehen und Lernschleife*
- Flow (5 Stufen): Datenquellen (5, teils Teacher-LLM) · Prüfungen (Sprache, Länge, Zitate, Grenzen) · Bereinigung (Duplikate, Lecks) · Feinabstimmung (LoRA r=16, 2 Epochen) · Geräte-Test (39 Fälle, Rückkopplung)
- 4 Bullets: Entstehung KI-gestützt in neun Wochen, 62 Commits, erst Spezifikation dann Code · Prinzip Code entscheidet, LLM schreibt · Trainingsdaten 7047 / 300 Zeilen, Split nach Gespräch · Tests 91 Swift- und 20 Node-Tests (2 bekannte Fehler), 66 Chat-Sonden
- `foot`: `docs/generator.md`, `training/training-config.yaml`, `out/eval/`, `tests/`

#### Folie 12 — Anhang C · Belege und Messdaten (`section.appendix`)
**Action Title:** *Anhang C · Belege und Messdaten*
- Tabelle «Messung | Ergebnis | Quelle» (5 Zeilen): Geräte-Evaluation Q6_K → 38/39 = 97,4 % → `out/eval/q6_tool.json` · Zutatenextraktion → 100 % gültiges JSON (18 Pläne) → `out/extraction_eval_v2.json` · Warenkorb-Machbarkeit → verifiziert am 25.11.2026 → `docs/shopping-basket-spec.md` · Trainingsdaten → 7047 Train, 300 Validierung → `out/train.jsonl` · Verbesserungen R1–R7 → umgesetzt → `docs/app-improvements-spec.md`
- Abschlusssatz «Bekannte Befunde:»: F11 (Referenz-Chips zu selten) · zwei Swift-Unit-Tests ohne App-Bezug

#### Folie 13 — Anhang D · Technischer Aufbau (`section.appendix`) — Abbildung 1 + 2
**Action Title:** *Anhang D · Technischer Aufbau: jede Schicht liegt auf dem Gerät*
- `.arch`-Schichtenbild (6 Schichten): Oberfläche (SwiftUI, 4 Tabs Chat · Training · Ernährung · Profil) · Steuerung (Sicherheitsregeln 17, Spracherkennung DE/FR/IT, Warenkorb-Werkzeuge 3) · Wissen (RAG, 91 Fachdokumente lokal, Zitate nur gezeigte Textstellen) · KI-Laufzeit (llama.cpp `llama.xcframework`, Qwen3-8B Q6_K 6,7 GB, 4096 Tokens, Metal GPU) · Daten (SwiftData, HealthKit, verschlüsselt auf dem Gerät) · Grenze (Chips `kein Cloud-Fallback`, `keine Analyse`, `keine Gesundheitsdaten im Netz` als `.no`-Blocker plus «einziger optionaler Abgang: Migros-Suche, nur Opt-in, nur Zutatenbegriffe»)
- `.flow` (5 Schritte): Anfrage → Schutzprüfung → Wissenssuche → Antwort → Auslage
- `foot`: Mermaid-Quelcode der Abbildungen 1 und 2: `presentation/diagrams.mmd`
- **Mermaid-Gegenstücke:** Abbildung 1 = `flowchart TB` mit Subgraph `iPad` (UI → ChatStore → ConversationEngine → Guardrails → llama.cpp; RAG, ToolRegistry, SwiftData, HealthKit angebunden; gestrichelte Kante zur Migros-Suche mit Opt-in-Bedingung). Abbildung 2 = `sequenceDiagram` Nutzer / App / Guardrails / RAG / llama.cpp / Werkzeuge mit `alt`-Zweig «Werkzeug gerufen» (zweiter Umlauf).

#### Folie 14 — Anhang E · Trainingsdaten-Generator (`section.appendix`) — Abbildung 3
**Action Title:** *Anhang E · Trainingsdaten-Generator: fünf Stufen, jede mit eigener Abnahme*
- `.pipe`-Kette (5 Stufen): Quellen (5, davon 2 mit Teacher-LLM) · Prüfung (Sprache, Länge, Quellenbezug, Themen- und Sicherheitsgrenzen) · Bereinigung (Duplikate, Split nach Gespräch) · Feinabstimmung (LoRA r=16, 2 Epochen, Qwen3-8B) · Geräte-Test (39 Fälle DE/FR/IT)
- Zweispalter «Prinzip» (Datei ist Gate; Code entscheidet; Rückkopplung Befund → Regel/Beispiel) und «Zahlen je Stufe» (5 Quellen · 5 Ausschlusskriterien · 7047 / 300 Zeilen · LoRA r=16, 2 Epochen · 39 Fälle → 97,4 % nach 82,1 %)
- `foot`: Mermaid-Quelcode der Abbildung 3: `presentation/diagrams.mmd`
- **Mermaid-Gegenstück:** Abbildung 3 = `flowchart LR` Quellen → Prüfung → Bereinigung → Feinabstimmung → Geräte-Test → Modell im App-Bundle, mit Rückkopplungskante Geräte-Test → Teacher-LLM und «abgelehnte Sätze → verworfen».

### 8.2 Diagramm-Deck · `presentation/diagramme.md`

> Entstanden am 30.11.2026 auf Weisung des Users («the diagrams, make them also a marp presentation»). Dasselbe Design und dieselben Zahlen; jede Abbildung füllt eine ganze Folie, damit sie im Player lesbar ist. Die Action Title sind gesetzt und nur bei Überlauf zu kürzen.

#### Folie 1 — Titelfolie (`section.title`, keine Seitenzahl)
- Titel: **FitCoach: Die drei Diagramme zum PoC**
- Subtitel: *Aufbau, Ablauf einer Anfrage und Entstehung der Trainingsdaten*
- `.meta`: `Ergänzung zum Deck «FitCoach» (fitcoach-poc.md) · Wavestone · 30. November 2026` / `Mermaid-Quellcode: presentation/diagrams.mmd · Abbildungen 1 bis 3`

#### Folie 2 — Abbildung 1, Bauplan
**Action Title:** *Abbildung 1: Alles auf dem Gerät; nur der Warenkorb darf ins Netz*
- `.arch`-Schichtenbild mit **8** Schichten: Oberfläche (SwiftUI, 4 Tabs) · Dialog (ChatStore letzte 12 Nachrichten, ConversationEngine System-Prompt und ChatML) · Sicherheit (Sicherheitsregeln, 17 Regeln: Freigabe, Umbau oder Ausstieg) · Wissen (RAG, 91 Fachdokumente lokal eingebettet, Zitierpflicht) · Werkzeuge (ToolRegistry: eigene Gesundheitsdaten, Ernährungsplan speichern, Trainingsplan speichern) · KI-Laufzeit (llama.cpp als `llama.xcframework` b12110, Qwen3-8B Q6_K 6,7 GB 4096 Tokens, Metal) · Daten (SwiftData, HealthKit) · Grenze
- Schicht «Grenze»: drei `.no`-Chips `kein Cloud-Fallback`, `keine Analyse`, `keine Gesundheitsdaten im Netz` plus der einzige optionale Abgang «Migros-Suche, nur Opt-in, nur Zutatenbegriffe»
- `foot`: `Mermaid-Quellcode: presentation/diagrams.mmd · Abbildung 1 (flowchart TB)`
- Gegenstück in `diagrams.mmd`: Block 1 (flowchart TB, Subgraph `DEV`, gestrichelte Kante zur Migros-Suche)

#### Folie 3 — Abbildung 2, Ablauf einer Anfrage
**Action Title:** *Abbildung 2: Alles läuft im Gerät; ein Werkzeug kostet einen zweiten Umlauf*
- `.seq`-Tabelle, Kopfbeile `von · nach · Schritt` und **12** Zeilen: Nutzer → App (Frage DE/FR/IT) · App → Sicherheitsregeln (Eingabe prüfen) · zurück (Freigabe, Umbau, Ausstieg mit Arztverweis) · App → RAG (Textstellen aus 91 Dokumenten) · zurück (mit Belegnummer) · App → llama.cpp (Prompt aus Wissen, Gesprächsverlauf, eigenen Daten) · zurück (Antwort oder Werkzeugwunsch) · App → Werkzeuge (nur bei Werkzeugwunsch) · zurück (Gesundheitswerte oder gespeicherter Plan) · App → llama.cpp (zweiter Umlauf) · zurück (fertige Antwort) · App → Nutzer (Text mit Quellenangabe)
- Rückgabezeilen tragen die Klasse `ret` (Pfeil ←, Namen in Grau)
- `.box` darunter: **Kein Schritt verlässt das Gerät.** Netzkontakt nur beim Warenkorb: Zutaten, nie Personendaten.
- Gegenstück in `diagrams.mmd`: Block 2 (`sequenceDiagram`, `alt`-Zweig «Werkzeug gerufen»)

#### Folie 4 — Abbildung 3, Trainingsdaten-Generator
**Action Title:** *Abbildung 3: Fünf Stufen, jede mit eigener Abnahme; der Test speist zurück*
- `.pipe`-Kette (5 Stufen): Quellen (5: Apple-Wissensbasis, Ernährungsfachtext, Teacher-LLM, Warenkorb) · Prüfung (Sprache, Länge, Quellenbezug, Themen- und Sicherheitsgrenzen) · Bereinigung (Duplikate entfernt, Train und Validierung nach Gespräch getrennt) · Feinabstimmung (LoRA r=16, 2 Epochen, Basismodell Qwen3-8B) · Geräte-Test (39 Fälle in drei Sprachen, Befunde fliessen zurück)
- `.cols` links «Regeln des Generators» (Datei ist Gate · Code entscheidet, das LLM schreibt · nie reparieren, neu erzeugen), rechts «Ergebnis je Stufe» (5 Quellen, 2 mit Teacher-LLM · 5 harte Ausschlusskriterien · 7047 Trainings- und 300 Validierungszeilen · LoRA r=16, 2 Epochen, Loss nur auf der Assistenzantwort · 39 Fälle → 97,4 % korrekte Aktionen, Ausgangswert 82,1 %)
- `foot`: `Mermaid-Quellcode: presentation/diagrams.mmd · Abbildung 3 (flowchart LR)`
- Gegenstück in `diagrams.mmd`: Block 3 (flowchart LR, `DROP["verworfen"]`, Rückkopplungskante Geräte-Test → Teacher-LLM)

#### Folien 5–7 — Mermaid-Quelltext (`section.appendix`)
- Action Title: *Mermaid-Quellcode · Abbildung 1 (Bauplan)* · *· Abbildung 2 (Ablauf)* · *· Abbildung 3 (Trainingsdaten-Generator)*
- Je ein ` ```text `-Fence mit dem **wortgleichen** Block aus `presentation/diagrams.mmd` (Zeilen 10–31, 36–57, 63–75). Absichtlich kein ` ```mermaid `: Jeder Player zeigt dann den Quelltext, statt neu zu zeichnen (§ 10, Schritt 9).
- `foot` je Folie: «Wortgleich mit presentation/diagrams.mmd, Block 1/2/3.»
- Höher als die übrigen Anhangfolien (546 / 565 / 395 px); Codezeilen dürfen nicht gekürzt werden — bei Überlauf Fence-Inhalt in `diagrams.mmd` kürzen und beide Blöcke neu vergleichen.

---

## 9. Abnahmekriterien

**Je Folie:**
1. Frontmatter vollständig (§ 7), CSS identisch mit § 6.4.
2. Genau eine `#`-Überschrift pro Folie; sie ist die Action Title von § 8.
3. Maximal 5 Bullets je Liste, maximal 7 Tabellenzeilen, keine Zeile ohne Mehrwert.
4. Alle Zahlen deckungsgleich mit § 4; Komma und Leerzeichen bei Prozent und Einheiten.
5. Kein Emoji, kein Ausrufezeichen, kein `ß`, keine Umlaut-Erschreibung, kein «wir glauben / hoffentlich», kein Quarterly Review.
6. Geschätzte Füllhöhe ≤ 636 px (§ 10, Schritt 5). Grenzwert gilt nicht für Folie 1 und 9 (zentriert).

**Deck-Ebene:**
7. `presentation/` enthält genau drei Dateien: `fitcoach-poc.md`, `diagramme.md`, `diagrams.mmd`.
8. `fitcoach-poc.md` hat 14 Folien (13 Trenner), `diagramme.md` 7 Folien (6 Trenner); Reihenfolge gemäss § 8.1 bzw. § 8.2, Direktiven gemäss § 7.
9. Roter Faden Hauptdeck: Folie 2 entscheidet, Folie 3–8 belegen; Folie 9 wiederholt die drei Entscheidungen von Folie 2; alles Technische steht in 10–14.
10. Einschränkungen aus § 4.5 sind auf Folie 6 sichtbar; Quellenpfade nur in 10–12, 13–14.
11. `diagrams.mmd` enthält drei Mermaid-Blöcke (flowchart TB, sequenceDiagram, flowchart LR) und keine Dateipfade ausser den in § 4 genannten.
12. Roter Faden Diagramm-Deck: Folie 2 zeigt, wo die Daten liegen (Abbildung 1), Folie 3, was eine Anfrage tut (Abbildung 2), Folie 4, wie das Modell entsteht (Abbildung 3); die drei Quelltext-Folien belegen die Nachpflege.
13. Die drei ` ```text `-Fences von `diagramme.md` sind zeichengleich mit den drei Mermaid-Blöcken von `diagrams.mmd` (§ 10, Schritt 9).
14. Beide Decks nutzen denselben CSS-Kontrakt; Abweichungen nur gemäss § 6.4 (Footerzeile, fehlendes `section.closing`, `pre` und `.seq`).

---

## 10. Validierung ohne MARP (statische Prüfung)

Installation ist nicht erlaubt (weder MARP noch Mermaid). Prüfung mit Bordmitteln, zuletzt am 2026-11-30 an **beiden** Decks ausgeführt und bestanden:

1. `ls presentation/` → genau `fitcoach-poc.md`, `diagramme.md`, `diagrams.mmd`.
2. Kopf je Datei: `---`, `marp: true`, `theme: default`, `size: 16:9`, `paginate: true`, `footer:` (Hauptdeck «FitCoach PoC | Ergebnisse und Entscheidungen | Wavestone», Diagramm-Deck «FitCoach PoC | Diagramme | Wavestone»), `style: |`; kein `header:`.
3. Folienzahl und Direktiven: `split(/^---\s*$/m)` ergibt 14 (Hauptdeck) bzw. 7 (Diagramm-Deck) Folien; pro Folie genau ein `# `; `<!-- _class: -->`-Werte nur `title`, `closing`, `appendix`; `_paginate: false` nur auf Hauptdeck Folie 1 und 9 sowie Diagramm-Deck Folie 1. Gesammelt in `node /tmp/checkdecks.mjs` (zählt zusätzlich `<div>`/`</div>`, Fences, `ß`, Tab, CJK, Emoji, Punkt-Dezimalzahlen, ae/oe/ue-Wortliste, Umlaute, und vergleicht die Fences mit `diagrams.mmd`).
4. Zeichnung: kein `ß`, keine Tabulatoren, keine CJK-Zeichen, kein Emoji, keine Punkt-Dezimalzahlen (`\d\.\d\s*%`).
5. Höhenabschätzung mit `node /tmp/fitdeck3.mjs presentation/<deck>.md` (Parser + CSS-Massstäbe gemäss § 6.2; Kapazität 636 px, Breite 1168 px; Details mit `DEBUG=1`).
   **Wichtig:** Das Vorgängerwerkzeug `/tmp/fitdeck2.mjs` hatte einen Einheitenfehler (Umbruchformel ohne Schriftgrösse, alles zählte als eine Zeile) und ist ausser Dienst; die vorher ausgewiesenen Werte bis 88 % waren zu tief. Korrigierte Formel: Zeilen pro Absatz = `ceilZeichen / floor(breite_px / (schriftgrösse_px × 0,52))`, Monospace 0,6.
   Hauptdeck, Stand 2026-11-30 (px von 636): 228 · 473 · 595 · 483 · 471 · 593 · 493 · 498 · 328 · 471 · 481 · 430 · 553 · 551 → grösste Folie 94 % (Folie 3, Folie 6 mit 93 %).
   Diagramm-Deck, Stand 2026-11-30: 228 · 574 · 583 · 569 · 546 · 565 · 395 → grösste Folie 92 %.
6. Zahlenabgleich mit § 4 (Stichprobe: 97,4 % · 82,1 % · 100 % · 98,4 % · 93 % · 0 · 6,7 GB · 12 GB · 17 Regeln · 91 Dokumente · 7047 / 300 · 39 · 62 Commits).
7. HTML-Balance je Folie: gleiche Anzahl `<div` / `</div>`; kein ```` ```mermaid ```` im Deck.
8. Mermaid: Syntax von Hand geprüft (alle Labels in Anführungszeichen, Kanten mit `-->|"…"|`, `alt`/`end`-Paar geschlossen, Subgraph-Titel quoted). **Nicht gerendert**, da keine Installation erlaubt ist — sichtbarer Render-Test obliegt dem User.
9. Identität Quelltext: die drei ` ```text `-Fences aus `diagramme.md` gegen die drei ` ```mermaid `-Blöcke aus `diagrams.mmd` vergleichen (Zeichen für Zeichen, `node /tmp/checkdecks.mjs`). Ergebnis 2026-11-30: Block 1, 2 und 3 wortgleich.

Ein etwaiger Render-Fehler im Online-Player wird vom User gemeldet; dann nur Layout anpassen, nie Inhalt.

---

## 11. Fortsetzungsprotokoll (falls der Lauf abbricht)

1. § 12 Status-Log lesen — erkennen, was schon steht.
2. Beide Decks sind **fertig**: `presentation/fitcoach-poc.md` ist abgenommen (User-Fassung), `presentation/diagramme.md` ist am 30.11.2026 erstellt und statisch geprüft. Nur punktuell ändern (`Edit`, nicht neu schreiben).
3. Für jede Änderung: Action Title und Struktur aus § 8.1 bzw. § 8.2 beibehalten, Zahlen nur aus § 4, CSS nur aus § 6.4 ergänzen (neue Klassen in § 6.3 nachtragen). Mermaid-Inhalt zuerst in `diagrams.mmd` ändern und die Fences im Diagramm-Deck nachziehen (§ 9, Kriterium 13).
4. Danach § 10 Schritte 2–9 erneut laufen lassen, an **beiden** Decks, auch die Höhenabschätzung mit `/tmp/fitdeck3.mjs` (Schriftgrössen nicht ändern).
5. `docs/presentation.md` nachziehen: betroffene Zeile in § 8, ggf. § 6.3/§ 6.4, § 10 Schritt 5 mit neuen Prozentwerten, neuer Eintrag im Status-Log.
6. Bei Unklarheiten: eher weglassen als erfinden; offene Frage im Status-Log notieren.

---

## 12. Status-Log

| Datum | Schritt | Status |
|---|---|---|
| 2026-11-29 | Faktenbasis aus Repo erhoben (`README.md`, `App/README.md`, `docs/*-spec.md`, `out/eval/*.json`, `out/extraction_eval*.json`, `git log`, Dateizählungen) | erledigt |
| 2026-11-29 | Spezifikation § 1–11 erstellt (zunächst 10 Einzeldateien + Sammeldeck + Buildskript) | erledigt, Layout überholt |
| 2026-11-29 | Zehn Einzeldateien und `build-deck.mjs` erstellt, dann auf Weisung des Users verworfen → `/tmp/fitcoach-split-deck/` (ausserhalb des Repos) | erledigt |
| 2026-11-29 | Palette auf wavestone.com umgestellt: `#451DC7` (69,29,199) Headlines, `#111111` (17,17,17) Subheadlines, `#201045`, `#3DDC97`; «Quarterly Review» aus allen Texten entfernt | erledigt |
| 2026-11-29 | **User-Fassung übernommen:** neues Frontmatter ohne `header:`, Footer «FitCoach PoC \| Ergebnisse und Entscheidungen \| Wavestone», grössere Typo-Skala (22 px Basis), `section.appendix`; 9 Inhaltsfolien + Anhang A–C in Entscheidung-erstmals-Reihenfolge, neue Risikofolie, Quellenpfade nur im Anhang | erledigt |
| 2026-11-29 | Eindeckig konsolidiert: nur noch `presentation/fitcoach-poc.md` | erledigt |
| 2026-11-29 | Abbildungen ergänzt: Anhang D (Schichtenbild + Anfragefluss) und Anhang E (Generator-Pipeline) als HTML/CSS; Mermaid-Quellen dreier Abbildungen in `presentation/diagrams.mmd`. Hintergrund: MARP rendert keine Mermaid-Fences; Rendering bleibt dem User überlassen | erledigt |
| 2026-11-29 | Faktenkorrektur § 4.4: Generator-Code sind **17** `.mjs`-Dateien (1563 Zeilen), nicht 24; Tabs gemäss `App/FitCoachApp/Views/` auf 4 korrigiert; Tausendertrennpunkte in § 4 entfernt | erledigt |
| 2026-11-29 | Etikettenkorrektur Folie 6: «Zutaten aus Plänen korrekt erkannt» → «Pläne korrekt maschinenlesbar extrahiert», weil das Mass die gültige JSON-Ausgabe ist (100 %), nicht eine Zutaten-Erkennungsrate | erledigt |
| 2026-11-29 | Statische Validierung gemäss § 10 (Struktur, Zeichen, HTML-Balance, Höhenabschätzung: grösste Folie F6 mit 88 % der nutzbaren Höhe, Anhang D 76 %) | erledigt |
| 2026-11-30 | **Zweites Deck erstellt:** `presentation/diagramme.md`, 7 Folien (Titel, Abbildungen 1–3 je als ganze Folie, 3 Mermaid-Quelltext-Folien), Footer «FitCoach PoC \| Diagramme \| Wavestone», CSS-Kontrakt aus § 6.4 ohne `section.closing` und mit `pre`/`pre code` und `.seq` | erledigt |
| 2026-11-30 | Quelltext-Folien als ` ```text `-Fences gesetzt (nicht ` ```mermaid `), damit kein Player neu zeichnet; Zeichenidentität mit `diagrams.mmd` geprüft | erledigt |
| 2026-11-30 | **Messverfahren korrigiert:** `/tmp/fitdeck2.mjs` zählte Umbruchzeilen ohne Schriftgrösse (Einheitenfehler) → `/tmp/fitdeck3.mjs` ersetzt es; dadurch echte Überlaufgefahr in Folie 6 sichtbar geworden | erledigt |
| 2026-11-30 | Action Title Folie 6 verkürzt (28 → 73 Zeichen), damit die Zeile bei 28 px nicht überläuft; Wortlaut in § 8.1 nachgezogen | erledigt |
| 2026-11-30 | Statische Validierung beider Decks: Struktur, HTML-Balance, Zeichen, Zahlen, Fence-Identität; Höhen Hauptdeck max 94 %, Diagramm-Deck max 92 % der nutzbaren 636 px | erledigt |
| 2026-11-29 | Rendertest im Online-Player durch den User; dabei insbesondere Abbildungen D/E und Footer prüfen | offen |
| 2026-11-30 | Rendertest Diagramm-Deck durch den User; dabei insbesondere `.seq`-Tabelle und die drei Quelltext-Folien prüfen | offen |

**Offene Punkte und Annahmen:**
- Footer-Text, Titel und KPI-Rundungen (`97 %` auf Folie 2 statt `97,4 %`) sind User-Entscheid; in dieser Spezifikation bleiben die exakten Werte.
- Testzahl-Konsistenz: Code zählt 91 Swift-Testfunktionen, `App/README.md` nennt 83; verwendet wird 91 (Code-Stand) inklusive Offenlegung der zwei bekannten Fehler.
- Firmenbezug HEICO erscheint nicht im Deck; keine Aussagen über Vertragsbeziehungen.
- Mermaid-Diagramme sind nicht gerendert geprüft (Installation nicht erlaubt). Falls der Player des Users Mermaid-Blöcke unterstützt und gewünscht ist, Abbildung 1–3 aus `diagrams.mmd` als ` ```mermaid `-Blöcke in die Anhangfolien übernehmen und die HTML/CSS-Pendants entfernen.
- Die Abbildungen existieren doppelt (Hauptdeck Anhang D/E, Diagramm-Deck Folie 2–4). Bewusst so gewollt: das Hauptdeck bleibt in sich geschlossen, das Diagramm-Deck ist die Detailfassung. Bei Inhaltsänderungen beide Stellen und `diagrams.mmd` nachziehen.
- Prüfmittel liegen in `/tmp` (`fitdeck3.mjs`, `checkdecks.mjs`) und sind nach einem Neustart eventuell weg; die Formeln und Prüfschritte stehen in § 10, damit sie neu gebaut werden können.

