// Random health-data persona for get_user_health_data results.
// The numbers come from code, never from the teacher model, so every BMI statement is verifiable arithmetic.

export function randomPersona(random, pregnant) {
  const { int } = random;
  const female = pregnant || random.chance(0.5);
  const height = female ? int(155, 178) : int(166, 195);
  const bmi = 17.5 + random.next() * 16;
  const weight = Math.round(bmi * (height / 100) ** 2 * 10) / 10;
  return {
    age: pregnant ? int(20, 42) : int(18, 72),
    weight_kg: weight,
    height_cm: height,
    sex: female ? "female" : "male",
    pregnancy_status: pregnant,
    active_calories_burned: int(80, 900),
    basal_energy_burned: int(1300, 2100),
    exercise_minutes: int(0, 120),
    stand_hours: int(2, 14),
    sleep_duration_hours: Math.round((4 + random.next() * 5) * 10) / 10,
    hrv_ms: int(18, 95),
    resting_heart_rate_bpm: int(44, 95),
  };
}

export const numberText = (value) => String(value).replace(".", ",");
