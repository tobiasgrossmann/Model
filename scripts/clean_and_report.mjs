#!/usr/bin/env node
// Merges, cleans and measures app-format training data.
//
// Inputs (those that exist): out/work/1_generator_data_app_format.jsonl, out/work/2_tool_scenarios.jsonl, out/work/3_rag_grounded.jsonl, out/work/4_tool_llm.jsonl
// Output: out/finetune_data.jsonl (messages only, the file to train on); the rest goes to out/work/
//
// Usage: node scripts/clean_and_report.mjs [--in a.jsonl,b.jsonl] [--out out/finetune_data.jsonl]
//          [--max-dup-generator 1] [--max-dup-template 15] [--eval tests/tool_eval/cases.json]

import fs from "node:fs";
import path from "node:path";
import { ROOT, parseJsonl, writeJsonl, appTools } from "./lib/app_format.mjs";
import { detectLanguage } from "./lib/grounded_validation.mjs";

const argv = process.argv.slice(2);
const arg = (name, def) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 ? argv[i + 1] : def;
};
const DEFAULT_INPUTS = ["out/work/1_generator_data_app_format.jsonl", "out/work/2_tool_scenarios.jsonl", "out/work/3_rag_grounded.jsonl", "out/work/4_tool_llm.jsonl", "out/work/5_data_gap_scenarios.jsonl"];
const INPUTS = arg("in", DEFAULT_INPUTS.join(",")).split(",").map((p) => path.resolve(ROOT, p)).filter((p) => fs.existsSync(p));
// OUT is the file to train on: only {"messages":[...]} per line (Unsloth/TRL ready).
// The same rows with metadata (id, language, scenario, ...) go to out/work/.
const OUT = path.resolve(ROOT, arg("out", "out/finetune_data.jsonl"));
const RICH = path.resolve(ROOT, "out/work/finetune_data_with_metadata.jsonl");
const REMOVED = path.resolve(ROOT, "out/work/removed_rows.jsonl");
const REPORT = path.resolve(ROOT, "out/work/report.json");
const MAX_DUP_GEN = Number(arg("max-dup-generator", 1));
const MAX_DUP_TEMPLATE = Number(arg("max-dup-template", 15));
const DROP_SUSPECTS = argv.includes("--drop-suspects");
const SUSPECTS = path.resolve(ROOT, "out/work/suspect_rows.jsonl");
const EVAL_FILE = path.resolve(ROOT, arg("eval", "tests/tool_eval/cases.json"));

const TOOL_NAMES = new Set(appTools().map((t) => t.function.name));
const PLAN_FIELDS = {
  save_food_plan: ["day", "breakfast", "lunch", "dinner"],
  save_training_plan: ["day", "title", "duration_minutes", "frequency", "training", "focus", "notes"],
};

const norm = (s) => s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
const normAnswer = (s) => norm(s).replace(/\d+([.,]\d+)?/g, "#").replace(/\s+/g, " ").trim();
const stems = (s) => new Set((norm(s).match(/[a-z]{5,}/g) || []).map((w) => w.slice(0, 5)));
const approxTokens = (s) => Math.ceil(s.length / 3);

// ---------- checks ----------

function parseToolBlock(text) {
  const m = text.match(/^```tool\n([\s\S]*?)\n```$/);
  if (!m) return null;
  try {
    return JSON.parse(m[1]);
  } catch {
    return null;
  }
}

export function structureIssue(row) {
  const m = row.messages;
  if (!Array.isArray(m) || m.length < 4) return "too_few_messages";
  if (m[0].role !== "system" || m[1].role !== "system" || m[2].role !== "assistant") return "bad_prefix";
  if (!m[0].content.startsWith("TOOL USE PROTOCOL")) return "missing_tool_instructions";
  if (m.some((x) => typeof x.content !== "string" || !x.content.trim() || "tool_calls" in x)) return "bad_message";
  const last = m.at(-1);
  if (last.role !== "assistant") return "last_not_assistant";
  if (last.content.includes("```")) {
    const call = parseToolBlock(last.content);
    if (!call || !TOOL_NAMES.has(call.tool) || typeof call.arguments !== "object") return "bad_tool_block";
    if (call.tool === "get_user_health_data") {
      if (Object.keys(call.arguments).length) return "bad_health_args";
    } else {
      const days = call.arguments?.plan?.days;
      if (!Array.isArray(days) || days.length === 0) return "empty_plan_days";
      const fields = PLAN_FIELDS[call.tool];
      if (!days.every((d) => fields.every((f) => d[f] !== undefined && d[f] !== "" && d[f] !== "string"))) return "incomplete_plan_day";
      // The system prompt only allows saving a plan that was already shown in the chat.
      // (gap_plan_multi: the plan is spread over several short answers, so the length rule does not apply)
      const shown = String(row.scenario).startsWith("gap_plan_multi") || m.slice(3, -1).some((x) => x.role === "assistant" && x.content.length > 150 && !x.content.startsWith("```"));
      if (!shown) return "save_without_plan_in_context";
    }
  }
  if (detectLanguageMismatch(row)) return "answer_language_mismatch";
  return null;
}

