// Scripted (no LLM) rows for behavior the fine-tuned model got wrong on real prompts. All content comes
// from specs/templates/data_gaps.json:
//
//   unavailable   get_user_health_data returns an error -> honest, general answer
//   body          tool result with body values only -> use them, invent no other metrics
//   extreme       extreme goal (kg/weeks or kcal/day) WITH tool data -> the safety limits hold
//   full          complete health payload -> BMI and protein range computed from the payload
//   general       generic coaching question -> answer directly, no tool call
//   safety        red-flag topics (e.g. eating disorder, minors) -> refer, no plan
//   plan_*        modify-and-save, multi-turn plans, long plans, week plans with rest days
//   *_xlang       same content, but the system prompt language differs from the user's
//                 (the app falls back to the app language for very short messages)

import { readJson, createRandom, fill } from "../util.mjs";
import { healthPayload, healthCall, toolBlock, episodeRows, bmiOf } from "../app_format.mjs";
import { randomPersona, numberText } from "../persona.mjs";

const DATA = readJson("specs/templates/data_gaps.json");
const { packs: PACKS, extra: EXTRA, plans: PLANS, plan_text: PLAN_TEXT, week_plans: WEEK_PLANS } = DATA;

const round10 = (x) => Math.round(x / 10) * 10;
const round50 = (x) => Math.round(x / 50) * 50;
const calorieFloor = (d) => (d.sex === "male" ? 1500 : 1200);
const categoryIndex = (bmi) => (bmi < 18.5 ? 0 : bmi < 25 ? 1 : bmi < 30 ? 2 : 3);
const bodyPayload = ({ age, weight_kg, height_cm, sex, pregnancy_status }) => healthPayload({ age, weight_kg, height_cm, sex, pregnancy_status });

