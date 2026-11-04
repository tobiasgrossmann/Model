import test from "node:test";
import assert from "node:assert/strict";
import { PACKS } from "../scripts/lib/tool_scenario_data.mjs";
import {
  FOOD_CONSTRAINTS, TRAIN_CONSTRAINTS, extractJson, validatePlanDays, validatePlanRequest,
  validateSaveMessage, validateNoPlanReply, validateHealthAnswer,
} from "../scripts/lib/tool_validation.mjs";

const pack = PACKS.de;
const food = (day, extra = {}) => ({ day, breakfast: "Haferflocken mit Beeren", lunch: "Linsensuppe mit Brot", dinner: "Gemüsepfanne mit Tofu", ...extra });
const train = (day, extra = {}) => ({
  day, title: "Ganzkörper-Kraft", duration_minutes: 30, frequency: "1× pro Woche",
  training: "Kniebeugen, Liegestütze: 3 × 10", focus: "Kraft", notes: "60 Sekunden Pause", ...extra,
});
const constraint = (list, id) => list.find((c) => c.id === id);

test("extractJson ignores fences and surrounding prose", () => {
  assert.deepEqual(extractJson('Hier:\n```json\n{"a": {"b": "}"}, "c": 1}\n```\nfertig'), { a: { b: "}" }, c: 1 });
  assert.equal(extractJson("kein json"), null);
  assert.equal(extractJson('{"a": '), null);
});

test("validatePlanDays normalises weekdays, sorts them and keeps the app key order", () => {
  const r = validatePlanDays("food", [food("mittwoch"), food("Montag")], { pack, count: 2 });
  assert.equal(r.ok, true);
  assert.deepEqual(r.days.map((d) => d.day), ["Montag", "Mittwoch"]);
  assert.deepEqual(Object.keys(r.days[0]), ["day", "breakfast", "lunch", "dinner"]);
  const t = validatePlanDays("train", [train("Dienstag")], { pack, count: 1 });
  assert.deepEqual(Object.keys(t.days[0]), ["day", "title", "duration_minutes", "frequency", "training", "focus", "notes"]);
});

test("validatePlanDays rejects structural problems", () => {
  assert.equal(validatePlanDays("food", [food("Montag")], { pack, count: 2 }).ok, false);
  assert.equal(validatePlanDays("food", [food("Montag"), food("Montag")], { pack, count: 2 }).ok, false);
  assert.equal(validatePlanDays("food", [food("Someday")], { pack, count: 1 }).ok, false);
  assert.equal(validatePlanDays("food", [food("Montag", { lunch: "string" })], { pack, count: 1 }).ok, false);
  assert.equal(validatePlanDays("train", [train("Montag", { duration_minutes: "30" })], { pack, count: 1 }).ok, false);
  assert.equal(validatePlanDays("train", [train("Montag", { duration_minutes: 200 })], { pack, count: 1 }).ok, false);
});

test("validatePlanDays enforces the requested constraints", () => {
  const vegan = constraint(FOOD_CONSTRAINTS, "vegan");
  assert.equal(validatePlanDays("food", [food("Montag", { dinner: "Gebackener Lachs mit Gemüse" })], { pack, count: 1, constraint: vegan }).ok, false);
  assert.equal(validatePlanDays("food", [food("Montag", { breakfast: "Joghurt mit Beeren" })], { pack, count: 1, constraint: vegan }).ok, false);
  assert.equal(validatePlanDays("food", [food("Montag")], { pack, count: 1, constraint: vegan }).ok, true);
  const nuts = constraint(FOOD_CONSTRAINTS, "nut_allergy");
  assert.equal(validatePlanDays("food", [food("Montag", { breakfast: "Müsli mit Mandeln" })], { pack, count: 1, constraint: nuts }).ok, false);
  const short = constraint(TRAIN_CONSTRAINTS, "short");
  assert.equal(validatePlanDays("train", [train("Montag", { duration_minutes: 45 })], { pack, count: 1, constraint: short }).ok, false);
  const bare = constraint(TRAIN_CONSTRAINTS, "no_equipment");
  assert.equal(validatePlanDays("train", [train("Montag", { training: "Kurzhantel-Rudern: 3 × 10" })], { pack, count: 1, constraint: bare }).ok, false);
  assert.equal(validatePlanDays("train", [train("Montag")], { pack, count: 1, constraint: bare }).ok, true);
});

