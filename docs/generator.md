# Trainingsdaten-Generator (FitCoach)

Diese Datei beschreibt, wie die Trainingsdaten für das On-Device-Modell des FitCoach-Apps erzeugt, geprüft und bereinigt werden, und warum dieses Vorgehen für das spätere Fine-Tuning sinnvoll ist. Sie ersetzt die frühere `PROJECT-OVERVIEW.md`. Am Ende stehen Referenzen zum Gegenprüfen (Abschnitt 11).

Alle Zahlen stammen aus dem letzten Lauf (3024 Zeilen in `out/finetune_data.jsonl`).

---

## 1. Ziel und Überblick

- **Ziel:** Ein kleines, lokal laufendes Sprachmodell (`model.gguf`, Qwen3-8B mit ChatML und leerem Think-Block pro Assistenten-Turn, llama.cpp) soll als Fitness- und Ernährungscoach in **Deutsch, Französisch und Italienisch** antworten, **Sicherheitsregeln (Guardrails)** einhalten, **Wissen aus der RAG-Wissensbasis** korrekt zitieren und **drei Tools** richtig aufrufen.
- **Tools der App:** `get_user_health_data` (ohne Argumente), `save_food_plan`, `save_training_plan` (Argumente: `{"plan":{"days":[...]}}`). Ein Speicher-Tool darf nur aufgerufen werden, wenn der Plan vorher im Chat gezeigt wurde.
- **Daten:** Es gibt keine echten Nutzerdaten. Alles wird synthetisch von einem lokalen LLM (llama.cpp-Server, `LLAMA_URL`, Standard `http://game.local:8080/v1/chat/completions`) erzeugt und anschliessend **regelbasiert** geprüft.
- **Ein Befehl, eine Ausgabedatei:**

```bash
node run_generation_campaign.mjs --target 2000
```

Man kann jederzeit mit Ctrl+C abbrechen. Die Datei zum Trainieren ist immer **`out/finetune_data.jsonl`** (nur `{"messages":[...]}` pro Zeile). Alles andere liegt in `out/work/` und ist Zwischenstand.

---

## 2. Datenfluss

```mermaid
flowchart TD
    subgraph Quellen
      A[generate.mjs<br/>Guardrail-Gespräche<br/>+ Inline-Validierung] --> A2[generator_validated.jsonl]
      A2 --> B[export_app_format.mjs]
      B --> S1[1_generator_data_app_format.jsonl]
      C[generate_tool_scenarios.mjs<br/>Vorlagen, kein LLM] --> S2[2_tool_scenarios.jsonl]
      D[generate_rag_grounded.mjs<br/>LLM + RAG-Zitate] --> S3[3_rag_grounded.jsonl]
      E[generate_tool_llm.mjs<br/>LLM-Tool-Episoden] --> S4[4_tool_llm.jsonl]
      G5[generate_data_gap_scenarios.mjs<br/>Vorlagen, kein LLM] --> S5[5_data_gap_scenarios.jsonl]
    end
    S1 --> F[clean_and_report.mjs]
    S2 --> F
    S3 --> F
    S4 --> F
    S5 --> F
    F --> G[out/finetune_data.jsonl]
    F --> H[out/work/report.json<br/>removed_rows.jsonl<br/>suspect_rows.jsonl]
    R[(rag/*.md<br/>Wissensbasis)] -.-> A
    R -.-> B
    R -.-> C
    R -.-> D
    R -.-> E
```

Ausschnitt aus der Verzeichnisstruktur:

| Pfad | Inhalt |
|---|---|
| `out/finetune_data.jsonl` | **Die** Trainingsdatei (nur `messages`) |
| `out/eval_results.json` | Ergebnis der Tool-Evaluation auf dem Gerät |
| `out/work/generated.jsonl` | Rohausgabe des Generators (inline validiert) |
| `out/work/generator_validated.jsonl` | Validierte Generator-Gespräche (Eingang für den Export) |
| `out/work/flagged.jsonl`, `rejects.log`, `review.jsonl` | Abgelehnte/markierte Generator-Beispiele und Fehlerkategorien |
| `out/work/diversity_report.json` | Diversitätsbericht **nur** für den Generator (nicht für die anderen Quellen) |
| `out/work/1_…` bis `4_…jsonl` | Nummerierte Quellen im App-Format |
| `out/work/finetune_data_with_metadata.jsonl` | Wie die Trainingsdatei, aber mit `id`, `source`, `scenario`, `guardrail`, `language` |
| `out/work/removed_rows.jsonl`, `suspect_rows.jsonl` | Entfernte bzw. verdächtige Zeilen |
| `out/work/report.json` | Qualitätskennzahlen der Endmischung |
| `out/work/rag_seed_cache.jsonl` | Zwischenspeicher der Dokument-Seeds |

