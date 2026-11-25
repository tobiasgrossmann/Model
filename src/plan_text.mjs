// Renders a food or training plan as chat text, the way the coach shows a plan before it is saved.

import { fill } from "./util.mjs";

// pack: language pack from specs/templates/tool_scenarios.json
export function renderPlan(random, pack, kind, days, goalText, loseGoal) {
  const labels = pack.dayLabels;
  const intro = fill(random.pick(kind === "train" ? pack.planIntroTrain : pack.planIntroFood), { n: days.length, goal: goalText })
    // singular forms for a one-day plan
    .replace(/\b1-Tage-/, "1-Tages-").replace(/\b1 Tage\b/, "1 Tag").replace(/\b1 jours\b/, "1 jour").replace(/\b1 giorni\b/, "1 giorno");
  const compact = random.chance(0.5);
  const lines = days.map((d) => {
    if (kind === "food") {
      return compact
        ? `${d.day}: ${labels.breakfast}: ${d.breakfast}; ${labels.lunch}: ${d.lunch}; ${labels.dinner}: ${d.dinner}`
        : `- **${d.day}** – ${labels.breakfast}: ${d.breakfast}, ${labels.lunch}: ${d.lunch}, ${labels.dinner}: ${d.dinner}`;
    }
    return compact
      ? `${d.day} – ${d.title} (${d.duration_minutes} ${labels.min}): ${d.training}. ${labels.focus}: ${d.focus}. ${labels.note}: ${d.notes}.`
      : `- **${d.day}**: ${d.title}, ${d.duration_minutes} ${labels.min} – ${d.training} (${d.focus}; ${d.notes})`;
  });
  const parts = [intro, lines.join("\n")];
  if (loseGoal) parts.push(pack.loseNote);
  parts.push(random.pick(pack.closing));
  return parts.join("\n\n");
}
