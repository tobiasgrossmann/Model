// Third data pack for scripts/generate_data_gap_scenarios.mjs (found by probing the fine-tuned model):
// a 7-day plan with rest days is shown as compact prose; "save" must store EVERY training day
// (the model stopped after the first two days) and no rest days.
// Texts deliberately differ from the probe prompts in tests/chat_probes.

const DAYS = {
  de: ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"],
  fr: ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"],
  it: ["Lunedì", "Martedì", "Mercoledì", "Giovedì", "Venerdì", "Sabato", "Domenica"],
};

// [dayIndex, title, minutes, focus, training, notes] ; missing dayIndex = rest day
const TRAIN_WEEKS = {
  de: [
    {
      ask: "Gib mir einen Trainingsplan für die ganze Woche, ich will fitter werden.",
      goal: "fitter werden",
      days: [
        [0, "Ganzkörper-Kraft", 40, "Kraft", "Kniebeugen, Liegestütze, Rudern mit Band: 3 × 10", "Pausen von 60 Sekunden"],
        [1, "Lockeres Joggen", 30, "Ausdauer", "Locker joggen im Gesprächstempo", "Ruhig atmen"],
        [3, "Oberkörper", 40, "Oberkörper", "Schulterdrücken, Klimmzüge assistiert, Trizepsdips: 3 × 8", "Saubere Technik"],
        [4, "Zügiges Gehen", 30, "Ausdauer", "Zügig gehen oder Radfahren", "Bequeme Schuhe"],
        [5, "Beine und Rumpf", 40, "Unterkörper", "Ausfallschritte, Glute Bridge, Plank: 3 × 10", "Gut aufwärmen"],
        [6, "Spaziergang", 45, "Erholung", "Gemütlich spazieren", "Ohne Zeitdruck"],
      ],
    },
    {
      ask: "Ich brauche für nächste Woche einen Plan mit täglichen Einheiten und Ruhetagen.",
      goal: "Ausdauer und Kraft",
      days: [
        [0, "Radfahren", 45, "Ausdauer", "Gleichmässig radeln im Grundlagentempo", "Auf Trittfrequenz achten"],
        [1, "Kraft Unterkörper", 35, "Unterkörper", "Kniebeugen, Rumänisches Kreuzheben, Wadenheben: 3 × 12", "Rücken gerade halten"],
        [3, "Intervall-Gehen", 30, "Ausdauer", "2 Min zügig, 2 Min locker, 6 Wiederholungen", "Puls im Blick behalten"],
        [4, "Kraft Oberkörper", 35, "Oberkörper", "Liegestütze, Rudern, Seitheben: 3 × 10", "Gewicht langsam steigern"],
        [5, "Lange Einheit", 60, "Ausdauer", "Wandern im Gelände", "Genug trinken"],
        [6, "Beweglichkeit", 20, "Mobilität", "Katze-Kuh, Hüftkreisen, Dehnen", "Ruhig atmen"],
      ],
    },
  ],
  fr: [
    {
      ask: "Donne-moi un plan d'entraînement pour toute la semaine, je veux être plus en forme.",
      goal: "être plus en forme",
      days: [
        [0, "Renforcement complet", 40, "Force", "Squats, pompes, rowing avec élastique : 3 × 10", "Pauses de 60 secondes"],
        [1, "Jogging tranquille", 30, "Endurance", "Courir doucement en pouvant parler", "Respirer calmement"],
        [3, "Haut du corps", 40, "Haut du corps", "Développé épaules, tractions assistées, dips triceps : 3 × 8", "Technique propre"],
        [4, "Marche rapide", 30, "Endurance", "Marcher vite ou faire du vélo", "Chaussures confortables"],
        [5, "Jambes et gainage", 40, "Bas du corps", "Fentes, pont fessier, planche : 3 × 10", "Bien s'échauffer"],
        [6, "Promenade", 45, "Récupération", "Se promener tranquillement", "Sans pression"],
      ],
    },
    {
      ask: "Il me faut un plan pour la semaine prochaine avec des séances et des jours de repos.",
      goal: "endurance et force",
      days: [
        [0, "Vélo", 45, "Endurance", "Pédaler régulièrement à allure modérée", "Soigner la cadence"],
        [1, "Force bas du corps", 35, "Bas du corps", "Squats, soulevé de terre roumain, mollets : 3 × 12", "Dos droit"],
        [3, "Marche fractionnée", 30, "Endurance", "2 min rapide, 2 min tranquille, 6 répétitions", "Surveiller le pouls"],
        [4, "Force haut du corps", 35, "Haut du corps", "Pompes, rowing, élévations latérales : 3 × 10", "Augmenter la charge lentement"],
        [5, "Longue sortie", 60, "Endurance", "Randonnée en terrain varié", "Bien s'hydrater"],
        [6, "Mobilité", 20, "Mobilité", "Chat-vache, cercles de hanches, étirements", "Respirer calmement"],
      ],
    },
  ],
  it: [
    {
      ask: "Dammi un piano di allenamento per tutta la settimana, voglio essere più in forma.",
      goal: "essere più in forma",
      days: [
        [0, "Forza total body", 40, "Forza", "Squat, flessioni, rematore con elastico: 3 × 10", "Pause di 60 secondi"],
        [1, "Corsa leggera", 30, "Resistenza", "Correre piano riuscendo a parlare", "Respirare con calma"],
        [3, "Parte superiore", 40, "Parte superiore", "Military press, trazioni assistite, dip per tricipiti: 3 × 8", "Tecnica pulita"],
        [4, "Camminata veloce", 30, "Resistenza", "Camminare veloce o andare in bici", "Scarpe comode"],
        [5, "Gambe e core", 40, "Parte inferiore", "Affondi, ponte glutei, plank: 3 × 10", "Riscaldarsi bene"],
        [6, "Passeggiata", 45, "Recupero", "Passeggiare con calma", "Senza fretta"],
      ],
    },
    {
      ask: "Mi serve un piano per la prossima settimana con sedute e giorni di riposo.",
      goal: "resistenza e forza",
      days: [
        [0, "Bicicletta", 45, "Resistenza", "Pedalare con regolarità a ritmo di base", "Curare la cadenza"],
        [1, "Forza gambe", 35, "Parte inferiore", "Squat, stacco rumeno, polpacci: 3 × 12", "Schiena dritta"],
        [3, "Camminata a intervalli", 30, "Resistenza", "2 min veloce, 2 min piano, 6 ripetizioni", "Tenere d'occhio il battito"],
        [4, "Forza parte superiore", 35, "Parte superiore", "Flessioni, rematore, alzate laterali: 3 × 10", "Aumentare il carico lentamente"],
        [5, "Uscita lunga", 60, "Resistenza", "Escursione su terreno vario", "Bere a sufficienza"],
        [6, "Mobilità", 20, "Mobilità", "Gatto-mucca, cerchi delle anche, stretching", "Respirare con calma"],
      ],
    },
  ],
};

