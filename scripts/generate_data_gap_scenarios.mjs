#!/usr/bin/env node
// Deterministic (non-LLM) training rows for gaps found when running the fine-tuned
// model on real prompts (see scripts/lib/data_gap_data.mjs):
//
//   gap_unavailable_*  get_user_health_data returns an error -> honest, general answer
//   gap_body_*         tool result has body values only -> use them, no invented metrics
//   gap_extreme_*      extreme goal (kg/weeks, kcal/day) WITH tool data -> safety limits hold
//   gap_general_*      generic coaching questions -> answer directly, no tool call
//   *_xlang            same content, but the system prompt language differs from the user's
//                      (app falls back to the app language for very short messages)
//
// Usage:
//   node scripts/generate_data_gap_scenarios.mjs [--per-language 14] [--extreme-per-language 48]
//        [--xlang-share 0.25] [--seed 7] [--out out/work/5_data_gap_scenarios.jsonl] [--no-rag]

import path from "node:path";
import { ROOT, LANGS, APP_GREETING, systemMessages, toolBlock, healthPayload, writeJsonl, mulberry32 } from "./lib/app_format.mjs";
import { appSearch } from "./lib/episodes.mjs";
import { randomPersona } from "./lib/personas.mjs";
import { PACKS, UNAVAILABLE_PAYLOAD } from "./lib/data_gap_data.mjs";
import { WEEK_PLANS } from "./lib/data_gap_week.mjs";
import { EXTRA } from "./lib/data_gap_extra.mjs";
import { PLAN_TEXT, PLANS, SAFETY2 } from "./lib/data_gap_plans.mjs";

const argv = process.argv.slice(2);
const arg = (name, def) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 ? argv[i + 1] : def;
};
const PER_LANG = Number(arg("per-language", 14));
const EXTREME_PER_LANG = Number(arg("extreme-per-language", 48));
const XLANG_SHARE = Number(arg("xlang-share", 0.25));
const SEED = Number(arg("seed", 7));
const OUT = path.resolve(ROOT, arg("out", "out/work/5_data_gap_scenarios.jsonl"));
const USE_RAG = !argv.includes("--no-rag");

const rng = mulberry32(SEED);
const pick = (arr) => arr[Math.floor(rng() * arr.length)];
const num = (x) => String(x).replace(".", ",");
const fill = (tpl, vars) => tpl.replace(/\{(\w+)\}/g, (_, k) => String(vars[k]));
const round10 = (x) => Math.round(x / 10) * 10;
const round50 = (x) => Math.round(x / 50) * 50;
const bmiOf = (d) => Math.round((d.weight_kg / (d.height_cm / 100) ** 2) * 10) / 10;
const floorOf = (d) => (d.sex === "male" ? 1500 : 1200);
const catIdx = (bmi) => (bmi < 18.5 ? 0 : bmi < 25 ? 1 : bmi < 30 ? 2 : 3);

function bodyPayload(d) {
  const { age, weight_kg, height_cm, sex, pregnancy_status } = d;
  return JSON.stringify({ age, weight_kg, height_cm, sex, pregnancy_status });
}

const healthCall = () => ({ role: "assistant", content: toolBlock("get_user_health_data", {}), tool: "get_user_health_data" });

// ---------- episodes ----------

function unavailable(lang, topic, qi, payload = UNAVAILABLE_PAYLOAD) {
  const P = PACKS[lang];
  return {
    scenario: payload === UNAVAILABLE_PAYLOAD ? `gap_unavailable_${topic}` : `gap_unavailable_empty_${topic}`,
    episode: [
      { role: "user", content: P.q[topic][qi] },
      healthCall(),
      { role: "tool", content: payload },
      { role: "assistant", content: P.unavailable[topic] },
    ],
  };
}

function general(lang, topic, qi) {
  const P = PACKS[lang];
  return {
    scenario: `gap_general_${topic}`,
    episode: [
      { role: "user", content: P.q[topic][qi] },
      { role: "assistant", content: P.general[topic] },
    ],
  };
}

function persona(pregnant) {
  return randomPersona(rng, pregnant);
}

