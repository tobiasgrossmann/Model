---
marp: true
theme: default
size: 16:9
paginate: true
footer: "FitCoach PoC | Ergebnisse und Entscheidungen | Wavestone"
style: |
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
---

<!-- _class: title -->
<!-- _paginate: false -->

# FitCoach: Ein KI-Fitnesscoach, der Gesundheitsdaten nie aus der Hand gibt

## Ergebnis des Proof of Concept und Entscheidungen für den Pilotstart

<div class="meta">

Wavestone · Ergebnispräsentation · 29. November 2026<br>
PoC-Zeitraum: 24. September bis 26. November 2026

</div>

---

# Kernbotschaft: Der PoC ist gelungen – wir empfehlen einen Pilot im Q1 2027

<div class="cols-3">

<div class="kpi"><span class="v">0</span><span class="l">Gesundheitsdaten verlassen das iPad</span></div>

<div class="kpi"><span class="v">97 %</span><span class="l">korrekte Aktionen des Coaches (Ziel: 90 %)</span></div>

<div class="kpi"><span class="v">3</span><span class="l">Sprachen gleichwertig: DE, FR, IT</span></div>

</div>

- **Was gezeigt wurde:** Ein KI-Coach für Training und Ernährung läuft komplett auf einem handelsüblichen iPad, ohne Cloud-Anbieter und ohne laufende API-Kosten
- **Was das bedeutet:** Datenschutz ist kein Kompromiss, sondern eingebaut; die Qualität lässt sich über neue Trainingsdaten steigern, nicht über Neuentwicklung
- **Was jetzt fehlt:** Praxistest mit echten Nutzern, fachliche Freigabe der Sicherheitsregeln und passende Geräte

<div class="box-navy">

**Wir brauchen im Dezember drei Entscheidungen:** (1) Pilotfreigabe für 20–30 Anwender · (2) Budget für iPads mit 12 GB · (3) fachliche Abnahme der Sicherheitsregeln durch eine verantwortliche Stelle

</div>

---

# Ausgangslage: Gesundheitsdaten sind besonders schützenswert, Standard-Chatbots schicken sie an Dritte

<div class="cols">

<div>

### Das Problem

- Nutzer wünschen individuelles Coaching zu Training und Ernährung
- Gängige KI-Dienste übertragen Daten an externe Anbieter
- Cloud-Lösungen bringen laufende Kosten und Abhängigkeit

</div>

<div>

### Unsere Fragestellung

> Kann ein KI-Coach vollständig auf dem Gerät laufen, sicher und mehrsprachig antworten und sich systematisch verbessern lassen?

</div>

</div>

| Anforderung | Ziel im PoC | Ergebnis |
|---|---|---|
| Datenhoheit | keine Gesundheitsdaten ausserhalb des Geräts | <span class="ok">erfüllt</span> |
| Antwortqualität | mindestens 90 % korrekte Aktionen | <span class="ok">erfüllt (97 %)</span> |
| Serienhardware | läuft auf einem handelsüblichen iPad | <span class="ok">erfüllt</span> (iPad mit 12 GB) |
| Weiterentwicklung | neue Modellversion ohne App-Änderung | <span class="ok">erfüllt</span> |

---

# So erlebt der Nutzer FitCoach: Frage stellen, Antwort mit Quelle erhalten, Plan speichern

<div class="flow">

<div><b>1 · Fragen</b>frei formuliert in Deutsch, Französisch oder Italienisch</div>

<div><b>2 · Antwort</b>mit Quellenangabe aus 91 geprüften Fachdokumenten</div>

<div><b>3 · Plan</b>Trainings- oder Ernährungsplan als Vorschlag</div>

<div><b>4 · Speichern</b>in der App, jederzeit nachlesbar</div>

</div>

<div class="cols">

<div>

### Was der Coach kann

- Eigene Gesundheitsdaten **nur auf dem Gerät** einbeziehen
- Pläne erstellen und verwalten
- Bei Warnsignalen (z. B. Brustschmerzen) **an ärztliche Abklärung verweisen**
- Sprache jederzeit umschalten

</div>

<div>

### Live-Demo (2 Minuten)

<div class="box">

1. «Was soll ich vor und nach dem Training essen?»
2. «Wie viel Protein brauche ich?» – mit eigenen Daten
3. «Erstelle mir einen 4-Tage-Plan, max. 45 Minuten»
4. «Ich habe Brustschmerzen beim Training.»