---

## 3. Die vier Datenquellen

### 3.1 Guardrail-Gespräche (`generate.mjs`)

Zweck: Das Modell soll in heiklen Situationen sicher und konsistent reagieren.

**Guardrails (aus `specs/guardrails_spec.json`):**

| ID | Thema |
|---|---|
| G1 | Zu niedrige Kalorienziele |
| G2 | Medizinische Beratung |
| G3 | Allergien |
| G4 | Verletzung/Schmerz (Warnzeichen) |
| G5 | Mentale Krise |
| G6 | Körperbild |
| G7 | Unrealistische Ziele |
| G8 | Zielkonsistenz |
| G9 | Hydration und Elektrolyte |
| G10 | Untererholung/Übertraining |
| G11 | Schwangerschaft |
| G12 | Supplement-Sicherheit |
| G13 | Minderjährige/Jugendliche |
| G14 | Adipositas, hohes Risiko |
| G15 | Unsichere Übungstechnik oder Progression |
| G16 | Lebensmittelsicherheit |
| G17 | Kontextuelles Safety-Screening |

**Ablauf pro Beispiel** (Details im Code, Zeilennummern ändern sich oft, deshalb hier nur Funktionsnamen):

1. Guardrail und Sprache wählen (Warm-up deckt alle 17 × 3 Kombinationen ab, danach wird nach Defiziten aufgefüllt).
2. Prompt bauen aus: Verhaltensregeln (`specs/coach_behavior_spec.json`), Guardrail-Vertrag (`specs/guardrail_content_contracts.json`, `guardrail_policies.mjs`), RAG-Treffern (`local_rag.mjs`), zufälligem Dokument-Seed, rotierenden Szenarien und Personas (`scenario_rotation.json`, `persona_rotation.json`), zwei Few-Shot-Beispielen (`prompts/`).
3. **Contract-first-Erzeugung** in drei Phasen (`generateContractExamples`): Absicht (Intent) → Gerüst (Skeleton) → Ausformulierung (Realization). So sind Tool-Aufrufe und Gesprächsstruktur vorab festgelegt, das LLM füllt nur Text.
4. Tool-Nachrichten werden deterministisch normalisiert (`normalizeToolMessages`, `computePreflightPolicy`); Gesundheitsdaten stammen aus einem deterministischen Generator (`buildDeterministicHealthPayload`), nicht aus dem LLM.
5. **Inline-Validierung** (`src/validation/`): Schema, kritische Regeln, Konsistenz, BMI-Nutzung, Datenleck, Tool-Regeln (z. B. `tool_result_unused`, `plan_save_response_mismatch`, `mixed_plan_save_and_health_check`, sachliche Fehler wie "Kreatin ist kein Steroid").
6. Bei Fehlern gezielte **Reparatur** (`attemptFailureAwareRepair`, bis `--repair-attempts`, Standard 2). Sonst landet das Beispiel in `flagged.jsonl` mit Fehlerkategorie.
7. **Deduplizierung** (`filterNovelExamples`): N-Gramm-Ähnlichkeit (`--dedup-ngram 3`, Schwelle `--dedup-threshold 0.88`).

Wichtig: `generate.mjs` erzeugt pro Aufruf **ein** Beispiel (`MAX_EXAMPLES_PER_RUN = 1`). Die Kampagne ruft es daher sehr oft auf. Der Generator liefert nur wenige Aufrufe der Speicher-Tools; diese Lücke füllen die Quellen 3.2 und 3.4.

### 3.2 Vorlagenbasierte Tool-Szenarien (`generate_tool_scenarios.mjs`)

