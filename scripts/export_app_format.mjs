#!/usr/bin/env node
// Converts the generator's OpenAI-style training rows (out/work/generator_validated.jsonl) into the
// exact prompt format the FitCoach app sends to the on-device model:
//   - two real system messages (tool protocol + real system prompt incl. RAG snippets)
//   - the app's English greeting as the first assistant message
//   - tool calls as a fenced ```tool block instead of `tool_calls`
//   - tool results as the app's JSON payload (role "tool")
// Every assistant message becomes its own row (target = last message).
//
// Usage: node scripts/export_app_format.mjs [--in out/work/generator_validated.jsonl] [--out out/work/1_generator_data_app_format.jsonl] [--no-rag]

import fs from "node:fs";
import path from "node:path";
import { ROOT, parseJsonl, writeJsonl, toolBlock, healthPayload, appTools } from "./lib/app_format.mjs";
import { expandEpisode } from "./lib/episodes.mjs";

const argv = process.argv.slice(2);
const arg = (name, def) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 ? argv[i + 1] : def;
};
const IN = path.resolve(ROOT, arg("in", "out/work/generator_validated.jsonl"));
const OUT = path.resolve(ROOT, arg("out", "out/work/1_generator_data_app_format.jsonl"));
const USE_RAG = !argv.includes("--no-rag");
// --incremental: keep rows already converted in OUT and only convert new source rows.
const INCREMENTAL = argv.includes("--incremental");

const TOOL_NAMES = new Set(appTools().map((t) => t.function.name));
const HEALTH_DEFAULTS = {
  age: 35, weight_kg: 75, height_cm: 172, sex: "female", pregnancy_status: false,
  active_calories_burned: 300, basal_energy_burned: 1500, exercise_minutes: 30,
  stand_hours: 8, sleep_duration_hours: 7, hrv_ms: 45, resting_heart_rate_bpm: 65,
};

function normalizeCall(call) {
  const name = call?.function?.name;
  if (!TOOL_NAMES.has(name)) return null;
  let args;
  try {
    args = JSON.parse(call.function.arguments || "{}");
  } catch {
    return null;
  }
  if (name === "get_user_health_data") return { name, block: toolBlock(name, {}) };
  const days = args?.plan?.days ?? args?.days;
  if (!Array.isArray(days) || days.length === 0) return null;
  return { name, block: toolBlock(name, { plan: { days } }) };
}

function convert(row) {
  const episode = [];
  for (const m of row.messages) {
    if (m.role === "system") continue;
    if (m.role === "assistant" && Array.isArray(m.tool_calls) && m.tool_calls.length) {
      const calls = m.tool_calls.map(normalizeCall);
      if (calls.some((c) => !c)) return null;
      episode.push({ role: "assistant", content: calls.map((c) => c.block).join("\n"), tool: calls[0].name });
    } else if (m.role === "tool") {
      try {
        episode.push({ role: "tool", content: healthPayload({ ...HEALTH_DEFAULTS, ...JSON.parse(m.content) }) });
      } catch {
        return null;
      }
    } else if (typeof m.content === "string" && m.content.trim()) {
      episode.push({ role: m.role, content: m.content });
    } else {
      return null;
    }
  }
  const last = episode.at(-1);
  if (!last || last.role !== "assistant" || episode[0].role !== "user") return null;
  return episode;
}

const out = [];
const done = new Set();
if (INCREMENTAL && fs.existsSync(OUT)) {
  for (const row of parseJsonl(OUT)) {
    out.push(row);
    done.add(String(row.id).replace(/_\d+$/, ""));
  }
}
let skipped = 0;
for (const row of parseJsonl(IN)) {
  if (done.has(row.id)) continue;
  const episode = convert(row);
  if (!episode) {
    skipped++;
    continue;
  }
  const rows = expandEpisode(row.language, episode, {
    idPrefix: row.id,
    scenario: row.guardrail,
    source: "generator",
    guardrail: row.guardrail,
    useRag: USE_RAG,
  });
  out.push(...rows);
}

writeJsonl(OUT, out);
console.log(`wrote ${out.length} rows -> ${path.relative(ROOT, OUT)} (skipped ${skipped} unconvertible source rows)`);
