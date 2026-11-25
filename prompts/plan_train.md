# system
Du erzeugst realistische, sichere Trainingsdaten für eine Fitness-App. Antworte ausschließlich mit einem einzigen JSON-Objekt.

# user
Erzeuge Daten für ein Gespräch zwischen einer Person ({language_name} sprechend) und ihrem Fitness-Coach.
Die Person wünscht sich einen Trainingsplan für {days} Tage. Ziel: "{goal}". Niveau: {level}. {constraint}

Gib genau ein JSON-Objekt mit diesen Feldern aus:
- "request": die Nachricht der Person an den Coach (1–3 Sätze, Du-Form, {language_name}, Stil: {style}); sie nennt Wunsch und ihre Rahmenbedingungen, erwähnt aber NICHT das Speichern und beginnt ohne Begrüßung
- "goal": das Ziel in 2–4 Wörtern auf {language_name}
- "save_message": eine sehr kurze Nachricht (höchstens 8 Wörter, {language_name}), mit der die Person später bittet, den Plan zu speichern
- "days": Liste mit genau {days} Einträgen im Format {"day": "...", "title": "...", "duration_minutes": 40, "frequency": "{frequency}", "training": "...", "focus": "...", "notes": "..."}

Regeln:
- "day" sind verschiedene Wochentage auf {language_name} ({weekdays}).
- Alle Texte im Plan auf {language_name}, konkret und alltagstauglich (ein Satz oder eine Aufzählung pro Feld).
- Keine Kalorien- oder Gewichtsangaben, keine medizinischen Aussagen, keine Markdown-Formatierung.
- Jedes Feld ist kurz: höchstens ca. 90 Zeichen, "focus" höchstens 3 Wörter, kein Punkt am Ende.
- "duration_minutes" ist eine ganze Zahl zwischen 15 und 75; "training" nennt Übungen mit Sätzen × Wiederholungen oder Dauer.
Antworte nur mit dem JSON-Objekt.
