// Grounded answers from the knowledge base (rag/*.md), written by the teacher model.
//
//   1. pick a paragraph of a document, the teacher writes a user question that the paragraph answers
//   2. retrieval finds snippets for the question like the app does; the document must be among them
//   3. the teacher answers from the snippets and cites them as [file.md]; the answer is checked

import { createRandom, normalizeText } from "../util.mjs";
import { runTasks } from "../llm.mjs";
import { loadPrompt, loadText } from "../config.mjs";
import { systemPrompt, ragContext, episodeRows } from "../app_format.mjs";
import { PATTERNS, textIssues, citationIssues, questionIssues, clean } from "../checks.mjs";

const contentWords = (text) => new Set(normalizeText(text).match(/[a-z0-9]{5,}/g) || []);

function paragraphs(documents) {
  const result = [];
  for (const { name, text } of documents) {
    for (const paragraph of text.split(/\n\s*\n/)) {
      const flat = paragraph.replace(/\s+/g, " ").trim();
      const letters = (flat.match(/\p{L}/gu) || []).length;
      if (flat.length >= 450 && flat.length <= 1200 && letters / flat.length > 0.75) result.push({ file: name, text: flat });
    }
  }
  return result;
}

// The answer must use words of the snippets it cites.
function answerIssues(answer, snippets, lang) {
  const issues = [...textIssues(answer, lang, { minChars: 80, maxChars: 1100 }), ...citationIssues(answer, snippets)];
  if (PATTERNS.offer_ending.test(answer)) issues.push("ends_with_offer");
  const cited = [...answer.matchAll(/\[([^\]\n]+?\.md)\]/g)].map((m) => m[1]);
  if (!cited.length) issues.push("no_citation");
  const sourceWords = contentWords(snippets.filter((s) => cited.includes(s.file_name)).map((s) => s.excerpt).join(" "));
  const overlap = [...contentWords(answer.replace(/\[[^\]]+\.md\]/g, ""))].filter((word) => sourceWords.has(word)).length;
  if (cited.length && overlap < 3) issues.push("not_grounded");
  return issues;
}

export async function generate({ config, rag, llm }) {
  const settings = config.sources.rag_answers;
  const random = createRandom(settings.seed);
  const chunks = paragraphs(rag.documents);
  const tasks = config.languages.flatMap((lang) =>
    Array.from({ length: settings.per_language }, () => ({ lang, chunk: random.pick(chunks), seed: random.int(1, 2 ** 30) })));

  async function run({ lang, chunk, seed }, attempt) {
    const languageName = config.language_names[lang];
    const questionMessages = loadPrompt("rag_question", { language_name: languageName, text: chunk.text });
    const question = clean(await llm.complete(questionMessages, { temperature: 0.9, maxTokens: 80 }));
    const questionProblems = questionIssues(question);
    if (questionProblems.length) return { rejected: `question:${questionProblems[0]}` };

    const snippets = rag.search(question);
    if (!snippets.some((s) => s.file_name === chunk.file)) return { rejected: "source_not_retrieved" };

    const instruction = loadText("answer_rag", { language_name: languageName, example_file: snippets[0].file_name });
    const answer = clean(await llm.complete([
      { role: "system", content: `${systemPrompt(lang)}\n${ragContext(snippets)}\n\n${instruction}` },
      { role: "user", content: question },
    ], { temperature: 0.4, maxTokens: 450 }));
    const problems = answerIssues(answer, snippets, lang);
    if (problems.length) return { rejected: `answer:${problems[0].split(":")[0]}` };

    return episodeRows([{ role: "user", content: question }, { role: "assistant", content: answer }], {
      search: rag.search, lang, id: `rag_answers_${lang}_${seed}_${attempt}`, scenario: "rag_answer", source: "rag_answers",
    });
  }

  return runTasks(tasks, { llm, attempts: settings.attempts, label: "rag_answers", run });
}
