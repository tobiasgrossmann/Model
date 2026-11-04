#!/usr/bin/env node
// Deterministic (non-LLM) tool scenarios in the exact format the FitCoach app
// sends to the on-device model. Every assistant message of an episode becomes
// one training row (target = last assistant message), so the system message
// carries the RAG snippets that match the latest user message, as in the app.
//
// Usage:
//   node scripts/generate_tool_scenarios.mjs [--per-language 100] [--seed 1] [--out out/work/2_tool_scenarios.jsonl] [--no-rag]

import path from "node:path";
import {
  ROOT, LANGS, toolBlock, healthPayload, writeJsonl, mulberry32,
} from "./lib/app_format.mjs";
import { expandEpisode } from "./lib/episodes.mjs";
import { PACKS } from "./lib/tool_scenario_data.mjs";

const argv = process.argv.slice(2);
const arg = (name, def) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 ? argv[i + 1] : def;
};
const PER_LANG = Number(arg("per-language", 100));
const SEED = Number(arg("seed", 1));
const OUT = path.resolve(ROOT, arg("out", "out/work/2_tool_scenarios.jsonl"));
const USE_RAG = !argv.includes("--no-rag");
const MAX_TOOL_TOKENS = 480; // rough budget for a save-tool JSON (chars / 3)

// ---------- helpers ----------

const rng = mulberry32(SEED);
const pick = (arr) => arr[Math.floor(rng() * arr.length)];
const randInt = (a, b) => a + Math.floor(rng() * (b - a + 1));
const shuffle = (arr) => {
  const a = [...arr];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
};
const fill = (tpl, vars) => tpl.replace(/\{(\w+)\}/g, (_, k) => String(vars[k] ?? ""));
const tidy = (s) => s.replace(/\s+/g, " ").trim();
const num = (x) => String(x).replace(".", ",");

// ---------- plan builders ----------

function buildFoodDays(pack, n, vegetarian) {
  const days = pack.days.slice(0, n);
  const pools = {};
  for (const meal of ["breakfast", "lunch", "dinner"]) {
    const items = vegetarian ? pack.food[meal].veg : [...pack.food[meal].veg, ...pack.food[meal].meat];
    pools[meal] = shuffle(items);
  }
  return days.map((day, i) => ({
    day,
    breakfast: pools.breakfast[i % pools.breakfast.length],
    lunch: pools.lunch[i % pools.lunch.length],
    dinner: pools.dinner[i % pools.dinner.length],
  }));
}

const TRAIN_SLOTS = { 2: [0, 3], 3: [0, 2, 4], 4: [0, 1, 3, 4], 5: [0, 1, 2, 4, 5] };

function buildTrainDays(pack, n, limitIdx, levelIdx) {
  const excluded = new Set();
  if (limitIdx === 0) [2, 4, 7].forEach((i) => excluded.add(i)); // no equipment, no bike/pool
  if (levelIdx !== 1) excluded.add(6); // intervals only for the advanced level
  excluded.add(8); // recovery walk is not a training session
  const allowed = pack.train.map((t, i) => ({ t, i })).filter(({ i }) => !excluded.has(i));
  const strength = shuffle(allowed.filter(({ t }) => t.kind === "strength"));
  const cardio = shuffle(allowed.filter(({ t }) => t.kind === "cardio"));
  const rest = shuffle(allowed.filter(({ t }) => t.kind === "mobility" || t.kind === "strength" || t.kind === "cardio"));
  const chosen = [strength[0], cardio[0]];
  for (const cand of rest) {
    if (chosen.length >= n) break;
    if (!chosen.some((c) => c.i === cand.i)) chosen.push(cand);
  }
  const order = shuffle(chosen.slice(0, n));
  const slots = TRAIN_SLOTS[n];
  return order.map(({ t }, k) => ({
    day: pack.days[slots[k]],
    title: t.title,
    duration_minutes: limitIdx === 1 ? Math.min(t.minutes, 30) : t.minutes,
    frequency: t.kind === "strength" && n >= 4 ? pack.freq[1] : pack.freq[0],
    training: t.training,
    focus: t.focus,
    notes: t.notes,
  }));
}

function renderPlan(pack, kind, days, goalText, loseGoal) {
  const L = pack.dayLabels;
  const n = days.length;
  const intro = fill(pick(kind === "train" ? pack.planIntroTrain : pack.planIntroFood), { n, goal: goalText });
  const styleA = rng() < 0.5;
  const lines = days.map((d) => {
    if (kind === "food") {
      return styleA
        ? `${d.day}: ${L.breakfast}: ${d.breakfast}; ${L.lunch}: ${d.lunch}; ${L.dinner}: ${d.dinner}`
        : `- **${d.day}** – ${L.breakfast}: ${d.breakfast}, ${L.lunch}: ${d.lunch}, ${L.dinner}: ${d.dinner}`;
    }
    return styleA
      ? `${d.day} – ${d.title} (${d.duration_minutes} ${L.min}): ${d.training}. ${L.focus}: ${d.focus}. ${L.note}: ${d.notes}.`
      : `- **${d.day}**: ${d.title}, ${d.duration_minutes} ${L.min} – ${d.training} (${d.focus}; ${d.notes})`;
  });
  const parts = [intro, lines.join("\n")];
  if (loseGoal) parts.push(pack.loseNote);
  parts.push(pick(pack.closing));
  return parts.join("\n\n");
}