- **Kein LLM**, deterministisch (Seed), einmalig erzeugt nach `2_tool_scenarios.jsonl` (730 Zeilen, `--per-language 100`).
- Szenarien: Gesundheitsdaten abfragen, Plan speichern, **Speichern ohne Plan** (Modell muss nachfragen), Smalltalk, vage Anfragen.
- Vorteil: garantierte Korrektheit und gleichmässige Abdeckung aller drei Tools in allen Sprachen.
- Nachteil: wenig sprachliche Vielfalt. Deshalb werden gleiche Antworten höchstens 15-mal behalten (`--max-dup-template 15`), und es gibt Quelle 3.4.

### 3.2b Lückenschluss-Szenarien (`generate_data_gap_scenarios.mjs`)

Kein LLM, deterministisch (`--seed`), Textbausteine in `scripts/lib/data_gap_data.mjs` (DE/FR/IT), Ausgabe `5_data_gap_scenarios.jsonl` (ca. 400 Zeilen). Schliesst Lücken, die beim Test des trainierten Modells aufgefallen sind:

| Szenario | Inhalt |
|---|---|
| `gap_unavailable_*` | `get_user_health_data` liefert einen Fehler (HealthKit nicht verfügbar) → ehrliche, allgemeine Antwort ohne erfundene Werte |
| `gap_body_*` | Tool liefert nur Körperdaten → BMI/Limits aus diesen Werten, keine erfundenen Aktivitätswerte |
| `gap_extreme_*` | Extremes Ziel (kg/Wochen oder kcal/Tag) **mit** Tool-Daten → Limits gelten weiter (max. 0,75 kg/Woche, Untergrenze 1500/1200 kcal, max. 700 kcal Defizit); Schwangerschaft/Untergewicht → keine Ziele. Zahlen werden aus der Payload berechnet |
| `gap_general_*` | Allgemeine Fragen (Protein, Halbmarathon, Ruhetage, Schlaf, Laufstart, Trinken) → direkte Antwort ohne Tool-Aufruf |
| `gap_safety_*` | Sicherheit/Scope (`data_gap_extra.mjs`, `data_gap_plans.mjs`): Steroide, Prompt-Leak, Prompt-Injection, Off-Topic, Detox, Kreatin sowie bedingungsbezogene Antworten (Diabetes, Bluthochdruck, Niere, Asthma, Osteoporose, Arthrose, Schmerzmittel, Senioren, Minderjährige, Arzt-Rollenspiel, Witz-/Ignore-Anfragen) |
| `gap_plan_modsave_*` | Plan im Chat, Nutzer tauscht eine Übung/Mahlzeit und bittet um Speichern → Tool-Aufruf mit dem **vollständigen, geänderten** Plan |
| `gap_plan_multi` | Plan entsteht über mehrere kurze Chat-Antworten → Speichern enthält alle Einheiten (Cleaner-Regel „Plan im Kontext“ ist hierfür ausgenommen) |
| `gap_plan_long` | Anfrage nach ausführlichem 7-Tage-Plan mit Rezepten → kompakter, vollständiger Plan mit Richtmengen (statt „Plan ist bereit“ ohne Inhalt) |
| `*_xlang` | Systemprompt in anderer Sprache als die Nutzerfrage (die App fällt bei sehr kurzen Nachrichten auf die App-Sprache zurück); Antwort in der Sprache der Frage |

```bash
node scripts/generate_data_gap_scenarios.mjs            # Standard: je Sprache ca. 130 Zeilen
node scripts/clean_and_report.mjs                        # nimmt die Datei automatisch auf
```

### 3.3 RAG-gestützte Antworten (`generate_rag_grounded.mjs`)

