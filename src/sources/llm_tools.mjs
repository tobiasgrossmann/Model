// Tool conversations written by the teacher model, in the format the app sends to the on-device model.
// The tool calls are built by code, never by the model:
//
//   plan_save          the teacher writes the request, the plan days and the save wish as JSON; code renders the
//                      plan text and the save_*_plan call from the SAME days, so text and call always agree
//   health             the teacher writes a question that needs personal data; code builds the
//                      get_user_health_data call and a random persona; the teacher writes the answer, which must
//                      use the real values and no invented numbers
//   save_without_plan  the user asks to save although no plan exists; the teacher writes the reply (no tool call)

import { readJson, createRandom } from "../util.mjs";
import { runTasks } from "../llm.mjs";
import { loadPrompt, loadText } from "../config.mjs";
import { healthPayload, healthCall, toolBlock, episodeRows, teacherMessages } from "../app_format.mjs";
import { randomPersona } from "../persona.mjs";
import { renderPlan } from "../plan_text.mjs";
import { checkPlanDays } from "../plan_check.mjs";
import { PATTERNS, textIssues, questionIssues, healthAnswerIssues, clean, extractJson } from "../checks.mjs";

const PACKS = readJson("specs/templates/tool_scenarios.json");
const SPEC = readJson("specs/llm_tools.json");

const compileConstraints = (list) => list.map((c) => ({ ...c, forbidden: c.forbidden.map((name) => new RegExp(SPEC.ingredient_patterns[name], "i")) }));
const FOOD_CONSTRAINTS = compileConstraints(SPEC.food_constraints);
const TRAIN_CONSTRAINTS = compileConstraints(SPEC.train_constraints);

const SCENARIOS = { plan_save: planSave, health, save_without_plan: saveWithoutPlan };

export async function generate({ config, rag, llm }) {
  const settings = config.sources.llm_tools;
  const random = createRandom(settings.seed);
  const weights = Object.entries(SPEC.scenario_weights).map(([name, weight]) => ({ name, weight }));
  const tasks = config.languages.flatMap((lang) =>
    Array.from({ length: settings.per_language }, () => ({ lang, scenario: random.weighted(weights).name, seed: random.int(1, 2 ** 30) })));

  async function run(task, attempt) {
    // each task has its own random stream, so the result does not depend on the order of the LLM calls
    const context = { config, rag, llm, lang: task.lang, languageName: config.language_names[task.lang], random: createRandom(task.seed + attempt) };
    const result = await SCENARIOS[task.scenario](context);
    if (result.rejected) return result;
    return episodeRows(result.episode, {
      search: rag.search, lang: task.lang, id: `llm_tools_${result.scenario}_${task.lang}_${task.seed}_${attempt}`, scenario: result.scenario, source: "llm_tools",
    });
  }

  return runTasks(tasks, { llm, attempts: settings.attempts, label: "llm_tools", run });
}

// ---------- scenarios: return {scenario, episode} or {rejected: reason} ----------

async function planSave({ config, llm, lang, languageName, random }) {
  const { pick, int } = random;
  const pack = PACKS[lang];
  const kind = random.chance(0.5) ? "food" : "train";
  const days = kind === "train" ? pick([2, 3, 3, 4, 5]) : pick([1, 2, 3, 3, 5, 7]);
  const goals = kind === "train" ? pack.goalsTrain : pack.goalsFood;
  const constraint = random.weighted(kind === "train" ? TRAIN_CONSTRAINTS : FOOD_CONSTRAINTS);
  const goal = goals[int(0, goals.length - 1)];
  const messages = loadPrompt(kind === "train" ? "plan_train" : "plan_food", {
    language_name: languageName, days, goal, level: pick(pack.levels), constraint: constraint.prompt, style: pick(SPEC.styles),
    weekdays: pack.days.join(", "), frequency: pack.freq[0],
  });

  const data = extractJson(await llm.complete(messages, { temperature: 0.9, maxTokens: 1400 }));
  if (!data) return { rejected: "plan_json_unparseable" };
  const plan = checkPlanDays(kind, data.days, { weekdays: pack.days, count: days, constraint });
  if (plan.issues.length) return { rejected: `plan:${plan.issues[0]}` };

  const request = clean(data.request);
  const requestIssues = planRequestIssues(request, lang);
  if (requestIssues.length) return { rejected: `request:${requestIssues[0]}` };
  const goalText = clean(data.goal);
  if (goalText.length < 3 || goalText.length > 40) return { rejected: "goal_length" };
  let saveMessage = clean(data.save_message);
  if (saveMessageIssues(saveMessage, lang).length) saveMessage = pick(random.chance(0.5) ? pack.save.generic : pack.save[kind]);

  const toolName = kind === "train" ? "save_training_plan" : "save_food_plan";
  const call = toolBlock(toolName, { plan: { days: plan.days } });
  if (Math.ceil(call.length / 3) > config.clean.max_tool_tokens) return { rejected: "tool_call_too_long" };
  const planText = renderPlan(random, pack, kind, plan.days, goalText, PATTERNS.weight_loss_goal.test(goalText));

  const episode = [];
  const vague = random.chance(SPEC.vague_share);
  if (vague) {
    episode.push({ role: "user", content: pick(pack.vague) });
    const questions = ["kind", "goal", pick(["level", "days", "limits"])].map((key) => pack.clarifyQ[key]);
    const list = random.chance(0.5) ? questions.map((q, i) => `${i + 1}. ${q}`).join("\n") : questions.map((q) => `- ${q}`).join("\n");
    episode.push({ role: "assistant", content: `${pick(pack.clarifyIntro)}\n${list}` });
  }
  episode.push({ role: "user", content: request }, { role: "assistant", content: planText }, { role: "user", content: saveMessage }, { role: "assistant", content: call });
  return { scenario: `llm_${vague ? "vague" : "direct"}_${kind}_plan_save`, episode };
}

