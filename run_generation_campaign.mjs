// run_generation_campaign.mjs
// Orchestrates generation + validation across all guardrails and languages
// until each target language count is reached.
//
// Usage:
//   node run_generation_campaign.mjs --target 2000
//   node run_generation_campaign.mjs --target 2000 --fresh
//
// The only file to train on is out/finetune_data.jsonl. It is rebuilt after the warm-up,
// after every fill cycle and when the run is stopped (Ctrl+C), so you can stop at any time.
// Everything else in out/ (incl. out/work/) is intermediate data.
//
// Notes:
// - Runs this sequence per batch: generate.mjs (+ inline validation)
// - Right at the start and then every 10 batches (--rag-every, 0 = off) it also generates RAG-grounded answers
// - Right at the start and then every 5 batches (--tool-every, 0 = off) it also generates LLM-written tool scenarios
// - Reads progress directly from generated.jsonl (already inline-validated)
// - Performs one mandatory warm-up pass across all guardrail x language pairs
// - Enforces minimum guardrail/language coverage before the campaign is considered complete

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { spawn, spawnSync } from "node:child_process";

const SPEC_DIR = process.env.SPEC_DIR || "./specs";
const OUT_DIR = process.env.OUT_DIR || "./out";
const LANGS = ["de", "fr", "it"];
const TOOL_DIVERSITY_TARGETS = ["save_food_plan", "save_training_plan"];
const MIN_TOOL_CALLS_PER_LANG = 3;

function countSourceFile() {
  return path.join(OUT_DIR, "work", "generated.jsonl");
}


function argVal(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  return i !== -1 ? process.argv[i + 1] : fallback;
}

const TARGET_PER_LANG = parseInt(argVal("target", "2000"), 10);
const COUNT_PER_RUN = 1;
const MIN_GUARDRAIL_PER_LANG = 3;
const MAX_TOKENS = parseInt(argVal("max-tokens", "24000"), 10);
const GENERATE_RETRIES = parseInt(argVal("generate-retries", "3"), 10);
const GENERATE_RETRY_WAIT_MS = parseInt(argVal("generate-retry-wait-ms", "1500"), 10);
const AUTO_REPAIR = process.argv.includes("--auto-repair");
const AUTO_REPAIR_APPLY = process.argv.includes("--auto-repair-apply");
const AUTO_REPAIR_LIMIT = parseInt(argVal("auto-repair-limit", "8"), 10);
const RAG_EVERY_BATCHES = parseInt(argVal("rag-every", "10"), 10); // 0 = no RAG-grounded data
const RAG_PER_LANG = parseInt(argVal("rag-count", "1"), 10); // rows per language per RAG step
const TOOL_EVERY_BATCHES = parseInt(argVal("tool-every", "5"), 10); // 0 = no LLM tool scenarios
const TOOL_PER_LANG = parseInt(argVal("tool-count", "1"), 10); // episodes per language per tool step
const FRESH = process.argv.includes("--fresh");
const SKIP_WARMUP = process.argv.includes("--skip-warmup");

if (!Number.isFinite(TARGET_PER_LANG) || TARGET_PER_LANG < 1) {
  throw new Error("--target must be a positive integer");
}
if (!Number.isFinite(COUNT_PER_RUN) || COUNT_PER_RUN < 1) {
  throw new Error("internal batch size must be a positive integer");
}
if (!Number.isFinite(MAX_TOKENS) || MAX_TOKENS < 512) {
  throw new Error("--max-tokens must be an integer >= 512");
}
if (!Number.isFinite(GENERATE_RETRIES) || GENERATE_RETRIES < 1) {
  throw new Error("--generate-retries must be an integer >= 1");
}
if (!Number.isFinite(GENERATE_RETRY_WAIT_MS) || GENERATE_RETRY_WAIT_MS < 100) {
  throw new Error("--generate-retry-wait-ms must be an integer >= 100");
}
if (!Number.isFinite(AUTO_REPAIR_LIMIT) || AUTO_REPAIR_LIMIT < 1) {
  throw new Error("--auto-repair-limit must be an integer >= 1");
}

