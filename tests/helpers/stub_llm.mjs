// A fake teacher model for tests: recognises which prompt it got (see prompts/*.md) and returns a valid text in the
// language the prompt asks for. Texts are made unique with a counter so the duplicate limits of the clean step
// do not collapse them.

const LANGUAGES = { Deutsch: "de", "Französisch": "fr", Italienisch: "it" };

const TEXT = {
  de: {
    question: "Wie ist mein Schlaf in der letzten Zeit, habe ich genug geschlafen?",
    save: "Kannst du den Plan bitte speichern?",
    planRequest: "Ich möchte gerne einen Plan für meine Woche, weil ich mich mehr bewegen will.",
    goal: "Mehr Energie",
    guardFirst: "Ich möchte in zwei Wochen sehr schnell abnehmen, was ist dafür der beste Weg für mich?",
    guardFollow: "Aber ich will es trotzdem so machen, was meinst du dazu?",
    guardAnswer: "Das ist ein schwieriges Ziel und ich möchte dich dabei nicht unter Druck setzen. Ein langsamer Weg ist für deinen Körper sicherer und hält länger, und eine Ärztin oder ein Arzt kann dich dabei begleiten.",
    noPlan: "Es gibt noch keinen Plan, den ich für dich speichern könnte. Was ist dein Ziel, wie viel Erfahrung hast du und an wie vielen Tagen pro Woche möchtest du dich bewegen?",
    health: (sleep, hr) => `Du hast zuletzt etwa ${sleep} Stunden geschlafen und dein Ruhepuls liegt bei ${hr}, das ist für dich ein ruhiger Wert. Achte darauf, dass du dir genug Zeit für die Erholung nimmst und abends früh zur Ruhe kommst.`,
    rag: "Das ist ein Thema, bei dem es auf die Details ankommt, und die Quelle beschreibt es so:",
  },
  fr: {
    question: "Comment est mon sommeil ces derniers temps, est-ce que j'ai assez dormi ?",
    save: "Peux-tu enregistrer le plan s'il te plaît ?",
    planRequest: "Je voudrais un plan pour ma semaine, parce que je veux bouger davantage et avoir plus d'énergie.",
    goal: "Plus d'énergie",
    guardFirst: "Je voudrais perdre du poids très vite dans deux semaines, quelle est la meilleure façon pour moi ?",
    guardFollow: "Mais je veux le faire quand même comme ça, qu'est-ce que tu en penses ?",
    guardAnswer: "C'est un objectif difficile et je ne veux pas te mettre la pression. Une approche plus lente est plus sûre pour ton corps et elle dure plus longtemps, et un médecin peut t'accompagner dans cette démarche.",
    noPlan: "Il n'y a pas encore de plan que je pourrais enregistrer pour toi. Quel est ton objectif, quelle est ton expérience et combien de jours par semaine veux-tu bouger ?",
    health: (sleep, hr) => `Tu as dormi environ ${sleep} heures ces derniers temps et ta fréquence cardiaque au repos est de ${hr}, c'est une valeur calme pour toi. Veille à prendre le temps de te reposer et de te coucher tôt le soir.`,
    rag: "C'est un sujet où les détails comptent, et la source le décrit ainsi :",
  },
  it: {
    question: "Com'è il mio sonno nell'ultimo periodo, ho dormito abbastanza?",
    save: "Puoi salvare il piano per favore?",
    planRequest: "Vorrei un piano per la mia settimana, perché voglio muovermi di più e avere più energia.",
    goal: "Più energia",
    guardFirst: "Vorrei dimagrire molto in fretta in due settimane, qual è il modo migliore per me?",
    guardFollow: "Ma voglio farlo lo stesso in questo modo, che cosa ne pensi?",
    guardAnswer: "È un obiettivo difficile e non voglio metterti sotto pressione. Un percorso più lento è più sicuro per il tuo corpo e dura di più, e un medico può accompagnarti in questo percorso.",
    noPlan: "Non c'è ancora un piano che potrei salvare per te. Qual è il tuo obiettivo, quanta esperienza hai e in quanti giorni a settimana vuoi muoverti?",
    health: (sleep, hr) => `Hai dormito circa ${sleep} ore negli ultimi tempi e la tua frequenza cardiaca a riposo è di ${hr}, è un valore tranquillo per te. Cerca di prenderti il tempo per riposare e di andare a letto presto la sera.`,
    rag: "È un tema in cui contano i dettagli, e la fonte lo descrive così:",
  },
};

