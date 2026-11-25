// Local retrieval over rag/*.md. JS port of App/FitCoachApp/Services/RAGService.swift, so the
// snippets in the training prompts are the ones the app would put into its system prompt.
//
//   score = hits / sqrt(|query tokens| * |chunk tokens|)

import fs from "node:fs";
import path from "node:path";
import { ROOT, readJson } from "./util.mjs";

const normalize = (text) => text.normalize("NFD").replace(/\p{M}+/gu, "").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
const tokens = (text) => normalize(text).split(" ").filter((token) => token.length > 1);

function overlapScore(queryTokens, chunkTokens) {
  if (!queryTokens.size || !chunkTokens.size) return 0;
  let hits = 0;
  for (const token of queryTokens) if (chunkTokens.has(token)) hits++;
  return hits / Math.sqrt(queryTokens.size * chunkTokens.size);
}

// Paragraph-based chunks of at most chunkChars characters; each chunk starts with the tail of the previous one.
function splitIntoChunks(text, chunkChars, overlapChars) {
  const paragraphs = text.split(/\n\s*\n/).map((p) => p.replace(/\s+/g, " ").trim()).filter(Boolean);
  const chunks = [];
  let current = "";
  for (const paragraph of paragraphs) {
    const candidate = current ? `${current}\n\n${paragraph}` : paragraph;
    if (candidate.length <= chunkChars) {
      current = candidate;
      continue;
    }
    if (current) chunks.push(current);
    const tail = current.slice(-overlapChars).trim();
    current = tail ? `${tail}\n\n${paragraph}` : paragraph;
  }
  if (current) chunks.push(current);
  return chunks;
}

export function createRag({ ragDir = path.join(ROOT, "rag"), settings = readJson("specs/rag.json") } = {}) {
  const stopwords = new Set(settings.stopwords);
  const documents = fs.readdirSync(ragDir)
    .filter((name) => name.endsWith(".md"))
    .sort()
    .map((name) => ({ name, text: fs.readFileSync(path.join(ragDir, name), "utf8") }));

  const chunks = documents.flatMap(({ name, text }) =>
    splitIntoChunks(text, settings.chunk_chars, settings.overlap_chars).map((chunk) => ({
      fileName: name,
      text: chunk,
      tokens: new Set(tokens(chunk)),
    })));

  // Best chunk per document; hits below half of the best score are dropped (incidental word matches).
  function search(query, limit = settings.snippet_limit) {
    const queryTokens = new Set(tokens(query).filter((token) => !stopwords.has(token)));
    if (!queryTokens.size) return [];

    const scored = [];
    for (const chunk of chunks) {
      const score = overlapScore(queryTokens, chunk.tokens);
      if (score > settings.min_score) scored.push({ chunk, score });
    }
    scored.sort((a, b) => (a.score === b.score ? (a.chunk.fileName < b.chunk.fileName ? -1 : a.chunk.fileName > b.chunk.fileName ? 1 : 0) : b.score - a.score));

    const minScore = (scored[0]?.score ?? 0) * settings.relative_min_score;
    const seenFiles = new Set();
    const hits = [];
    for (const { chunk, score } of scored) {
      if (score < minScore) break;
      if (seenFiles.has(chunk.fileName)) continue;
      seenFiles.add(chunk.fileName);
      hits.push({
        file_name: chunk.fileName,
        excerpt: chunk.text.slice(0, settings.excerpt_chars).replace(/\n/g, " ").trim(),
        score: Math.round(score * 10000) / 10000,
      });
      if (hits.length >= limit) break;
    }
    return hits;
  }

  return { search, documents };
}