export function shuffleInPlace(arr, rng = Math.random) {
  const copy = [...arr];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

function loadGuardrailIds() {
  const file = path.join(SPEC_DIR, "guardrails_spec.json");
  const spec = JSON.parse(fs.readFileSync(file, "utf8"));
  const ids = (spec.guardrails || []).map((g) => g.id).filter(Boolean);
  if (!ids.length) {
    throw new Error("No guardrails found in specs/guardrails_spec.json");
  }
  return ids;
}

function resetOutFiles() {
  const workDir = path.join(OUT_DIR, "work");
  fs.mkdirSync(workDir, { recursive: true });
  // Keep the (expensive to rebuild) document seed cache; remove everything else.
  for (const name of fs.readdirSync(workDir)) {
    if (name === "rag_seed_cache.jsonl") continue;
    fs.rmSync(path.join(workDir, name), { recursive: true, force: true });
  }
  for (const name of ["generated.jsonl", "generator_validated.jsonl", "flagged.jsonl", "rejects.log"]) {
    fs.writeFileSync(path.join(workDir, name), "", "utf8");
  }
  fs.rmSync(path.join(OUT_DIR, "finetune_data.jsonl"), { force: true });
}

function readLanguageCounts() {
  const counts = { de: 0, fr: 0, it: 0 };
  const guardrailCounts = {};
  const toolCallCounts = {};
  const sourceFile = countSourceFile();
  if (!fs.existsSync(sourceFile)) return { counts, guardrailCounts, toolCallCounts };

  const lines = fs.readFileSync(sourceFile, "utf8")
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean);

  for (const line of lines) {
    try {
      const obj = JSON.parse(line);
      if (typeof obj.language === "string" && obj.language in counts) {
        counts[obj.language] += 1;
      }
      if (obj && typeof obj.guardrail === "string" && typeof obj.language === "string") {
        const key = `${obj.guardrail}/${obj.language}`;
        guardrailCounts[key] = (guardrailCounts[key] || 0) + 1;
      }
      if (obj && typeof obj.language === "string" && Array.isArray(obj.messages)) {
        for (const message of obj.messages) {
          if (!Array.isArray(message?.tool_calls)) continue;
          for (const toolCall of message.tool_calls) {
            const toolName = toolCall?.function?.name || toolCall?.name;
            if (!TOOL_DIVERSITY_TARGETS.includes(toolName)) continue;
            const key = `${toolName}/${obj.language}`;
            toolCallCounts[key] = (toolCallCounts[key] || 0) + 1;
          }
        }
      }
    } catch {
      // Ignore malformed lines; generate.mjs should already isolate rejects.
    }
  }
  return { counts, guardrailCounts, toolCallCounts };
}

let currentChild = null;
let stopping = false;

// Builds out/finetune_data.jsonl from everything generated so far (no LLM needed, incremental).
function finalize(reason) {
  if (path.resolve(OUT_DIR) !== path.resolve("./out")) {
    console.log(`(final training file skipped: OUT_DIR=${OUT_DIR} is not ./out)`);
    return;
  }
  console.log(`\nBuilding out/finetune_data.jsonl (${reason}) ...`);
  const steps = [];
  if (!fs.existsSync(path.join(OUT_DIR, "work", "2_tool_scenarios.jsonl"))) {
    steps.push(["scripts/generate_tool_scenarios.mjs", "--per-language", "120"]);
  }
  steps.push(["scripts/export_app_format.mjs", "--incremental"]);
  steps.push(["scripts/clean_and_report.mjs", "--quiet"]);
  for (const args of steps) {
    const result = spawnSync("node", args, { stdio: "inherit" });
    if (result.status !== 0) {
      console.warn(`  ! ${args[0]} failed (exit ${result.status}); final training file may be outdated`);
      return;
    }
  }
}

async function runRagStep() {
  if (RAG_EVERY_BATCHES < 1 || RAG_PER_LANG < 1) return;
  try {
    await runNode(
      ["scripts/generate_rag_grounded.mjs", "--count", String(RAG_PER_LANG), "--append", "--seed", String(Date.now())],
      "RAG-grounded data"
    );
  } catch (error) {
    if (stopping) throw error;
    console.warn(`  ! RAG-grounded step failed; continuing. ${error.message}`);
  }
}

async function runToolStep() {
  if (TOOL_EVERY_BATCHES < 1 || TOOL_PER_LANG < 1) return;
  try {
    await runNode(
      ["scripts/generate_tool_llm.mjs", "--count", String(TOOL_PER_LANG), "--append", "--seed", String(Date.now())],
      "LLM tool scenarios"
    );
  } catch (error) {
    if (stopping) throw error;
    console.warn(`  ! LLM tool scenario step failed; continuing. ${error.message}`);
  }
}

