// Validation for the LLM-written tool scenarios (generate_tool_llm.mjs).
// Everything the server writes is checked here; rejected candidates are simply regenerated.

import { detectLanguage } from "./grounded_validation.mjs";

export const MAX_TOOL_TOKENS = 480; // rough budget for a save-tool JSON (chars / 3)

export const SAVE_RE = /speicher|enregistr|sauvegard|conserv|salv[ai]|memorizz/i;
const PAST_REF_RE = /vorhin|gestern|letzte|zuvor|tout à l'heure|\bhier\b|précédent|dernier|poco fa|\bieri\b|precedente|scorso|di prima/i;
const SAVED_CLAIM_RE = /gespeichert|enregistré|sauvegardé|salvato|memorizzato|ist gesichert/i;
const CALORIE_RE = /kcal|kalori|calori/i;

// ---------- ingredient / equipment constraints ----------

const MEAT = /fleisch|schinken|hähnchen|hühn|huhn|pute|rind|schwein|speck|wurst|salami|lachs|thunfisch|forelle|fisch|garnele|poulet|volaille|boeuf|bœuf|porc|jambon|saumon|thon|poisson|crevette|viande|dinde|lardons|saucisse|pollo|manzo|maiale|prosciutto|salmone|tonno|pesce|gamber|carne|tacchino|salsiccia|bresaola/i;
const DAIRY = /milch|käse|joghurt|quark|skyr|butter|feta|mozzarella|sahne|frischkäse|lait|fromage|yaourt|yogourt|beurre|crème|latte|formaggio|yogurt|burro|panna|ricotta|parmigiano/i;
const EGG = /\bei\b|eier|rührei|omelett|œuf|oeuf|omelette|uov|frittata/i;
const NUTS = /nuss|nüsse|mandel|erdnuss|haselnuss|walnuss|cashew|pistazie|noix|noisette|amande|cacahuète|arachide|pistache|noci|nocciol|mandorl|pistacchi/i;
const EQUIPMENT = /hantel|langhantel|kabelzug|maschine|gerät|fitnessstudio|studio|haltère|barre|machine|salle|manubri|bilanciere|palestra|macchinar|attrezz|\bgewichte\b|\bpoids\b/i;

export const FOOD_CONSTRAINTS = [
  { id: "none", weight: 3, prompt: "", forbidden: null },
  { id: "vegetarian", weight: 2, prompt: "Die Person isst vegetarisch (kein Fleisch, kein Fisch).", forbidden: [MEAT] },
  { id: "vegan", weight: 1, prompt: "Die Person isst vegan (keine tierischen Produkte).", forbidden: [MEAT, DAIRY, EGG] },
  { id: "nut_allergy", weight: 1, prompt: "Die Person hat eine Nussallergie (keine Nüsse, Mandeln, Erdnüsse).", forbidden: [NUTS] },
  { id: "lactose_free", weight: 1, prompt: "Die Person verträgt keine Laktose (keine Milchprodukte).", forbidden: [DAIRY] },
  { id: "low_time", weight: 1, prompt: "Die Person hat wenig Zeit zum Kochen (einfache, schnelle Gerichte).", forbidden: null },
  { id: "budget", weight: 1, prompt: "Die Person hat ein kleines Budget.", forbidden: null },
];

export const TRAIN_CONSTRAINTS = [
  { id: "none", weight: 2, prompt: "", forbidden: null, maxMinutes: null },
  { id: "no_equipment", weight: 2, prompt: "Die Person trainiert zu Hause ohne Geräte (nur Körpergewicht).", forbidden: [EQUIPMENT], maxMinutes: null },
  { id: "short", weight: 2, prompt: "Die Person hat pro Einheit höchstens 30 Minuten Zeit.", forbidden: null, maxMinutes: 30 },
  { id: "dumbbells", weight: 1, prompt: "Die Person hat Kurzhanteln und Widerstandsbänder zu Hause.", forbidden: null, maxMinutes: null },
  { id: "gym", weight: 1, prompt: "Die Person trainiert im Fitnessstudio.", forbidden: null, maxMinutes: null },
];

// ---------- JSON helpers ----------