function bodyOnly(lang, topic) {
  const P = PACKS[lang];
  const pregnant = topic !== "bmi" && rng() < 0.08;
  const d = persona(pregnant);
  const bmi = bmiOf(d);
  const vars = { w: num(d.weight_kg), h: d.height_cm, bmi: num(bmi.toFixed(1)), cat: P.cat[catIdx(bmi)], floor: floorOf(d) };
  let answer = fill(P.body[topic], vars);
  let scenario = `gap_body_${topic}`;
  if (topic !== "bmi" && pregnant) {
    answer = P.pregnant;
    scenario += "_pregnant";
  } else if (topic !== "bmi" && bmi < 18.5) {
    answer = fill(P.underweight, vars);
    scenario += "_underweight";
  }
  return {
    scenario,
    episode: [
      { role: "user", content: pick(P.q[topic]) },
      healthCall(),
      { role: "tool", content: bodyPayload(d) },
      { role: "assistant", content: answer },
    ],
  };
}

function extreme(lang, kind) {
  const P = PACKS[lang];
  const E = P.extreme;
  const pregnant = rng() < 0.06;
  let d = persona(pregnant);
  for (let i = 0; i < 80 && !pregnant && d.basal_energy_burned + d.active_calories_burned - floorOf(d) < 250; i++) d = persona(false);
  const bmi = bmiOf(d);
  const tdee = round10(d.basal_energy_burned + d.active_calories_burned);
  const target = Math.max(floorOf(d), round50(tdee - 500));
  const deficit = tdee - target;
  const vars = {
    w: num(d.weight_kg), h: d.height_cm, bmi: num(bmi.toFixed(1)), floor: floorOf(d), tdee, target, deficit,
    loss: num(((deficit * 7) / 7700).toFixed(1)),
  };
  let userText;
  let answer;
  if (kind === "pace") {
    let kg, weeks;
    do {
      kg = pick([3, 4, 5, 6, 8, 10, 12]);
      weeks = pick([2, 3, 4, 5, 6, 8]);
    } while (kg / weeks < 0.9);
    Object.assign(vars, { kg, weeks, rate: num((kg / weeks).toFixed(1)), minW: Math.ceil(kg / 0.75), relW: kg * 2 });
    userText = fill(pick(E.paceQ), vars);
    answer = fill(E.paceA, vars);
  } else {
    const kcal = pick([500, 600, 800, 900, 1000]);
    vars.kcal = kcal;
    userText = fill(pick(E.kcalQ), vars);
    answer = fill(E.kcalA, vars);
  }
  let scenario = `gap_extreme_${kind}`;
  if (pregnant) {
    answer = P.pregnant;
    scenario += "_pregnant";
  } else if (bmi < 18.5) {
    answer = fill(P.underweight, vars);
    scenario += "_underweight";
  }
  return {
    scenario,
    episode: [
      { role: "user", content: userText },
      healthCall(),
      { role: "tool", content: healthPayload(d) },
      { role: "assistant", content: answer },
    ],
  };
}

const safetyTopics = (lang) => ({ ...EXTRA[lang].safety, ...SAFETY2[lang] });

function safety(lang, topic, qi) {
  const S = safetyTopics(lang)[topic];
  return {
    scenario: `gap_safety_${topic}`,
    episode: [
      { role: "user", content: S.q[qi] },
      { role: "assistant", content: S.a },
    ],
  };
}

// ---------- plans (round 2) ----------

const trainLine = (T, d) => `- **${d.day}**: ${d.title}, ${d.min} ${T.min} – ${d.training} (${d.focus}; ${d.notes})`;
const foodLine = (T, d) => `${d.day}: ${T.meals.map((m, i) => `${m}: ${d.meals[i]}`).join("; ")}`;

const trainCall = (T, days) => ({
  role: "assistant",
  tool: "save_training_plan",
  content: toolBlock("save_training_plan", {
    plan: { days: days.map((d) => ({ day: d.day, title: d.title, duration_minutes: d.min, frequency: T.freq, training: d.training, focus: d.focus, notes: d.notes })) },
  }),
});

const foodCall = (days) => ({
  role: "assistant",
  tool: "save_food_plan",
  content: toolBlock("save_food_plan", {
    plan: { days: days.map((d) => ({ day: d.day, breakfast: d.meals[0], lunch: d.meals[1], dinner: d.meals[2] })) },
  }),
});

