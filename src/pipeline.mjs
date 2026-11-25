// The whole generator: sources -> clean -> split -> out/train.jsonl + out/val.jsonl.

import path from "node:path";
import { ROOT, writeJsonl } from "./util.mjs";
import { loadConfig } from "./config.mjs";
import { createLlm } from "./llm.mjs";
import { createRag } from "./rag.mjs";
import { cleanRows } from "./clean.mjs";
import { splitRows } from "./split.mjs";
import * as toolTemplates from "./sources/tool_templates.mjs";
import * as dataGaps from "./sources/data_gaps.mjs";
import * as guardrails from "./sources/guardrails.mjs";
import * as ragAnswers from "./sources/rag_answers.mjs";
import * as llmTools from "./sources/llm_tools.mjs";

// Scripted sources need no model; the others are written by the teacher LLM.
const SOURCES = [
  { name: "tool_templates", module: toolTemplates },
  { name: "data_gaps", module: dataGaps },
  { name: "guardrails", module: guardrails },
  { name: "rag_answers", module: ragAnswers },
  { name: "llm_tools", module: llmTools },
];

const counts = (object) => Object.entries(object).map(([key, n]) => `${key}=${n}`).join(" ") || "none";

export async function runPipeline({ config = loadConfig(), llm = createLlm(config.llm), rag = createRag(), log = console.log } = {}) {
  await llm.complete([{ role: "user", content: "ping" }], { temperature: 0, maxTokens: 1 }); // fail early if the teacher is unreachable

  const generated = [];
  for (const { name, module } of SOURCES) {
    const { rows, rejected = {}, failed = 0 } = await module.generate({ config, rag, llm });
    log(`${name}: ${rows.length} rows` + (failed ? `, ${failed} tasks without result` : "") + (Object.keys(rejected).length ? `\n  rejected texts: ${counts(rejected)}` : ""));
    generated.push(...rows);
  }

  const { rows, removed } = cleanRows(generated, config.clean);
  log(`clean: ${generated.length} -> ${rows.length} rows; removed: ${counts(removed)}`);

  const { train, val } = splitRows(rows, config.split);
  const toMessages = (list) => list.map(({ messages }) => ({ messages }));
  const outDir = path.resolve(ROOT, config.output.dir);
  writeJsonl(path.join(outDir, config.output.train), toMessages(train));
  writeJsonl(path.join(outDir, config.output.val), toMessages(val));
  log(`wrote ${train.length} rows to ${config.output.dir}/${config.output.train} and ${val.length} rows to ${config.output.dir}/${config.output.val}`);
  return { train, val };
}
