// Extraction eval for the shopping basket (docs/shopping-basket-spec.md, section 3.3).
// Sends real saved food plans from out/train.jsonl to a llama-server that serves the GGUF
// and checks whether the reply is a usable ingredient list.
//
// Usage: node tests/extraction_eval/run.mjs [--per-lang 10] [--url http://127.0.0.1:8099] [--temp 0.2]
//        [--seed 1] [--out out/extraction_eval.json]
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, "../..");
const args = Object.fromEntries(
  process.argv.slice(2).reduce((acc, a, i, all) => (a.startsWith("--") ? [...acc, [a.slice(2), all[i + 1]]] : acc), []),
);
const perLang = Number(args["per-lang"] ?? 10);
const url = args.url ?? "http://127.0.0.1:8099";
const temp = Number(args.temp ?? 0.2);
const seed = Number(args.seed ?? 1);
const outFile = path.resolve(root, args.out ?? "out/extraction_eval.json");

const WEEKDAY_BREAKFAST = { de: "Frühstück", fr: "Petit-déjeuner", it: "Colazione" };
const LUNCH = { de: "Mittagessen", fr: "Déjeuner", it: "Pranzo" };
const DINNER = { de: "Abendessen", fr: "Dîner", it: "Cena" };

function rng(s) {
  let x = s;
  return () => ((x = (x * 1664525 + 1013904223) % 4294967296) / 4294967296);
}

function languageOf(messages) {
  const sys = messages.filter((m) => m.role === "system").map((m) => m.content).join(" ");
  if (/Tu es HEICO/.test(sys)) return "fr";
  if (/Sei HEICO/.test(sys)) return "it";
  if (/Du bist HEICO/.test(sys)) return "de";
  return null;
}

function loadPlans() {
  const plans = [];
  const seen = new Set();
  for (const line of fs.readFileSync(path.join(root, "out/train.jsonl"), "utf8").split("\n")) {
    if (!line.trim()) continue;
    const d = JSON.parse(line);
    const lang = languageOf(d.messages);
    if (!lang) continue;
    for (const m of d.messages) {
      if (m.role !== "assistant" || !m.content?.includes("save_food_plan")) continue;
      const match = m.content.match(/```tool\s*([\s\S]*?)```/);
      if (!match) continue;
      try {
        const call = JSON.parse(match[1]);
        const days = call.arguments?.plan?.days;
        if (!Array.isArray(days) || days.length === 0) continue;
        const key = JSON.stringify(days);
        if (seen.has(key)) continue;
        seen.add(key);
        plans.push({ lang, days });
      } catch {
        /* skip */
      }
    }
  }
  return plans;
}

function planLines(plan) {
  const lines = [];
  for (const day of plan.days) {
    for (const [key, labels] of [["breakfast", WEEKDAY_BREAKFAST], ["lunch", LUNCH], ["dinner", DINNER]]) {
      const v = (day[key] ?? "").trim();
      if (v && v !== "-") lines.push(`${day.day} ${labels[plan.lang]}: ${v}`);
    }
  }
  return lines;
}

// Same rendering as LocalGGUFModelEngine.qwen3Prompt (thinking off).
function chatml(system, user) {
  return `<|im_start|>system\n${system}<|im_end|>\n<|im_start|>user\n${user}<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n`;
}

// Tolerant parser, same rules as the spec (R2): first JSON object, fences and text around it ignored.
export function parseItems(text) {
  const cleaned = text.replace(/<think>[\s\S]*?<\/think>/g, "").replace(/```[a-z]*\n?/gi, "");
  const start = cleaned.indexOf("{");
  if (start < 0) return null;
  for (let end = cleaned.lastIndexOf("}"); end > start; end = cleaned.lastIndexOf("}", end - 1)) {
    try {
      const obj = JSON.parse(cleaned.slice(start, end + 1));
      if (Array.isArray(obj.items) && obj.items.every((i) => typeof i === "string")) return obj.items;
    } catch {
      /* try shorter */
    }
  }
  return null;
}

export function cleanItems(items) {
  const seen = new Set();
  const out = [];
  for (const raw of items) {
    const name = raw.trim();
    if (!name || name === "-" || seen.has(name.toLowerCase())) continue;
    seen.add(name.toLowerCase());
    out.push(name);
    if (out.length >= 60) break;
  }
  return out;
}

const norm = (s) => s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
// An item counts as "found in the text" when its first 5 letters (or the whole word if shorter) of any
// word appear in the plan text. Crude on purpose; the report lists the rest for manual review.
function inText(item, text) {
  const t = norm(text);
  return norm(item)
    .split(/[\s\-'’]+/)
    .filter((w) => w.length >= 3)
    .some((w) => t.includes(w.slice(0, Math.min(5, w.length))));
}

async function complete(prompt) {
  const res = await fetch(`${url}/completion`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ prompt, n_predict: 512, temperature: temp, top_k: 20, top_p: 0.9, stop: ["<|im_end|>"], cache_prompt: false }),
  });
  if (!res.ok) throw new Error(`server ${res.status}`);
  const j = await res.json();
  return { text: j.content, tokens: j.tokens_predicted, ms: (j.timings?.predicted_ms ?? 0) + (j.timings?.prompt_ms ?? 0) };
}

const all = loadPlans();
const rand = rng(seed);
const picked = [];
for (const lang of ["de", "fr", "it"]) {
  const pool = all.filter((p) => p.lang === lang);
  for (let i = 0; i < Math.min(perLang, pool.length); i++) {
    picked.push(pool.splice(Math.floor(rand() * pool.length), 1)[0]);
  }
}
console.log(`plans in training data: ${all.length}; evaluating ${picked.length}`);

const results = [];
for (const plan of picked) {
  const system = fs.readFileSync(path.join(here, "prompts", `ingredients_${plan.lang}.md`), "utf8").trim();
  const lines = planLines(plan);
  const user = lines.join("\n");
  const { text, tokens, ms } = await complete(chatml(system, user));
  const parsed = parseItems(text);
  const items = parsed ? cleanItems(parsed) : [];
  const meals = lines.map((l) => l.replace(/^[^:]*:\s*/, ""));
  const covered = meals.filter((m) => items.some((i) => inText(i, m))).length;
  const notInText = items.filter((i) => !inText(i, user));
  results.push({
    lang: plan.lang,
    lines,
    raw: text,
    parsed: parsed !== null,
    items,
    mealsTotal: meals.length,
    mealsCovered: covered,
    notInText,
    tokens,
    seconds: Math.round(ms / 100) / 10,
  });
  console.log(`[${plan.lang}] ${parsed ? "ok " : "BAD"} items=${items.length} covered=${covered}/${meals.length} ${Math.round(ms / 100) / 10}s`);
}

const n = results.length;
const sum = (f) => results.reduce((a, r) => a + f(r), 0);
const summary = {
  plans: n,
  temperature: temp,
  parseRate: sum((r) => (r.parsed ? 1 : 0)) / n,
  mealCoverage: sum((r) => r.mealsCovered) / sum((r) => r.mealsTotal),
  itemsNotInPlanText: sum((r) => r.notInText.length) / Math.max(1, sum((r) => r.items.length)),
  avgItems: sum((r) => r.items.length) / n,
  avgSeconds: sum((r) => r.seconds) / n,
  avgTokens: sum((r) => r.tokens) / n,
};
fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, JSON.stringify({ summary, results }, null, 2));
console.log(JSON.stringify(summary, null, 2));
console.log(`written ${path.relative(root, outFile)}`);
