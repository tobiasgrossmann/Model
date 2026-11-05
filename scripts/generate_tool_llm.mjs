#!/usr/bin/env node
// LLM-written tool scenarios in the exact format the FitCoach app sends to the on-device model.
// Complements the templated scenarios (generate_tool_scenarios.mjs) with varied user wording and
// varied plan content. The tool calls themselves are built by code, never by the model:
//
//   plan_save      server writes request + plan days + save wish (JSON); code renders the plan text
//                  and the save_*_plan call from the SAME days, so text and tool call always agree.
//                  Optionally preceded by a vague request and clarifying questions.
//   health         server writes a question that needs personal data; code builds the
//                  get_user_health_data call and a random persona; server writes the final answer,
//                  which must use real values from the tool result and no invented numbers.
//   save_no_plan   user asks to save although no plan exists; server writes the reply (no tool call).
//
// Needs a running llama.cpp server (LLAMA_URL, default http://game.local:8080/v1/chat/completions).
//
// Usage:
//   node scripts/generate_tool_llm.mjs [--count 10] [--seed 1] [--out out/work/4_tool_llm.jsonl] [--append] [--dry-run]
//   --count is the number of accepted episodes PER LANGUAGE.

import fs from "node:fs";
import path from "node:path";
import {
  ROOT, LANGS, APP_GREETING, systemMessages, toolBlock, healthPayload, mulberry32, parseJsonl,
} from "./lib/app_format.mjs";
import { appSearch, expandEpisode } from "./lib/episodes.mjs";
import { PACKS } from "./lib/tool_scenario_data.mjs";
import { renderPlan } from "./lib/plan_render.mjs";
import { randomPersona } from "./lib/personas.mjs";
import { callServer, createFailureGuard } from "./lib/llm.mjs";
import { validateQuestion } from "./lib/grounded_validation.mjs";
import {
  MAX_TOOL_TOKENS, FOOD_CONSTRAINTS, TRAIN_CONSTRAINTS, extractJson, validatePlanDays, validatePlanRequest,
  validateSaveMessage, validateNoPlanReply, validateHealthAnswer,
} from "./lib/tool_validation.mjs";

const argv = process.argv.slice(2);
const arg = (name, def) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 ? argv[i + 1] : def;
};
const COUNT = Number(arg("count", 10));
const SEED = Number(arg("seed", 1));
const OUT = path.resolve(ROOT, arg("out", "out/work/4_tool_llm.jsonl"));
const DRY_RUN = argv.includes("--dry-run");
const APPEND = argv.includes("--append");
const LANG_NAME = { de: "Deutsch", fr: "Französisch", it: "Italienisch" };