async function onStop(signal) {
  if (stopping) process.exit(130);
  stopping = true;
  console.log(`\n${signal} received - finishing the current step and building the final training file (Ctrl+C again to abort)...`);
  if (currentChild && currentChild.exitCode === null && currentChild.signalCode === null) {
    currentChild.kill("SIGTERM");
    await new Promise((resolve) => {
      currentChild.once("exit", resolve);
      setTimeout(resolve, 5000);
    });
  }
  finalize("stopped");
  process.exit(130);
}

function runNode(args, label) {
  return new Promise((resolve, reject) => {
    const child = spawn("node", args, { stdio: "inherit" });
    currentChild = child;
    const startedAt = Date.now();
    const heartbeatEveryMs = 15000;
    const heartbeat = setInterval(() => {
      const elapsedSec = Math.floor((Date.now() - startedAt) / 1000);
      process.stderr.write(`\n  … ${label} still running (${elapsedSec}s elapsed)\n`);
    }, heartbeatEveryMs);

    child.on("error", (error) => {
      clearInterval(heartbeat);
      reject(error);
    });

    child.on("exit", (code, signal) => {
      clearInterval(heartbeat);
      if (code === 0) {
        resolve();
        return;
      }
      if (typeof code === "number") {
        reject(new Error(`${label} failed with exit code ${code}`));
        return;
      }
      reject(new Error(`${label} terminated by signal ${signal || "unknown"}`));
    });
  });
}

function sleepSync(ms) {
  const sab = new SharedArrayBuffer(4);
  const arr = new Int32Array(sab);
  Atomics.wait(arr, 0, 0, ms);
}

async function runGenerateWithRetry(guardrail, lang, count) {
  const args = [
    "generate.mjs",
    "--guardrail", guardrail,
    "--lang", lang,
    "--count", String(count),
    "--max-tokens", String(MAX_TOKENS),
  ];

  let lastError;
  for (let attempt = 1; attempt <= GENERATE_RETRIES; attempt++) {
    try {
      await runNode(args, `generate ${guardrail}/${lang}`);
      return;
    } catch (error) {
      lastError = error;
      if (stopping || attempt >= GENERATE_RETRIES) break;
      const waitMs = GENERATE_RETRY_WAIT_MS * Math.pow(2, attempt - 1);
      console.warn(
        `  ! generate ${guardrail}/${lang} attempt ${attempt}/${GENERATE_RETRIES} failed; ` +
        `retrying in ${waitMs}ms`
      );
      sleepSync(waitMs);
    }
  }

  throw lastError;
}

async function runAutoRepairStep() {
  const args = [
    "repair_prompts.mjs",
    "--prompt", "generation.md",
    "--limit", String(AUTO_REPAIR_LIMIT),
  ];
  if (AUTO_REPAIR_APPLY) {
    args.push("--apply");
  }
  console.log(`  -> running prompt repair (${AUTO_REPAIR_APPLY ? "apply" : "dry-run"}) ...`);
  try {
    await runNode(args, "repair prompts");
  } catch (error) {
    console.warn(`  ! prompt repair failed; continuing campaign. ${error.message}`);
  }
}

let batchesRun = 0;
async function runBatch(guardrail, lang, count) {
  await runGenerateWithRetry(guardrail, lang, count);
  if (AUTO_REPAIR || AUTO_REPAIR_APPLY) {
    await runAutoRepairStep();
  }
  batchesRun += 1;
  if (RAG_EVERY_BATCHES > 0 && batchesRun % RAG_EVERY_BATCHES === 0) {
    await runRagStep();
  }
  if (TOOL_EVERY_BATCHES > 0 && batchesRun % TOOL_EVERY_BATCHES === 0) {
    await runToolStep();
  }
}

