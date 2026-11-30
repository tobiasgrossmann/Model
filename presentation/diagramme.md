---
marp: true
theme: default
size: 16:9
paginate: true
footer: "FitCoach PoC | Diagramme | Wavestone"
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
  pre { background: #F6F4FC; border: 1px solid #DDD8F0; padding: 12px 14px; margin: 0 0 12px; font-size: 13px; line-height: 1.45; }
  pre code { background: transparent; color: #2A2A33; padding: 0; font-size: 13px; line-height: 1.45; }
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
  .seq { border: 1px solid #DDD8F0; margin-bottom: 12px; }
  .seq .hd, .seq .row { display: grid; grid-template-columns: 152px 26px 152px 1fr; gap: 10px; align-items: center; padding: 6px 10px; border-top: 1px solid #E6E2F2; }
  .seq .hd { border-top: none; background: #EFEAFB; color: #451DC7; font-size: 14px; font-weight: 700; }
  .seq .row { font-size: 16px; line-height: 1.3; }
  .seq .row:nth-child(odd) { background: #F6F4FC; }
  .seq .f, .seq .g { font-weight: 600; }
  .seq .ret .f, .seq .ret .g { color: #5A5A66; }
  .seq .a { text-align: center; color: #451DC7; font-size: 18px; }
  section::after { font-size: 12px; color: #6B6B78; }
  section.title {
    background: linear-gradient(135deg, #201045 0%, #33129C 42%, #451DC7 78%, #7A55E8 100%);
    color: #FFFFFF; justify-content: center; padding: 72px;
  }
  section.title h1 { background: transparent; border-left: none; color: #FFFFFF; font-size: 46px; font-weight: 700; line-height: 1.15; padding: 0; margin: 0 0 16px; }
  section.title h2 { color: #C9BBF5; font-size: 23px; font-weight: 400; letter-spacing: 0; text-transform: none; margin: 0 0 26px; }
  section.title .meta { font-size: 17px; color: #E4DDFA; }
  section.appendix h1 { background: #201045; }
---

<!-- _class: title -->
<!-- _paginate: false -->

# FitCoach: Die drei Diagramme zum PoC

## Aufbau, Ablauf einer Anfrage und Entstehung der Trainingsdaten

<div class="meta">

Ergänzung zum Deck «FitCoach» (fitcoach-poc.md) · Wavestone · 30. November 2026<br>
Mermaid-Quellcode: presentation/diagrams.mmd · Abbildungen 1 bis 3

</div>

---

# Abbildung 1: Alles auf dem Gerät; nur der Warenkorb darf ins Netz

<div class="arch">

<div class="layer"><span class="ln">Oberfläche</span><div class="lc"><span class="cells"><span class="c"><b>SwiftUI</b>4 Tabs: Chat · Training · Ernährung · Profil</span></span></div></div>

<div class="layer"><span class="ln">Dialog</span><div class="lc"><span class="cells"><span class="c"><b>ChatStore</b>Gesprächsstatus, letzte 12 Nachrichten</span><span class="c"><b>ConversationEngine</b>System-Prompt, ChatML-Aufbau</span></span></div></div>

<div class="layer"><span class="ln">Sicherheit</span><div class="lc"><span class="cells"><span class="c"><b>Sicherheitsregeln</b>17 Regeln: Freigabe, Umbau oder Ausstieg</span></span></div></div>

<div class="layer"><span class="ln">Wissen</span><div class="lc"><span class="cells"><span class="c"><b>RAG-Wissensbasis</b>91 Fachdokumente, lokal eingebettet, Zitierpflicht</span></span></div></div>

<div class="layer"><span class="ln">Werkzeuge</span><div class="lc"><span class="cells"><span class="c"><b>ToolRegistry</b>eigene Gesundheitsdaten · Ernährungsplan speichern · Trainingsplan speichern</span></span></div></div>

<div class="layer"><span class="ln">KI-Laufzeit</span><div class="lc"><span class="cells"><span class="c"><b>llama.cpp</b>als llama.xcframework, Version b12110</span><span class="c"><b>Qwen3-8B Q6_K</b>6,7 GB, 4096 Tokens</span><span class="c"><b>Metal</b>alle Rechenlayer auf der Grafikeinheit</span></span></div></div>

<div class="layer"><span class="ln">Daten</span><div class="lc"><span class="cells"><span class="c"><b>SwiftData</b>Profile, Pläne, Protokolle</span><span class="c"><b>HealthKit</b>Schlaf, Puls, Aktivität</span></span></div></div>

<div class="layer"><span class="ln">Grenze</span><div class="lc"><span class="cells"><span class="c no">kein Cloud-Fallback</span><span class="c no">keine Analyse</span><span class="c no">keine Gesundheitsdaten im Netz</span><span class="c">einziger optionaler Abgang: Migros-Suche, nur Opt-in, nur Zutatenbegriffe</span></span></div></div>

</div>

<div class="foot">Mermaid-Quellcode: presentation/diagrams.mmd · Abbildung 1 (flowchart TB)</div>

---

# Abbildung 2: Alles läuft im Gerät; ein Werkzeug kostet einen zweiten Umlauf

<div class="seq">

<div class="hd"><span>von</span><span></span><span>nach</span><span>Schritt</span></div>

<div class="row"><span class="f">Nutzer</span><span class="a">→</span><span class="g">App</span><span class="t">Frage in Deutsch, Französisch oder Italienisch</span></div>

<div class="row"><span class="f">App</span><span class="a">→</span><span class="g">Sicherheitsregeln</span><span class="t">Eingabe prüfen: Sprache, Warnsignale, Thema</span></div>

<div class="row ret"><span class="f">Sicherheitsregeln</span><span class="a">←</span><span class="g">App</span><span class="t">Freigabe, Umbau der Bitte oder Ausstieg mit Arztverweis</span></div>

<div class="row"><span class="f">App</span><span class="a">→</span><span class="g">RAG</span><span class="t">passende Textstellen aus 91 Dokumenten suchen</span></div>

<div class="row ret"><span class="f">RAG</span><span class="a">←</span><span class="g">App</span><span class="t">Textstellen mit Belegnummer</span></div>

<div class="row"><span class="f">App</span><span class="a">→</span><span class="g">llama.cpp</span><span class="t">Prompt aus Wissen, Gesprächsverlauf und eigenen Daten</span></div>

<div class="row ret"><span class="f">llama.cpp</span><span class="a">←</span><span class="g">App</span><span class="t">Antwort oder Wunsch nach einem Werkzeug</span></div>

<div class="row"><span class="f">App</span><span class="a">→</span><span class="g">Werkzeuge</span><span class="t">Ausführung auf dem Gerät, nur bei Werkzeugwunsch</span></div>

<div class="row ret"><span class="f">Werkzeuge</span><span class="a">←</span><span class="g">App</span><span class="t">Ergebnis, etwa Gesundheitswerte oder ein gespeicherter Plan</span></div>

<div class="row"><span class="f">App</span><span class="a">→</span><span class="g">llama.cpp</span><span class="t">zweiter Umlauf: Antwort mit dem Ergebnis formulieren</span></div>

<div class="row ret"><span class="f">llama.cpp</span><span class="a">←</span><span class="g">App</span><span class="t">fertige Antwort</span></div>

<div class="row"><span class="f">App</span><span class="a">→</span><span class="g">Nutzer</span><span class="t">Text mit Quellenangabe, optional Plan zum Speichern</span></div>

</div>

<div class="box">

**Kein Schritt verlässt das Gerät.** Netzkontakt nur beim Warenkorb: Zutaten, nie Personendaten.

</div>

---

# Abbildung 3: Fünf Stufen, jede mit eigener Abnahme; der Test speist zurück

<div class="pipe">

<div><b>1 · Quellen</b>5 Quellen: Apple-Wissensbasis · Ernährungsfachtext · Teacher-LLM für Gesprächsverläufe und Pläne · Warenkorb</div>

<div><b>2 · Prüfung</b>Sprache · Länge · Quellenbezug · Themen- und Sicherheitsgrenzen</div>

<div><b>3 · Bereinigung</b>Duplikate entfernt · Train und Validierung nach Gespräch getrennt</div>

<div><b>4 · Feinabstimmung</b>LoRA r=16 · 2 Epochen · Basismodell Qwen3-8B</div>

<div><b>5 · Geräte-Test</b>39 Fälle in drei Sprachen · Befunde fliessen in Quelle oder Regel zurück</div>

</div>

<div class="cols">

<div>

### Regeln des Generators

- **Datei ist Gate:** jede Stufe liefert eine JSON-Datei; die nächste prüft sie und verwirft sie sonst
- **Code entscheidet, das LLM schreibt:** Prüfung und Metriken stammen nicht aus dem Modell
- **Nie reparieren:** abgelehnte Sätze werden verworfen und mit neuem Seed erzeugt

</div>

<div>

### Ergebnis je Stufe

- <strong>Quellen:</strong> 5, davon 2 mit Teacher-LLM
- <strong>Prüfung:</strong> 5 harte Ausschlusskriterien
- <strong>Bereinigt:</strong> 7047 Trainings- und 300 Validierungszeilen
- <strong>Feinabstimmung:</strong> LoRA r=16, 2 Epochen, Loss nur auf der Assistenzantwort
- <strong>Geräte-Test:</strong> 39 Fälle → 97,4 % korrekte Aktionen (Ausgangswert 82,1 %)

</div>

</div>

<div class="foot">Mermaid-Quellcode: presentation/diagrams.mmd · Abbildung 3 (flowchart LR)</div>

---

<!-- _class: appendix -->

# Mermaid-Quellcode · Abbildung 1 (Bauplan)

```text
flowchart TB
  subgraph DEV["iPad · vollständig offline, kein Cloud-Fallback"]
    UI["SwiftUI-Oberfläche<br/>Chat · Training · Ernährung · Profil"]
    CS["ChatStore<br/>Dialogstatus, letzte 12 Nachrichten"]
    CE["ConversationEngine<br/>System-Prompt, ChatML-Aufbau"]
    GR["Guardrails<br/>17 Regeln: Freigabe, Umbau oder Ausstieg"]
    RAG["RAG-Wissensbasis<br/>91 Fachdokumente, lokal eingebettet"]
    TR["ToolRegistry<br/>drei Werkzeuge"]
    LLM["llama.cpp als llama.xcframework<br/>Qwen3-8B Q6_K, 6,7 GB, 4096 Tokens, Metal GPU"]
    DB[("SwiftData<br/>Profile, Trainingspläne, Protokolle")]
    HK[("HealthKit<br/>Schlaf, Puls, Aktivität")]
    UI --> CS --> CE --> GR --> LLM
    CE --> RAG
    GR --> TR
    LLM -->|"Werkzeug gerufen"| TR
    TR --> DB
    CE --> DB
    HK --> CS
  end
  MILL["Migros-Suche<br/>nicht offiziell dokumentiert"]
  TR -.->|"nur nach Zustimmung, nur Zutatenbegriffe, nie Personendaten"| MILL
```

<div class="foot">Wortgleich mit presentation/diagrams.mmd, Block 1. Als Text-Fence gesetzt, damit jeder Player den Quelltext zeigt und nicht versucht, ihn zu zeichnen.</div>

---

<!-- _class: appendix -->

# Mermaid-Quellcode · Abbildung 2 (Ablauf)

```text
sequenceDiagram
    participant N as Nutzer
    participant A as App
    participant G as Guardrails
    participant R as RAG mit 91 Dokumenten
    participant L as llama.cpp mit Qwen3-8B
    participant T as Werkzeuge
    N->>A: Frage in Deutsch, Französisch oder Italienisch
    A->>G: Eingabe prüfen
    G-->>A: erkannte Sprache, Warnsignale, Themenfreigabe
    A->>R: passende Textstellen suchen
    R-->>A: Textstellen mit Belegnummer
    A->>L: Prompt aus Wissen, Kontext und eigenen Daten
    L-->>A: Antwort oder Werkzeugaufruf
    alt Werkzeug gerufen
        A->>T: Ausführung auf dem Gerät
        T-->>A: Ergebnis
        A->>L: zweiter Umlauf mit Ergebnis
    end
    L-->>A: fertige Antwort
    A->>N: Text mit Quellenangabe, optional Plan zum Speichern
    Note over A,L: Kein Netzwerkzugriff. Der einzige mögliche Abgang ist die Warenkorb-Suche nach Zutaten.
```

<div class="foot">Wortgleich mit presentation/diagrams.mmd, Block 2.</div>

---

<!-- _class: appendix -->

# Mermaid-Quellcode · Abbildung 3 (Trainingsdaten-Generator)

```text
flowchart LR
  subgraph Q1["1 Quellen"]
    A1["Apple-Wissensbasis"]
    A2["Ernährungsfachtext"]
    A3["Teacher-LLM für Gesprächsverläufe und Pläne"]
  end
  Q1 --> P2["2 Prüfung<br/>Sprache · Länge · Quellenbezug · Themen- und Sicherheitsgrenzen"]
  P2 --> P3["3 Bereinigung<br/>Duplikate entfernt · Train und Validierung nach Gespräch getrennt"]
  P3 --> P4["4 Feinabstimmung<br/>LoRA r=16, 2 Epochen, Basismodell Qwen3-8B"]
  P4 --> P5["5 Geräte-Test<br/>39 Fälle in drei Sprachen"]
  P5 --> OUT["Modell Qwen3-8B Q6_K im App-Bundle<br/>97,4 Prozent korrekte Aktionen"]
  P2 -.->|"abgelehnte Sätze"| DROP["verworfen"]
  P5 -.->|"Befund wird neue Regel oder neues Beispiel"| A3
```

<div class="foot">Wortgleich mit presentation/diagrams.mmd, Block 3.</div>