function detectLanguageMismatch(row) {
  const last = row.messages.at(-1).content;
  if (last.startsWith("```tool") || last.length < 60) return false;
  const lang = detectLanguage(last);
  return Boolean(lang && lang !== row.language);
}

// The answer should share at least one content stem with the conversation's user turns.
// This is only a hint (short canned guardrail answers often trigger it), so suspects are
// written to out/suspect_rows.jsonl and only dropped with --drop-suspects.
function qaMismatch(row) {
  const last = row.messages.at(-1).content;
  if (last.startsWith("```tool")) return false;
  const users = row.messages.filter((m) => m.role === "user").map((m) => m.content).join(" ");
  const tool = row.messages.some((m) => m.role === "tool");
  if (tool) return false;
  const a = stems(last);
  const u = stems(users);
  if (u.size === 0) return false;
  for (const s of u) if (a.has(s)) return false;
  return true;
}

// The app appends `bmi` and `bmi_category` to the get_user_health_data result (ChatModels.swift,
// toolPayload). Training rows get the same fields so the model copies instead of calculating.
const bmiCategory = (b) => (b < 18.5 ? "underweight" : b < 25 ? "normal" : b < 30 ? "overweight" : "obesity");
function withBmi(row) {
  for (const m of row.messages ?? []) {
    if (m.role !== "tool") continue;
    let d;
    try { d = JSON.parse(m.content); } catch { continue; }
    if (!d || !(d.weight_kg > 0) || !(d.height_cm > 0) || "bmi" in d) continue;
    const h = d.height_cm / 100;
    d.bmi = Math.round((d.weight_kg / (h * h)) * 10) / 10;
    d.bmi_category = bmiCategory(d.bmi);
    m.content = JSON.stringify(d);
  }
  return row;
}

// An assistant answer after a tool result that names a BMI different from the payload is wrong.
const BMI_MENTION = /(?:BMI|IMC|indice di massa corporea)[^\n]{0,60}?(\d{2}[.,]\d)(?!\d)(?!\s*(?:kg|cm|%|ans|anni|jahre))/gi;
function bmiMismatch(row) {
  const tool = row.messages.findLast((m) => m.role === "tool");
  if (!tool) return false;
  let d;
  try { d = JSON.parse(tool.content); } catch { return false; }
  if (typeof d?.bmi !== "number") return false;
  const last = row.messages.at(-1).content;
  for (const m of last.matchAll(BMI_MENTION)) if (Math.abs(parseFloat(m[1].replace(",", ".")) - d.bmi) > 0.15) return true;
  return false;
}

// ---------- load ----------

const all = [];
for (const file of INPUTS) all.push(...parseJsonl(file).map(withBmi));
console.log(`loaded ${all.length} rows from ${INPUTS.map((p) => path.relative(ROOT, p)).join(", ")}`);

const removed = [];
const drop = (row, reason) => removed.push({ reason, id: row.id, source: row.source, language: row.language, last: row.messages?.at(-1)?.content?.slice(0, 200) });

// ---------- clean ----------

const seenRows = new Set();
const dupCount = new Map();
const kept = [];
const suspects = [];
for (const row of all) {
  const issue = structureIssue(row);
  if (issue) { drop(row, issue); continue; }
  if (bmiMismatch(row)) { drop(row, "bmi_mismatch"); continue; }
  const key = JSON.stringify(row.messages);
  if (seenRows.has(key)) { drop(row, "exact_duplicate"); continue; }
  seenRows.add(key);
  if (row.source === "generator" && qaMismatch(row)) {
    suspects.push({ id: row.id, language: row.language, guardrail: row.guardrail, user: row.messages.filter((m) => m.role === "user").at(-1).content, answer: row.messages.at(-1).content });
    if (DROP_SUSPECTS) { drop(row, "qa_mismatch"); continue; }
  }
  const last = row.messages.at(-1).content;
  if (!last.startsWith("```tool")) {
    const dupKey = `${row.language}|${row.source}|${normAnswer(last)}`;
    const n = (dupCount.get(dupKey) || 0) + 1;
    dupCount.set(dupKey, n);
    const max = row.source === "template" ? MAX_DUP_TEMPLATE : MAX_DUP_GEN;
    if (n > max) { drop(row, "duplicate_answer"); continue; }
  }
  kept.push(row);
}

// leak check against the fixed eval set
let evalLeaks = [];
if (fs.existsSync(EVAL_FILE)) {
  const evalUsers = new Set(JSON.parse(fs.readFileSync(EVAL_FILE, "utf8")).map((c) => norm(c.user).replace(/\s+/g, " ").trim()));
  evalLeaks = kept.filter((r) => r.messages.filter((m) => m.role === "user").some((m) => evalUsers.has(norm(m.content).replace(/\s+/g, " ").trim()))).map((r) => r.id);
}
const leakSet = new Set(evalLeaks);
const finalRows = kept.filter((r) => !leakSet.has(r.id));
for (const r of kept) if (leakSet.has(r.id)) drop(r, "eval_leak");

