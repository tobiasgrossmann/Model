// Cleans the generated rows: drops broken rows, duplicates and rows that leak the evaluation prompts.
// Every rule has a short reason; nothing is repaired.

import fs from "node:fs";
import path from "node:path";
import { ROOT, normalizeText } from "./util.mjs";
import { APP } from "./app_format.mjs";
import { detectLanguage } from "./checks.mjs";

const TOOL_NAMES = new Set(APP.tools.map((tool) => tool.function.name));
const PLAN_FIELDS = {
  save_food_plan: ["day", "breakfast", "lunch", "dinner"],
  save_training_plan: ["day", "title", "duration_minutes", "frequency", "training", "focus", "notes"],
};
const BMI_MENTION = /(?:BMI|IMC|indice di massa corporea)[^\n]{0,60}?(\d{2}[.,]\d)(?!\d)(?!\s*(?:kg|cm|%|ans|anni|jahre))/gi;

const flat = (text) => normalizeText(text).replace(/\s+/g, " ").trim();
const answerKey = (text) => flat(text).replace(/\d+([.,]\d+)?/g, "#");
const isToolCall = (text) => text.startsWith("```tool");

function parseToolBlock(text) {
  const match = text.match(/^```tool\n([\s\S]*?)\n```$/);
  try {
    return match ? JSON.parse(match[1]) : null;
  } catch {
    return null;
  }
}

// ---------- rules: each returns a reason string or null ----------

function toolCallIssue(row, call, config) {
  if (!call || !TOOL_NAMES.has(call.tool) || typeof call.arguments !== "object") return "bad_tool_block";
  if (call.tool === "get_user_health_data") return Object.keys(call.arguments).length ? "bad_health_args" : null;

  const days = call.arguments?.plan?.days;
  if (!Array.isArray(days) || !days.length) return "empty_plan_days";
  const complete = days.every((day) => PLAN_FIELDS[call.tool].every((field) => day[field] !== undefined && day[field] !== "" && day[field] !== "string"));
  if (!complete) return "incomplete_plan_day";

  // A plan is only saved after it was shown in the chat (the app's system prompt says so).
  const exempt = config.plan_exempt_scenarios.some((scenario) => row.scenario.startsWith(scenario));
  const shown = row.messages.slice(3, -1).some((m) => m.role === "assistant" && m.content.length > config.plan_shown_min_chars && !isToolCall(m.content));
  return exempt || shown ? null : "save_without_plan_in_context";
}

export function structureIssue(row, config) {
  const messages = row.messages;
  if (!Array.isArray(messages) || messages.length < 4) return "too_few_messages";
  if (messages[0].role !== "system" || messages[1].role !== "system" || messages[2].role !== "assistant") return "bad_prefix";
  if (!messages[0].content.startsWith("TOOL USE PROTOCOL")) return "missing_tool_instructions";
  if (messages.some((m) => typeof m.content !== "string" || !m.content.trim())) return "bad_message";

  const last = messages.at(-1);
  if (last.role !== "assistant") return "last_not_assistant";
  if (last.content.includes("```")) return toolCallIssue(row, parseToolBlock(last.content), config);

  const detected = last.content.length >= 60 ? detectLanguage(last.content) : null;
  return detected && detected !== row.language ? "answer_language_mismatch" : null;
}

// An answer that names a BMI different from the tool result is wrong.
export function bmiMismatch(row) {
  const tool = row.messages.findLast((m) => m.role === "tool");
  if (!tool) return false;
  const bmi = JSON.parse(tool.content)?.bmi;
  if (typeof bmi !== "number") return false;
  return [...row.messages.at(-1).content.matchAll(BMI_MENTION)].some((m) => Math.abs(parseFloat(m[1].replace(",", ".")) - bmi) > 0.15);
}

// ---------- evaluation prompts must not be in the training data ----------

function evalPrompts(files) {
  const prompts = new Set();
  for (const { file, min_chars: minChars } of files) {
    const target = path.join(ROOT, file);
    if (!fs.existsSync(target)) continue;
    for (const testCase of JSON.parse(fs.readFileSync(target, "utf8"))) {
      const users = testCase.user ? [testCase.user] : testCase.messages.filter((m) => m.role === "user").map((m) => m.content);
      users.filter((text) => text.length > minChars).forEach((text) => prompts.add(flat(text)));
    }
  }
  return prompts;
}

// ---------- clean ----------

// Returns {rows, removed: {reason: count}}.
export function cleanRows(rows, config) {
  const removed = {};
  const drop = (reason) => (removed[reason] = (removed[reason] || 0) + 1);
  const leaks = evalPrompts(config.eval_files);
  const seenRows = new Set();
  const answerCounts = new Map();
  const kept = [];

  for (const row of rows) {
    const issue = structureIssue(row, config) || (bmiMismatch(row) && "bmi_mismatch");
    if (issue) { drop(issue); continue; }

    const key = JSON.stringify(row.messages);
    if (seenRows.has(key)) { drop("exact_duplicate"); continue; }
    seenRows.add(key);

    if (row.messages.some((m) => m.role === "user" && leaks.has(flat(m.content)))) { drop("eval_leak"); continue; }

    const answer = row.messages.at(-1).content;
    if (!isToolCall(answer)) {
      const answerId = `${row.language}|${row.source}|${answerKey(answer)}`;
      const count = (answerCounts.get(answerId) || 0) + 1;
      answerCounts.set(answerId, count);
      if (count > (config.max_same_answer[row.source] ?? config.max_same_answer.default)) { drop("duplicate_answer"); continue; }
    }
    kept.push(row);
  }
  return { rows: kept, removed };
}