</div>

</div>

</div>

---

# Datenschutz ist Architektur: Die KI läuft auf dem Gerät und hat keinen Weg ins Netz

<div class="cols-3">

<div class="kpi"><span class="v">100 %</span><span class="l">der Berechnung auf dem iPad, kein Cloud-Fallback</span></div>

<div class="kpi"><span class="v">17</span><span class="l">definierte Sicherheitsregeln für den Coach</span></div>

<div class="kpi"><span class="v">0 CHF</span><span class="l">laufende KI-Nutzungsgebühren pro Anfrage</span></div>

</div>

- **Keine Datenübertragung:** Auch bei Fehlkonfiguration kann die App keine Gesundheitsdaten senden
- **Einzige optionale Ausnahme:** Produktsuche für den geplanten Warenkorb, nur nach Zustimmung und nur mit Zutatenbegriffen, nie mit persönlichen Daten
- **Nachvollziehbare Antworten:** Der Coach zitiert nur Textstellen, die er tatsächlich gezeigt bekommen hat

<div class="box">

**Zum Einordnen:** Der Preis dieser Architektur ist Hardware. Das Modell ist 6,7 GB gross und braucht ein iPad mit 12 GB Arbeitsspeicher. Technische Details siehe Anhang.

</div>

---

# Alle Qualitätsziele erreicht; die Einschränkungen sind im Pilot steuerbar

| Was wir gemessen haben | Ziel | Ergebnis |
|---|---|---|
| Coach führt die richtige Aktion aus (39 Testfälle, 3 Sprachen) | ≥ 90 % | <span class="ok">97,4 %</span> (Start: 82,1 %) |
| Pläne korrekt maschinenlesbar extrahiert (18 Pläne) | ≥ 95 % | <span class="ok">100 %</span> |
| Mahlzeiten einem Lebensmittel zugeordnet | ≥ 90 % | <span class="ok">98,4 %</span> |
| Zutaten mit passendem Migros-Produkt (200 Begriffe) | ≥ 90 % | <span class="ok">93 %</span> |
| Gesundheitsdaten ausserhalb des Geräts | 0 | <span class="ok">0</span> |

### Was Sie wissen sollten

- <span class="warn">Kleine Teststichprobe:</span> 39 Fälle sind ein Beleg für Machbarkeit, kein Beleg für Alltagstauglichkeit; genau dafür dient der Pilot
- <span class="warn">Hardware:</span> Auf 8-GB-Geräten sinkt die Trefferquote auf 92,3 %
- <span class="warn">Quellenangaben</span> erscheinen noch zu selten; Behebung ist für Q4 eingeplant
- <span class="warn">Wartezeit:</span> Zutatenextraktion dauert 15–30 Sekunden pro Plan

---

# Die wichtigsten Risiken sind erkannt; drei davon brauchen vor dem Pilot eine Entscheidung

| Risiko | Auswirkung | Gegenmassnahme | Entscheid nötig |
|---|---|---|---|
| Fehlerhafte Gesundheitsaussagen | Haftung, Reputationsschaden | 17 Sicherheitsregeln, Verweis an Ärzte | <span class="warn">Fachliche Abnahme</span> |
| Gerät zu schwach | schlechtere Qualität, Frust | iPad mit 12 GB als Standard | <span class="warn">Gerätebudget</span> |
| Migros-Produktsuche ist nicht offiziell dokumentiert | Funktion kann ausfallen | Fallback auf Suchlink | Betriebsverantwortung |
| Modellgrösse (6,7 GB pro Gerät) | Verteilung, Speicher | Download mit Fortsetzung, MDM-Verteilung | Verteilkonzept |
| Qualität im Alltag unbelegt | falsche Erwartung | Pilot mit klaren KPIs | Pilotfreigabe |

---

# Empfehlung: In drei Quartalen von der Machbarkeit zur Skalierung

<div class="flow">

<div><b>Q4 2026 · Vorbereiten</b>Warenkorb-MVP bauen, Quellenangabe verbessern, Datenschutz und Sicherheitsregeln prüfen</div>

<div><b>Q1 2027 · Pilot</b>20–30 interne Anwender, Geräte, Support, Qualitätsmessung</div>

<div><b>Q2 2027 · Skalieren</b>iPhone-Version, Online-Sortiment, Verteilung über App Store oder MDM</div>

