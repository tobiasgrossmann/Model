// Checks the plan days written by the teacher model before they become a plan text and a save_*_plan call.

import { PATTERNS } from "./checks.mjs";

// [min, max] length per field, in the key order of the app's tool schema
const FIELDS = {
  food: { day: [3, 20], breakfast: [3, 140], lunch: [3, 140], dinner: [3, 140] },
  train: { day: [3, 20], title: [3, 60], duration_minutes: null, frequency: [3, 40], training: [10, 220], focus: [3, 60], notes: [3, 140] },
};

// constraint: {forbidden: [RegExp], max_minutes}. Returns {issues, days}; days are normalised and sorted by weekday.
export function checkPlanDays(kind, rawDays, { weekdays, count, constraint }) {
  if (!Array.isArray(rawDays) || rawDays.length !== count) return { issues: ["wrong_day_count"] };
  const weekdayIndex = new Map(weekdays.map((name, i) => [name.toLowerCase(), i]));
  const issues = new Set();
  const days = [];

  for (const raw of rawDays) {
    if (!raw || typeof raw !== "object") return { issues: ["bad_day"] };
    const index = weekdayIndex.get(String(raw.day || "").trim().toLowerCase());
    if (index === undefined) return { issues: ["unknown_weekday"] };
    if (days.some((d) => d.index === index)) return { issues: ["duplicate_weekday"] };

    const day = { index };
    for (const [field, range] of Object.entries(FIELDS[kind])) {
      if (field === "day") {
        day.day = weekdays[index];
      } else if (field === "duration_minutes") {
        const minutes = raw.duration_minutes;
        if (!Number.isInteger(minutes) || minutes < 10 || minutes > 90) return { issues: ["bad_duration"] };
        if (constraint.max_minutes && minutes > constraint.max_minutes) issues.add("duration_over_limit");
        day.duration_minutes = minutes;
      } else {
        if (typeof raw[field] !== "string") return { issues: [`field_not_string:${field}`] };
        const text = raw[field].replace(/\s+/g, " ").trim().replace(/[.;,]+$/, "");
        if (text.length < range[0] || text.length > range[1] || text.toLowerCase() === "string") return { issues: [`field_length:${field}`] };
        if (/```|[{}]/.test(text)) return { issues: ["field_markup"] };
        if (PATTERNS.calories.test(text)) issues.add("calories_in_plan");
        day[field] = text;
      }
    }
    if (constraint.forbidden.some((pattern) => Object.values(day).some((value) => typeof value === "string" && pattern.test(value)))) issues.add("violates_constraint");
    days.push(day);
  }

  days.sort((a, b) => a.index - b.index);
  return { issues: [...issues], days: days.map(({ index, ...rest }) => rest) };
}