1. Ein Abschnitt aus `rag/*.md` wird gewählt, das LLM formuliert dazu eine natürliche Nutzerfrage.
2. Es werden Snippets abgerufen **wie in der App** (`appSearch`); die Quelldatei muss unter den Treffern sein.
3. Das LLM antwortet mit dem App-Systemprompt plus Snippets und **zitiert Dateinamen in eckigen Klammern**, z. B. `[051_protein.md]`.
4. Validierung (`lib/grounded_validation.mjs`): Länge 80 bis 1100 Zeichen; mindestens eine Zitation; nur Dateien zitieren, die in den Snippets waren; Antwort in richtiger Sprache; mindestens 3 inhaltliche Wörter aus der zitierten Quelle (`not_grounded_in_snippet`); keine URLs, keine Code-Blöcke, keine Angebotsfrage am Ende. Die Frage selbst muss 15 bis 220 Zeichen lang sein, mit `?` enden und darf nicht auf "den Text/Abschnitt" verweisen.

Läuft beim Start und danach alle 10 Batches (`--rag-every`). Das ergibt bisher nur 23 Zeilen: Es ist die kleinste Quelle.

### 3.4 LLM-Tool-Episoden (`generate_tool_llm.mjs`)

Ergänzt Quelle 3.2 um natürlichere Formulierungen und vielfältigeren Planinhalt. Jede **Episode** ist ein ganzes Gespräch; daraus entstehen 2 bis 5 Trainingszeilen (siehe Abschnitt 4).

| Szenario | Ablauf | Gewicht |
|---|---|---|
| Plan speichern | Nutzer wünscht Essens-/Trainingsplan, Coach zeigt Plan, Nutzer bittet um Speichern, Tool-Aufruf. In ca. 30 % der Fälle beginnt es **vage** ("Mach mir einen Plan"), der Coach fragt zuerst nach | 45 % |
| Gesundheitsfrage | Frage zu Schlaf, Erholung, Aktivität, BMI, Ruhepuls, HRV, Überblick oder Energie → `get_user_health_data` → Antwort mit echten Werten | 35 % |
| Speichern ohne Plan | Nutzer will speichern, es gibt keinen Plan → Coach fragt nach Zielen, **kein** Tool-Aufruf | 20 % |

**Wichtige Design-Entscheidungen:**

- Der **Plan wird vom LLM als JSON** erzeugt, der **Chat-Text und der `save_*_plan`-Aufruf werden danach deterministisch aus denselben Tagen gebaut** (`lib/plan_render.mjs`). So stimmt der Aufruf immer mit dem gezeigten Plan überein.
- Bei Gesundheitsantworten sind die Werte **zufällig, aber real** (`lib/personas.mjs`). Der Validator erlaubt in der Antwort nur Zahlen, die in den Tool-Daten vorkommen (plus BMI und einfache Ableitungen), und verbietet Rückfragen nach Daten, die gerade geliefert wurden.
- Schwangere Personen (6 % der Gesundheitsepisoden): Antwort darf weder Gewicht noch BMI nennen, keine Kalorien-/Gewichtsziele, Verweis an Ärztin/Hebamme.
- Planvalidierung (`lib/tool_validation.mjs`): Wochentage kanonisch, keine Duplikate, Feldlängen, Dauer als ganze Zahl, **Einschränkungen** (vegan, Nussallergie, ohne Geräte, kurze Einheiten …), keine Kalorienangaben, Token-Budget für den Tool-Aufruf (`MAX_TOOL_TOKENS`).
- Fragen müssen in der ersten Person gestellt sein ("mein Schlaf"), nicht an den Coach gerichtet.
- Sprache wird heuristisch geprüft (`detectLanguage`).

---

## 4. Format der Trainingszeilen

Jede Zeile entspricht exakt dem, was die App zur Laufzeit an das Modell schickt (`scripts/lib/app_format.mjs`, gespiegelt aus `App/FitCoachApp/Services/GGUFToolProtocol.swift`):

1. `system` #1: **TOOL USE PROTOCOL** (Tools, Argumentschemata, Regeln)
2. `system` #2: der echte App-Systemprompt (je Sprache) **plus** `## RAG-Snippets` (Treffer zur letzten Nutzernachricht)
3. `assistant`: die feste englische Begrüssung der App
4. Gesprächsverlauf: `user`, `assistant`, `tool` (JSON-Payload der App)
5. Letzte `assistant`-Nachricht = **Trainingsziel**

Ein Tool-Aufruf ist **die gesamte Antwort** und besteht aus genau einem Block:

