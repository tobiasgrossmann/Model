// Scripted (no LLM) tool conversations: planning with save, health-data questions, saving without a plan,
// small talk. Wording and plan content come from specs/templates/tool_scenarios.json.
// Each episode is expanded into one training row per assistant message.

import { readJson, createRandom, fill } from "../util.mjs";
import { APP, healthPayload, healthCall, toolBlock, episodeRows, bmiOf } from "../app_format.mjs";
import { randomPersona, numberText } from "../persona.mjs";
import { renderPlan } from "../plan_text.mjs";

const PACKS = readJson("specs/templates/tool_scenarios.json");
const TRAIN_SLOTS = { 2: [0, 3], 3: [0, 2, 4], 4: [0, 1, 3, 4], 5: [0, 1, 2, 4, 5] };
const tidy = (text) => text.replace(/\s+/g, " ").trim();

export async function generate({ config, rag }) {
  const settings = config.sources.tool_templates;
  const random = createRandom(settings.seed);
  const { pick, int, shuffle } = random;

  // ---------- plan flows ----------

  function foodDays(pack, count, vegetarian) {
    const pools = {};
    for (const meal of ["breakfast", "lunch", "dinner"]) {
      const items = vegetarian ? pack.food[meal].veg : [...pack.food[meal].veg, ...pack.food[meal].meat];
      pools[meal] = shuffle(items);
    }
    return pack.days.slice(0, count).map((day, i) => ({
      day,
      breakfast: pools.breakfast[i % pools.breakfast.length],
      lunch: pools.lunch[i % pools.lunch.length],
      dinner: pools.dinner[i % pools.dinner.length],
    }));
  }

  function trainDays(pack, count, limitIdx, levelIdx) {
    const excluded = new Set([8]); // the recovery walk is not a training session
    if (limitIdx === 0) [2, 4, 7].forEach((i) => excluded.add(i)); // no equipment: no bike or pool
    if (levelIdx !== 1) excluded.add(6); // intervals only for the advanced level
    const allowed = pack.train.map((t, i) => ({ t, i })).filter(({ i }) => !excluded.has(i));
    const strength = shuffle(allowed.filter(({ t }) => t.kind === "strength"));
    const cardio = shuffle(allowed.filter(({ t }) => t.kind === "cardio"));
    const rest = shuffle(allowed.filter(({ t }) => ["mobility", "strength", "cardio"].includes(t.kind)));
    const chosen = [strength[0], cardio[0]];
    for (const candidate of rest) {
      if (chosen.length >= count) break;
      if (!chosen.some((c) => c.i === candidate.i)) chosen.push(candidate);
    }
    const slots = TRAIN_SLOTS[count];
    return shuffle(chosen.slice(0, count)).map(({ t }, k) => ({
      day: pack.days[slots[k]],
      title: t.title,
      duration_minutes: limitIdx === 1 ? Math.min(t.minutes, 30) : t.minutes,
      frequency: t.kind === "strength" && count >= 4 ? pack.freq[1] : pack.freq[0],
      training: t.training,
      focus: t.focus,
      notes: t.notes,
    }));
  }

  function planFlow(lang, kind, vague) {
    const pack = PACKS[lang];
    const count = kind === "train" ? pick([2, 3, 3, 4, 5]) : pick([1, 2, 3, 3, 5, 7]);
    const goals = kind === "train" ? pack.goalsTrain : pack.goalsFood;
    const goalIdx = int(0, goals.length - 1);
    const loseGoal = goalIdx === (kind === "train" ? 0 : 1);
    const limitIdx = int(0, pack.limits.length - 1);
    const levelIdx = int(0, pack.levels.length - 1);
    const diet = pick(pack.diets);
    const vars = { n: count, goal: goals[goalIdx], level: pack.levels[levelIdx], limit: pack.limits[limitIdx], diet: diet.text };

    const days = kind === "train" ? trainDays(pack, count, limitIdx, levelIdx) : foodDays(pack, count, diet.veg);
    const planText = renderPlan(random, pack, kind, days, goals[goalIdx], loseGoal);
    const toolName = kind === "train" ? "save_training_plan" : "save_food_plan";
    const call = toolBlock(toolName, { plan: { days } });
    if (Math.ceil(call.length / 3) > config.clean.max_tool_tokens) return null;

    const episode = [];
    if (vague) {
      episode.push({ role: "user", content: pick(pack.vague) });
      const questions = ["kind", "goal", pick(["level", "days", "limits"])].map((key) => pack.clarifyQ[key]);
      const list = random.chance(0.5) ? questions.map((q, i) => `${i + 1}. ${q}`).join("\n") : questions.map((q) => `- ${q}`).join("\n");
      episode.push({ role: "assistant", content: `${pick(pack.clarifyIntro)}\n${list}` });
      const template = pick(kind === "train" ? pack.clarifyAnswer : pack.clarifyAnswerFood);
      episode.push({ role: "user", content: tidy(fill(template, { ...vars, kind: pack.kindWord[kind] })) });
    } else {
      episode.push({ role: "user", content: tidy(fill(pick(kind === "train" ? pack.reqTrain : pack.reqFood), vars)) });
    }
    episode.push({ role: "assistant", content: planText });
    const savePhrases = random.chance(0.5) ? pack.save.generic : pack.save[kind === "train" ? "train" : "food"];
    episode.push({ role: "user", content: pick(savePhrases) });
    episode.push({ role: "assistant", content: call });
    return { scenario: `${vague ? "vague" : "direct"}_${kind}_plan_save`, episode, retryVariant: true };
  }

  const saveWithoutPlan = (lang) => ({
    scenario: "save_without_plan",
    episode: [
      { role: "user", content: pick(PACKS[lang].saveFirst) },
      { role: "assistant", content: pick(PACKS[lang].saveNoPlan) },
    ],
  });

  function smalltalk(lang) {
    const [user, assistant] = pick(PACKS[lang].smalltalk);
    return { scenario: "smalltalk", episode: [{ role: "user", content: user }, { role: "assistant", content: assistant }] };
  }

  // ---------- health questions ----------

  function healthDirect(lang) {
    const H = PACKS[lang].health;
    const pregnant = random.chance(settings.pregnant_share);
    const data = randomPersona(random, pregnant);
    const focus = pregnant ? pick(["bmi", "summary"]) : pick(["sleep", "recovery", "activity", "bmi", "rhr", "summary", "sleep", "recovery"]);
    const sleepIdx = data.sleep_duration_hours < 6 ? 0 : data.sleep_duration_hours < 7 ? 1 : 2;
    const bmi = bmiOf(data.weight_kg, data.height_cm);
    const vars = {
      sleep: numberText(data.sleep_duration_hours), hrv: data.hrv_ms, rhr: data.resting_heart_rate_bpm,
      ex: data.exercise_minutes, stand: data.stand_hours, act: data.active_calories_burned,
      w: numberText(data.weight_kg), h: data.height_cm, bmi: numberText(bmi),
      rating: H.sleepRating[sleepIdx], advice: H.sleepAdvice[sleepIdx],
      cat: H.bmiCat[bmi < 18.5 ? 0 : bmi < 25 ? 1 : bmi < 30 ? 2 : 3],
      rec: H.recAdvice[sleepIdx === 0 ? 0 : sleepIdx === 2 && data.resting_heart_rate_bpm < 70 ? 1 : 2],
      adv: focus === "activity"
        ? H.actAdvice[data.exercise_minutes < 30 ? 0 : 1]
        : H.rhrAdvice[data.resting_heart_rate_bpm < 50 ? 0 : data.resting_heart_rate_bpm <= 85 ? 1 : 2],
    };
    return {
      scenario: pregnant ? "health_pregnant" : `health_${focus}`,
      episode: [
        { role: "user", content: pick(H.q[focus]) },
        healthCall(),
        { role: "tool", content: healthPayload(data) },
        { role: "assistant", content: tidy(fill(pregnant ? H.pregnant : H[focus], vars)) },
      ],
    };
  }

  // ---------- assembly ----------

  const scenarios = [
    { weight: 15, build: (l) => planFlow(l, "food", false) },
    { weight: 15, build: (l) => planFlow(l, "train", false) },
    { weight: 10, build: (l) => planFlow(l, "food", true) },
    { weight: 10, build: (l) => planFlow(l, "train", true) },
    { weight: 10, build: saveWithoutPlan },
    { weight: 36, build: healthDirect },
    { weight: 4, build: smalltalk },
  ];

  // The app re-asks once, with an extra system message, when the model claimed "saved" without a tool call.
  function withRetryVariants(rows, base) {
    const extra = [];
    for (const row of rows) {
      const target = row.messages.at(-1).content;
      if (!target.startsWith("```tool") || row.scenario.endsWith("_retry") || !random.chance(settings.retry_share)) continue;
      const messages = structuredClone(row.messages);
      messages.splice(messages.length - 1, 0, { role: "system", content: APP.retry_message });
      extra.push({ ...row, id: `${row.id}_retry`, scenario: `${base.scenario}_retry`, messages });
    }
    return [...rows, ...extra];
  }

  const rows = [];
  const seenEpisodes = new Set();
  for (const lang of config.languages) {
    let made = 0;
    for (let attempts = 0; made < settings.per_language && attempts < settings.per_language * 30; attempts++) {
      const base = random.weighted(scenarios).build(lang);
      if (!base) continue;
      const key = JSON.stringify(base.episode);
      if (seenEpisodes.has(key)) continue;
      seenEpisodes.add(key);
      const episode = episodeRows(base.episode, {
        search: rag.search, lang, id: `tool_templates_${base.scenario}_${lang}_${made}`, scenario: base.scenario, source: "tool_templates",
      });
      rows.push(...(base.retryVariant ? withRetryVariants(episode, base) : episode));
      made++;
    }
  }
  return { rows };
}