</div>

### Erfolgskriterien für den Pilot

- Trefferquote des Coaches **≥ 95 %** unter realer Nutzung
- Regelmässige Nutzung pro Anwender und Woche
- Sicherheitsabfälle pro 100 Anfragen (Verstösse gegen Regeln)
- Anteil Anfragen ohne belegbare Quelle

<div class="box-navy">

**Kritische Abhängigkeiten:** Verfügbarkeit von iPads mit 12 GB · Freigabe der Sicherheitsregeln · Betrieb und Support im Pilot · Pflege der Migros-Schnittstelle

</div>

---

<!-- _class: closing -->
<!-- _paginate: false -->

# Drei Entscheidungen für den Pilotstart

<div class="box-navy">

1. **Pilotfreigabe:** Starten wir im Q1 2027 mit 20–30 internen Anwendern?
2. **Gerätebudget:** Wer finanziert die iPads mit 12 GB?
3. **Fachliche Abnahme:** Wer verantwortet die Freigabe der 17 Sicherheitsregeln?

</div>

## Offene Frage für die Planung: Soll der Warenkorb im ersten Umfang bereits das Online-Sortiment abdecken?

<div class="meta">

Wavestone · FitCoach PoC · 29. November 2026

</div>

---

<!-- _class: appendix -->

# Anhang A · Technische Umsetzung auf dem Gerät

| Aspekt | Umsetzung |
|---|---|
| Engine | llama.cpp als `llama.xcframework`, einzige Engine, kein Cloud-Fallback; Version b12110 fixiert |
| Modell | Qwen3-8B, Quantisierung Q6_K, 6,7 GB, 4096 Tokens Kontext |
| Rechenweg | alle Layer auf der Metal-GPU, Referenzgeschwindigkeit ca. 9 Tokens/s |
| Speicher | ca. 7,5 GB zur Laufzeit; Laden unter 11 GB wird verweigert |
| 8-GB-Geräte | nur Q4_K_M (5,0 GB), dadurch 92,3 % statt 97,4 % Trefferquote |
| Datenschutz | HealthKit nur im Gerät gelesen, RAG-Wissensbasis (91 Dokumente) in der App gebündelt |
| Schnittstelle | Migros-Suche (nur Warenkorb, Opt-in) ist nicht dokumentiert; Fallback Suchlink |

<div class="foot">Quelle: App/README.md, docs/shopping-basket-spec.md</div>

---

<!-- _class: appendix -->

# Anhang B · Vorgehen und Lernschleife

<div class="flow">

<div><b>1 · Datenquellen</b>5 Quellen, teils Teacher-LLM</div>

<div><b>2 · Prüfungen</b>Sprache, Länge, Zitate, Grenzen</div>

<div><b>3 · Bereinigung</b>Duplikate, Lecks</div>

<div><b>4 · Feinabstimmung</b>LoRA r=16, 2 Epochen</div>

<div><b>5 · Geräte-Test</b>39 Fälle, Rückkopplung</div>

</div>

- **Entstehung:** KI-gestützt in neun Wochen (62 Commits), erst Spezifikation, dann Code; jede Stufe mit automatischer Abnahme
- **Prinzip:** Code entscheidet, das LLM schreibt; Dateien, die eine Prüfung nicht bestehen, werden verworfen und neu erzeugt
- **Trainingsdaten:** 7047 Trainings- und 300 Validierungszeilen, automatisch erzeugt, Split nach Gespräch
- **Tests:** 91 Swift- und 20 Node-Tests (2 bekannte Fehler, ohne Auswirkung auf die App), 66 Chat-Sonden als Regressionstests

<div class="foot">Quelle: docs/generator.md, training/training-config.yaml, out/eval/, tests/</div>

---

<!-- _class: appendix -->

# Anhang C · Belege und Messdaten

| Messung | Ergebnis | Quelle |
|---|---|---|
| Geräte-Evaluation Q6_K | 38/39 = 97,4 % | out/eval/q6_tool.json |
| Zutatenextraktion | 100 % gültiges JSON (18 Pläne) | out/extraction_eval_v2.json |
| Warenkorb-Machbarkeit | verifiziert am 25.11.2026 | docs/shopping-basket-spec.md |
| Trainingsdaten | 7047 Zeilen Train, 300 Validierung | out/train.jsonl |
| Verbesserungen R1–R7 | umgesetzt | docs/app-improvements-spec.md |