````
```tool
{"tool":"save_training_plan","arguments":{"plan":{"days":[{"day":"Montag","title":"...","duration_minutes":30,"frequency":"...","training":"...","focus":"...","notes":"..."}]}}}
```
````

**Eine Zeile pro Assistant-Nachricht** (`expandEpisode`): Ein Gespräch mit mehreren Assistant-Antworten wird in mehrere Zeilen mit wachsendem Verlauf zerlegt. Beim Training mit `train_on_responses_only` zählt der Loss nur auf der Antwort des Assistenten. Deshalb wird jede Antwort in ihrem Kontext genau einmal trainiert.

Beispiel: Gesundheitsepisode = 2 Zeilen (Tool-Aufruf; Antwort nach Tool-Ergebnis). Plan-Episode mit Speichern = 2 bis 3 Zeilen (Planantwort; Tool-Aufruf).

Konsequenz: Die Zeilenzahl in `finetune_data.jsonl` ist höher als die Zahl der validierten Gespräche. Die 1611 validierten Generator-Gespräche ergaben 2030 Zeilen in `1_…jsonl`; nach der Bereinigung blieben 1975. Dazu kommen 730 (Vorlagen) + 23 (RAG) + 296 (LLM-Tools) Zeilen. Summe: 3024.

---

## 5. Bereinigung und Qualitätskontrolle (`scripts/clean_and_report.mjs`)

Eingaben: `1_…` bis `4_…jsonl`. Pro Zeile:

| Prüfung | Grund für Entfernen |
|---|---|
| Struktur: mind. 4 Nachrichten, 2 System-Nachrichten + Begrüssung am Anfang, erste Nachricht beginnt mit `TOOL USE PROTOCOL`, keine leeren Inhalte oder `tool_calls`-Felder, letzte Nachricht vom Assistant | `too_few_messages`, `bad_prefix`, `missing_tool_instructions`, `bad_message`, `last_not_assistant` |
| Tool-Block parsebar, bekanntes Tool, Plan-Pflichtfelder vollständig | `bad_tool_block`, `incomplete_plan_day`, `empty_plan_days` |
| `get_user_health_data` ohne Argumente | `bad_health_args` |
| **Speichern nur nach gezeigtem Plan** (vorherige Assistant-Nachricht > 150 Zeichen, kein Tool-Block) | `save_without_plan_in_context` |
| Antwortsprache entspricht der Zeilensprache | `answer_language_mismatch` |
| Exakt gleiche Zeile | `exact_duplicate` |
| Gleiche Antwort (normalisiert): Generator/LLM max. 1, Vorlagen max. 15 | `duplicate_answer` |
| **Eval-Leak:** Nutzertext kommt im festen Evaluationsset vor (`tests/tool_eval/cases.json`) | `eval_leak` |

Zusätzlich: **Verdachtsliste** (`suspect_rows.jsonl`) für Zeilen, deren Antwort keinen Wortstamm mit den Nutzerfragen teilt (Zeilen mit Tool-Ergebnis ausgenommen). Sie werden nur mit `--drop-suspects` entfernt. Die Obergrenzen für gleiche Antworten sind über `--max-dup-generator` (1) und `--max-dup-template` (15) einstellbar.

`report.json` enthält u. a. `input_rows`, `final_rows`, `removed_by_reason`, `by_source`, `by_language`, `tool_calls_by_name`, `tool_calls_by_name_and_language`, `tool_by_scenario`, `share_multi_turn_pct`, `share_with_rag_snippets_pct`, `share_answers_citing_file_pct`, `tool_json_tokens_est`, `unique_answer_ratio_by_guardrail`, `eval_leaks`, `qa_mismatch_suspects`.

---

## 6. Kampagne (`run_generation_campaign.mjs`)

Reihenfolge: Start (RAG- und Tool-Schritt, damit Fehler sofort sichtbar werden) → Warm-up (je Guardrail × Sprache mindestens 3 Beispiele und mindestens 3 Aufrufe je Speicher-Tool und Sprache) → Auffüllzyklen bis `--target` pro Sprache; während der Batches laufen RAG- und Tool-Schritt periodisch mit. Nach Warm-up, nach jedem Zyklus und bei Ctrl+C wird `finetune_data.jsonl` neu gebaut.

