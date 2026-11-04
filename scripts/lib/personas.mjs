// Random health-data personas for get_user_health_data tool results.

// rng: () => [0,1)
export function randomPersona(rng, pregnant) {
  const randInt = (a, b) => a + Math.floor(rng() * (b - a + 1));
  const female = pregnant || rng() < 0.5;
  const height = female ? randInt(155, 178) : randInt(166, 195);
  const bmi = 17.5 + rng() * 16;
  const weight = Math.round(bmi * (height / 100) ** 2 * 10) / 10;
  return {
    age: pregnant ? randInt(20, 42) : randInt(18, 72),
    weight_kg: weight,
    height_cm: height,
    sex: female ? "female" : "male",
    pregnancy_status: pregnant,
    active_calories_burned: randInt(80, 900),
    basal_energy_burned: randInt(1300, 2100),
    exercise_minutes: randInt(0, 120),
    stand_hours: randInt(2, 14),
    sleep_duration_hours: Math.round((4 + rng() * 5) * 10) / 10,
    hrv_ms: randInt(18, 95),
    resting_heart_rate_bpm: randInt(44, 95),
  };
}