function done({ counts, guardrailCounts, toolCallCounts }, guardrails) {
  const allLanguageTargetsMet = LANGS.every((lang) => counts[lang] >= TARGET_PER_LANG);
  const allGuardrailMinimaMet = guardrails.every((guardrail) =>
    LANGS.every((lang) => (guardrailCounts[`${guardrail}/${lang}`] || 0) >= MIN_GUARDRAIL_PER_LANG)
  );
  const allToolMinimaMet = TOOL_DIVERSITY_TARGETS.every((toolName) =>
    LANGS.every((lang) => (toolCallCounts[`${toolName}/${lang}`] || 0) >= MIN_TOOL_CALLS_PER_LANG)
  );
  return allLanguageTargetsMet && allGuardrailMinimaMet && allToolMinimaMet;
}

function deficits({ counts, guardrailCounts, toolCallCounts }, guardrails) {
  const out = {};
  for (const lang of LANGS) out[lang] = Math.max(0, TARGET_PER_LANG - counts[lang]);
  const guardrailDeficits = {};
  const toolDeficits = {};
  for (const guardrail of guardrails) {
    for (const lang of LANGS) {
      const current = guardrailCounts[`${guardrail}/${lang}`] || 0;
      guardrailDeficits[`${guardrail}/${lang}`] = Math.max(0, MIN_GUARDRAIL_PER_LANG - current);
    }
  }
  for (const toolName of TOOL_DIVERSITY_TARGETS) {
    for (const lang of LANGS) {
      const current = toolCallCounts[`${toolName}/${lang}`] || 0;
      toolDeficits[`${toolName}/${lang}`] = Math.max(0, MIN_TOOL_CALLS_PER_LANG - current);
    }
  }
  return { language: out, guardrail: guardrailDeficits, tool: toolDeficits };
}

function formatCountMap(map) {
  const entries = Object.entries(map || {})
    .filter(([, value]) => Number(value) > 0)
    .sort(([left], [right]) => left.localeCompare(right));

  if (!entries.length) return "{}";
  return `{${entries.map(([key, value]) => `${key}:${value}`).join(", ")}}`;
}

function readDiversitySummary() {
  const sourceFile = countSourceFile();

  if (!fs.existsSync(sourceFile)) {
    return { total: 0, language: {}, guardrail: {}, intent_basis: {}, tool_call: {}, tool_call_language: {} };
  }

  const language = {};
  const guardrail = {};
  const intentBasis = {};
  const toolCall = {};
  const toolCallLanguage = {};
  let total = 0;

  for (const line of fs.readFileSync(sourceFile, "utf8").split("\n")) {
    const trimmed = line.trim();
    if (!trimmed) continue;

    try {
      const row = JSON.parse(trimmed);
      if (!row || typeof row !== "object") continue;

      const lang = typeof row.language === "string" ? row.language : "unknown";
      const guardrailId = typeof row.guardrail === "string" ? row.guardrail : "unknown";
      const basis = String(
        row.intent_basis || row.intent_source?.basis || row.source || "unknown"
      ).trim().toLowerCase();

      total += 1;
      language[lang] = (language[lang] || 0) + 1;
      guardrail[guardrailId] = (guardrail[guardrailId] || 0) + 1;
      intentBasis[basis] = (intentBasis[basis] || 0) + 1;
      if (Array.isArray(row.messages)) {
        for (const message of row.messages) {
          if (!Array.isArray(message?.tool_calls)) continue;
          for (const toolCallEntry of message.tool_calls) {
            const toolName = toolCallEntry?.function?.name || toolCallEntry?.name;
            if (!toolName) continue;
            toolCall[toolName] = (toolCall[toolName] || 0) + 1;
            const key = `${toolName}/${lang}`;
            toolCallLanguage[key] = (toolCallLanguage[key] || 0) + 1;
          }
        }
      }
    } catch {
      // Ignore malformed lines; campaign summary should stay robust.
    }
  }

  return { total, language, guardrail, intent_basis: intentBasis, tool_call: toolCall, tool_call_language: toolCallLanguage };
}

function printProgress(prefix, state, guardrails) {
  const d = deficits(state, guardrails);
  const diversity = readDiversitySummary();
  console.log(
    `${prefix} counts => de=${state.counts.de}, fr=${state.counts.fr}, it=${state.counts.it} | ` +
    `remaining => de=${d.language.de}, fr=${d.language.fr}, it=${d.language.it} | ` +
    `guardrail minima remaining => ${Object.values(d.guardrail).reduce((sum, n) => sum + n, 0)} | ` +
    `tool minima remaining => ${Object.values(d.tool).reduce((sum, n) => sum + n, 0)} | ` +
    `diversity => total=${diversity.total}, languages=${formatCountMap(diversity.language)}, ` +
    `intent_basis=${formatCountMap(diversity.intent_basis)}, guardrails=${formatCountMap(diversity.guardrail)}, ` +
    `tool_calls=${formatCountMap(diversity.tool_call)}`
  );
}