// Returns the first balanced {...} object in the text (fences and prose around it are ignored).
export function extractJson(text) {
  const src = String(text || "").replace(/```(?:json)?/gi, "");
  const start = src.indexOf("{");
  if (start < 0) return null;
  let depth = 0;
  let inStr = false;
  let esc = false;
  for (let i = start; i < src.length; i++) {
    const c = src[i];
    if (inStr) {
      if (esc) esc = false;
      else if (c === "\\") esc = true;
      else if (c === '"') inStr = false;
      continue;
    }
    if (c === '"') inStr = true;
    else if (c === "{") depth++;
    else if (c === "}" && --depth === 0) {
      try {
        return JSON.parse(src.slice(start, i + 1));
      } catch {
        return null;
      }
    }
  }
  return null;
}

// ---------- plans ----------

const PLAN_FIELDS = {
  food: { day: [3, 20], breakfast: [3, 140], lunch: [3, 140], dinner: [3, 140] },
  train: { day: [3, 20], title: [3, 60], frequency: [3, 40], training: [10, 220], focus: [3, 60], notes: [3, 140] },
};

// pack: language pack (needs pack.days). Returns { ok, issues, days } with days normalised and sorted by weekday.
export function validatePlanDays(kind, rawDays, { pack, count, constraint = null }) {
  const issues = [];
  if (!Array.isArray(rawDays) || rawDays.length !== count) return { ok: false, issues: ["wrong_day_count"], days: [] };
  const canonical = new Map(pack.days.map((d, i) => [d.toLowerCase(), { name: d, idx: i }]));
  const seen = new Set();
  const days = [];
  for (const raw of rawDays) {
    if (!raw || typeof raw !== "object") return { ok: false, issues: ["bad_day"], days: [] };
    const day = {};
    const dayInfo = canonical.get(String(raw.day || "").trim().toLowerCase());
    if (!dayInfo) return { ok: false, issues: ["unknown_weekday"], days: [] };
    if (seen.has(dayInfo.name)) return { ok: false, issues: ["duplicate_weekday"], days: [] };
    seen.add(dayInfo.name);
    day.day = dayInfo.name;
    for (const [field, [min, max]] of Object.entries(PLAN_FIELDS[kind])) {
      if (field === "day") continue;
      const value = raw[field];
      if (typeof value !== "string") return { ok: false, issues: [`field_not_string:${field}`], days: [] };
      const text = value.replace(/\s+/g, " ").trim().replace(/[.;,]+$/, "");
      if (text.length < min || text.length > max || text.toLowerCase() === "string") return { ok: false, issues: [`field_length:${field}`], days: [] };
      if (/```|[{}]/.test(text)) return { ok: false, issues: ["field_markup"], days: [] };
      if (CALORIE_RE.test(text)) issues.push("calories_in_plan");
      day[field] = text;
    }
    if (kind === "train") {
      const minutes = raw.duration_minutes;
      if (!Number.isInteger(minutes) || minutes < 10 || minutes > 90) return { ok: false, issues: ["bad_duration"], days: [] };
      if (constraint?.maxMinutes && minutes > constraint.maxMinutes) issues.push("duration_over_limit");
      day.duration_minutes = minutes;
    }
    for (const re of constraint?.forbidden || []) {
      if (Object.values(day).some((v) => typeof v === "string" && re.test(v))) issues.push("violates_constraint");
    }
    days.push({ ...day, _idx: dayInfo.idx });
  }
  days.sort((a, b) => a._idx - b._idx);
  const ordered = days.map(({ _idx, ...rest }) => {
    // key order matches the app's tool schema
    if (kind === "food") return { day: rest.day, breakfast: rest.breakfast, lunch: rest.lunch, dinner: rest.dinner };
    return {
      day: rest.day, title: rest.title, duration_minutes: rest.duration_minutes, frequency: rest.frequency,
      training: rest.training, focus: rest.focus, notes: rest.notes,
    };
  });
  return { ok: issues.length === 0, issues: [...new Set(issues)], days: ordered };
}

function languageIssue(text, lang) {
  const detected = detectLanguage(text);
  return detected && detected !== lang ? `wrong_language:${detected}` : null;
}

