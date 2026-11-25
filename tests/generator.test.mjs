import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { loadConfig } from "../src/config.mjs";
import { createRag } from "../src/rag.mjs";
import { runPipeline } from "../src/pipeline.mjs";
import { cleanRows, structureIssue } from "../src/clean.mjs";
import { splitRows, conversationId } from "../src/split.mjs";
import { systemMessages, episodeRows, healthCall, healthPayload, toolBlock, APP } from "../src/app_format.mjs";
import { detectLanguage, healthAnswerIssues, unknownNumberIssues, allNumbers } from "../src/checks.mjs";
import { createRandom, fill } from "../src/util.mjs";
import * as toolTemplates from "../src/sources/tool_templates.mjs";
import * as dataGaps from "../src/sources/data_gaps.mjs";
import * as guardrails from "../src/sources/guardrails.mjs";
import { createStubLlm } from "./helpers/stub_llm.mjs";

const config = loadConfig();
const rag = createRag();
const lines = (file) => fs.readFileSync(file, "utf8").trim().split("\n").map((line) => JSON.parse(line));

// A minimal valid row: greeting plus one user question and a plain answer.
function row(id, { lang = "de", source = "t", scenario = "s", user = "Wie oft soll ich trainieren?", answer = "Zwei bis drei Mal pro Woche reicht für den Anfang, das ist für dich ein guter Plan." } = {}) {
  return episodeRows([{ role: "user", content: user }, { role: "assistant", content: answer }], { search: () => [], lang, id, scenario, source })[0];
}

// ---------- pipeline ----------

test("pipeline writes train.jsonl and val.jsonl with messages only", async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "gen-"));
  const logs = [];
  const { train, val } = await runPipeline({ config: { ...config, output: { ...config.output, dir } }, llm: createStubLlm(), rag, log: (line) => logs.push(line) });

  const written = { train: lines(path.join(dir, config.output.train)), val: lines(path.join(dir, config.output.val)) };
  assert.equal(written.train.length, train.length);
  assert.equal(written.val.length, val.length);
  assert.ok(written.train.length > 1000 && written.val.length > 20);
  for (const item of [...written.train, ...written.val]) {
    assert.deepEqual(Object.keys(item), ["messages"]);
    assert.ok(item.messages[0].content.startsWith("TOOL USE PROTOCOL") && item.messages.at(-1).role === "assistant");
  }
  assert.ok(logs.some((line) => line.startsWith("llm_tools:")) && logs.some((line) => line.startsWith("clean:")));

  const trainConversations = new Set(train.map(conversationId));
  assert.ok(val.every((item) => !trainConversations.has(conversationId(item))), "a conversation is in train and val");
  const languages = new Set(val.map((item) => item.language));
  assert.deepEqual([...languages].sort(), [...config.languages].sort());
  const sources = new Set([...train, ...val].map((item) => item.source));
  assert.deepEqual([...sources].sort(), ["data_gaps", "guardrails", "llm_tools", "rag_answers", "tool_templates"]);
});

test("pipeline stops when the teacher is unreachable", async () => {
  const llm = { concurrency: 1, complete: async () => { throw new Error("LLM request failed"); } };
  await assert.rejects(runPipeline({ config, llm, rag, log: () => {} }), /LLM request failed/);
});

test("texts that fail the checks are dropped, not repaired, and reported", async () => {
  const llm = createStubLlm({ fail: (kind) => kind === "answer_guardrail" });
  const result = await guardrails.generate({ config, rag, llm });
  assert.ok(result.rows.length > 0 && result.rows.every((item) => item.scenario.endsWith("_health")), "only health-tool conversations use another answer prompt");
  assert.ok(result.failed > 0);
  assert.ok(result.rejected["answer:bad_length"] > 0);
});

// ---------- scripted sources ----------

test("scripted sources are deterministic and rows have the app layout", async () => {
  for (const source of [toolTemplates, dataGaps]) {
    const a = (await source.generate({ config, rag })).rows;
    const b = (await source.generate({ config, rag })).rows;
    assert.deepEqual(a, b);
    assert.ok(a.length > 100);
    for (const item of a.slice(0, 200)) {
      assert.ok(item.messages[0].content.startsWith("TOOL USE PROTOCOL"));
      assert.equal(item.messages[1].role, "system");
      assert.equal(item.messages[2].content, APP.greeting);
    }
  }
});

test("scripted sources produce a row structure the clean step accepts", async () => {
  const rows = [...(await toolTemplates.generate({ config, rag })).rows, ...(await dataGaps.generate({ config, rag })).rows];
  const issues = {};
  for (const item of rows) {
    const issue = structureIssue(item, config.clean);
    if (issue) issues[issue] = (issues[issue] || 0) + 1;
  }
  const bad = Object.entries(issues).filter(([issue]) => issue !== "answer_language_mismatch");
  assert.deepEqual(bad, []);
});

// ---------- clean ----------

test("clean drops exact duplicates and caps identical answers per source", () => {
  const a = row("a_1", { user: "Frage eins?" });
  const b = row("b_1", { user: "Frage zwei?" }); // same answer text as a -> over the cap of 1
  const dup = { ...a, id: "c_1" };
  const { rows, removed } = cleanRows([a, b, dup], config.clean);
  assert.deepEqual(rows.map((r) => r.id), ["a_1_1"]);
  assert.equal(removed.exact_duplicate, 1);
  assert.equal(removed.duplicate_answer, 1);
});

