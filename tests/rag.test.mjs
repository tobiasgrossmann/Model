import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { ROOT } from "../src/util.mjs";

// The stopword list in specs/rag.json must be the one the app uses (App/.../RAGService.swift).
test("RAG stopwords match the Swift RAGService", () => {
  const swift = fs.readFileSync(path.join(ROOT, "App/FitCoachApp/Services/RAGService.swift"), "utf8");
  const block = swift.match(/static let stopwords: Set<String> = \[([\s\S]*?)\n    \]/)[1];
  const fromSwift = [...block.replace(/\/\/.*$/gm, "").matchAll(/"([^"]+)"/g)].map((m) => m[1]);
  const fromSpec = JSON.parse(fs.readFileSync(path.join(ROOT, "specs/rag.json"), "utf8")).stopwords;
  assert.deepEqual([...new Set(fromSpec)].sort(), [...new Set(fromSwift)].sort());
});

test("search finds the document a question is about, and nothing for stopword-only queries", async () => {
  const { createRag } = await import("../src/rag.mjs");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "rag-"));
  fs.writeFileSync(path.join(dir, "a.md"), "Schlaf und Erholung: Wer gut schläft, regeneriert schneller nach dem Training.");
  fs.writeFileSync(path.join(dir, "b.md"), "Salz im Essen: Die empfohlene Menge Speisesalz pro Tag ist begrenzt.");
  const rag = createRag({ ragDir: dir });
  assert.equal(rag.search("Wie wichtig ist Schlaf für die Erholung?")[0].file_name, "a.md");
  assert.deepEqual(rag.search("wie was wer"), []);
  assert.equal(rag.documents.length, 2);
});
