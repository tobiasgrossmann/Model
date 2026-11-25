// Splits rows into training and validation data BY CONVERSATION: one conversation yields several rows
// (one per assistant message), and rows of the same conversation never end up in different files.
// The conversation id is the row id without its trailing "_<n>".

import { createRandom } from "./util.mjs";

// "<conversation>_<assistant index>", or "..._<index>_retry" for the app's retry variant of a row
export const conversationId = (row) => row.id.replace(/_\d+(_retry)?$/, "");

// Returns {train, val}. Each language contributes about `val_fraction` of its conversations to val.
export function splitRows(rows, { val_fraction: valFraction, seed }) {
  const random = createRandom(seed);
  const conversationsByLanguage = new Map();
  for (const row of rows) {
    const conversation = conversationId(row);
    if (!conversationsByLanguage.has(row.language)) conversationsByLanguage.set(row.language, new Set());
    conversationsByLanguage.get(row.language).add(conversation);
  }

  const valConversations = new Set();
  for (const [, conversations] of [...conversationsByLanguage].sort()) {
    const shuffled = random.shuffle([...conversations].sort());
    shuffled.slice(0, Math.max(1, Math.round(shuffled.length * valFraction))).forEach((id) => valConversations.add(id));
  }

  const train = [];
  const val = [];
  for (const row of rows) (valConversations.has(conversationId(row)) ? val : train).push(row);
  return { train, val };
}