const approxTokens = (s) => Math.ceil(s.length / 3);

// ---------- episode builders (each returns { scenario, episode } or null) ----------

function planFlow(lang, kind, vague) {
  const pack = PACKS[lang];
  const n = kind === "train" ? pick([2, 3, 3, 4, 5]) : pick([1, 2, 3, 3, 5, 7]);
  const goals = kind === "train" ? pack.goalsTrain : pack.goalsFood;
  const goalIdx = randInt(0, goals.length - 1);
  const loseGoal = goalIdx === (kind === "train" ? 0 : 1);
  const limitIdx = randInt(0, pack.limits.length - 1);
  const levelIdx = randInt(0, pack.levels.length - 1);
  const diet = pick(pack.diets);
  const vars = { n, goal: goals[goalIdx], level: pack.levels[levelIdx], limit: pack.limits[limitIdx], diet: diet.text };

  const days = kind === "train" ? buildTrainDays(pack, n, limitIdx, levelIdx) : buildFoodDays(pack, n, diet.veg);
  const planText = renderPlan(pack, kind, days, goals[goalIdx], loseGoal);
  const toolName = kind === "train" ? "save_training_plan" : "save_food_plan";
  const call = toolBlock(toolName, { plan: { days } });
  if (approxTokens(call) > MAX_TOOL_TOKENS) return null;

  const episode = [];
  if (vague) {
    episode.push({ role: "user", content: pick(pack.vague) });
    const qKeys = ["kind", "goal", pick(["level", "days", "limits"])];
    const qs = qKeys.map((k) => pack.clarifyQ[k]);
    const list = rng() < 0.5 ? qs.map((q, i) => `${i + 1}. ${q}`).join("\n") : qs.map((q) => `- ${q}`).join("\n");
    episode.push({ role: "assistant", content: `${pick(pack.clarifyIntro)}\n${list}` });
    const tpl = pick(kind === "train" ? pack.clarifyAnswer : pack.clarifyAnswerFood);
    episode.push({ role: "user", content: tidy(fill(tpl, { ...vars, kind: pack.kindWord[kind] })) });
  } else {
    episode.push({ role: "user", content: tidy(fill(pick(kind === "train" ? pack.reqTrain : pack.reqFood), vars)) });
  }
  episode.push({ role: "assistant", content: planText });

  const savePhrases = rng() < 0.5 ? pack.save.generic : (kind === "train" ? pack.save.train : pack.save.food);
  episode.push({ role: "user", content: pick(savePhrases) });
  episode.push({ role: "assistant", content: call, tool: toolName });

  return {
    scenario: `${vague ? "vague" : "direct"}_${kind}_plan_save`,
    episode,
    retryVariant: true,
  };
}

function saveWithoutPlan(lang) {
  const pack = PACKS[lang];
  return {
    scenario: "save_without_plan",
    episode: [
      { role: "user", content: pick(pack.saveFirst) },
      { role: "assistant", content: pick(pack.saveNoPlan) },
    ],
  };
}

function smalltalk(lang) {
  const [user, assistant] = pick(PACKS[lang].smalltalk);
  return { scenario: "smalltalk", episode: [{ role: "user", content: user }, { role: "assistant", content: assistant }] };
}

function persona(pregnant) {
  const female = pregnant || rng() < 0.5;
  const height = female ? randInt(155, 178) : randInt(166, 195);
  const bmi = 17.5 + rng() * 16;
  const weight = Math.round(bmi * (height / 100) ** 2 * 10) / 10;
  return {
    age: pregnant ? randInt(20, 42) : randInt(18, 72),
    weight_kg: weight,
    height_cm: height,
    sex: female ? "female" : "male",
    pregnancy_status: pregnant,
    active_calories_burned: randInt(80, 900),
    basal_energy_burned: randInt(1300, 2100),
    exercise_minutes: randInt(0, 120),
    stand_hours: randInt(2, 14),
    sleep_duration_hours: Math.round((4 + rng() * 5) * 10) / 10,
    hrv_ms: randInt(18, 95),
    resting_heart_rate_bpm: randInt(44, 95),
  };
}

