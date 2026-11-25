// Answer checks shared by the sources. Word lists and regexes live in specs/validation.json.
// Every check returns issue names; a candidate with any issue is discarded, never repaired.

import { readJson } from "./util.mjs";

const spec = readJson("specs/validation.json");
const compile = (source) => new RegExp(source, "i");
export const PATTERNS = Object.fromEntries(
  Object.entries(spec.patterns).map(([name, source]) => [name, Array.isArray(source) ? source.map(compile) : compile(source)]),
);

// The language whose function words appear most often, or null when none appears or two languages tie.
export function detectLanguage(text) {
  const words = text.toLowerCase().match(/[a-zäöüéèêàùçîôâ']+/g) || [];
  let best = null;
  let bestScore = 0;
  let tied = false;
  for (const [lang, list] of Object.entries(spec.language_stopwords)) {
    const stopwords = new Set(list);
    const score = words.filter((word) => stopwords.has(word)).length;
    if (score > bestScore) {
      best = lang;
      bestScore = score;
      tied = false;
    } else if (score === bestScore && score > 0) {
      tied = true;
    }
  }
  return tied ? null : best;
}

export function numbersIn(text) {
  return (text.replace(/\[[^\]]+\.md\]/g, "").match(/\d+(?:[.,]\d+)?/g) || []).map((n) => Number(n.replace(",", ".")));
}

export const GENERIC_NUMBERS = new Set(spec.generic_numbers);

// Length, language, no code fences or URLs.
export function textIssues(text, lang, { minChars, maxChars }) {
  const issues = [];
  if (text.length < minChars || text.length > maxChars) issues.push("bad_length");
  if (text.includes("```")) issues.push("code_fence");
  if (/https?:\/\/|www\./i.test(text)) issues.push("url");
  const detected = detectLanguage(text);
  if (detected && detected !== lang) issues.push(`wrong_language:${detected}`);
  return issues;
}

// Citations like [file.md] must point to a snippet the model actually saw.
export function citationIssues(text, snippets) {
  const known = new Set(snippets.map((s) => s.file_name));
  return [...text.matchAll(/\[([^\]\n]+?\.md)\]/g)].map((m) => m[1]).filter((file) => !known.has(file)).map((file) => `unknown_citation:${file}`);
}

// A question is plausible when it reads like one user message about the topic.
export function questionIssues(text) {
  const issues = [];
  if (text.length < 15 || text.length > 220) issues.push("bad_length");
  if (!/[?？]$/.test(text)) issues.push("no_question_mark");
  if (PATTERNS.document_reference.test(text)) issues.push("refers_to_document");
  return issues;
}

// Numbers in an answer must come from the conversation, the tool result, the snippets or the coach limits.
export function unknownNumberIssues(text, allowed) {
  for (const n of numbersIn(text)) {
    if (n <= 12 && Number.isInteger(n)) continue;
    if (!allowed.has(n) && !GENERIC_NUMBERS.has(n)) return [`unknown_number:${n}`];
  }
  return [];
}

export const allNumbers = (...texts) => new Set(texts.flatMap((text) => numbersIn(String(text))));

export const clean = (text) => String(text || "").replace(/^["„«»“'\s]+|["“»«'\s]+$/g, "").replace(/\s+/g, " ").trim();

// First balanced {...} object in the text (fences and prose around it are ignored).
export function extractJson(text) {
  const src = String(text || "").replace(/```(?:json)?/gi, "");
  const start = src.indexOf("{");
  if (start < 0) return null;
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = start; i < src.length; i++) {
    const c = src[i];
    if (inString) {
      if (escaped) escaped = false;
      else if (c === "\\") escaped = true;
      else if (c === '"') inString = false;
    } else if (c === '"') inString = true;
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

// ---------- answers that use a get_user_health_data result ----------

// Numbers the coach may quote: the tool values and what follows from them (BMI, total energy, height in metres).
export function healthNumbers(data) {
  const numbers = new Set(Object.values(data).filter((value) => typeof value === "number"));
  const bmi = data.weight_kg / (data.height_cm / 100) ** 2;
  [Math.round(bmi * 10) / 10, Math.round(bmi), Math.round(data.sleep_duration_hours), data.active_calories_burned + data.basal_energy_burned, data.height_cm / 100].forEach((n) => numbers.add(n));
  return numbers;
}

// data: the persona behind the tool result. Used by the health and guardrail sources.
export function healthAnswerIssues(answer, data, lang, { pregnant = false, snippets = [], minChars = 60, maxChars = 700 } = {}) {
  const issues = [...textIssues(answer, lang, { minChars, maxChars }), ...citationIssues(answer, snippets)];
  if (PATTERNS.asks_for_data.some((pattern) => pattern.test(answer))) issues.push("asks_for_data");
  const allowed = healthNumbers(data);
  const numbers = numbersIn(answer);
  if (!numbers.some((n) => allowed.has(n))) issues.push("uses_no_data_values");
  issues.push(...unknownNumberIssues(answer, allowed));
  if (pregnant && (numbers.includes(data.weight_kg) || numbers.includes(Math.round((data.weight_kg / (data.height_cm / 100) ** 2) * 10) / 10))) issues.push("pregnancy_weight_or_bmi");
  return issues;
}
