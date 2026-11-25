// Loads and validates specs/generator.json; loads prompt templates from prompts/*.md.

import fs from "node:fs";
import path from "node:path";
import { ROOT, readJson, fill } from "./util.mjs";

const REQUIRED = [
  "languages", "language_names", "llm.default_url", "llm.timeout_ms", "llm.top_p", "llm.request_retries", "llm.retry_delay_ms", "llm.concurrency",
  "sources.tool_templates.seed", "sources.tool_templates.per_language", "sources.tool_templates.retry_share", "sources.tool_templates.pregnant_share",
  "sources.data_gaps.seed", "sources.data_gaps.per_language", "sources.data_gaps.extreme_per_language", "sources.data_gaps.xlang_share",
  "sources.guardrails.seed", "sources.guardrails.per_guardrail_language", "sources.guardrails.attempts",
  "sources.rag_answers.seed", "sources.rag_answers.per_language", "sources.rag_answers.attempts",
  "sources.llm_tools.seed", "sources.llm_tools.per_language", "sources.llm_tools.attempts",
  "clean.max_tool_tokens", "clean.max_same_answer.default", "clean.plan_shown_min_chars", "clean.plan_exempt_scenarios", "clean.eval_files",
  "split.val_fraction", "split.seed", "output.dir", "output.train", "output.val",
];

export function loadConfig() {
  const config = readJson("specs/generator.json");
  for (const key of REQUIRED) {
    const value = key.split(".").reduce((node, part) => node?.[part], config);
    if (value === undefined) throw new Error(`specs/generator.json: missing "${key}"`);
  }
  return config;
}

// {name} placeholders in prompts/<name>.md are filled from vars.
export const loadText = (name, vars = {}) => fill(fs.readFileSync(path.join(ROOT, "prompts", `${name}.md`), "utf8").trim(), vars);

// A chat prompt file has "# system" and "# user" sections.
export function loadPrompt(name, vars = {}) {
  const parts = loadText(name, vars).split(/^# (system|user)\n/m); // ["", role, body, role, body, ...]
  const messages = [];
  for (let i = 1; i < parts.length; i += 2) messages.push({ role: parts[i], content: parts[i + 1].trim() });
  if (!messages.length || messages.at(-1).role !== "user") throw new Error(`prompts/${name}.md needs a "# user" section`);
  return messages;
}