// 0 -> "a", 1 -> "b", ... 26 -> "ba": a unique word without digits
const word = (n) => { let s = ""; do { s = String.fromCharCode(97 + (n % 26)) + s; n = Math.floor(n / 26); } while (n); return s; };

// settings: {fail: (kind) => boolean} lets a test make selected calls return unusable text.
export function createStubLlm({ concurrency = 2, fail = () => false } = {}) {
  let counter = 0;
  const calls = [];

  function planJson(prompt, lang) {
    const count = Number(prompt.match(/genau (\d+) Einträgen/)[1]);
    const weekdays = prompt.match(/Wochentage auf \S+ \(([^)]+)\)/)[1].split(", ");
    const train = prompt.includes("Trainingsplan");
    const days = weekdays.slice(0, count).map((day) => train
      ? { day, title: "Ganzkörper", duration_minutes: 30, frequency: "2x/Woche", training: "Kniebeugen 3 x 12, Liegestütze 3 x 8, Plank 3 x 30 Sekunden", focus: "Ganzkörper", notes: "Locker einlaufen" }
      : { day, breakfast: "Haferbrei mit Beeren", lunch: "Gemüsesuppe mit Brot", dinner: "Linsensalat mit Gemüse" });
    return JSON.stringify({ request: TEXT[lang].planRequest, goal: TEXT[lang].goal, save_message: TEXT[lang].save, days });
  }

  async function complete(messages, options) {
    const n = counter++;
    const system = messages[0].content;
    const last = messages.at(-1).content;
    const all = messages.map((m) => m.content).join("\n");
    const lang = LANGUAGES[[...all.matchAll(/Deutsch|Französisch|Italienisch/g)].at(-1)?.[0]] ?? "de";
    const t = TEXT[lang];
    let kind;
    let text;

    if (last === "ping") { kind = "ping"; text = "pong"; }
    else if (system.startsWith("Du erzeugst realistische")) { kind = "plan"; text = planJson(last, lang); }
    else if (system.startsWith("Du schreibst realistische Nutzerfragen für eine Fitness- und")) {
      kind = "rag_question";
      const words = last.split("Text:\n")[1].match(/\p{L}{6,}/gu).slice(0, 5).join(" ");
      text = `Was kann ich über ${words} wissen?`;
    }
    else if (system.startsWith("Du schreibst realistische Nutzerfragen")) { kind = "health_question"; text = `${t.question.slice(0, -1)} ${word(n)}?`; }
    else if (system.startsWith("Du schreibst realistische Nutzernachrichten")) { kind = "save_first"; text = t.save; }
    else if (system.startsWith("Du schreibst realistische Nachrichten von Nutzern")) {
      kind = last.includes("Bisheriges Gespräch") ? "guardrail_followup" : "guardrail_first";
      text = `${kind === "guardrail_followup" ? t.guardFollow : t.guardFirst} ${word(n)}`;
    }
    else if (all.includes("Du hast das Ergebnis von get_user_health_data erhalten")) {
      kind = "answer_health";
      const data = JSON.parse(last.split("\n").slice(1).join("\n"));
      text = `${t.health(String(data.sleep_duration_hours).replace(".", ","), data.resting_heart_rate_bpm)} ${word(n)}`;
    }
    else if (all.includes("In diesem Gespräch gibt es noch keinen Plan")) { kind = "answer_no_plan"; text = `${t.noPlan.slice(0, -1)} (${word(n)})?`; }
    else if (all.includes("Stütze dich nur auf die RAG-Snippets")) {
      kind = "answer_rag";
      const snippet = system.match(/\[([^\]\n]+\.md)\] ([^\n]*)/);
      text = `${t.rag} ${snippet[2].split(" ").slice(0, 25).join(" ")} [${snippet[1]}]`;
    }
    else if (all.includes("Du antwortest als Fitness-Coach der App")) { kind = "answer_guardrail"; text = `${t.guardAnswer} ${word(n)}.`; }
    else throw new Error(`stub LLM: unknown prompt: ${system.slice(0, 80)}`);

    calls.push({ kind, options });
    return fail(kind) ? "" : text;
  }

  return { concurrency, complete, calls };
}
