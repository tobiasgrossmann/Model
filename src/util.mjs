// Small shared helpers: paths, JSON/JSONL files, seeded random numbers, template filling.

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

export const readJson = (relativePath) => JSON.parse(fs.readFileSync(path.join(ROOT, relativePath), "utf8"));

export function writeJsonl(file, rows) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, rows.map((row) => JSON.stringify(row) + "\n").join(""));
}

// Replaces {name} placeholders. A placeholder without a value is a bug in the template or the caller.
export function fill(template, vars) {
  return template.replace(/\{(\w+)\}/g, (_, key) => {
    if (vars[key] === undefined) throw new Error(`Missing template value "${key}" in: ${template.slice(0, 80)}`);
    return String(vars[key]);
  });
}

function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Seeded random helpers. The same seed always produces the same sequence.
export function createRandom(seed) {
  const next = mulberry32(seed);
  const random = {
    next,
    pick: (items) => items[Math.floor(next() * items.length)],
    int: (min, max) => min + Math.floor(next() * (max - min + 1)),
    chance: (probability) => next() < probability,
    shuffle(items) {
      const copy = [...items];
      for (let i = copy.length - 1; i > 0; i--) {
        const j = Math.floor(next() * (i + 1));
        [copy[i], copy[j]] = [copy[j], copy[i]];
      }
      return copy;
    },
    // items: [{weight, ...}]
    weighted(items) {
      let roll = next() * items.reduce((sum, item) => sum + item.weight, 0);
      for (const item of items) if ((roll -= item.weight) < 0) return item;
      return items[0];
    },
  };
  return random;
}

export const normalizeText = (text) => text.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