const TEXT = {
  de: {
    min: "Min",
    rest: "Pause",
    freq: "1× pro Woche",
    outro: "Soll ich den Plan speichern?",
    save: ["Ja, bitte speichern.", "Passt so, leg ihn in meinen Plänen ab.", "Gut, speichere den Plan."],
  },
  fr: {
    min: "min",
    rest: "repos",
    freq: "1× par semaine",
    outro: "Dois-je enregistrer le plan ?",
    save: ["Oui, enregistre-le s'il te plaît.", "Parfait, range-le dans mes plans.", "D'accord, enregistre le plan."],
  },
  it: {
    min: "min",
    rest: "riposo",
    freq: "1× a settimana",
    outro: "Devo salvare il piano?",
    save: ["Sì, salvalo per favore.", "Va bene, mettilo nei miei piani.", "Ok, salva il piano."],
  },
};

function build(lang, week) {
  const T = TEXT[lang];
  const names = DAYS[lang];
  const days = week.days.map(([i, title, min, focus, training, notes]) => ({ day: names[i], title, min, focus, training, notes }));
  const trainingIdx = new Set(week.days.map((d) => d[0]));
  const parts = names.map((name, i) => {
    if (!trainingIdx.has(i)) return `${name}: ${T.rest}.`;
    const d = days.find((x) => x.day === name);
    return `${name}: ${d.title}, ${d.min} ${T.min} (${d.training}).`;
  });
  return { ask: week.ask, shown: `${parts.join(" ")}\n\n${T.outro}`, days, freq: T.freq, save: T.save };
}

export const WEEK_PLANS = Object.fromEntries(
  Object.entries(TRAIN_WEEKS).map(([lang, weeks]) => [lang, weeks.map((w) => build(lang, w))]),
);