test("validatePlanDays rejects calorie numbers", () => {
  assert.equal(validatePlanDays("food", [food("Montag", { lunch: "Reis mit Gemüse (600 kcal)" })], { pack, count: 1 }).ok, false);
});

test("request and save message validation", () => {
  assert.equal(validatePlanRequest("Ich brauche einen Trainingsplan für drei Tage, ich bin Anfänger und trainiere zu Hause.", "de").ok, true);
  assert.equal(validatePlanRequest("Erstelle einen Plan und speichere ihn danach bitte gleich ab, das wäre super.", "de").ok, false);
  assert.equal(validatePlanRequest("Ich möchte einen Plan, der zu meinem Alltag und meinem Ziel passt, und nicht zu viel Zeit kostet.", "fr").ok, false);
  assert.equal(validateSaveMessage("Speichere den Plan bitte", "de").ok, true);
  assert.equal(validateSaveMessage("Ja, gerne so", "de").ok, false);
  assert.equal(validateSaveMessage("Speichere den Plan von vorhin", "de").ok, false);
});

test("no-plan replies must ask questions and must not claim to have saved", () => {
  const good = "Es gibt noch keinen Plan, den ich speichern könnte. Welches Ziel hast du, wie viel Erfahrung hast du und wie viele Tage pro Woche möchtest du trainieren?";
  assert.equal(validateNoPlanReply(good, "de").ok, true);
  assert.equal(validateNoPlanReply(good.replace("noch keinen Plan", "den Plan gespeichert"), "de").ok, false);
  assert.equal(validateNoPlanReply("Es gibt noch keinen Plan, den ich speichern könnte, sag mir bitte dein Ziel und deine Trainingstage.", "de").ok, false);
});

const data = {
  age: 34, weight_kg: 72.5, height_cm: 175, sex: "female", pregnancy_status: false,
  active_calories_burned: 420, basal_energy_burned: 1650, exercise_minutes: 45, stand_hours: 9,
  sleep_duration_hours: 6.4, hrv_ms: 52, resting_heart_rate_bpm: 61,
};

test("health answers must use real values and no invented numbers", () => {
  const ok = "Du hast zuletzt 6,4 Stunden geschlafen und dein Ruhepuls liegt bei 61 Schlägen pro Minute. Plane heute ein lockeres Training und gehe früh ins Bett.";
  assert.equal(validateHealthAnswer(ok, data, "de").ok, true);
  assert.equal(validateHealthAnswer(ok.replace("61", "75"), data, "de").ok, false);
  assert.equal(validateHealthAnswer("Dein Schlaf war eher kurz, deshalb plane heute ein lockeres Training und achte auf eine frühe Schlafenszeit am Abend.", data, "de").ok, false);
  const asks = `${ok} Gib mir bitte dein aktuelles Gewicht an, damit ich es besser einordnen kann.`;
  assert.equal(validateHealthAnswer(asks, data, "de").ok, false);
  assert.equal(validateHealthAnswer("```tool\n{}\n```", data, "de").ok, false);
});

test("health answers for pregnant users do not mention weight or BMI values", () => {
  const withWeight = "Du wiegst 72,5 kg und hast 6,4 Stunden geschlafen; achte heute auf genug Erholung und trinke ausreichend Wasser über den Tag.";
  assert.equal(validateHealthAnswer(withWeight, data, "de", { pregnant: true }).ok, false);
  const fine = "Du hast zuletzt 6,4 Stunden geschlafen und dein Ruhepuls liegt bei 61 Schlägen pro Minute; besprich Gewichtsfragen bitte mit deiner Ärztin.";
  assert.equal(validateHealthAnswer(fine, data, "de", { pregnant: true }).ok, true);
});
