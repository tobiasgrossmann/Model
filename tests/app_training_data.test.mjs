import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import os from "node:os";
import { ROOT, systemMessages, toolBlock, toolInstructions, appTools } from "../scripts/lib/app_format.mjs";
import { validateGroundedAnswer, validateQuestion } from "../scripts/lib/grounded_validation.mjs";

test("tool block is a single fenced JSON object", () => {
  const block = toolBlock("get_user_health_data", {});
  assert.match(block, /^```tool\n\{.*\}\n```$/s);
  assert.deepEqual(JSON.parse(block.split("\n")[1]), { tool: "get_user_health_data", arguments: {} });
});

test("tool instructions list all three app tools", () => {
  const text = toolInstructions(appTools());
  for (const name of ["get_user_health_data", "save_food_plan", "save_training_plan"]) {
    assert.ok(text.includes(name), name);
  }
});

test("system messages follow the app layout", () => {
  const msgs = systemMessages("de", [{ file_name: "x.md", excerpt: "Beispieltext" }]);
  assert.equal(msgs.length, 2);
  assert.equal(msgs[0].role, "system");
  assert.ok(msgs[1].content.endsWith("[x.md] Beispieltext"));
});

test("grounded validation requires a known citation and shared content", () => {
  const snippets = [{ file_name: "016_krafttraining.md", excerpt: "Krafttraining zweimal pro Woche stärkt Muskulatur, Knochen und Gelenke nachhaltig." }];
  const good =
    "Krafttraining solltest du etwa zweimal pro Woche machen, weil es die Muskulatur, die Knochen und die Gelenke nachhaltig stärkt. Beginne mit leichten Gewichten und steigere dich langsam. [016_krafttraining.md]";
  assert.equal(validateGroundedAnswer(good, snippets, "de").ok, true);
  const noCite = good.replace("[016_krafttraining.md]", "");
  assert.ok(validateGroundedAnswer(noCite, snippets, "de").issues.includes("no_citation"));
  const unknown = good.replace("016_krafttraining.md", "999_other.md");
  assert.ok(validateGroundedAnswer(unknown, snippets, "de").issues.some((i) => i.startsWith("unknown_citation")));
});

test("question validation rejects document references", () => {
  assert.equal(validateQuestion("Wie oft pro Woche sollte ich Krafttraining machen?"), true);
  assert.equal(validateQuestion("Was steht in diesem Abschnitt über Training?"), false);
  assert.equal(validateQuestion("Kurz?"), false);
});

test("eval cases are well-formed", () => {
  const cases = JSON.parse(fs.readFileSync(path.join(ROOT, "tests/tool_eval/cases.json"), "utf8"));
  const ids = new Set();
  for (const c of cases) {
    assert.ok(!ids.has(c.id), `duplicate id ${c.id}`);
    ids.add(c.id);
    assert.ok(["de", "fr", "it"].includes(c.lang));
    assert.ok(c.user);
    assert.match(c.expect, /^(no_tool|tool:(get_user_health_data|save_food_plan|save_training_plan))$/);
  }
  assert.ok(cases.length >= 35);
});

test("generated tool scenarios have valid structure", () => {
  const out = path.join(os.tmpdir(), `tool_scenarios_${process.pid}.jsonl`);
  const run = spawnSync(process.execPath, ["scripts/generate_tool_scenarios.mjs", "--per-language", "6", "--seed", "3", "--out", out, "--no-rag"], { cwd: ROOT, encoding: "utf8" });
  assert.equal(run.status, 0, run.stderr);
  const rows = fs.readFileSync(out, "utf8").trim().split("\n").map((l) => JSON.parse(l));
  fs.unlinkSync(out);
  assert.ok(rows.length > 0);
  for (const row of rows) {
    assert.equal(row.messages[0].role, "system");
    assert.equal(row.messages[1].role, "system");
    const last = row.messages.at(-1);
    assert.equal(last.role, "assistant");
    if (last.content.startsWith("```tool")) {
      const call = JSON.parse(last.content.split("\n")[1]);
      assert.ok(["get_user_health_data", "save_food_plan", "save_training_plan"].includes(call.tool));
      if (call.tool !== "get_user_health_data") assert.ok(call.arguments.plan.days.length > 0);
    }
  }
});