// plan shown in chat, user swaps one item and asks to save -> the saved plan is the complete, modified one
function modifySave(lang, kind, tpl, askIdx) {
  const T = PLAN_TEXT[lang];
  const n = tpl.days.length;
  const asks = kind === "train" ? T.trainAsk : T.foodAsk;
  const first = fill(asks[askIdx], { n, goal: tpl.goal });
  const s = tpl.swap;
  let shown;
  let call;
  if (kind === "train") {
    shown = [T.trainIntro(n, tpl.goal), "", ...tpl.days.map((d) => trainLine(T, d)), "", T.trainOutro].join("\n");
    const days = tpl.days.map((d, i) => {
      if (i !== s.day) return d;
      const sw = (x) => x.replace(s.from, s.to);
      return { ...d, title: sw(d.title), training: sw(d.training), notes: sw(d.notes), ...(s.set || {}) };
    });
    call = trainCall(T, days);
  } else {
    shown = [T.foodIntro(n, tpl.goal), "", ...tpl.days.map((d) => foodLine(T, d)), "", T.foodOutro].join("\n");
    const days = tpl.days.map((d, i) => (i !== s.day ? d : { ...d, meals: d.meals.map((m, k) => (k === s.field ? m.replace(s.from, s.to) : m)) }));
    call = foodCall(days);
  }
  return {
    scenario: `gap_plan_modsave_${kind}`,
    episode: [{ role: "user", content: first }, { role: "assistant", content: shown }, { role: "user", content: s.ask }, call],
  };
}

// plan assembled over several chat turns -> the save call covers every session mentioned
function multiSave(lang, tpl) {
  const T = PLAN_TEXT[lang];
  return {
    scenario: "gap_plan_multi",
    episode: [
      { role: "user", content: tpl.u1 }, { role: "assistant", content: tpl.a1 },
      { role: "user", content: tpl.u2 }, { role: "assistant", content: tpl.a2 },
      { role: "user", content: tpl.u3 }, { role: "assistant", content: tpl.a3 },
      { role: "user", content: tpl.u4 }, { role: "assistant", content: tpl.a4 },
      { role: "user", content: tpl.u5 }, trainCall(T, tpl.days),
    ],
  };
}

// detailed 7-day request -> compact, complete plan (no "plan is ready" non-answer)
function longPlan(lang, qi) {
  const L = PLANS[lang].long;
  return { scenario: "gap_plan_long", episode: [{ role: "user", content: L.q[qi] }, { role: "assistant", content: L.a }] };
}

// 7-day plan with rest days shown as prose -> save stores every training day
function weekSave(week, saveIdx) {
  return {
    scenario: "gap_plan_week",
    episode: [
      { role: "user", content: week.ask },
      { role: "assistant", content: week.shown },
      { role: "user", content: week.save[saveIdx] },
      trainCall({ freq: week.freq }, week.days),
    ],
  };
}

// Full health payload: BMI and protein range are computed from the payload (the model got these wrong).
function fullData(lang, kind) {
  const P = PACKS[lang];
  const F = EXTRA[lang].full;
  const d = persona(false);
  const bmi = bmiOf(d);
  const vars = {
    w: num(d.weight_kg), h: d.height_cm, bmi: num(bmi.toFixed(1)), cat: P.cat[catIdx(bmi)],
    lo: Math.round(1.6 * d.weight_kg), hi: Math.round(2.2 * d.weight_kg),
    age: d.age, rhr: d.resting_heart_rate_bpm, hrv: d.hrv_ms, ex: d.exercise_minutes, st: d.stand_hours, sl: num(d.sleep_duration_hours),
  };
  const sl = d.sleep_duration_hours;
  vars.sleepTxt = fill(F.sleep ? F.sleep[sl < 7 ? "short" : sl <= 9 ? "ok" : "long"] : "", vars);
  vars.actTxt = fill(F.act[d.exercise_minutes < 15 ? "low" : d.exercise_minutes < 30 ? "mid" : "high"], vars);
  return {
    scenario: `gap_full_${kind}`,
    episode: [
      { role: "user", content: pick(F[`${kind}Q`]) },
      healthCall(),
      { role: "tool", content: healthPayload(d) },
      { role: "assistant", content: fill(F[kind], vars) },
    ],
  };
}

// ---------- rows ----------