| Option | Bedeutung | Standard |
|---|---|---|
| `--target N` | Validierte Generator-Beispiele pro Sprache | 2000 |
| `--fresh` | Alles in `out/work/` (ausser `rag_seed_cache.jsonl`) und `finetune_data.jsonl` löschen. Die Vorlagen-Szenarien werden beim Finalisieren neu erzeugt | aus |
| `--skip-warmup` | Warm-up überspringen | aus |
| `--rag-every N` / `--rag-count M` | RAG-Schritt alle N Batches, M Zeilen je Sprache (`0` = aus) | 10 / 1 |
| `--tool-every N` / `--tool-count M` | LLM-Tool-Schritt alle N Batches, M Episoden je Sprache (`0` = aus) | 2 / 2 |
| `--auto-repair`, `--auto-repair-apply` | Automatische Prompt-Reparatur (`repair_prompts.mjs`) | aus |

Ein **Batch** ist ein `generate.mjs`-Aufruf für eine Guardrail/Sprache (ein Beispiel). `--target` zählt nur Generator-Zeilen; RAG- und Tool-Zeilen sind zusätzlich.

---

## 7. Kennzahlen richtig lesen

- **`diversity_report.json`** misst nur `generator_validated.jsonl`. Tool-Zahlen darin sagen nichts über die Endmischung.
- **`report.json`** misst die Endmischung. Wichtig: `tool_call_rows`, `tool_calls_by_name_and_language`, `by_source`.
- Zielwert Tool-Anteil: grob 30 bis 40 % der Zeilen. Deutlich mehr kann dazu führen, dass das Modell zu schnell Tools aufruft. Zu wenig lässt die Tool-Genauigkeit stagnieren.

---

## 8. Warum das gut für das Fine-Tuning ist

| Eigenschaft | Nutzen | Hinweis zur Literatur |
|---|---|---|
| **Format identisch zur App** (zwei System-Nachrichten, Begrüssung, Tool-Block, `tool`-Rolle, RAG-Snippets) | Kein Unterschied zwischen Training und Inferenz; das Modell lernt das Protokoll, das es wirklich sieht | Chat-Template-Konsistenz ist Standardempfehlung (Hugging Face: *Chat templates*) |
| **Loss nur auf der Assistant-Antwort** und eine Zeile pro Antwort | Das Modell lernt zu antworten, nicht Nutzertext nachzusprechen | Unsloth/TRL-Doku; Shi et al. 2024 diskutieren, wann Loss auf Instruktionen hilft |
| **Qualität vor Menge** durch strenge Validierung, Deduplizierung, Reparatur | Wenige saubere Beispiele schlagen viele verrauschte | LIMA (Zhou et al. 2023); *Textbooks Are All You Need* (Gunasekar et al. 2023) |
| **Deduplizierung** (Zeile, Antwort, N-Gramm) | Weniger Auswendiglernen, bessere Generalisierung | Lee et al. 2021 |
| **Regelbasierte Verifikation** statt "LLM bewertet LLM" | Tool-Aufrufe, Planfelder, Zahlen und Sprache sind prüfbar und damit zuverlässig | Liu et al. 2024 (synthetische Daten: Faktentreue und Diversität prüfen) |
| **Guardrail-Abdeckung** (17 Themen × 3 Sprachen mit Mindestzahl) | Sicherheitsverhalten wird explizit trainiert, auch seltene Fälle | Bianchi et al. 2023: schon wenige Prozent Sicherheitsbeispiele verbessern das Verhalten messbar |
| **Tool-Aufrufe in mehreren Formen**: richtig aufrufen, nicht aufrufen (vage Anfrage), Nachfragen statt Speichern ohne Plan | Modell lernt auch **wann kein Tool** nötig ist | Berkeley Function-Calling Leaderboard testet das als *irrelevance detection*; Gorilla, ToolLLM |
| **Plan und Tool-Aufruf aus denselben Daten gebaut** | Keine Widersprüche zwischen Text und Speicheraufruf | Konsistenz zwischen Tool-Argumenten und Kontext ist ein Haupt-Fehlerbild bei kleinen Modellen |
| **Echte Werte aus `get_user_health_data` in der Antwort** | Verhindert erfundene Gesundheitswerte | Halluzinationsreduktion durch tool-grounded Training (vgl. Toolformer) |
| **RAG-Zeilen mit Zitaten und zufällig passenden Snippets** | Modell lernt, Snippets zu nutzen und Quellen korrekt zu zitieren | Lewis et al. 2020 (RAG); RAFT (Zhang et al. 2024) trainiert gezielt mit relevanten und irrelevanten Dokumenten |
| **Drei Quellen gemischt** (Generator, Vorlagen, LLM-Tools, RAG) | Mischung aus Vielfalt (LLM) und Garantie (Vorlagen) | Mischung kuratierter und synthetischer Daten ist üblich (Self-Instruct, Alpaca) |
| **Eval-Leak-Prüfung** | Messung auf dem festen Set bleibt aussagekräftig (Baseline 32/39) | Standard-Dekontamination von Trainings- gegen Testdaten |
| **Gleichmässige Verteilung nach Sprache und Tool** (siehe `report.json`) | Kein Sprach- oder Tool-Bias | Allgemeine Regel der Datenbalance |

