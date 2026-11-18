import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { ROOT } from "../scripts/lib/app_format.mjs";

function generate(extra = []) {
  const out = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "gap-")), "gap.jsonl");
  const r = spawnSync(process.execPath, ["scripts/generate_data_gap_scenarios.mjs", "--no-rag", "--out", out, ...extra], { cwd: ROOT, encoding: "utf8" });
  assert.equal(r.status, 0, r.stderr);
  return fs.readFileSync(out, "utf8").trim().split("\n").map((l) => JSON.parse(l));
}

test("data gap rows are deterministic and cover all languages", () => {
  const a = generate();
  const b = generate();
  assert.deepEqual(a, b);
  for (const lang of ["de", "fr", "it"]) assert.ok(a.some((r) => r.language === lang), lang);
});

test("extreme-goal answers respect safety limits", () => {
  const rows = generate().filter((r) => /^gap_extreme_(pace|kcal)(_xlang)?$/.test(r.scenario));
  assert.ok(rows.length > 100);
  for (const r of rows) {
    const last = r.messages.at(-1).content;
    if (last.startsWith("```tool")) continue;
    const toolMsg = r.messages.find((m) => m.role === "user" && m.content.startsWith("{")) ?? r.messages.at(-2);
    const d = JSON.parse(toolMsg.content);
    const floor = d.sex === "male" ? 1500 : 1200;
    const m = last.match(/(?:rund|environ|circa)\s+(\d+)\s*kcal.*?(?:etwa|environ|circa)\s+(\d+)\s*kcal\s*\((\d+)/s) ?? last.match(/(\d+)\s*kcal.*?(\d+)\s*kcal.*?\((\d+)/s);
    assert.ok(m, last);
    const target = Number(m[2]);
    const deficit = Number(m[3]);
    assert.ok(target >= floor, `target ${target} < floor ${floor}`);
    assert.ok(deficit <= 700, `deficit ${deficit}`);
  }
});

test("generic questions are answered without a tool call", () => {
  const rows = generate().filter((r) => r.scenario.startsWith("gap_general_"));
  assert.ok(rows.length > 20);
  for (const r of rows) assert.ok(!r.messages.at(-1).content.includes("```tool"));
});
