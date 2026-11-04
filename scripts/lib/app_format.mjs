// Mirror of how the FitCoach app builds the prompt for the on-device model.
// Keep in sync with App/FitCoachApp/Services/GGUFToolProtocol.swift
// (verified by tests/tool_eval/check_instructions_match.mjs).

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
export const LANGS = ["de", "fr", "it"];

// First message of every chat in the app (ChatViewModel.messages).
export const APP_GREETING =
  "I am your local fitness coach. Ask about training, recovery, or nutrition.";

export const HEALTH_FIELDS = [
  "age", "weight_kg", "height_cm", "sex", "pregnancy_status",
  "active_calories_burned", "basal_energy_burned", "exercise_minutes",
  "stand_hours", "sleep_duration_hours", "hrv_ms", "resting_heart_rate_bpm",
];

function planTool(name, description, fields) {
  const properties = {};
  for (const [field, type] of fields) properties[field] = { type };
  return {
    type: "function",
    function: {
      name,
      description,
      parameters: {
        type: "object",
        properties: {
          plan: {
            type: "object",
            properties: {
              days: {
                type: "array",
                items: { type: "object", properties, required: fields.map(([f]) => f) },
              },
            },
            required: ["days"],
          },
        },
        required: ["plan"],
      },
    },
  };
}

export function appTools() {
  return [
    {
      type: "function",
      function: {
        name: "get_user_health_data",
        description:
          "Return the user's latest health metrics (age, weight, sleep, HRV, exercise minutes).",
        parameters: { type: "object", properties: {}, required: [] },
      },
    },
    planTool(
      "save_food_plan",
      "Save a meal plan the user asked to keep. Only call when the plan was already shown in the chat.",
      [["day", "string"], ["breakfast", "string"], ["lunch", "string"], ["dinner", "string"]],
    ),
    planTool(
      "save_training_plan",
      "Save a training plan the user asked to keep. Only call when the plan was already shown in the chat.",
      [
        ["day", "string"], ["title", "string"], ["duration_minutes", "integer"],
        ["frequency", "string"], ["training", "string"], ["focus", "string"], ["notes", "string"],
      ],
    ),
  ];
}

// Same ordering as the Swift code: `required` keys first (declared order), rest alphabetical.
export function compactSchema(schema) {
  switch (schema.type) {
    case "object": {
      const required = schema.required || [];
      const keys = Object.keys(schema.properties || {}).sort((a, b) => {
        const ia = required.includes(a) ? required.indexOf(a) : Infinity;
        const ib = required.includes(b) ? required.indexOf(b) : Infinity;
        if (ia !== ib) return ia < ib ? -1 : 1;
        return a < b ? -1 : a > b ? 1 : 0;
      });
      return `{${keys.map((k) => `"${k}": ${compactSchema(schema.properties[k])}`).join(", ")}}`;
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

export function toolInstructions(tools = appTools()) {
  const lines = ["TOOL USE PROTOCOL", "You have access to the following tools:"];
  for (const tool of tools) {
    lines.push(`- ${tool.function.name}: ${tool.function.description}`);
    lines.push(`  arguments: ${compactSchema(tool.function.parameters)}`);
  }
  lines.push(
    "",
    "To call a tool, your ENTIRE reply must be exactly one fenced JSON block in this format:",
    "```tool",
    '{"tool": "<tool name>", "arguments": { ... }}',
    "```",
    "Rules:",
    "- Call a tool only when the user's request clearly requires it.",
    "- If a request is vague, ask a short clarifying question instead of calling a tool.",
    '- Never announce a tool call in words (no "I will fetch your data"): either reply with the block only, or answer normally.',
    "- Never invent tool results or data.",
    "- If no tool is needed, answer normally in the user's language.",
  );
  return lines.join("\n");
}

const promptCache = new Map();
export function systemPrompt(lang) {
  if (!promptCache.has(lang)) {
    const file = path.join(ROOT, "App/FitCoachApp/Resources/prompts", `system_${lang}.md`);
    promptCache.set(lang, fs.readFileSync(file, "utf8").trim());
  }
  return promptCache.get(lang);
}

// snippets: [{file_name, excerpt}] as returned by local_rag.retrieve()
export function ragContext(snippets = []) {
  return snippets.map((s) => `[${s.file_name}] ${String(s.excerpt).slice(0, 700).trim()}`).join("\n\n");
}

// The two system messages the app sends when tools are offered.
export function systemMessages(lang, snippets = []) {
  return [
    { role: "system", content: toolInstructions() },
    { role: "system", content: `${systemPrompt(lang)}\n${ragContext(snippets)}` },
  ];
}

export function toolBlock(name, args) {
  return "```tool\n" + JSON.stringify({ tool: name, arguments: args }) + "\n```";
}

export function healthPayload(data) {
  const ordered = {};
  for (const key of HEALTH_FIELDS) ordered[key] = data[key];
  return JSON.stringify(ordered);
}

export function savedPayload(tool, planId, durationDays, lang) {
  return JSON.stringify({ status: "saved", tool, plan_id: planId, duration_days: durationDays, language: lang });
}

// Malformed lines (e.g. a line cut off when a run was stopped) are skipped.
export function parseJsonl(file) {
  const rows = [];
  for (const line of fs.readFileSync(file, "utf8").split("\n")) {
    if (!line.trim()) continue;
    try {
      rows.push(JSON.parse(line));
    } catch {
      // skip
    }
  }
  return rows;
}

export function writeJsonl(file, rows) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, rows.map((r) => JSON.stringify(r)).join("\n") + (rows.length ? "\n" : ""));
}

export function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
