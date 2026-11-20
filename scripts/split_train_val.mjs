#!/usr/bin/env node
// Splits out/finetune_data.jsonl into out/train.jsonl and out/val.jsonl BY CONVERSATION.
// One conversation produces several rows (one per assistant message, growing history);
// the conversation id is the row id without its last "_<turn>" suffix.
// Rows of the same conversation never end up in different files.
//
// Usage: node scripts/split_train_val.mjs [--val-fraction 0.04] [--seed 3407]
//        [--in out/finetune_data.jsonl] [--meta out/work/finetune_data_with_metadata.jsonl]

import fs from "node:fs";
import path from "node:path";
import { ROOT, mulberry32, writeJsonl } from "./lib/app_format.mjs";

const argv = process.argv.slice(2);
const arg = (n, d) => {
  const i = argv.indexOf(`--${n}`);
  return i >= 0 ? argv[i + 1] : d;
};
const VAL_FRACTION = Number(arg("val-fraction", 0.04));
const SEED = Number(arg("seed", 3407));
const IN = path.resolve(ROOT, arg("in", "out/finetune_data.jsonl"));
const META = path.resolve(ROOT, arg("meta", "out/work/finetune_data_with_metadata.jsonl"));

const read = (p) => fs.readFileSync(p, "utf8").trim().split("\n").map((l) => JSON.parse(l));
const rows = read(IN);
const meta = read(META);
if (rows.length !== meta.length) throw new Error(`row count mismatch: ${rows.length} vs ${meta.length}; rerun scripts/clean_and_report.mjs`);

const groups = new Map(); // conversation id -> {language, idx[]}
meta.forEach((m, i) => {
  const key = m.id.replace(/_\d+$/, "");
  const g = groups.get(key) ?? { language: m.language, idx: [] };
  g.idx.push(i);
  groups.set(key, g);
});

// Per language, shuffle conversations deterministically and take the first share as validation.
const rng = mulberry32(SEED);
const byLang = new Map();
for (const [key, g] of groups) (byLang.get(g.language) ?? byLang.set(g.language, []).get(g.language)).push(key);
const valKeys = new Set();
for (const keys of byLang.values()) {
  keys.sort();
  for (let i = keys.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [keys[i], keys[j]] = [keys[j], keys[i]];
  }
  keys.slice(0, Math.max(1, Math.round(keys.length * VAL_FRACTION))).forEach((k) => valKeys.add(k));
}

const train = [];
const val = [];
for (const [key, g] of groups) for (const i of g.idx) (valKeys.has(key) ? val : train).push({ messages: rows[i].messages });

writeJsonl(path.join(ROOT, "out/train.jsonl"), train);
writeJsonl(path.join(ROOT, "out/val.jsonl"), val);
console.log(`conversations ${groups.size} (val ${valKeys.size}); rows train ${train.length}, val ${val.length}`);
