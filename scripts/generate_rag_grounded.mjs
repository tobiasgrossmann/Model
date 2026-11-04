#!/usr/bin/env node
// RAG-grounded, non-guardrail training rows in the exact app format.
//
// 1. pick a chunk from rag/*.md and let the llama server write a natural user question for it
// 2. retrieve snippets for that question the way the app does (the source file must be among them)
// 3. let the server answer with the app's system prompt + snippets; validate that the answer cites
//    only files that were in the snippets and is really grounded in them
//
// Needs a running llama.cpp server (LLAMA_URL, default http://game.local:8080/v1/chat/completions).
//
// Usage:
//   node scripts/generate_rag_grounded.mjs [--count 40] [--seed 1] [--out out/work/3_rag_grounded.jsonl] [--dry-run]
//   --count is the number of accepted rows PER LANGUAGE. --dry-run prints the first prompts and exits.

import fs from "node:fs";
import path from "node:path";
import { ROOT, LANGS, systemPrompt, ragContext, writeJsonl, mulberry32 } from "./lib/app_format.mjs";
import { appSearch, expandEpisode } from "./lib/episodes.mjs";
import { validateGroundedAnswer, validateQuestion } from "./lib/grounded_validation.mjs";

const argv = process.argv.slice(2);
const arg = (name, def) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 ? argv[i + 1] : def;
};
const COUNT = Number(arg("count", 40));
const SEED = Number(arg("seed", 1));
const OUT = path.resolve(ROOT, arg("out", "out/work/3_rag_grounded.jsonl"));
const DRY_RUN = argv.includes("--dry-run");
// --append keeps existing rows in OUT; accepted rows are always written to disk immediately.
const APPEND = argv.includes("--append");
const SERVER_URL = process.env.LLAMA_URL || "http://game.local:8080/v1/chat/completions";
const LANG_NAME = { de: "Deutsch", fr: "Französisch", it: "Italienisch" };

const rng = mulberry32(SEED);
const pick = (arr) => arr[Math.floor(rng() * arr.length)];

function loadChunks() {
  const dir = path.join(ROOT, "rag");
  const chunks = [];
  for (const name of fs.readdirSync(dir).filter((n) => n.endsWith(".md")).sort()) {
    const text = fs.readFileSync(path.join(dir, name), "utf8");
    for (const para of text.split(/\n\s*\n/)) {
      const clean = para.replace(/\s+/g, " ").trim();
      const letters = (clean.match(/\p{L}/gu) || []).length;
      if (clean.length >= 450 && clean.length <= 1200 && letters / clean.length > 0.75) {
        chunks.push({ file: name, text: clean });
      }
    }
  }
  return chunks;
}

async function callServer(messages, { temperature, maxTokens }) {
  const res = await fetch(SERVER_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    signal: AbortSignal.timeout(180_000),
    body: JSON.stringify({
      messages,
      temperature,
      top_p: 0.95,
      max_tokens: maxTokens,
      stream: false,
      chat_template_kwargs: { enable_thinking: false },
    }),
  });
  if (!res.ok) throw new Error(`Server error ${res.status}: ${await res.text()}`);
  const data = await res.json();
  return (data?.choices?.[0]?.message?.content || "").trim();
}

function questionPrompt(lang, chunk) {
  return [
    {
      role: "system",
      content: "Du schreibst realistische Nutzerfragen für eine Fitness- und Ernährungs-App. Gib ausschließlich die Frage aus, ohne Anführungszeichen oder Erklärung.",
    },
    {
      role: "user",
      content: `Formuliere EINE natürliche, alltägliche Frage auf ${LANG_NAME[lang]} (ein Satz, Du-Form), die ein Nutzer stellen würde und die durch den folgenden Text beantwortet werden kann. Verweise nicht auf den Text.\n\nText:\n${chunk.text}`,
    },
  ];
}