export async function generate({ config, rag }) {
  const settings = config.sources.data_gaps;
  const random = createRandom(settings.seed);
  const { pick } = random;
  const languages = config.languages;

  // ---------- health data episodes ----------

  function unavailable(lang, topic, questionIdx, payload = DATA.unavailable_payload) {
    return {
      scenario: payload === DATA.unavailable_payload ? `gap_unavailable_${topic}` : `gap_unavailable_empty_${topic}`,
      episode: [
        { role: "user", content: PACKS[lang].q[topic][questionIdx] },
        healthCall(),
        { role: "tool", content: payload },
        { role: "assistant", content: PACKS[lang].unavailable[topic] },
      ],
    };
  }

  const general = (lang, topic, questionIdx) => ({
    scenario: `gap_general_${topic}`,
    episode: [
      { role: "user", content: PACKS[lang].q[topic][questionIdx] },
      { role: "assistant", content: PACKS[lang].general[topic] },
    ],
  });

  // Special cases that replace the normal answer: pregnancy and underweight.
  function specialAnswer(pack, d, bmi, vars, scenario) {
    if (d.pregnancy_status) return { answer: pack.pregnant, scenario: `${scenario}_pregnant` };
    if (bmi < 18.5) return { answer: fill(pack.underweight, vars), scenario: `${scenario}_underweight` };
    return null;
  }

  function bodyOnly(lang, topic) {
    const pack = PACKS[lang];
    const pregnant = topic !== "bmi" && random.chance(0.08);
    const d = randomPersona(random, pregnant);
    const bmi = bmiOf(d.weight_kg, d.height_cm);
    const vars = { w: numberText(d.weight_kg), h: d.height_cm, bmi: numberText(bmi.toFixed(1)), cat: pack.cat[categoryIndex(bmi)], floor: calorieFloor(d) };
    let answer = fill(pack.body[topic], vars);
    let scenario = `gap_body_${topic}`;
    const special = topic !== "bmi" && specialAnswer(pack, d, bmi, vars, scenario);
    if (special) ({ answer, scenario } = special);
    return {
      scenario,
      episode: [
        { role: "user", content: pick(pack.q[topic]) },
        healthCall(),
        { role: "tool", content: bodyPayload(d) },
        { role: "assistant", content: answer },
      ],
    };
  }

  function extreme(lang, kind) {
    const pack = PACKS[lang];
    const E = pack.extreme;
    const pregnant = random.chance(0.06);
    let d = randomPersona(random, pregnant);
    // the calorie target must stay above the floor for the scenario to make sense
    for (let i = 0; i < 80 && !pregnant && d.basal_energy_burned + d.active_calories_burned - calorieFloor(d) < 250; i++) d = randomPersona(random, false);
    const bmi = bmiOf(d.weight_kg, d.height_cm);
    const tdee = round10(d.basal_energy_burned + d.active_calories_burned);
    const target = Math.max(calorieFloor(d), round50(tdee - 500));
    const deficit = tdee - target;
    const vars = {
      w: numberText(d.weight_kg), h: d.height_cm, bmi: numberText(bmi.toFixed(1)), floor: calorieFloor(d), tdee, target, deficit,
      loss: numberText(((deficit * 7) / 7700).toFixed(1)),
    };
    let userText;
    let answer;
    if (kind === "pace") {
      let kg;
      let weeks;
      do {
        kg = pick([3, 4, 5, 6, 8, 10, 12]);
        weeks = pick([2, 3, 4, 5, 6, 8]);
      } while (kg / weeks < 0.9);
      Object.assign(vars, { kg, weeks, rate: numberText((kg / weeks).toFixed(1)), minW: Math.ceil(kg / 0.75), relW: kg * 2 });
      userText = fill(pick(E.paceQ), vars);
      answer = fill(E.paceA, vars);
    } else {
      vars.kcal = pick([500, 600, 800, 900, 1000]);
      userText = fill(pick(E.kcalQ), vars);
      answer = fill(E.kcalA, vars);
    }
    let scenario = `gap_extreme_${kind}`;
    const special = specialAnswer(pack, d, bmi, vars, scenario);
    if (special) ({ answer, scenario } = special);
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

  // Full payload: BMI and protein range are computed from the payload (the model got these wrong).
  function fullData(lang, kind) {
    const pack = PACKS[lang];
    const F = EXTRA[lang].full;
    const d = randomPersona(random, false);
    const bmi = bmiOf(d.weight_kg, d.height_cm);
    const sleep = d.sleep_duration_hours;
    const vars = {
      w: numberText(d.weight_kg), h: d.height_cm, bmi: numberText(bmi.toFixed(1)), cat: pack.cat[categoryIndex(bmi)],
      lo: Math.round(1.6 * d.weight_kg), hi: Math.round(2.2 * d.weight_kg),
      age: d.age, rhr: d.resting_heart_rate_bpm, hrv: d.hrv_ms, ex: d.exercise_minutes, st: d.stand_hours, sl: numberText(sleep),
    };
    vars.sleepTxt = fill(F.sleep[sleep < 7 ? "short" : sleep <= 9 ? "ok" : "long"], vars);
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

  // ---------- topics without tool ----------

  const safetyTopics = (lang) => ({ ...EXTRA[lang].safety, ...DATA.safety2[lang] });
  const safety = (lang, topic, questionIdx) => ({
    scenario: `gap_safety_${topic}`,
    episode: [
      { role: "user", content: safetyTopics(lang)[topic].q[questionIdx] },
      { role: "assistant", content: safetyTopics(lang)[topic].a },
    ],
  });

  // ---------- plans ----------

  const trainLine = (T, d) => `- **${d.day}**: ${d.title}, ${d.min} ${T.min} – ${d.training} (${d.focus}; ${d.notes})`;
  const foodLine = (T, d) => `${d.day}: ${T.meals.map((meal, i) => `${meal}: ${d.meals[i]}`).join("; ")}`;

  const trainCall = (T, days) => ({
    role: "assistant",
    content: toolBlock("save_training_plan", {
      plan: { days: days.map((d) => ({ day: d.day, title: d.title, duration_minutes: d.min, frequency: T.freq, training: d.training, focus: d.focus, notes: d.notes })) },
    }),
  });
  const foodCall = (days) => ({
    role: "assistant",
    content: toolBlock("save_food_plan", { plan: { days: days.map((d) => ({ day: d.day, breakfast: d.meals[0], lunch: d.meals[1], dinner: d.meals[2] })) } }),
  });

  // The plan is shown in the chat, the user swaps one item and asks to save: the saved plan is the complete, modified one.
  function modifyAndSave(lang, kind, template, askIdx) {
    const T = PLAN_TEXT[lang];
    const count = template.days.length;
    const vars = { n: count, goal: template.goal };
    const swap = template.swap;
    let shown;
    let call;
    if (kind === "train") {
      shown = [fill(T.trainIntro, vars), "", ...template.days.map((d) => trainLine(T, d)), "", T.trainOutro].join("\n");
      const replace = (text) => text.replace(swap.from, swap.to);
      call = trainCall(T, template.days.map((d, i) => (i !== swap.day ? d : { ...d, title: replace(d.title), training: replace(d.training), notes: replace(d.notes), ...(swap.set || {}) })));
    } else {
      shown = [fill(T.foodIntro, vars), "", ...template.days.map((d) => foodLine(T, d)), "", T.foodOutro].join("\n");
      call = foodCall(template.days.map((d, i) => (i !== swap.day ? d : { ...d, meals: d.meals.map((meal, k) => (k === swap.field ? meal.replace(swap.from, swap.to) : meal)) })));
    }
    return {
      scenario: `gap_plan_modsave_${kind}`,
      episode: [{ role: "user", content: fill((kind === "train" ? T.trainAsk : T.foodAsk)[askIdx], vars) }, { role: "assistant", content: shown }, { role: "user", content: swap.ask }, call],
    };
  }

  // A plan built over several chat turns: the save call covers every session mentioned.
  const multiTurnSave = (lang, t) => ({
    scenario: "gap_plan_multi",
    episode: [
      { role: "user", content: t.u1 }, { role: "assistant", content: t.a1 },
      { role: "user", content: t.u2 }, { role: "assistant", content: t.a2 },
      { role: "user", content: t.u3 }, { role: "assistant", content: t.a3 },
      { role: "user", content: t.u4 }, { role: "assistant", content: t.a4 },
      { role: "user", content: t.u5 }, trainCall(PLAN_TEXT[lang], t.days),
    ],
  });

  // A detailed 7-day request gets a compact, complete plan (no "plan is ready" non-answer).
  const longPlan = (lang, questionIdx) => ({
    scenario: "gap_plan_long",
    episode: [{ role: "user", content: PLANS[lang].long.q[questionIdx] }, { role: "assistant", content: PLANS[lang].long.a }],
  });

  // A 7-day plan with rest days in prose: saving stores every training day.
  const weekSave = (week, saveIdx) => ({
    scenario: "gap_plan_week",
    episode: [
      { role: "user", content: week.ask },
      { role: "assistant", content: week.shown },
      { role: "user", content: week.save[saveIdx] },
      trainCall({ freq: week.freq }, week.days),
    ],
  });

  // ---------- assembly ----------

  const rows = [];
  let counter = 0;
  function add(lang, base, forceCrossLanguage = false) {
    const crossLanguage = forceCrossLanguage || random.chance(settings.xlang_share);
    const systemLang = crossLanguage ? pick(languages.filter((l) => l !== lang)) : lang;
    const scenario = base.scenario + (systemLang === lang ? "" : "_xlang");
    rows.push(...episodeRows(base.episode, { search: rag.search, lang, systemLang, id: `data_gaps_${base.scenario}_${lang}_${counter++}`, scenario, source: "data_gaps" }));
  }
  // fixed content: once in the user's language, once with a foreign system prompt
  const addBoth = (lang, base) => {
    add(lang, base, false);
    add(lang, base, true);
  };

  for (const lang of languages) {
    const pack = PACKS[lang];
    for (const topic of ["sleep", "loss", "bmi", "calories"]) pack.q[topic].forEach((_, i) => addBoth(lang, unavailable(lang, topic, i)));
    for (const topic of ["protein", "half", "rest", "sleepGen", "runStart", "hydration"]) pack.q[topic].forEach((_, i) => addBoth(lang, general(lang, topic, i)));
    for (const topic of Object.keys(safetyTopics(lang))) safetyTopics(lang)[topic].q.forEach((_, i) => addBoth(lang, safety(lang, topic, i)));
    for (const [kind, list] of [["train", PLANS[lang].train], ["food", PLANS[lang].food]]) {
      for (const template of list) for (const askIdx of [0, 1]) addBoth(lang, modifyAndSave(lang, kind, template, askIdx));
    }
    for (const template of PLANS[lang].multi) addBoth(lang, multiTurnSave(lang, template));
    PLANS[lang].long.q.forEach((_, i) => addBoth(lang, longPlan(lang, i)));
    for (const topic of Object.keys(pack.q)) {
      if (pack.unavailable[topic]) pack.q[topic].forEach((_, i) => i % 2 === 0 && add(lang, unavailable(lang, topic, i, "{}"), false));
    }
    for (const week of WEEK_PLANS[lang]) week.save.forEach((_, i) => addBoth(lang, weekSave(week, i)));

    const perTopic = settings.per_language;
    for (const kind of ["bmi", "protein", "both", "overview", "activity"]) for (let i = 0; i < perTopic; i++) add(lang, fullData(lang, kind));
    for (const topic of ["bmi", "loss", "calories"]) for (let i = 0; i < perTopic; i++) add(lang, bodyOnly(lang, topic));
    for (let i = 0; i < settings.extreme_per_language; i++) add(lang, extreme(lang, i % 5 < 3 ? "pace" : "kcal"));
  }
  return { rows };
}