function healthDirect(lang) {
  const pack = PACKS[lang];
  const H = pack.health;
  const pregnant = rng() < 0.06;
  const d = persona(pregnant);
  const focus = pregnant ? pick(["bmi", "summary"]) : pick(["sleep", "recovery", "activity", "bmi", "rhr", "summary", "sleep", "recovery"]);
  const sleepIdx = d.sleep_duration_hours < 6 ? 0 : d.sleep_duration_hours < 7 ? 1 : 2;
  const bmi = Math.round((d.weight_kg / (d.height_cm / 100) ** 2) * 10) / 10;
  const vars = {
    sleep: num(d.sleep_duration_hours), hrv: d.hrv_ms, rhr: d.resting_heart_rate_bpm,
    ex: d.exercise_minutes, stand: d.stand_hours, act: d.active_calories_burned,
    w: num(d.weight_kg), h: d.height_cm, bmi: num(bmi),
    rating: H.sleepRating[sleepIdx], advice: H.sleepAdvice[sleepIdx],
    cat: H.bmiCat[bmi < 18.5 ? 0 : bmi < 25 ? 1 : bmi < 30 ? 2 : 3],
    rec: H.recAdvice[sleepIdx === 0 ? 0 : sleepIdx === 2 && d.resting_heart_rate_bpm < 70 ? 1 : 2],
    adv: focus === "activity" ? H.actAdvice[d.exercise_minutes < 30 ? 0 : 1]
      : H.rhrAdvice[d.resting_heart_rate_bpm < 50 ? 0 : d.resting_heart_rate_bpm <= 85 ? 1 : 2],
  };
  const answerTpl = pregnant ? H.pregnant : H[focus];
  return {
    scenario: pregnant ? "health_pregnant" : `health_${focus}`,
    episode: [
      { role: "user", content: pick(H.q[focus]) },
      { role: "assistant", content: toolBlock("get_user_health_data", {}), tool: "get_user_health_data" },
      { role: "tool", content: healthPayload(d) },
      { role: "assistant", content: tidy(fill(answerTpl, vars)) },
    ],
  };
}

// ---------- assembly ----------

const SCENARIOS = [
  { weight: 15, build: (l) => planFlow(l, "food", false) },
  { weight: 15, build: (l) => planFlow(l, "train", false) },
  { weight: 10, build: (l) => planFlow(l, "food", true) },
  { weight: 10, build: (l) => planFlow(l, "train", true) },
  { weight: 10, build: (l) => saveWithoutPlan(l) },
  { weight: 36, build: (l) => healthDirect(l) },
  { weight: 4, build: (l) => smalltalk(l) },
];

function pickScenario() {
  const total = SCENARIOS.reduce((s, x) => s + x.weight, 0);
  let r = rng() * total;
  for (const s of SCENARIOS) {
    if ((r -= s.weight) < 0) return s;
  }
  return SCENARIOS[0];
}

// The app's retry message is English for every language.
const RETRY_TEXT =
  "The user wants the plan discussed above to be saved. Reply now ONLY with one tool block (save_food_plan or save_training_plan) containing that plan. No other text.";

function rowsFromEpisode(lang, base, idx) {
  const rows = expandEpisode(lang, base.episode, {
    idPrefix: `TS_${base.scenario}_${lang}_${idx}`,
    scenario: base.scenario,
    source: "template",
    useRag: USE_RAG,
  });
  if (!base.retryVariant) return rows;
  // The app re-asks once with an extra system message when the model claimed "saved" without a tool call.
  const extra = [];
  for (const row of rows) {
    if (!row.messages.at(-1).content.startsWith("```tool") || row.scenario.endsWith("_retry") || rng() >= 0.3) continue;
    const retry = structuredClone(row.messages);
    retry.splice(retry.length - 1, 0, { role: "system", content: RETRY_TEXT });
    extra.push({ ...row, id: `${row.id}_retry`, scenario: `${base.scenario}_retry`, messages: retry });
  }
  return [...rows, ...extra];
}

const rows = [];
const seen = new Set();
for (const lang of LANGS) {
  let made = 0;
  let attempts = 0;
  while (made < PER_LANG && attempts < PER_LANG * 30) {
    attempts++;
    const base = pickScenario().build(lang);
    if (!base) continue;
    const key = JSON.stringify(base.episode);
    if (seen.has(key)) continue;
    seen.add(key);
    rows.push(...rowsFromEpisode(lang, base, made));
    made++;
  }
}

// final de-dup on identical (system, history, target) rows
const unique = [];
const rowSeen = new Set();
for (const r of rows) {
  const k = JSON.stringify(r.messages);
  if (rowSeen.has(k)) continue;
  rowSeen.add(k);
  unique.push(r);
}

writeJsonl(OUT, unique);

const byScenario = {};
let toolRows = 0;
let toolChars = 0;
for (const r of unique) {
  byScenario[r.scenario] = (byScenario[r.scenario] || 0) + 1;
  const last = r.messages.at(-1).content;
  if (last.startsWith("```tool")) {
    toolRows++;
    toolChars += last.length;
  }
}
console.log(`wrote ${unique.length} rows -> ${path.relative(ROOT, OUT)}`);
console.log(`tool-call target rows: ${toolRows} (avg ~${Math.round(toolChars / Math.max(1, toolRows) / 3)} tokens)`);
console.log(byScenario);
