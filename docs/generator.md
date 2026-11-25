# Trainingsdaten-Generator (FitCoach)

`node generate.mjs` (ohne Optionen) erzeugt `out/train.jsonl` und `out/val.jsonl` für `training/train.py`. Jede Zeile ist `{"messages":[...]}` im Format, das die App zur Laufzeit sendet. Konfiguration: [specs/generator.json](../specs/generator.json). Tests: `node --test tests/*.test.mjs`.

## Ablauf

```mermaid
flowchart LR
    T[tool_templates<br/>Code] --> C
    D[data_gaps<br/>Code] --> C
    G[guardrails<br/>Teacher-LLM] --> C
    R[rag_answers<br/>Teacher-LLM] --> C
    L[llm_tools<br/>Teacher-LLM] --> C
    C[clean] --> S[split] --> O[out/train.jsonl<br/>out/val.jsonl]
```

Code: `src/pipeline.mjs` ruft die fünf Quellen in `src/sources/` nacheinander auf, danach `src/clean.mjs` und `src/split.mjs`.

## Prinzipien

- **Code entscheidet, das LLM schreibt.** Tool-Aufrufe, Tool-Ergebnisse (Personas, BMI), Pläne-als-Text, IDs und Zufall kommen aus Code. Das Teacher-Modell schreibt nur Nutzernachrichten, Coach-Antworten und Planinhalte.
- **Nichts wird repariert.** Ein Text, der die Prüfungen nicht besteht, wird verworfen und neu erzeugt (`attempts` je Quelle). Nach den letzten Versuchen fehlt die Aufgabe; der Lauf meldet die Gründe.
- **Alles in Dateien.** Prompts in `prompts/`, Texte und Regeln in `specs/`; die Zahlen (Anzahl, Seeds, Grenzen) in `specs/generator.json`. Platzhalter `{name}` werden strikt gefüllt: ein fehlender Wert bricht ab.
- **Format der App.** `src/app_format.mjs` bildet die Nachrichten der App nach: Tool-Protokoll als erste System-Nachricht, Coach-Prompt plus RAG-Snippets als zweite, Begrüssung, Verlauf, Zielnachricht. Jede Assistenten-Nachricht eines Gesprächs ergibt eine Zeile (ID `<Gespräch>_<Index>`).
- **RAG wie in der App.** `src/rag.mjs` ist ein Port von `RAGService.swift` (Stoppwörter, Chunks 900/120, Schwellen, 3 Treffer). `tests/rag.test.mjs` vergleicht die Stoppwörter mit dem Swift-Quelltext.
- **Zufall ist reproduzierbar.** Jede Aufgabe hat einen eigenen Seed; das Ergebnis hängt nicht von der Reihenfolge der LLM-Antworten ab.

## Quellen

| Quelle | Inhalt |
|---|---|
| `tool_templates` | Vorlagen für Gesundheitsdaten-Aufruf, Plan speichern, Rückfrage bei unklarer Bitte, Retry-Variante (`specs/templates/tool_scenarios.json`) |
| `data_gaps` | Daten nicht verfügbar oder lückenhaft, Grenzen nach Tool-Daten, Fragen ohne Tool, Prompts in anderer Sprache (`specs/templates/data_gaps.json`) |
| `guardrails` | Guardrails G1-G17 mit Situation, verbindlicher Regel, Szenarien und Beispielen je Sprache (`specs/guardrails.json`); G1, G7, G10, G17 teils mit Gesundheitsdaten-Aufruf |
| `rag_answers` | Ein Absatz aus `rag/*.md` wird zur Nutzerfrage; die Antwort stützt sich auf die gefundenen Snippets und zitiert `[datei.md]` |
| `llm_tools` | `plan_save` (Plan wird gezeigt, dann gespeichert), `health` (Frage braucht persönliche Daten), `save_without_plan` (Speichern ohne Plan: Rückfrage statt Aufruf) |

## Prüfungen der LLM-Texte (`src/checks.mjs`, `specs/validation.json`)

Länge, Sprache (Funktionswörter; bei Gleichstand keine Aussage), keine Code-Blöcke oder URLs, Zitate nur auf gesehene Snippets, keine Angebots-Frage am Ende, kein "gespeichert", keine Zahlen ausserhalb von Gespräch, Tool-Ergebnis und Snippets (Notrufnummern erlaubt), bei Gesundheitsdaten mindestens ein echter Wert und keine Rückfrage nach Daten, bei Schwangerschaft weder Gewicht noch BMI. Pläne (`src/plan_check.mjs`): genau die verlangte Zahl verschiedener Wochentage, alle Felder, Feldlängen, Dauer, keine Kalorien, Einschränkung (z. B. vegan) eingehalten.

## Bereinigen (`src/clean.mjs`)

Verworfen werden Zeilen mit: falscher Struktur (Präfix, Tool-Block, Planfelder), Speicher-Aufruf ohne gezeigten Plan, Antwort in falscher Sprache, BMI-Angabe, die vom Tool-Ergebnis abweicht, exakt gleichem Inhalt, zu oft identischer Antwort (Grenze je Quelle) und Nutzernachrichten, die in den Evaluationsfällen stehen (`tests/tool_eval/`, `tests/chat_probes/`). Die Gründe werden am Ende des Laufs mit Anzahl ausgegeben.

## Aufteilen (`src/split.mjs`)

Nach Gespräch und Sprache, nicht nach Zeile: Zeilen desselben Gesprächs landen nie in verschiedenen Dateien. Anteil `val_fraction`, mindestens ein Gespräch je Sprache, fester Seed.

## Evaluation

Tool-Evaluation auf dem Gerät: `tests/tool_eval/` (siehe [README](../README.md)). `node tests/tool_eval/check_instructions_match.mjs` prüft, dass das Tool-Protokoll in `src/app_format.mjs` mit `GGUFToolProtocol.swift` übereinstimmt.
