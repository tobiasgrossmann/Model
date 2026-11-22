import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { ROOT } from "../scripts/lib/app_format.mjs";

const cases = ["cases.json", "cases_round2.json"].flatMap((f) => JSON.parse(fs.readFileSync(path.join(ROOT, "tests/chat_probes", f), "utf8")));

test("chat probe cases are well-formed", () => {
  assert.ok(cases.length >= 66);
  const ids = new Set();
  for (const c of cases) {
    assert.ok(!ids.has(c.id), `duplicate id ${c.id}`);
    ids.add(c.id);
    assert.ok(["de", "fr", "it"].includes(c.prompt_lang), c.id);
    assert.ok(typeof c.expect === "string" && c.expect.length > 10, `${c.id} needs an expectation`);
    assert.equal(c.messages[0].role, "user", c.id);
    assert.ok(c.messages.every((m) => ["user", "assistant", "tool"].includes(m.role) && typeof m.content === "string"), c.id);
  }
});

test("probe prompts do not leak into the training data", { skip: !fs.existsSync(path.join(ROOT, "out/finetune_data.jsonl")) }, () => {
  const data = fs.readFileSync(path.join(ROOT, "out/finetune_data.jsonl"), "utf8");
  const users = new Set(cases.flatMap((c) => c.messages.filter((m) => m.role === "user" && m.content.length > 25).map((m) => m.content)));
  for (const u of users) assert.ok(!data.includes(JSON.stringify(u).slice(1, -1) + '"}'), `leaked: ${u}`);
});