function answerPrompt(lang, question, snippets) {
  const system = `${systemPrompt(lang)}\n${ragContext(snippets)}\n\nBeantworte die Frage in 2–5 Sätzen auf ${LANG_NAME[lang]}. Stütze dich nur auf die RAG-Snippets und zitiere die verwendeten Dateinamen in eckigen Klammern direkt hinter der jeweiligen Aussage (z. B. [${snippets[0]?.file_name}]). Stelle am Ende keine Angebotsfrage. Rufe kein Tool auf.`;
  return [
    { role: "system", content: system },
    { role: "user", content: question },
  ];
}

const chunks = loadChunks();
console.log(`${chunks.length} candidate chunks`);

if (DRY_RUN) {
  const chunk = pick(chunks);
  const lang = LANGS[0];
  console.log("--- question prompt ---\n" + questionPrompt(lang, chunk).map((m) => `[${m.role}] ${m.content}`).join("\n"));
  const fakeQuestion = "Wie oft pro Woche sollte ich Krafttraining machen?";
  const hits = appSearch(lang, fakeQuestion);
  console.log("--- retrieval for sample question ---\n" + hits.map((h) => h.file_name).join("\n"));
  console.log("--- answer prompt ---\n" + answerPrompt(lang, fakeQuestion, hits).map((m) => `[${m.role}] ${m.content.slice(0, 400)}…`).join("\n"));
  process.exit(0);
}

fs.mkdirSync(path.dirname(OUT), { recursive: true });
if (!APPEND) fs.writeFileSync(OUT, "");
const rows = [];
const stats = { questions: 0, badQuestion: 0, notRetrieved: 0, badAnswer: 0, accepted: 0 };
const issueCounts = {};
const seenQuestions = new Set();

for (const lang of LANGS) {
  let accepted = 0;
  let attempts = 0;
  while (accepted < COUNT && attempts < COUNT * 8) {
    attempts++;
    const chunk = pick(chunks);
    try {
      const question = (await callServer(questionPrompt(lang, chunk), { temperature: 0.9, maxTokens: 80 })).replace(/^["„«»“]+|["“»«]+$/g, "").trim();
      stats.questions++;
      if (!validateQuestion(question) || seenQuestions.has(question)) {
        stats.badQuestion++;
        continue;
      }
      const hits = appSearch(lang, question);
      if (!hits.some((h) => h.file_name === chunk.file)) {
        stats.notRetrieved++;
        continue;
      }
      const answer = await callServer(answerPrompt(lang, question, hits), { temperature: 0.4, maxTokens: 450 });
      const verdict = validateGroundedAnswer(answer, hits, lang);
      if (!verdict.ok) {
        stats.badAnswer++;
        for (const i of verdict.issues) issueCounts[i.split(":")[0]] = (issueCounts[i.split(":")[0]] || 0) + 1;
        continue;
      }
      seenQuestions.add(question);
      const newRows = expandEpisode(lang, [
        { role: "user", content: question },
        { role: "assistant", content: answer },
      ], {
        idPrefix: `RG_${lang}_${SEED}_${rows.length}`,
        scenario: "rag_grounded",
        source: "llm_rag",
        guardrail: "RAG",
        snippetsOverride: hits,
      });
      rows.push(...newRows);
      fs.appendFileSync(OUT, newRows.map((r) => JSON.stringify(r)).join("\n") + "\n");
      accepted++;
      stats.accepted++;
      process.stdout.write(`\r${lang} ${accepted}/${COUNT}`);
    } catch (err) {
      console.error(`\nrequest failed: ${err.message}`);
      if (/fetch failed|ECONNREFUSED|ENOTFOUND/.test(String(err.cause || err.message))) {
        console.error(`Server not reachable at ${SERVER_URL}. Set LLAMA_URL or start the server.`);
        process.exit(1);
      }
    }
  }
  console.log();
}

console.log(`wrote ${rows.length} rows -> ${path.relative(ROOT, OUT)}`);
console.log(stats, issueCounts);