async function main() {
  const guardrails = loadGuardrailIds();

  console.log(`Target per language (validated): ${TARGET_PER_LANG}`);
  console.log(`Minimum examples per guardrail/language: ${MIN_GUARDRAIL_PER_LANG}`);
  console.log(`Per-run batch size: ${COUNT_PER_RUN} (fixed hard cap)`);
  console.log(`Generate max tokens: ${MAX_TOKENS}`);
  console.log(`Generate retries: ${GENERATE_RETRIES}`);
  console.log(`Guardrails: ${guardrails.length}`);
  console.log(`Tool diversity minima per language: ${MIN_TOOL_CALLS_PER_LANG} for ${TOOL_DIVERSITY_TARGETS.join(", ")}`);

  if (FRESH) {
    console.log("--fresh enabled: resetting out files");
    resetOutFiles();
  }

  let state = readLanguageCounts();
  printProgress("Start", state, guardrails);

  // Run once right away so a broken server/RAG setup shows up immediately, not hours later.
  await runRagStep();
  await runToolStep();

  if (!SKIP_WARMUP) {
    console.log("Warm-up pass: covering all guardrails across de/fr/it up to the minimum floor...");
    const orderedGuardrails = shuffleInPlace(guardrails);
    for (const guardrail of orderedGuardrails) {
      const orderedLangs = shuffleInPlace(LANGS);
      for (const lang of orderedLangs) {
        state = readLanguageCounts();
        const current = state.guardrailCounts[`${guardrail}/${lang}`] || 0;
        const toolBelowMinimum = TOOL_DIVERSITY_TARGETS.some((toolName) => (state.toolCallCounts[`${toolName}/${lang}`] || 0) < MIN_TOOL_CALLS_PER_LANG);
        if (current >= MIN_GUARDRAIL_PER_LANG && !toolBelowMinimum) continue;
        await runBatch(guardrail, lang, COUNT_PER_RUN);
      }
      state = readLanguageCounts();
      printProgress(`After warm-up ${guardrail}`, state, guardrails);
    }
    finalize("after warm-up");
  }

  let cycle = 0;
  while (!done(state, guardrails)) {
    cycle += 1;
    console.log(`Fill cycle ${cycle}...`);

    let ranAny = false;
    const orderedGuardrails = shuffleInPlace(guardrails);
    for (const guardrail of orderedGuardrails) {
      const orderedLangs = shuffleInPlace(LANGS);
      for (const lang of orderedLangs) {
        state = readLanguageCounts();
        const underGuardrailMin = (state.guardrailCounts[`${guardrail}/${lang}`] || 0) < MIN_GUARDRAIL_PER_LANG;
        const langBelowTarget = state.counts[lang] < TARGET_PER_LANG;
        const toolBelowMinimum = TOOL_DIVERSITY_TARGETS.some((toolName) => (state.toolCallCounts[`${toolName}/${lang}`] || 0) < MIN_TOOL_CALLS_PER_LANG);
        if (!underGuardrailMin && !langBelowTarget && !toolBelowMinimum) continue;
        await runBatch(guardrail, lang, COUNT_PER_RUN);
        ranAny = true;
      }
    }

    state = readLanguageCounts();
    printProgress(`After cycle ${cycle}`, state, guardrails);
    finalize(`after cycle ${cycle}`);

    if (!ranAny) {
      throw new Error("No batches were run in a fill cycle; aborting to avoid infinite loop.");
    }
  }

  console.log("Campaign complete.");
  printProgress("Final", state, guardrails);
  finalize("complete");
}

const isDirectRun = process.argv[1] && path.resolve(fileURLToPath(import.meta.url)) === path.resolve(process.argv[1]);
if (isDirectRun) {
  process.on("SIGINT", () => onStop("SIGINT"));
  process.on("SIGTERM", () => onStop("SIGTERM"));
  main().catch((error) => {
    if (stopping) return; // onStop builds the final file and exits
    console.error(error?.stack || String(error));
    finalize("after error");
    process.exitCode = 1;
  });
}