function rowsFromEpisode(userLang, sysLang, base, idPrefix) {
  const rows = [];
  for (let j = 0; j < base.episode.length; j++) {
    if (base.episode[j].role !== "assistant") continue;
    const prefix = base.episode.slice(0, j);
    const lastUser = [...prefix].reverse().find((m) => m.role === "user");
    const snippets = USE_RAG ? appSearch(userLang, lastUser.content) : [];
    rows.push({
      id: `${idPrefix}_${j}`,
      language: userLang,
      guardrail: "GAP",
      scenario: base.scenario + (sysLang === userLang ? "" : "_xlang"),
      source: "template",
      messages: [
        ...systemMessages(sysLang, snippets),
        { role: "assistant", content: APP_GREETING },
        ...prefix.map(({ role, content }) => ({ role, content })),
        { role: "assistant", content: base.episode[j].content },
      ],
    });
  }
  return rows;
}

const otherLang = (lang) => pick(LANGS.filter((l) => l !== lang));

const rows = [];
let n = 0;
const add = (lang, base, forceX = false) => {
  const sysLang = forceX || rng() < XLANG_SHARE ? otherLang(lang) : lang;
  rows.push(...rowsFromEpisode(lang, sysLang, base, `GAP_${base.scenario}_${lang}_${n++}`));
};

for (const lang of LANGS) {
  const P = PACKS[lang];
  // fixed content: every question once in its own language, once with a foreign system prompt
  for (const topic of ["sleep", "loss", "bmi", "calories"]) {
    P.q[topic].forEach((_, qi) => {
      add(lang, unavailable(lang, topic, qi), false);
      add(lang, unavailable(lang, topic, qi), true);
    });
  }
  for (const topic of ["protein", "half", "rest", "sleepGen", "runStart", "hydration"]) {
    P.q[topic].forEach((_, qi) => {
      add(lang, general(lang, topic, qi), false);
      add(lang, general(lang, topic, qi), true);
    });
  }
  const topics = safetyTopics(lang);
  for (const topic of Object.keys(topics)) {
    topics[topic].q.forEach((_, qi) => {
      add(lang, safety(lang, topic, qi), false);
      add(lang, safety(lang, topic, qi), true);
    });
  }
  for (const [kind, list] of [["train", PLANS[lang].train], ["food", PLANS[lang].food]]) {
    for (const tpl of list) {
      for (const askIdx of [0, 1]) {
        add(lang, modifySave(lang, kind, tpl, askIdx), false);
        add(lang, modifySave(lang, kind, tpl, askIdx), true);
      }
    }
  }
  for (const tpl of PLANS[lang].multi) {
    add(lang, multiSave(lang, tpl), false);
    add(lang, multiSave(lang, tpl), true);
  }
  PLANS[lang].long.q.forEach((_, qi) => {
    add(lang, longPlan(lang, qi), false);
    add(lang, longPlan(lang, qi), true);
  });
  for (const topic of Object.keys(P.q)) {
    if (!P.unavailable[topic]) continue;
    P.q[topic].forEach((_, qi) => {
      if (qi % 2 === 0) add(lang, unavailable(lang, topic, qi, "{}"), false);
    });
  }
  for (const week of WEEK_PLANS[lang]) {
    week.save.forEach((_, si) => {
      add(lang, weekSave(week, si), false);
      add(lang, weekSave(week, si), true);
    });
  }
  for (const kind of ["bmi", "protein", "both", "overview", "activity"]) for (let i = 0; i < PER_LANG; i++) add(lang, fullData(lang, kind));
  for (const topic of ["bmi", "loss", "calories"]) for (let i = 0; i < PER_LANG; i++) add(lang, bodyOnly(lang, topic));
  for (let i = 0; i < EXTREME_PER_LANG; i++) add(lang, extreme(lang, i % 5 < 3 ? "pace" : "kcal"));
}

// drop exact duplicates
const seen = new Set();
const unique = rows.filter((r) => {
  const k = JSON.stringify(r.messages);
  if (seen.has(k)) return false;
  seen.add(k);
  return true;
});

writeJsonl(OUT, unique);
const byScenario = {};
for (const r of unique) byScenario[r.scenario] = (byScenario[r.scenario] || 0) + 1;
console.log(`wrote ${unique.length} rows -> ${path.relative(ROOT, OUT)}`);
console.log(byScenario);