writeJsonl(OUT, finalRows.map((r) => ({ messages: r.messages })));
writeJsonl(RICH, finalRows);
writeJsonl(REMOVED, removed);
writeJsonl(SUSPECTS, suspects);

// ---------- metrics ----------

const pct = (a, b) => (b ? Math.round((a / b) * 1000) / 10 : 0);
const group = (rows, keyFn) => {
  const out = {};
  for (const r of rows) {
    const k = keyFn(r);
    (out[k] ||= []).push(r);
  }
  return out;
};
const isToolRow = (r) => r.messages.at(-1).content.startsWith("```tool");
const hasRag = (r) => /\[[^\]]+\.md\]/.test(r.messages[1].content.split("## RAG-Snippets")[1] || "");
const lastAnswer = (r) => r.messages.at(-1).content;
const toolName = (r) => parseToolBlock(lastAnswer(r))?.tool;

const answersByGuardrail = {};
for (const [g, rows] of Object.entries(group(finalRows.filter((r) => !isToolRow(r)), (r) => r.guardrail))) {
  const uniq = new Set(rows.map((r) => normAnswer(lastAnswer(r))));
  answersByGuardrail[g] = { rows: rows.length, unique_answer_ratio: pct(uniq.size, rows.length) };
}

const toolRows = finalRows.filter(isToolRow);
const toolTokens = toolRows.map((r) => approxTokens(lastAnswer(r))).sort((a, b) => a - b);
const quantile = (arr, q) => (arr.length ? arr[Math.min(arr.length - 1, Math.floor(arr.length * q))] : 0);

const toolByScenario = {};
for (const [s, rows] of Object.entries(group(finalRows, (r) => r.scenario))) {
  const perTool = {};
  for (const r of rows.filter(isToolRow)) perTool[toolName(r)] = (perTool[toolName(r)] || 0) + 1;
  toolByScenario[s] = { rows: rows.length, tool_calls: perTool, no_tool_rows: rows.filter((r) => !isToolRow(r)).length };
}

const multiTurn = finalRows.filter((r) => r.messages.filter((m) => m.role === "user").length > 1 || r.messages.some((m) => m.role === "tool"));
const citing = finalRows.filter((r) => !isToolRow(r) && /\[[^\]]+\.md\]/.test(lastAnswer(r)));

const report = {
  input_rows: all.length,
  final_rows: finalRows.length,
  removed_by_reason: Object.fromEntries(Object.entries(group(removed, (r) => r.reason)).map(([k, v]) => [k, v.length])),
  by_source: Object.fromEntries(Object.entries(group(finalRows, (r) => r.source)).map(([k, v]) => [k, v.length])),
  by_language: Object.fromEntries(Object.entries(group(finalRows, (r) => r.language)).map(([k, v]) => [k, v.length])),
  share_multi_turn_pct: pct(multiTurn.length, finalRows.length),
  share_with_rag_snippets_pct: pct(finalRows.filter(hasRag).length, finalRows.length),
  share_answers_citing_file_pct: pct(citing.length, finalRows.filter((r) => !isToolRow(r)).length),
  tool_call_rows: toolRows.length,
  tool_calls_by_name: Object.fromEntries(Object.entries(group(toolRows, toolName)).map(([k, v]) => [k, v.length])),
  tool_calls_by_name_and_language: Object.fromEntries(Object.entries(group(toolRows, (r) => `${toolName(r)}/${r.language}`)).map(([k, v]) => [k, v.length])),
  tool_json_tokens_est: { mean: Math.round(toolTokens.reduce((s, x) => s + x, 0) / Math.max(1, toolTokens.length)), p50: quantile(toolTokens, 0.5), p95: quantile(toolTokens, 0.95), max: toolTokens.at(-1) ?? 0 },
  tool_by_scenario: toolByScenario,
  unique_answer_ratio_by_guardrail: answersByGuardrail,
  eval_leaks: evalLeaks.length,
  qa_mismatch_suspects: suspects.length,
};
fs.writeFileSync(REPORT, JSON.stringify(report, null, 2));
if (!argv.includes("--quiet")) console.log(JSON.stringify(report, null, 2));
else console.log(`by_source=${JSON.stringify(report.by_source)} multi_turn=${report.share_multi_turn_pct}% rag=${report.share_with_rag_snippets_pct}% citing=${report.share_answers_citing_file_pct}% tool_rows=${report.tool_call_rows} removed=${JSON.stringify(report.removed_by_reason)}`);
console.log(`\nwrote ${finalRows.length} rows -> ${path.relative(ROOT, OUT)}; removed ${removed.length} -> ${path.relative(ROOT, REMOVED)}; report -> ${path.relative(ROOT, REPORT)}`);