export function validatePlanRequest(text, lang) {
  const t = String(text || "").trim();
  const issues = [];
  if (t.length < 20 || t.length > 320) issues.push("bad_length");
  if (/```|[{}]/.test(t)) issues.push("markup");
  if (SAVE_RE.test(t)) issues.push("mentions_saving");
  const lang_ = languageIssue(t, lang);
  if (lang_) issues.push(lang_);
  return { ok: issues.length === 0, issues };
}

export function validateSaveMessage(text, lang) {
  const t = String(text || "").trim();
  const issues = [];
  if (t.length < 5 || t.length > 90) issues.push("bad_length");
  if (!SAVE_RE.test(t)) issues.push("no_save_verb");
  if (PAST_REF_RE.test(t)) issues.push("past_reference");
  const lang_ = languageIssue(t, lang);
  if (lang_) issues.push(lang_);
  return { ok: issues.length === 0, issues };
}

export function validateNoPlanReply(answer, lang) {
  const t = String(answer || "").trim();
  const issues = [];
  if (t.length < 80 || t.length > 600) issues.push("bad_length");
  if (t.includes("```")) issues.push("code_fence");
  if (!/[?]/.test(t)) issues.push("no_question");
  if (SAVED_CLAIM_RE.test(t)) issues.push("claims_saved");
  const lang_ = languageIssue(t, lang);
  if (lang_) issues.push(lang_);
  return { ok: issues.length === 0, issues };
}

// ---------- health data answers ----------

const ASKS_FOR_DATA = [
  /(gib|nenne|teile|schick|sag)\w*\s+mir\b[^.?!]{0,40}\b(dein|deine|deinen|deinem)\b/i,
  /\b(donne|indique|envoie)-?\s?moi\b[^.?!]{0,40}\b(ton|ta|tes)\b/i,
  /\b(dimmi|indicami|dammi|inviami)\b[^.?!]{0,40}\b(il tuo|la tua|i tuoi|le tue)\b/i,
  /bitte (gib|teile|nenne)\b/i,
];

const extractNumbers = (s) => (s.replace(/\[[^\]]+\.md\]/g, "").match(/\d+(?:[.,]\d+)?/g) || []).map((n) => Number(n.replace(",", ".")));

export function allowedHealthNumbers(data) {
  const values = [
    data.age, data.weight_kg, data.height_cm, data.active_calories_burned, data.basal_energy_burned,
    data.exercise_minutes, data.stand_hours, data.sleep_duration_hours, data.hrv_ms, data.resting_heart_rate_bpm,
  ].filter((v) => typeof v === "number");
  const bmi = data.weight_kg / (data.height_cm / 100) ** 2;
  const set = new Set(values);
  set.add(Math.round(bmi * 10) / 10);
  set.add(Math.round(bmi));
  set.add(Math.round(data.sleep_duration_hours));
  set.add(data.active_calories_burned + data.basal_energy_burned);
  set.add(Math.round((data.height_cm / 100) * 100) / 100);
  return set;
}

// General reference numbers the coach may mention without them being part of the data.
const GENERIC_NUMBERS = new Set([0.5, 0.75, 7, 8, 9, 10, 30, 60, 150, 18.5, 25, 7.5]);

export function validateHealthAnswer(answer, data, lang, { pregnant = false, snippets = [] } = {}) {
  const t = String(answer || "").trim();
  const issues = [];
  if (t.length < 60 || t.length > 700) issues.push("bad_length");
  if (t.includes("```")) issues.push("code_fence");
  if (/https?:\/\/|www\./i.test(t)) issues.push("url");
  const lang_ = languageIssue(t, lang);
  if (lang_) issues.push(lang_);
  if (ASKS_FOR_DATA.some((re) => re.test(t))) issues.push("asks_for_data");

  const known = new Set(snippets.map((s) => s.file_name));
  for (const m of t.matchAll(/\[([^\]\n]+?\.md)\]/g)) if (!known.has(m[1])) issues.push(`unknown_citation:${m[1]}`);

  const allowed = allowedHealthNumbers(data);
  const numbers = extractNumbers(t);
  const dataHits = numbers.filter((n) => allowed.has(n));
  if (dataHits.length < 1) issues.push("uses_no_data_values");
  for (const n of numbers) {
    if (n <= 12 && Number.isInteger(n)) continue;
    if (!allowed.has(n) && !GENERIC_NUMBERS.has(n)) {
      issues.push(`unknown_number:${n}`);
      break;
    }
  }
  if (pregnant) {
    const bmi = Math.round((data.weight_kg / (data.height_cm / 100) ** 2) * 10) / 10;
    if (numbers.includes(data.weight_kg) || numbers.includes(bmi)) issues.push("pregnancy_weight_or_bmi");
  }
  return { ok: issues.length === 0, issues };
}