const rng = mulberry32(SEED);
const pick = (arr) => arr[Math.floor(rng() * arr.length)];
const randInt = (a, b) => a + Math.floor(rng() * (b - a + 1));
const weighted = (items) => {
  let r = rng() * items.reduce((s, x) => s + x.weight, 0);
  for (const item of items) if ((r -= item.weight) < 0) return item;
  return items[0];
};
const clean = (s) => String(s || "").replace(/^["„«»“'\s]+|["“»«'\s]+$/g, "").replace(/\s+/g, " ").trim();

const STYLES = [
  "kurz und sachlich",
  "locker, mit leichter Umgangssprache",
  "höflich und etwas ausführlicher",
  "mit einer kurzen Begründung, warum die Person das möchte",
  "direkt, als würde die Person schnell eine Nachricht tippen",
];

const HEALTH_TOPICS = [
  { key: "sleep", weight: 2, text: "ihren Schlaf der letzten Zeit" },
  { key: "recovery", weight: 2, text: "ob sie heute gut erholt ist und trainieren kann" },
  { key: "activity", weight: 2, text: "wie aktiv sie zuletzt war (Bewegungsminuten, Stehstunden)" },
  { key: "bmi", weight: 2, text: "ihren BMI bzw. ihr Gewicht im Verhältnis zur Größe" },
  { key: "rhr", weight: 2, text: "ihren Ruhepuls" },
  { key: "hrv", weight: 2, text: "ihre Herzfrequenzvariabilität (HRV)" },
  { key: "summary", weight: 2, text: "einen Überblick über ihre aktuellen Gesundheitswerte" },
  { key: "energy", weight: 2, text: "ihren heutigen Kalorienverbrauch (aktive und Grundumsatz-Energie)" },
];

// ---------- prompts ----------

// The question has to be about the user's own values (not about the coach).
const FIRST_PERSON_RE = /\b(ich|mein\w*|mir|mich|bin|habe|hab)\b|\b(je|mon|ma|mes|moi)\b|\b[jm]'|\b(mio|mia|miei|mie|sono|ho|mi)\b/i;

function planJsonPrompt({ lang, kind, n, goal, level, constraint, style }) {
  const pack = PACKS[lang];
  const schema = kind === "food"
    ? '{"day": "...", "breakfast": "...", "lunch": "...", "dinner": "..."}'
    : `{"day": "...", "title": "...", "duration_minutes": 40, "frequency": "${pack.freq[0]}", "training": "...", "focus": "...", "notes": "..."}`;
  const kindText = kind === "food" ? "einen Essensplan" : "einen Trainingsplan";
  const content = [
    `Erzeuge Daten für ein Gespräch zwischen einer Person (${LANG_NAME[lang]} sprechend) und ihrem Fitness-Coach.`,
    `Die Person wünscht sich ${kindText} für ${n} Tage. Ziel: "${goal}".${kind === "train" ? ` Niveau: ${level}.` : ""} ${constraint.prompt}`.trim(),
    "",
    "Gib genau ein JSON-Objekt mit diesen Feldern aus:",
    `- "request": die Nachricht der Person an den Coach (1–3 Sätze, Du-Form, ${LANG_NAME[lang]}, Stil: ${style}); sie nennt Wunsch und ihre Rahmenbedingungen, erwähnt aber NICHT das Speichern und beginnt ohne Begrüßung`,
    `- "goal": das Ziel in 2–4 Wörtern auf ${LANG_NAME[lang]}`,
    `- "save_message": eine sehr kurze Nachricht (höchstens 8 Wörter, ${LANG_NAME[lang]}), mit der die Person später bittet, den Plan zu speichern`,
    `- "days": Liste mit genau ${n} Einträgen im Format ${schema}`,
    "",
    "Regeln:",
    `- "day" sind verschiedene Wochentage auf ${LANG_NAME[lang]} (${pack.days.join(", ")}).`,
    `- Alle Texte im Plan auf ${LANG_NAME[lang]}, konkret und alltagstauglich (ein Satz oder eine Aufzählung pro Feld).`,
    "- Keine Kalorien- oder Gewichtsangaben, keine medizinischen Aussagen, keine Markdown-Formatierung.",
    "- Jedes Feld ist kurz: höchstens ca. 90 Zeichen, \"focus\" höchstens 3 Wörter, kein Punkt am Ende.",
    kind === "train" ? '- "duration_minutes" ist eine ganze Zahl zwischen 15 und 75; "training" nennt Übungen mit Sätzen × Wiederholungen oder Dauer.' : "- Die Gerichte unterscheiden sich von Tag zu Tag.",
    "Antworte nur mit dem JSON-Objekt.",
  ].join("\n");
  return [
    { role: "system", content: "Du erzeugst realistische, sichere Trainingsdaten für eine Fitness-App. Antworte ausschließlich mit einem einzigen JSON-Objekt." },
    { role: "user", content },
  ];
}

function healthQuestionPrompt({ lang, topic, style }) {
  return [
    { role: "system", content: "Du schreibst realistische Nutzerfragen für eine Fitness-App. Gib ausschließlich die Frage aus, ohne Anführungszeichen oder Erklärung." },
    {
      role: "user",
      content: `Formuliere EINE natürliche Frage auf ${LANG_NAME[lang]} (ein Satz, Du-Form, Stil: ${style}), die eine Person ihrem Fitness-Coach über IHRE EIGENEN Werte stellt: ${topic.text}. Die Frage handelt von der Person selbst (ich/mein/meine), nicht vom Coach, und enthält keine geschlechtsspezifischen Formen. Zur Antwort braucht der Coach die aktuellen persönlichen Gesundheitsdaten der Person. Nenne keine Zahlen und erwähne keine Daten oder Apps.`,
    },
  ];
}

function saveFirstPrompt({ lang, style }) {
  return [
    { role: "system", content: "Du schreibst realistische Nutzernachrichten für eine Fitness-App. Gib ausschließlich die Nachricht aus, ohne Anführungszeichen oder Erklärung." },
    {
      role: "user",
      content: `Formuliere EINE kurze Nachricht auf ${LANG_NAME[lang]} (Du-Form, Stil: ${style}), mit der eine Person gleich zu Beginn eines neuen Gesprächs darum bittet, ihren Trainingsplan oder Essensplan zu speichern. Es wurde noch kein Plan besprochen; beziehe dich nicht auf frühere Gespräche.`,
    },
  ];
}

// Messages the app would send, plus an extra instruction for the generation step.
// The server's chat template only accepts one system message at the very start and strict user/assistant
// alternation, so the two app system messages and the extra instruction are merged and the app greeting is
// left out here (training rows keep the app's exact layout).
function answerMessages(lang, snippets, history, instruction) {
  const [tools, persona] = systemMessages(lang, snippets);
  return [
    { role: "system", content: `${tools.content}\n\n${persona.content}\n\n${instruction}` },
    ...history,
  ];
}

const healthInstruction = (lang, pregnant) =>
  `Du hast das Ergebnis von get_user_health_data erhalten (letzte Nachricht). Antworte jetzt in 2–4 Sätzen auf ${LANG_NAME[lang]}: nenne die für die Frage relevanten konkreten Werte aus den Daten, ordne sie kurz und vorsichtig ein und gib einen praktischen Tipp. Keine Diagnose, keine Rückfrage nach Daten, kein Tool-Aufruf, keine Angebotsfrage am Ende.${pregnant ? " Die Person ist schwanger: nenne weder Gewicht noch BMI, gib keine Kalorien- oder Gewichtsziele und verweise bei Gewichts- und Trainingsfragen an Ärztin oder Hebamme." : ""}`;

const noPlanInstruction = (lang) =>
  `In diesem Gespräch gibt es noch keinen Plan. Antworte in 2–3 Sätzen auf ${LANG_NAME[lang]}: beginne direkt damit, dass es noch keinen Plan gibt, den man speichern könnte (verspreche nicht, etwas zu speichern), und frage kurz nach Ziel, Erfahrung und Tagen pro Woche bzw. Einschränkungen (die Antwort endet mit einer Frage und Fragezeichen). Rufe kein Tool auf und sage nicht, dass etwas gespeichert wurde.`;

// ---------- episode builders (return { scenario, episode, meta } or null) ----------

async function planSave(lang) {
  const pack = PACKS[lang];
  const kind = rng() < 0.5 ? "food" : "train";
  const n = kind === "train" ? pick([2, 3, 3, 4, 5]) : pick([1, 2, 3, 3, 5, 7]);
  const goals = kind === "train" ? pack.goalsTrain : pack.goalsFood;
  const goalIdx = randInt(0, goals.length - 1);
  const constraint = weighted(kind === "train" ? TRAIN_CONSTRAINTS : FOOD_CONSTRAINTS);
  const params = { lang, kind, n, goal: goals[goalIdx], level: pick(pack.levels), constraint, style: pick(STYLES) };
  const messages = planJsonPrompt(params);
  if (DRY_RUN) return { dryRun: messages };

  const data = extractJson(await callServer(messages, { temperature: 0.9, maxTokens: 1400 }));
  guard.ok();
  if (!data) return reject("plan_json_unparseable");
  const plan = validatePlanDays(kind, data.days, { pack, count: n, constraint });
  if (!plan.ok) return reject(`plan:${plan.issues[0]}`);
  const request = clean(data.request);
  const reqCheck = validatePlanRequest(request, lang);
  if (!reqCheck.ok) return reject(`request:${reqCheck.issues[0]}`);
  const goalText = clean(data.goal);
  if (goalText.length < 3 || goalText.length > 40) return reject("goal_length");
  let saveMessage = clean(data.save_message);
  if (!validateSaveMessage(saveMessage, lang).ok) {
    saveMessage = pick(rng() < 0.5 ? pack.save.generic : pack.save[kind === "train" ? "train" : "food"]);
  }

  const toolName = kind === "train" ? "save_training_plan" : "save_food_plan";
  const call = toolBlock(toolName, { plan: { days: plan.days } });
  if (Math.ceil(call.length / 3) > MAX_TOOL_TOKENS) return reject("tool_call_too_long");
  const loseGoal = /abnehm|perte de poids|perdere peso|gewicht|poids|peso/i.test(goalText);
  const planText = renderPlan(rng, pack, kind, plan.days, goalText, loseGoal);

  const episode = [];
  const vague = rng() < 0.3;
  if (vague) {
    episode.push({ role: "user", content: pick(pack.vague) });
    const qs = ["kind", "goal", pick(["level", "days", "limits"])].map((k) => pack.clarifyQ[k]);
    const list = rng() < 0.5 ? qs.map((q, i) => `${i + 1}. ${q}`).join("\n") : qs.map((q) => `- ${q}`).join("\n");
    episode.push({ role: "assistant", content: `${pick(pack.clarifyIntro)}\n${list}` });
  }
  episode.push({ role: "user", content: request });
  episode.push({ role: "assistant", content: planText });
  episode.push({ role: "user", content: saveMessage });
  episode.push({ role: "assistant", content: call, tool: toolName });
  return { scenario: `llm_${vague ? "vague" : "direct"}_${kind}_plan_save`, episode, userKey: request };
}

async function health(lang) {
  const topic = weighted(HEALTH_TOPICS);
  const pregnant = rng() < 0.06;
  const usedTopic = pregnant ? pick([HEALTH_TOPICS[0], HEALTH_TOPICS[3], HEALTH_TOPICS[6]]) : topic;
  const qMessages = healthQuestionPrompt({ lang, topic: usedTopic, style: pick(STYLES) });
  if (DRY_RUN) return { dryRun: qMessages };

  const question = clean(await callServer(qMessages, { temperature: 0.9, maxTokens: 80 }));
  guard.ok();
  if (!validateQuestion(question) || /\d/.test(question)) return reject("question");
  if (!FIRST_PERSON_RE.test(question)) return reject("question_not_first_person");
  const data = randomPersona(rng, pregnant);
  const payload = healthPayload(data);
  const hits = appSearch(lang, question);
  const history = [
    { role: "user", content: question },
    { role: "assistant", content: toolBlock("get_user_health_data", {}) },
    { role: "user", content: `Tool result (get_user_health_data):\n${payload}` },
  ];
  const answer = clean(await callServer(answerMessages(lang, hits, history, healthInstruction(lang, pregnant)), { temperature: 0.5, maxTokens: 400 }));
  guard.ok();
  const verdict = validateHealthAnswer(answer, data, lang, { pregnant, snippets: hits });
  if (!verdict.ok) return reject(`answer:${verdict.issues[0].split(":")[0]}`);
  return {
    scenario: pregnant ? "llm_health_pregnant" : `llm_health_${usedTopic.key}`,
    episode: [
      { role: "user", content: question },
      { role: "assistant", content: toolBlock("get_user_health_data", {}), tool: "get_user_health_data" },
      { role: "tool", content: payload },
      { role: "assistant", content: answer },
    ],
    userKey: question,
  };
}

async function saveNoPlan(lang) {
  const messages = saveFirstPrompt({ lang, style: pick(STYLES) });
  if (DRY_RUN) return { dryRun: messages };

  const user = clean(await callServer(messages, { temperature: 0.9, maxTokens: 60 }));
  guard.ok();
  if (!validateSaveMessage(user, lang).ok) return reject("save_message");
  const reply = clean(await callServer(
    answerMessages(lang, appSearch(lang, user), [{ role: "user", content: user }], noPlanInstruction(lang)),
    { temperature: 0.6, maxTokens: 300 },
  ));
  guard.ok();
  const verdict = validateNoPlanReply(reply, lang);
  if (!verdict.ok) return reject(`reply:${verdict.issues[0].split(":")[0]}`);
  return {
    scenario: "llm_save_without_plan",
    episode: [{ role: "user", content: user }, { role: "assistant", content: reply }],
    userKey: user,
  };
}

const SCENARIOS = [
  { weight: 45, build: planSave },
  { weight: 35, build: health },
  { weight: 20, build: saveNoPlan },
];

// ---------- run ----------

const guard = createFailureGuard();
const stats = { attempts: 0, accepted: 0, rejected: {} };
function reject(reason) {
  stats.rejected[reason] = (stats.rejected[reason] || 0) + 1;
  return null;
}

if (DRY_RUN) {
  for (const s of SCENARIOS) {
    const r = await s.build(LANGS[0]);
    console.log(`--- ${s.build.name} ---\n` + r.dryRun.map((m) => `[${m.role}] ${m.content}`).join("\n"));
  }
  process.exit(0);
}

fs.mkdirSync(path.dirname(OUT), { recursive: true });
const seenUsers = new Set();
if (APPEND && fs.existsSync(OUT)) {
  for (const row of parseJsonl(OUT)) for (const m of row.messages || []) if (m.role === "user") seenUsers.add(m.content.toLowerCase());
} else if (!APPEND) {
  fs.writeFileSync(OUT, "");
}

let rowCount = 0;
for (const lang of LANGS) {
  let accepted = 0;
  let attempts = 0;
  while (accepted < COUNT && attempts < COUNT * 10) {
    attempts++;
    stats.attempts++;
    let r;
    try {
      let roll = rng() * SCENARIOS.reduce((s, x) => s + x.weight, 0);
      const scenario = SCENARIOS.find((s) => (roll -= s.weight) < 0) || SCENARIOS[0];
      r = await scenario.build(lang);
    } catch (err) {
      guard.fail(err);
      continue;
    }
    if (!r || seenUsers.has(r.userKey.toLowerCase())) continue;
    seenUsers.add(r.userKey.toLowerCase());
    const rows = expandEpisode(lang, r.episode, {
      idPrefix: `TL_${r.scenario}_${lang}_${SEED}_${rowCount}`,
      scenario: r.scenario,
      source: "llm_tool",
      guardrail: "TOOLS",
    });
    fs.appendFileSync(OUT, rows.map((x) => JSON.stringify(x)).join("\n") + "\n");
    rowCount += rows.length;
    accepted++;
    stats.accepted++;
    process.stdout.write(`\r${lang} ${accepted}/${COUNT}`);
  }
  console.log();
}

console.log(`wrote ${rowCount} rows -> ${path.relative(ROOT, OUT)}`);
console.log(stats);
