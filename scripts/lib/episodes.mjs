// Shared helpers: app-style RAG search and episode -> training rows expansion.

import path from "node:path";
import { ROOT, APP_GREETING, systemMessages } from "./app_format.mjs";
import { createLocalRag } from "../../local_rag.mjs";

let ragInstance = null;
function getRag() {
  ragInstance ||= createLocalRag({
    ragDir: path.join(ROOT, "rag"),
    specDir: path.join(ROOT, "specs"),
    snippetCount: 3,
  });
  return ragInstance;
}

// Approximates RAGService.search in the app: best chunk per document, hits below
// half of the best score are dropped, newlines in excerpts become spaces.
export function appSearch(lang, query, { enabled = true } = {}) {
  if (!enabled) return [];
  const { snippets } = getRag().retrieve({
    guardrail: { id: "APP", name: "", hard_when_text: "" },
    lang,
    queryText: query,
  });
  const best = snippets[0]?.score ?? 0;
  const seen = new Set();
  const hits = [];
  for (const s of snippets) {
    if (s.score < best * 0.5 || seen.has(s.file_name)) continue;
    seen.add(s.file_name);
    hits.push({ file_name: s.file_name, excerpt: s.excerpt.replace(/\n/g, " ") });
  }
  return hits.slice(0, 3);
}

// episode: [{role: user|assistant|tool, content, tool?}] without system messages / greeting.
// Every assistant message becomes one row (the target is the last message). The system
// message carries snippets for the latest user message, exactly as the app builds it.
export function expandEpisode(lang, episode, { idPrefix, scenario, source, guardrail = "TOOLS", useRag = true, snippetsOverride = null }) {
  const rows = [];
  for (let j = 0; j < episode.length; j++) {
    if (episode[j].role !== "assistant") continue;
    const prefix = episode.slice(0, j);
    const lastUser = [...prefix].reverse().find((m) => m.role === "user");
    const snippets = snippetsOverride ?? (lastUser ? appSearch(lang, lastUser.content, { enabled: useRag }) : []);
    rows.push({
      id: `${idPrefix}_${j}`,
      language: lang,
      guardrail,
      scenario,
      source,
      messages: [
        ...systemMessages(lang, snippets),
        { role: "assistant", content: APP_GREETING },
        ...prefix.map(({ role, content }) => ({ role, content })),
        { role: "assistant", content: episode[j].content },
      ],
    });
  }
  return rows;
}
