---
marp: true
theme: default
size: 16:9
paginate: true
footer: "© WAVESTONE"
style: |
  /* Wavestone-Template: Violett #451DC7, Tieflila #250F6B, Grün #04F06A, Hellgrau #F6F6F6, Text #111111 */
  section {
    font-family: "Aptos", "Helvetica Neue", Helvetica, Arial, "Segoe UI", system-ui, sans-serif;
    font-size: 22px; line-height: 1.4; color: #111111; background: #FFFFFF;
    padding: 82px 56px 52px; display: flex; flex-direction: column; justify-content: flex-start;
  }
  /* Toptitle über dem Titel */
  section::before {
    content: "FitCoach PoC | Ergebnisse und Entscheidungen";
    position: absolute; top: 20px; left: 56px; font-size: 13px; color: #250F6B;
  }
  h1 { font-size: 32px; font-weight: 600; line-height: 1.2; color: #451DC7; margin: 0 0 26px; position: absolute; top: 40px; left: 56px; right: 56px; }
  section.has2 h1 { }
  h2 { font-size: 18px; font-weight: 700; color: #111111; margin: 14px 0 8px; }
  h3 { font-size: 22px; font-weight: 700; color: #451DC7; margin: 0 0 12px; }
  p { margin: 0 0 10px; }
  ul, ol { margin: 0 0 10px; padding-left: 24px; }
  li { margin-bottom: 9px; }
  li::marker { color: #451DC7; }
  strong { color: #451DC7; }
  section table { display: table; border-collapse: collapse; width: 100%; font-size: 17px; margin: 4px 0 12px; }
  th { background: #451DC7; color: #FFFFFF; text-align: left; font-weight: 600; padding: 7px 12px; border: 1px solid #D9D3F0; }
  td { padding: 6px 12px; border: 1px solid #D9D3F0; background: #FFFFFF; vertical-align: top; }
  td:first-child { color: #451DC7; font-weight: 700; white-space: nowrap; }
  tr:nth-child(even) td { background: #F6F6F6; }
  code { background: #F6F6F6; color: #451DC7; padding: 1px 5px; border-radius: 3px; font-size: 16px; }
  .top { margin-top: 70px; width: 100%; }
  .cols { display: grid; grid-template-columns: 1fr 1fr; gap: 28px; margin-bottom: 10px; }
  .cols-3 { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 20px; margin-bottom: 16px; }
  /* Karten wie im Template: Verlauf Violett -> Tieflila */
  .card { background: linear-gradient(135deg, #451DC7 0%, #250F6B 100%); color: #FFFFFF; border-radius: 8px; padding: 16px 22px; }
  .card strong { color: #04F06A; }
  .card-light { background: #FFFFFF; border: 1px solid #D9D3F0; border-radius: 8px; padding: 20px 24px; margin-bottom: 16px; font-size: 24px; }
  .card-light strong { color: #451DC7; }
  .kpi { display: flex; flex-direction: column; justify-content: center; min-height: 74px; }
  .kpi .v { display: block; font-size: 38px; font-weight: 700; color: #04F06A; line-height: 1.05; }
  .kpi .l { display: block; font-size: 17px; color: #FFFFFF; margin-top: 4px; }
  .big { font-size: 28px; font-weight: 700; line-height: 1.3; }
  .demo { font-size: 24px; margin-bottom: 26px; }
  .demo b { color: #04F06A; margin-right: 10px; font-size: 24px; }
  .flow { display: flex; gap: 12px; align-items: stretch; margin: 4px 0 8px; }
  .flow div { flex: 1; background: linear-gradient(135deg, #451DC7 0%, #250F6B 100%); color: #FFFFFF; border-radius: 8px; padding: 10px 14px; font-size: 16px; line-height: 1.3; }
  .flow div b { display: block; color: #04F06A; font-size: 17px; margin-bottom: 3px; }
  /* Swimlane: Spalten = Beteiligte, Zeilen = Phasen, grün = Verbesserungsschleife */
  .sw { display: flex; flex-direction: column; gap: 6px; font-size: 15px; line-height: 1.25; }
  .sw .row { display: grid; grid-template-columns: 138px repeat(5, 1fr); gap: 8px; align-items: stretch; padding: 6px 8px; border-radius: 8px; background: #F6F6F6; border: 2px solid transparent; }
  .sw .row.head { background: none; padding-top: 0; padding-bottom: 0; }
  .sw .row.it { background: #E3FBEC; border: 2px dashed #04F06A; }
  .sw .h { background: #451DC7; color: #FFFFFF; font-weight: 700; text-align: center; padding: 7px 4px; border-radius: 6px; }
  .sw .p { font-weight: 700; color: #451DC7; display: flex; flex-direction: column; justify-content: center; gap: 4px; }
  .sw .s { background: #FFFFFF; border: 1px solid #D9D3F0; border-radius: 6px; padding: 6px 9px; display: flex; align-items: center; }
  .sw .s.g { border: 2px solid #04F06A; }
  .sw .n { display: inline-block; flex: none; min-width: 22px; height: 22px; line-height: 22px; margin-right: 8px; border-radius: 11px; text-align: center; font-weight: 700; font-size: 13px; background: #451DC7; color: #FFFFFF; }
  .sw .g .n { background: #04F06A; color: #250F6B; }
  .sw .badge { align-self: flex-start; background: #04F06A; color: #250F6B; font-weight: 700; font-size: 12px; border-radius: 10px; padding: 1px 9px; }
  .foot { font-size: 12px; color: #6B6B78; margin-top: auto; }
  section::after { font-size: 12px; color: #250F6B; }
  section > footer { font-size: 12px; color: #250F6B; left: auto; right: 80px; }
  /* Titelfolie: tiefes Violett mit Wavestone-Kurven */
  section.title {
    background:
      url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 1280 720' preserveAspectRatio='none'><path d='M0 372 C 300 760 800 700 1280 330' fill='none' stroke='%2304F06A' stroke-width='3'/><path d='M1280 205 C 1000 300 800 520 720 720' fill='none' stroke='%23FFFFFF' stroke-width='3'/></svg>") center/100% 100% no-repeat,
      radial-gradient(circle at 50% 50%, #4520C8 0%, #2E1590 60%, #250F6B 100%);
    color: #FFFFFF; justify-content: flex-start; padding: 56px 56px;
  }
  section.title::before, section.title::after, section.title footer { display: none; }
  section.title h1 { position: static; color: #FFFFFF; font-size: 44px; font-weight: 600; line-height: 1.15; max-width: 760px; margin: 0 0 18px; }
  section.title h2 { color: #FFFFFF; font-size: 24px; font-weight: 400; margin: 0 0 22px; }
  section.title .meta { font-size: 17px; color: #FFFFFF; }
  section.title .logo { position: absolute; left: 56px; bottom: 36px; font-size: 30px; font-weight: 400; letter-spacing: .18em; color: #FFFFFF; }
---

<!-- _class: title -->
<!-- _paginate: false -->

# FitCoach: Ein KI-Fitnesscoach, der Gesundheitsdaten nie aus der Hand gibt

## Ergebnis des Proof of Concept

<div class="meta">Wavestone · 29. November 2026</div>
<div class="logo">WAVESTONE</div>

---

# Der PoC ist gelungen

<div class="cols-3 top">

<div class="card kpi"><span class="v">0</span><span class="l">Gesundheitsdaten verlassen das iPad</span></div>
<div class="card kpi"><span class="v">97&nbsp;%</span><span class="l">korrekte Aktionen des Coaches (Ziel: 90&nbsp;%)</span></div>
<div class="card kpi"><span class="v">3</span><span class="l">Sprachen gleichwertig: DE, FR, IT</span></div>
<div class="card kpi"><span class="v">100&nbsp;%</span><span class="l">der Berechnung auf dem iPad</span></div>
<div class="card kpi"><span class="v">17</span><span class="l">definierte Sicherheitsregeln für den Coach</span></div>
<div class="card kpi"><span class="v">0&nbsp;CHF</span><span class="l">laufende KI-Nutzungsgebühren pro Anfrage</span></div>

</div>

<div class="cols" style="grid-template-columns: 2fr 1fr;">

<div>

- **Was gezeigt wurde:** Ein KI-Coach für Training und Ernährung läuft komplett auf einem handelsüblichen iPad, ohne Cloud-Anbieter und ohne laufende API-Kosten.
- **Was das bedeutet:** Datenschutz ist kein Kompromiss, sondern eingebaut; die Qualität lässt sich über neue Trainingsdaten steigern, nicht über Neuentwicklung.
- **Für KI wird heute kein Cloud Anbieter mehr benötigt.**

</div>

<div class="card" style="display:flex;align-items:center;font-size:24px;font-weight:700;margin-bottom:8px;">KI Kosten lassen sich massiv reduzieren.</div>

</div>

---

# Gesundheitsdaten sind besonders schützenswert, Standard-Chatbots schicken sie an Dritte

<div class="cols top">

<div>

### Das Problem

<div class="card-light">Nutzer wünschen individuelles Coaching zu Training und Ernährung</div>
<div class="card-light">Gängige KI-Dienste übertragen Daten an externe Anbieter</div>
<div class="card-light">Cloud-Lösungen bringen laufende Kosten und Abhängigkeit</div>

</div>

<div>

### Fragestellung

<div class="card big" style="padding:44px 34px; font-size:32px;">Kann ein KI-Coach vollständig auf dem Gerät laufen, sicher und mehrsprachig antworten und sich systematisch verbessern lassen?</div>

</div>

</div>

---

# So erlebt der Nutzer FitCoach: Frage stellen, Antwort mit Quelle erhalten, Plan speichern

<div class="cols top">

<div>

### Was der Coach kann

<div class="card-light">Eigene Gesundheitsdaten <strong>nur auf dem Gerät</strong> einbeziehen</div>
<div class="card-light">Pläne erstellen und verwalten</div>
<div class="card-light">Bei Warnsignalen (z. B. Brustschmerzen) <strong>an ärztliche Abklärung verweisen</strong></div>
<div class="card-light">Sprache jederzeit umschalten</div>

</div>

<div>

### Live-Demo

<div class="card" style="padding:34px 30px;">

<div class="demo"><b>1</b>«Was soll ich vor und nach dem Training essen?»</div>
<div class="demo"><b>2</b>«Erstelle mir einen 4-Tage-Plan, max. 45 Minuten»</div>
<div class="demo"><b>3</b>«Ich habe Brustschmerzen beim Training.»</div>

</div>

</div>

</div>

---

# So entsteht FitCoach: fünf Schritte, drei Verbesserungsschleifen

<div class="sw">
<div class="row head"><div></div><div class="h">Manuell mit Quellen</div><div class="h">KI-Generator</div><div class="h">Modell</div><div class="h">Test und Messung</div><div class="h">FitCoach-App</div></div>
<div class="row">
<div class="p">1 · Daten sammeln</div>
<div class="s"><span class="n">1</span>91 Fachdokumente sammeln →</div>
<div class="s"><span class="n">2</span>Wissen als Grundlage (RAG)</div>
<div></div><div></div><div></div>
</div>
<div class="row it">
<div class="p">2 · Generator bauen und verbessern<span class="badge">↻ Selbstlernend</span></div>
<div class="s"><span class="n">3</span>Generator mit KI aufbauen →</div>
<div class="s g"><span class="n">4</span>Prüft eigene Daten (Sprache, Länge, Zitate) und lernt aus Fehlern</div>
<div></div><div></div><div></div>
</div>
<div class="row">
<div class="p">3 · Modell trainieren</div>
<div></div>
<div class="s"><span class="n">5</span>Trainingsdaten erzeugen →</div>
<div class="s"><span class="n">6</span>Finetuning</div>
<div></div><div></div>
</div>
<div class="row it">
<div class="p">4 · Testen und verbessern<span class="badge">↻ Iteration</span></div>
<div></div>
<div class="s g"><span class="n">9</span>← Schwächen verbessern den Generator, zurück zu 5</div>
<div class="s"><span class="n">7</span>Modell wird geprüft →</div>
<div class="s"><span class="n">8</span>Messung: 97 % korrekte Aktionen (Ziel 90 %)</div>
<div></div>
</div>
<div class="row it">
<div class="p">5 · App bauen und verbessern<span class="badge">↻ Iteration</span></div>
<div></div><div></div><div></div>
<div class="s"><span class="n">11</span>← Test auf dem Gerät, automatisch und manuell</div>
<div style="display:flex; flex-direction:column; gap:6px;">
<div class="s"><span class="n">10</span>App mit Modell bauen →</div>
<div class="s g"><span class="n">12</span>Befunde einarbeiten, zurück zu 11</div>
</div>
</div>
</div>
<div class="foot" style="margin-top:8px; font-size:14px; color:#250F6B;"><strong>Grün = Verbesserungsschleife:</strong> wird wiederholt, bis die Zielwerte erreicht sind. Die Nummern zeigen die Reihenfolge der Schritte.</div>

---

# Technische Umsetzung auf dem Gerät

<div class="top">

| Aspekt | Umsetzung |
|---|---|
| Engine | llama.cpp als `llama.xcframework`, einzige Engine, Version b12110 fixiert |
| Modell | Qwen3-8B, Quantisierung Q6_K, 6,7 GB, 4096 Tokens Kontext |
| Rechenweg | alle Layer auf der Metal-GPU, Referenzgeschwindigkeit ca. 9 Tokens/s |
| Speicher | ca. 7,5 GB zur Laufzeit; Laden unter 11 GB wird verweigert |
| 8-GB-Geräte | nur Q4_K_M (5,0 GB), dadurch 92,3&nbsp;% statt 97,4&nbsp;% Trefferquote |
| Datenschutz | HealthKit nur im Gerät gelesen, RAG-Wissensbasis (91 Dokumente) in der App gebündelt |
| Schnittstelle | Migros-Suche (nur Warenkorb, Opt-in) ist nicht dokumentiert; Fallback Suchlink |

</div>

### Vorgehen und Lernschleife

<div class="flow">

<div><b>1 · Datenquellen</b>Teacher-LLM mit RAG</div>
<div><b>2 · Prüfungen</b>Sprache, Länge, Zitate, Grenzen</div>
<div><b>3 · Bereinigung</b>Duplikate, Lecks</div>
<div><b>4 · Training</b>Finetuning</div>
<div><b>5 · Geräte-Test</b>Automatische und manuelle Tests</div>

</div>

<div class="foot">Quelle: App/README.md, docs/shopping-basket-spec.md</div>