test("clean drops rows whose user message is an evaluation prompt", () => {
  const leaked = row("leak_1", { user: "Wie war mein Schlaf diese Woche?", answer: "Das sind meine Gedanken zu deinem Schlaf in dieser Woche, und sie sind ziemlich ausführlich." });
  const { rows, removed } = cleanRows([leaked], config.clean);
  assert.equal(rows.length, 0);
  assert.equal(removed.eval_leak, 1);
});

test("clean drops a save call without a shown plan and a wrong BMI", () => {
  const call = toolBlock("save_food_plan", { plan: { days: [{ day: "Montag", breakfast: "a", lunch: "b", dinner: "c" }] } });
  const noPlan = row("np_1", { user: "Bitte speichere den Plan.", answer: call });
  assert.equal(structureIssue(noPlan, config.clean), "save_without_plan_in_context");

  const persona = { weight_kg: 80, height_cm: 180, sleep_duration_hours: 7 };
  const wrongBmi = episodeRows([
    { role: "user", content: "Wie ist mein BMI?" }, healthCall(), { role: "tool", content: healthPayload(persona) },
    { role: "assistant", content: "Dein BMI liegt bei 31,5 und das ist für dich ein Wert, den wir uns genauer ansehen sollten." },
  ], { search: () => [], lang: "de", id: "bmi", scenario: "s", source: "t" }).at(-1);
  assert.equal(cleanRows([wrongBmi], config.clean).removed.bmi_mismatch, 1);
});

test("clean drops answers in the wrong language", () => {
  const wrong = row("lang_1", { lang: "fr", answer: "Das ist eine längere Antwort in deutscher Sprache, die nicht zu der französischen Sprache passt." });
  assert.equal(structureIssue(wrong, config.clean), "answer_language_mismatch");
});

// ---------- split ----------

test("split keeps conversations together and puts every language in val", () => {
  const rows = [];
  for (const lang of config.languages) {
    for (let c = 0; c < 60; c++) {
      rows.push(row(`${lang}_conv${c}_1`, { lang }), row(`${lang}_conv${c}_3`, { lang }), row(`${lang}_conv${c}_3_retry`, { lang }));
    }
  }
  const { train, val } = splitRows(rows, config.split);
  assert.equal(train.length + val.length, rows.length);
  const valIds = new Set(val.map(conversationId));
  assert.ok(train.every((item) => !valIds.has(conversationId(item))));
  assert.ok(config.languages.every((lang) => val.some((item) => item.language === lang)));
  assert.deepEqual(splitRows(rows, config.split).val.map((r) => r.id), val.map((r) => r.id));
  assert.equal(conversationId({ id: "x_3_retry" }), "x");
});

// ---------- checks and format ----------

test("language detection is null for ties", () => {
  assert.equal(detectLanguage("Je propose du sport"), null);
  assert.equal(detectLanguage("Das ist ein Plan für die Woche"), "de");
});

test("number check allows tool values and rejects invented numbers", () => {
  const persona = { weight_kg: 80, height_cm: 180, sleep_duration_hours: 6.5, active_calories_burned: 300, basal_energy_burned: 1700 };
  assert.deepEqual(unknownNumberIssues("Du hast 6,5 Stunden geschlafen.", allNumbers(JSON.stringify(persona))), []);
  assert.deepEqual(unknownNumberIssues("Du brauchst 2350 Kalorien.", allNumbers("Hallo")), ["unknown_number:2350"]);
  const answer = "Du hast 6,5 Stunden geschlafen und das ist etwas wenig für dich, versuche früher ins Bett zu gehen.";
  assert.deepEqual(healthAnswerIssues(answer, persona, "de"), []);
  assert.ok(healthAnswerIssues("Du hast sehr wenig geschlafen und solltest dich mehr erholen, das ist wichtig.", persona, "de").includes("uses_no_data_values"));
});

test("app format: system messages, snippets for the last user message, one row per assistant turn", () => {
  const search = (query) => [{ file_name: "x.md", excerpt: `Snippet zu ${query}` }];
  const rows = episodeRows(
    [{ role: "user", content: "eins" }, { role: "assistant", content: "A1" }, { role: "user", content: "zwei" }, { role: "assistant", content: "A2" }],
    { search, lang: "de", id: "e", scenario: "s", source: "t" },
  );
  assert.deepEqual(rows.map((r) => r.id), ["e_1", "e_3"]);
  assert.ok(rows[1].messages[1].content.includes("[x.md] Snippet zu zwei"));
  assert.equal(rows[1].messages.at(-1).content, "A2");
  assert.equal(systemMessages("fr")[1].role, "system");
});

test("fill throws on a missing variable and random is reproducible", () => {
  assert.throws(() => fill("Hallo {name}", {}), /name/);
  assert.equal(fill("Hallo {name}", { name: "Welt" }), "Hallo Welt");
  const draw = (seed) => Array.from({ length: 5 }, ((random) => () => random.int(1, 100))(createRandom(seed)));
  assert.deepEqual(draw(5), draw(5));
  assert.notDeepEqual(draw(5), draw(6));
});