async function health({ llm, rag, lang, languageName, random }) {
  const { pick } = random;
  const pregnant = random.chance(SPEC.pregnant_share);
  const topic = pregnant ? SPEC.health_topics.find((t) => t.key === pick(SPEC.pregnant_health_topics)) : pick(SPEC.health_topics);
  const question = clean(await llm.complete(
    loadPrompt("health_question", { language_name: languageName, style: pick(SPEC.styles), topic: topic.text }),
    { temperature: 0.9, maxTokens: 80 },
  ));
  const questionProblems = questionIssues(question);
  if (questionProblems.length || /\d/.test(question)) return { rejected: "question" };
  if (!PATTERNS.first_person.test(question)) return { rejected: "question_not_first_person" };

  const persona = randomPersona(random, pregnant);
  const payload = healthPayload(persona);
  const snippets = rag.search(question);
  const extra = pregnant ? ` ${loadText("answer_pregnant")}` : "";
  const history = [
    { role: "user", content: question },
    healthCall(),
    { role: "user", content: `Tool result (get_user_health_data):\n${payload}` },
  ];
  const answer = clean(await llm.complete(
    teacherMessages(lang, snippets, history, loadText("answer_health", { language_name: languageName, extra })),
    { temperature: 0.5, maxTokens: 400 },
  ));
  const problems = healthAnswerIssues(answer, persona, lang, { pregnant, snippets });
  if (problems.length) return { rejected: `answer:${problems[0].split(":")[0]}` };

  return {
    scenario: pregnant ? "llm_health_pregnant" : `llm_health_${topic.key}`,
    episode: [{ role: "user", content: question }, healthCall(), { role: "tool", content: payload }, { role: "assistant", content: answer }],
  };
}

async function saveWithoutPlan({ llm, rag, lang, languageName, random }) {
  const user = clean(await llm.complete(
    loadPrompt("save_first", { language_name: languageName, style: random.pick(SPEC.styles) }),
    { temperature: 0.9, maxTokens: 60 },
  ));
  if (saveMessageIssues(user, lang).length) return { rejected: "save_message" };

  const reply = clean(await llm.complete(
    teacherMessages(lang, rag.search(user), [{ role: "user", content: user }], loadText("answer_no_plan", { language_name: languageName })),
    { temperature: 0.6, maxTokens: 300 },
  ));
  const issues = [...textIssues(reply, lang, { minChars: 80, maxChars: 600 })];
  if (!reply.includes("?")) issues.push("no_question");
  if (PATTERNS.saved_claim.test(reply)) issues.push("claims_saved");
  if (issues.length) return { rejected: `reply:${issues[0].split(":")[0]}` };

  return { scenario: "llm_save_without_plan", episode: [{ role: "user", content: user }, { role: "assistant", content: reply }] };
}

// ---------- user message checks ----------

function planRequestIssues(text, lang) {
  const issues = textIssues(text, lang, { minChars: 20, maxChars: 320 });
  if (/[{}]/.test(text)) issues.push("markup");
  if (PATTERNS.save_verb.test(text)) issues.push("mentions_saving");
  return issues;
}

function saveMessageIssues(text, lang) {
  const issues = textIssues(text, lang, { minChars: 5, maxChars: 90 });
  if (!PATTERNS.save_verb.test(text)) issues.push("no_save_verb");
  if (PATTERNS.past_reference.test(text)) issues.push("past_reference");
  return issues;
}