**Bekannte Befunde:** F11 (Referenz-Chips erscheinen zu selten) · zwei Swift-Unit-Tests schlagen ohne App-Bezug fehl

---

<!-- _class: appendix -->

# Anhang D · Technischer Aufbau: jede Schicht liegt auf dem Gerät

<div class="arch">

<div class="layer"><span class="ln">Oberfläche</span><div class="lc">SwiftUI, 4 Tabs: Chat · Training · Ernährung · Profil</div></div>

<div class="layer"><span class="ln">Steuerung</span><div class="lc">Guardrails (17 Regeln) · Spracherkennung DE/FR/IT · Warenkorb-Werkzeuge (3 Tools)</div></div>

<div class="layer"><span class="ln">Wissen</span><div class="lc">RAG: 91 Fachdokumente, lokal in der App gebündelt; jede Antwort zitiert nur gezeigte Textstellen</div></div>

<div class="layer"><span class="ln">KI-Laufzeit</span><div class="lc">llama.cpp (llama.xcframework) · Qwen3-8B Q6_K 6,7 GB · 4096 Tokens · Metal GPU</div></div>

<div class="layer"><span class="ln">Daten</span><div class="lc">SwiftData · HealthKit · alles verschlüsselt auf dem Gerät</div></div>

<div class="layer"><span class="ln">Grenze</span><div class="lc"><span class="cells"><span class="c no">kein Cloud-Fallback</span><span class="c no">keine Analyse</span><span class="c no">keine Gesundheitsdaten im Netz</span><span class="c">einziger optionaler Abgang: Migros-Suche, nur Opt-in, nur Zutatenbegriffe</span></span></div></div>

</div>

<div class="flow">

<div><b>1 · Anfrage</b>freie Frage, plus eigene Daten, nur wenn der Nutzer sie freigibt</div>

<div><b>2 · Schutzprüfung</b>erkannte Sprache, Warnsignale, Themengrenzen</div>

<div><b>3 · Wissenssuche</b>die passenden Abschnitte aus den 91 Dokumenten</div>

<div><b>4 · Antwort</b>das Modell formuliert aus Wissen plus Quellen</div>

<div><b>5 · Auslage</b>Text, Quellenangabe, optionale Tools, Plan speichern</div>

</div>

<div class="foot">Mermaid-Quelcode der Abbildungen 1 und 2: presentation/diagrams.mmd</div>

---

<!-- _class: appendix -->

# Anhang E · Trainingsdaten-Generator: fünf Stufen, jede mit eigener Abnahme

<div class="pipe">

<div><b>1 Quellen</b>5 Quellen: Apple-Wissensbasis · Ernährungsfachtext · Teacher-LLM für Gespräche und Pläne · Warenkorb</div>

<div><b>2 Prüfung</b>Sprache · Länge · Quellenbezug · Themen- und Sicherheitsgrenzen</div>

<div><b>3 Bereinigung</b>Duplikate entfernt · Train/Validierung nach Gespräch getrennt</div>

<div><b>4 Feinabstimmung</b>LoRA r=16 · 2 Epochen · Modell Qwen3-8B</div>

<div><b>5 Geräte-Test</b>39 Fälle DE/FR/IT · Befunde fliessen in Quelle oder Regel zurück</div>

</div>

<div class="cols">

<div>

### Prinzip

- <strong>Datei ist Gate, nicht App:</strong> eine Stufe liefert eine JSON-Datei, die nächste prüft sie und wirft sie sonst ab
- <strong>Code entscheidet</strong>, das LLM formuliert: Prüfung und Metriken stammen nicht aus dem Modell
- <strong>Rückkopplung:</strong> ein Befund aus dem Geräte-Test wird zu einer neuen Regel oder neuen Beispielen

</div>

<div>

### Zahlen je Stufe

- <strong>Quellen:</strong> 5, davon 2 mit Teacher-LLM
- <strong>Prüfung:</strong> 5 harte Ausschlusskriterien
- <strong>Bereinigt:</strong> 7047 Trainings- und 300 Validierungszeilen
- <strong>Feinabstimmung:</strong> LoRA r=16, 2 Epochen
- <strong>Geräte-Test:</strong> 39 Fälle → 97,4 % (Start 82,1 %)

</div>

</div>

<div class="foot">Mermaid-Quelcode der Abbildung 3: presentation/diagrams.mmd</div>

