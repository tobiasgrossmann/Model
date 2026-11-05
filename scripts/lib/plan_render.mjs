// Renders a food/training plan as chat text (the way the coach shows a plan before it is saved).
// Used by the templated and the LLM-based tool scenarios.

export const fill = (tpl, vars) => tpl.replace(/\{(\w+)\}/g, (_, k) => String(vars[k] ?? ""));

// rng: () => [0,1). pack: language pack from tool_scenario_data.mjs.
export function renderPlan(rng, pack, kind, days, goalText, loseGoal) {
  const pick = (arr) => arr[Math.floor(rng() * arr.length)];
  const L = pack.dayLabels;
  const n = days.length;
  const intro = fill(pick(kind === "train" ? pack.planIntroTrain : pack.planIntroFood), { n, goal: goalText })
    .replace(/\b1-Tage-/, "1-Tages-").replace(/\b1 Tage\b/, "1 Tag").replace(/\b1 jours\b/, "1 jour").replace(/\b1 giorni\b/, "1 giorno");
  const styleA = rng() < 0.5;
  const lines = days.map((d) => {
    if (kind === "food") {
      return styleA
        ? `${d.day}: ${L.breakfast}: ${d.breakfast}; ${L.lunch}: ${d.lunch}; ${L.dinner}: ${d.dinner}`
        : `- **${d.day}** – ${L.breakfast}: ${d.breakfast}, ${L.lunch}: ${d.lunch}, ${L.dinner}: ${d.dinner}`;
    }
    return styleA
      ? `${d.day} – ${d.title} (${d.duration_minutes} ${L.min}): ${d.training}. ${L.focus}: ${d.focus}. ${L.note}: ${d.notes}.`
      : `- **${d.day}**: ${d.title}, ${d.duration_minutes} ${L.min} – ${d.training} (${d.focus}; ${d.notes})`;
  });
  const parts = [intro, lines.join("\n")];
  if (loseGoal) parts.push(pack.loseNote);
  parts.push(pick(pack.closing));
  return parts.join("\n\n");
}