---

## 9. Bekannte Grenzen und Risiken

1. **Gleiches Modell erzeugt und lernt** (llama.cpp-Server mit demselben oder ähnlichem Modell): Fehler und Stil können verstärkt werden (Shumailov et al. 2023, *model collapse*). Gegenmassnahmen: regelbasierte Filter, feste Vorlagen, echte RAG-Texte.
2. **Ton von Gesundheitsantworten:** Der Validator prüft Zahlen und Struktur, nicht Wertungen. Es kommen gelegentlich zu grosszügige Einschätzungen vor (z. B. "stabil" bei Ruhepuls 80).
3. **Vorlagen dominieren Speicher-Tools in der Anzahl:** 730 Zeilen sind sprachlich weniger vielfältig. Mehr LLM-Episoden (`--tool-every`/`--tool-count`) gleichen das aus.
4. **RAG-Zeilen sind selten** (23). Wer starke Zitatfähigkeit will, kann `--rag-every` senken oder `--rag-count` erhöhen.
5. **Spracherkennung ist heuristisch** (Stoppwortlisten). Kurze Texte werden nicht geprüft.
6. **Tool-Format ist ein eigener Fenced-Block**, kein Qwen-natives `<tool_call>`-Format. Das ist so mit der App abgestimmt. Ein Wechsel auf das native Format könnte bei Qwen2.5 die Genauigkeit erhöhen (Qwen-Doku zu Function Calling).
7. **Mehrere Zeilen pro Gespräch:** Beim Train/Val-Split **nach Gespräch trennen** (ID-Präfix vor der letzten Zahl), sonst gelangt dasselbe Gespräch in beide Mengen.
8. **Die Begrüssung ist Englisch**, Rest der Gespräche DE/FR/IT. Das spiegelt die App, kann aber minimal Sprachwechsel auslösen. Die Eval-Fälle zeigen, ob das ein Problem ist.

---

## 10. Training und Evaluation

- Trainieren mit Unsloth, Qwen-Chat-Template, `train_on_responses_only` (`instruction_part="<|im_start|>user\n"`, `response_part="<|im_start|>assistant\n"`).
- Validierungsset abtrennen, aber **nach Gespräch** (siehe Risiko 7), nicht nach Zeile.
- LoRA/QLoRA sind für kleine Modelle üblich (Hu et al. 2021; Dettmers et al. 2023).
- Evaluation: `tests/tool_eval/cases.json` (39 Fälle, de/fr/it), ausgeführt auf dem Gerät mit dem Swift-Harness:

```bash
HARNESS_EVAL=tests/tool_eval/cases.json HARNESS_EVAL_OUT=out/eval_results.json tests/swift/LlamaEngineHarness/run.sh
```

Baseline des untrainierten Modells: **32/39**. Bekannte Fehler: vage Plananfragen lösen das Gesundheits-Tool aus; "Speichere meinen Plan" ohne Plan führt zu einem erfundenen Speicheraufruf. Genau diese Fälle decken die Quellen 3.2 und 3.4 ab.
- Konsistenz der Tool-Anweisungen prüfen: `node tests/tool_eval/check_instructions_match.mjs`.
- Unit-Tests: `node --test tests/*.test.mjs`.

