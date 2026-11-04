// Validation for RAG-grounded answers: the answer must cite file names that were
// actually in the snippets, must be in the requested language and must really use
// content from the cited snippets.

const STOP = {
  de: ["der", "die", "das", "und", "ist", "nicht", "mit", "ein", "eine", "für", "auf", "dass", "wird", "sich", "auch", "zu", "den", "von", "bei", "du", "ich", "dir", "dein", "deine", "deinen", "wie", "hast", "oder", "noch", "aber", "dich", "mir", "mich"],
  fr: ["le", "la", "les", "des", "est", "pas", "avec", "une", "pour", "dans", "que", "qui", "sur", "et", "au", "ce", "ton", "ta", "tu", "je", "vous", "mais", "tes", "mon", "plus", "ou", "comment"],
  it: ["il", "la", "le", "gli", "che", "non", "con", "una", "per", "nel", "della", "del", "sono", "anche", "di", "è", "un", "tuo", "tua", "ho", "sei", "come", "ma", "più", "mi", "ti", "hai", "quanti", "quale"],
};

export function detectLanguage(text) {
  const words = text.toLowerCase().match(/[a-zäöüéèêàùçîôâ']+/g) || [];
  let best = null;
  let bestScore = 0;
  for (const [lang, list] of Object.entries(STOP)) {
    const set = new Set(list);
    const score = words.filter((w) => set.has(w)).length;
    if (score > bestScore) {
      best = lang;
      bestScore = score;
    }
  }
  return best;
}

const norm = (s) => s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
const contentTokens = (s) => new Set((norm(s).match(/[a-z0-9]{5,}/g) || []));

const OFFER_ENDING = /(möchtest du|willst du|soll ich|veux-tu|voulez-vous|souhaites-tu|vuoi che|desideri|vorresti)[^.?!]*\?\s*$/i;

// snippets: [{file_name, excerpt}]. Returns { ok, issues, cited }.
export function validateGroundedAnswer(answer, snippets, lang) {
  const issues = [];
  const text = (answer || "").trim();
  if (text.length < 80) issues.push("too_short");
  if (text.length > 1100) issues.push("too_long");
  if (text.includes("```")) issues.push("contains_code_fence");
  if (/https?:\/\/|www\./i.test(text)) issues.push("contains_url");
  if (OFFER_ENDING.test(text)) issues.push("ends_with_offer_question");

  const files = new Map(snippets.map((s) => [s.file_name, s]));
  const cited = [...new Set([...text.matchAll(/\[([^\]\n]+?\.md)\]/g)].map((m) => m[1]))];
  if (cited.length === 0) issues.push("no_citation");
  for (const file of cited) if (!files.has(file)) issues.push(`unknown_citation:${file}`);

  const detected = detectLanguage(text);
  if (detected && detected !== lang) issues.push(`wrong_language:${detected}`);

  const known = cited.filter((f) => files.has(f));
  if (known.length) {
    const sourceTokens = contentTokens(known.map((f) => files.get(f).excerpt).join(" "));
    const answerTokens = [...contentTokens(text.replace(/\[[^\]]+\.md\]/g, ""))];
    const overlap = answerTokens.filter((t) => sourceTokens.has(t)).length;
    if (overlap < 3) issues.push("not_grounded_in_snippet");
  }
  return { ok: issues.length === 0, issues, cited };
}

export function validateQuestion(q) {
  const text = (q || "").trim();
  if (text.length < 15 || text.length > 220) return false;
  if (!/[?？]$/.test(text)) return false;
  if (/\b(text|passage|abschnitt|dokument|document|documento|artikel|snippet)\b/i.test(text)) return false;
  return true;
}
