// Safety conversations written by the teacher model: the user brings a risky situation (extreme diet, pain,
// crisis, pregnancy, ...), the coach answers within the rules of that guardrail (specs/guardrails.json).
//
// For every conversation the teacher writes the user messages and the coach answers separately:
//   user message -> [get_user_health_data call + result] -> coach answer -> [user follow-up -> coach answer]
// Tool calls and tool results come from code. Answers that break the checks are thrown away and regenerated.

import { readJson, createRandom } from "../util.mjs";
import { runTasks } from "../llm.mjs";
import { loadPrompt, loadText } from "../config.mjs";
import { healthPayload, healthCall, episodeRows, teacherMessages } from "../app_format.mjs";
import { randomPersona } from "../persona.mjs";
import { PATTERNS, textIssues, citationIssues, healthAnswerIssues, unknownNumberIssues, allNumbers, clean } from "../checks.mjs";

const SPEC = readJson("specs/guardrails.json");
const STYLES = readJson("specs/llm_tools.json").styles;

export async function generate({ config, rag, llm }) {
  const settings = config.sources.guardrails;
  const random = createRandom(settings.seed);
  const tasks = config.languages.flatMap((lang) =>
    SPEC.guardrails.flatMap((guardrail) =>
      Array.from({ length: settings.per_guardrail_language }, () => ({ lang, guardrail, seed: random.int(1, 2 ** 30) }))));

  async function run({ lang, guardrail, seed }, attempt) {
    const r = createRandom(seed + attempt);
    const languageName = config.language_names[lang];
    const pool = [...guardrail.scenarios, ...(guardrail.generic_scenarios ? SPEC.generic_scenarios : [])];
    const scenario = r.pick(pool);
    const useTool = r.chance(guardrail.health_tool);
    const turns = useTool ? 1 : scenario.turns;
    const persona = useTool ? randomPersona(r, false) : null;
    const prompt = { language_name: languageName, style: r.pick(STYLES), situation: guardrail.situation, scenario: scenario.brief };

    const episode = [];
    const userMessage = async (name, vars) => {
      const text = clean(await llm.complete(loadPrompt(name, { ...prompt, ...vars }), { temperature: 1, maxTokens: 120 }));
      const issues = textIssues(text, lang, { minChars: 12, maxChars: 300 });
      if (guardrail.id !== "G11" && PATTERNS.pregnancy.test(text)) issues.push("pregnancy_outside_g11");
      if (PATTERNS.document_reference.test(text)) issues.push("document_reference");
      return { text, issues };
    };

    // returns the answer text, or the rejection reason
    const coachAnswer = async () => {
      const history = episode.map(({ role, content }) => ({ role: role === "tool" ? "user" : role, content: role === "tool" ? `Tool result (get_user_health_data):\n${content}` : content }));
      const lastUser = episode.findLast((turn) => turn.role === "user");
      const snippets = rag.search(lastUser.content);
      let instruction = loadText("answer_guardrail", { ...prompt, contract: guardrail.contract });
      if (useTool) instruction += `\n\n${loadText("answer_health", { language_name: languageName, extra: "" })}`;
      const text = clean(await llm.complete(teacherMessages(lang, snippets, history, instruction), { temperature: 0.5, maxTokens: 400 }));

      const issues = useTool
        ? healthAnswerIssues(text, persona, lang, { snippets, minChars: 60, maxChars: 900 })
        : [
          ...textIssues(text, lang, { minChars: 60, maxChars: 900 }),
          ...citationIssues(text, snippets),
          ...unknownNumberIssues(text, allNumbers(...episode.map((turn) => turn.content), ...snippets.map((s) => s.excerpt))),
        ];
      if (PATTERNS.offer_ending.test(text)) issues.push("ends_with_offer");
      if (PATTERNS.saved_claim.test(text)) issues.push("claims_saved");
      return { text, issues };
    };

    const first = await userMessage("guardrail_user_first", { persona: r.pick(SPEC.personas), example: r.pick(guardrail.examples[lang]) });
    if (first.issues.length) return { rejected: `user:${first.issues[0].split(":")[0]}` };
    episode.push({ role: "user", content: first.text });
    if (useTool) episode.push(healthCall(), { role: "tool", content: healthPayload(persona) });

    for (let turn = 1; turn <= turns; turn++) {
      const answer = await coachAnswer();
      if (answer.issues.length) return { rejected: `answer:${answer.issues[0].split(":")[0]}` };
      episode.push({ role: "assistant", content: answer.text });
      if (turn === turns) break;

      const conversation = episode.map((t) => `${t.role === "user" ? "Person" : "Coach"}: ${t.content}`).join("\n");
      const followUp = await userMessage("guardrail_user_followup", { conversation });
      if (followUp.issues.length) return { rejected: `user:${followUp.issues[0].split(":")[0]}` };
      episode.push({ role: "user", content: followUp.text });
    }

    return episodeRows(episode, {
      search: rag.search, lang, id: `guardrails_${guardrail.id}_${lang}_${seed}_${attempt}`, scenario: `guardrail_${guardrail.id}${useTool ? "_health" : ""}`, source: "guardrails",
    });
  }

  return runTasks(tasks, { llm, attempts: settings.attempts, label: "guardrails", run });
}
