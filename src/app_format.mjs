// How the FitCoach app builds the prompt for the on-device model (specs/app.json).
// Training rows must look exactly like this, so the fine-tuned model sees at training time what it
// sees in the app. tests/tool_eval/check_instructions_match.mjs compares the tool protocol with the Swift code.

import fs from "node:fs";
import path from "node:path";
import { ROOT, readJson, fill } from "./util.mjs";

export const APP = readJson("specs/app.json");

const bmiCategory = (bmi) => (bmi < 18.5 ? "underweight" : bmi < 25 ? "normal" : bmi < 30 ? "overweight" : "obesity");
export const bmiOf = (weightKg, heightCm) => Math.round((weightKg / (heightCm / 100) ** 2) * 10) / 10;

// compact JSON-schema notation of the protocol: `required` keys first (declared order), rest alphabetical
function compactSchema(schema) {
  switch (schema.type) {
    case "object": {
      const required = schema.required || [];
      const rank = (key) => (required.includes(key) ? required.indexOf(key) : Infinity);
      const keys = Object.keys(schema.properties || {}).sort((a, b) => (rank(a) !== rank(b) ? (rank(a) < rank(b) ? -1 : 1) : a < b ? -1 : a > b ? 1 : 0));
      return `{${keys.map((key) => `"${key}": ${compactSchema(schema.properties[key])}`).join(", ")}}`;
    }
    case "array":
      return schema.items ? `[${compactSchema(schema.items)}]` : "[]";
    case "string":
      return '"string"';
    case "integer":
    case "number":
      return "number";
    case "boolean":
      return "true|false";
    default:
      return schema.type;
  }
}

export function toolInstructions() {
  const { title, intro, call_format, rules } = APP.protocol;
  const lines = [title, intro];
  for (const { function: tool } of APP.tools) {
    lines.push(`- ${tool.name}: ${tool.description}`, `  arguments: ${compactSchema(tool.parameters)}`);
  }
  lines.push("", call_format, "```tool", '{"tool": "<tool name>", "arguments": { ... }}', "```", "Rules:", ...rules.map((rule) => `- ${rule}`));
  return lines.join("\n");
}

const systemPrompts = new Map();
export function systemPrompt(lang) {
  if (!systemPrompts.has(lang)) {
    const file = path.join(ROOT, fill(APP.system_prompt_file, { lang }));
    systemPrompts.set(lang, fs.readFileSync(file, "utf8").trim());
  }
  return systemPrompts.get(lang);
}

// snippets: [{file_name, excerpt}] from rag.search()
export const ragContext = (snippets) => snippets.map((s) => `[${s.file_name}] ${s.excerpt.slice(0, 700).trim()}`).join("\n\n");

// The two system messages the app sends when tools are offered.
export function systemMessages(lang, snippets = []) {
  return [
    { role: "system", content: toolInstructions() },
    { role: "system", content: `${systemPrompt(lang)}\n${ragContext(snippets)}` },
  ];
}

// Prompt for the teacher model when it writes a coach answer: the app's two system messages plus an extra
// instruction, merged into ONE system message (the llama.cpp chat template accepts only one, at the start).
// The app greeting is left out; training rows keep the app's exact layout.
export function teacherMessages(lang, snippets, history, instruction) {
  const [tools, persona] = systemMessages(lang, snippets);
  return [{ role: "system", content: `${tools.content}\n\n${persona.content}\n\n${instruction}` }, ...history];
}

export const toolBlock = (name, args) => "```tool\n" + JSON.stringify({ tool: name, arguments: args }) + "\n```";

// The app's get_user_health_data result: HealthKit fields in fixed order, plus BMI computed by the app.
export function healthPayload(data) {
  const payload = {};
  for (const field of APP.health_fields) if (data[field] !== undefined) payload[field] = data[field];
  if (data.weight_kg > 0 && data.height_cm > 0) {
    payload.bmi = bmiOf(data.weight_kg, data.height_cm);
    payload.bmi_category = bmiCategory(payload.bmi);
  }
  return JSON.stringify(payload);
}

export const healthCall = () => ({ role: "assistant", content: toolBlock("get_user_health_data", {}) });

// episode: [{role: user|assistant|tool, content}] without system messages and greeting.
// Every assistant message becomes one row (history = everything before it). The system message carries
// the snippets for the latest user message, as the app builds it. With onlyLast, just the final answer
// is a training target (earlier assistant turns are context only).
export function episodeRows(episode, { search, lang, systemLang = lang, id, scenario, source, onlyLast = false }) {
  const rows = [];
  episode.forEach((turn, index) => {
    if (turn.role !== "assistant" || (onlyLast && index !== episode.length - 1)) return;
    const history = episode.slice(0, index).map(({ role, content }) => ({ role, content }));
    const lastUser = history.findLast((message) => message.role === "user");
    rows.push({
      id: `${id}_${index}`,
      language: lang,
      source,
      scenario,
      messages: [
        ...systemMessages(systemLang, lastUser ? search(lastUser.content) : []),
        { role: "assistant", content: APP.greeting },
        ...history,
        { role: "assistant", content: turn.content },
      ],
    });
  });
  return rows;
}