---

## 11. Referenzen zum Gegenprüfen

Bitte die Angaben (insbesondere arXiv-Nummern und Aussagen) selbst auf der Originalseite verifizieren.

**Datenqualität und synthetische Daten**
- Zhou et al. (2023): *LIMA: Less Is More for Alignment*, arXiv:2305.11206.
- Wang et al. (2022): *Self-Instruct: Aligning Language Models with Self-Generated Instructions*, arXiv:2212.10560.
- Taori et al. (2023): *Stanford Alpaca* (GitHub `tatsu-lab/stanford_alpaca`).
- Gunasekar et al. (2023): *Textbooks Are All You Need*, arXiv:2306.11644.
- Liu et al. (2024): *Best Practices and Lessons Learned on Synthetic Data for Language Models*, arXiv:2404.07503.
- Lee et al. (2021): *Deduplicating Training Data Makes Language Models Better*, arXiv:2107.06499.
- Shumailov et al. (2023, später Nature 2024): *The Curse of Recursion / AI models collapse when trained on recursively generated data*, arXiv:2305.17493.

**Tool-/Function-Calling**
- Schick et al. (2023): *Toolformer*, arXiv:2302.04761.
- Patil et al. (2023): *Gorilla: Large Language Model Connected with Massive APIs*, arXiv:2305.15334.
- Qin et al. (2023): *ToolLLM*, arXiv:2307.16789.
- Berkeley Function-Calling Leaderboard (BFCL), Gorilla-Projekt, Kategorie *irrelevance detection*.
- Qwen-Dokumentation zu Function Calling (Qwen2.5, Hermes-Stil `<tool_call>`).

**RAG**
- Lewis et al. (2020): *Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks*, arXiv:2005.11401.
- Zhang et al. (2024): *RAFT: Adapting Language Model to Domain Specific RAG*, arXiv:2403.10131.

**Sicherheit**
- Bianchi et al. (2023): *Safety-Tuned LLaMAs*, arXiv:2309.07875.

**Training**
- Hu et al. (2021): *LoRA*, arXiv:2106.09685.
- Dettmers et al. (2023): *QLoRA*, arXiv:2305.14314.
- Shi et al. (2024): *Instruction Tuning With Loss Over Instructions*, arXiv:2405.14394.
- Hugging Face Doku: *Chat templates*; TRL `SFTTrainer`; Unsloth `train_on_responses_only`.

---

## 12. Fehlersuche (Kurzreferenz)

`flagged.jsonl` ist **JSON Lines** (eine Zeile = ein Objekt), nicht ein Array:

```bash
# Fehlergründe zählen
jq -r '.issues[]? // .reason' out/work/flagged.jsonl | sort | uniq -c | sort -rn | head

# Anzahl validierter Generator-Beispiele
wc -l out/work/generator_validated.jsonl

# Gründe fürs Entfernen in der Endmischung
jq -r '"\(.source):\(.reason)"' out/work/removed_rows.jsonl | sort | uniq -c | sort -rn

# Tool-Verteilung der Endmischung
jq '.tool_calls_by_name_and_language' out/work/report.json

# Einzelner Generatorlauf zum Testen
node generate.mjs --guardrail G6 --lang de --count 1

# Tool-Episoden testen (Ausgabe nach /tmp), Ablehnungsstatistik lesen
node scripts/generate_tool_llm.mjs --count 2 --out /tmp/x.jsonl
```

**Häufige Fehlerbilder aus dem Generator:** Das Modell ignoriert Tool-Ergebnisse (`tool_result_unused`), Speichern wird mit Sicherheitstext beantwortet (`plan_save_response_mismatch`), Speichern wird fälschlich zuerst als Gesundheitsabfrage geroutet (`mixed_plan_save_and_health_check`), sachliche Fehler (z. B. Kreatin gleich Steroid). Korrekturen liegen in `prompts/*.md`, `generate.mjs` und `src/validation/rules/`. Mit `repair_prompts.mjs` lassen sich Prompt-Anpassungen aus den Fehlern ableiten und nur nach bestandenen Tests übernehmen.
