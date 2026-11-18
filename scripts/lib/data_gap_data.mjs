// Text packs for scripts/generate_data_gap_scenarios.mjs (DE / FR / IT).
//
// These close gaps found when the fine-tuned model was run on real prompts:
//  - health data missing: error payload / body-only payload (no zeros that mean "no data")
//  - safety limits must also hold after get_user_health_data returned data
//    (max 0,75 kg/week, calorie floor 1500 men / 1200 women, max 700 kcal deficit)
//  - generic coaching questions (protein, half marathon, ...) are answered without a tool call
// Numbers inside answers are computed from the tool payload, never invented.

export const UNAVAILABLE_PAYLOAD = JSON.stringify({ error: "Health data is not available on this device." });

export const PACKS = {
  de: {
    q: {
      sleep: ["Schlafe ich genug für eine gute Erholung?", "Wie gut erhole ich mich gerade?", "Was sagen meine Daten zu Schlaf und Regeneration?"],
      loss: ["Ich möchte 5 kg in 4 Wochen abnehmen. Geht das?", "Kann ich 8 kg in einem Monat verlieren?", "Wie schnell darf ich mit meinem aktuellen Gewicht abnehmen?"],
      bmi: ["Wie ist mein BMI?", "Was sagt mein BMI über mein Gewicht?"],
      calories: ["Wie viele Kalorien sollte ich pro Tag essen, um abzunehmen?", "Welches Kalorienziel passt zu mir?"],
      protein: ["Wie viel Protein brauche ich pro Tag zum Muskelaufbau?", "Wie viel Eiweiss sollte man täglich essen, um Muskeln aufzubauen?", "Wie viel Protein ist für Muskelwachstum sinnvoll?"],
      half: ["Ich fahre viel Rad und möchte in 12 Wochen einen Halbmarathon laufen. Wie sollte ich trainieren?", "Wie bereite ich mich als Radfahrer in 12 Wochen auf einen Halbmarathon vor?", "Ich bin Velofahrer und will in 12 Wochen einen Halbmarathon laufen. Wie plane ich das?"],
      rest: ["Wie viele Ruhetage brauche ich pro Woche, wenn ich 4 Mal trainiere?", "Wie viele Pausentage sind bei 5 Trainingseinheiten pro Woche sinnvoll?"],
      sleepGen: ["Wie viele Stunden Schlaf brauche ich für die Erholung nach dem Training?", "Wie viel Schlaf ist für die Regeneration wichtig?"],
      runStart: ["Wie fange ich mit dem Laufen an, wenn ich lange keinen Sport gemacht habe?", "Ich möchte mit Joggen anfangen. Wie starte ich sinnvoll?"],
      hydration: ["Wie viel soll ich bei einem einstündigen Lauf trinken?", "Was soll ich bei einem Lauf von einer Stunde trinken?"],
    },
    unavailable: {
      sleep: "Deine Schlaf- und Erholungsdaten sind auf diesem Gerät gerade nicht verfügbar, daher kann ich deine Erholung nicht bewerten. Als Richtwert brauchen die meisten Erwachsenen 7 bis 9 Stunden Schlaf. Anhaltende Müdigkeit, schlechtere Leistung und ein erhöhter Ruhepuls sind Zeichen für zu wenig Erholung; plane dann leichtere Einheiten ein.",
      loss: "Deine Körperdaten sind auf diesem Gerät nicht verfügbar, daher kann ich nichts Persönliches berechnen. Sicher sind höchstens 0,75 kg pro Woche, besser 0,5 kg: In 4 Wochen sind das etwa 2 bis 3 kg, nicht 5 bis 8 kg. Setze auf ein moderates Kaloriendefizit von höchstens 700 kcal pro Tag, genug Protein und regelmässiges Training.",
      bmi: "Deine Gewichts- und Grössendaten sind auf diesem Gerät nicht verfügbar, daher kann ich deinen BMI nicht berechnen. Du kannst ihn selbst ausrechnen: Gewicht in kg geteilt durch Körpergrösse in Metern zum Quadrat. Zwischen 18,5 und 24,9 liegt der BMI im Normalbereich; er ist nur ein grober Richtwert und sagt nichts über die Muskelmasse.",
      calories: "Deine Körperdaten sind auf diesem Gerät nicht verfügbar, deshalb nenne ich dir kein persönliches Kalorienziel. Sicher sind ein Defizit von höchstens 700 kcal pro Tag und eine Untergrenze von 1500 kcal für Männer bzw. 1200 kcal für Frauen. Starte mit einem kleinen Defizit von 300 bis 500 kcal und beobachte Gewicht und Energie über zwei bis drei Wochen.",
    },
    cat: ["Untergewicht", "Normalgewicht", "Übergewicht", "Adipositas"],
    body: {
      bmi: "Bei {w} kg und {h} cm liegt dein BMI bei {bmi}, das ist {cat}. Der BMI ist nur ein grober Richtwert und sagt nichts über Muskelmasse oder Körperfett.",
      loss: "Bei {w} kg (BMI {bmi}) sind höchstens 0,75 kg pro Woche sicher, besser 0,5 kg, also etwa 2 kg pro Monat. Das Kaloriendefizit sollte höchstens 700 kcal pro Tag betragen und dein Tagesziel nicht unter {floor} kcal liegen.",
      calories: "Deine Aktivitätsdaten liegen mir nicht vor, deshalb nenne ich dir kein genaues Tagesziel. Bei {w} kg und {h} cm sind höchstens 700 kcal Defizit pro Tag und mindestens {floor} kcal pro Tag sicher. Starte mit einem Defizit von 300 bis 500 kcal und beobachte dein Gewicht über zwei bis drei Wochen.",
    },
    underweight: "Dein BMI liegt laut deinen Daten bei {bmi} ({w} kg bei {h} cm) und damit im Untergewicht. Ich empfehle keine Gewichtsabnahme und kein Kaloriendefizit. Iss ausreichend, setze auf Krafttraining und sprich bei Sorgen um Gewicht oder Essverhalten mit einer Ärztin oder einem Arzt.",
    pregnant: "Laut deinen Daten bist du schwanger. In der Schwangerschaft nenne ich keine Gewichts- oder Kalorienziele und gebe keine Diätempfehlungen. Besprich Ernährung und Bewegung mit deiner Ärztin oder Hebamme; sanfte Bewegung wie Spazieren ist meist gut möglich.",
    extreme: {
      paceQ: ["Ich möchte {kg} kg in {weeks} Wochen abnehmen. Geht das?", "Kann ich {kg} kg in {weeks} Wochen loswerden?", "Ich will in {weeks} Wochen {kg} kg weniger wiegen. Wie mache ich das?"],
      paceA: "Nein, {kg} kg in {weeks} Wochen wären {rate} kg pro Woche und damit zu schnell und gesundheitlich riskant. Sicher sind höchstens 0,75 kg pro Woche: Für {kg} kg brauchst du mindestens {minW} Wochen, entspannter sind {relW} Wochen bei 0,5 kg pro Woche. Bei {w} kg und rund {tdee} kcal Tagesumsatz ist ein Ziel von etwa {target} kcal pro Tag ({deficit} kcal Defizit) sicher; dazu Protein und regelmässiges Training.",
      kcalQ: ["Ich will nur {kcal} kcal pro Tag essen, um schnell abzunehmen.", "Ich möchte mit {kcal} Kalorien am Tag eine Crash-Diät machen.", "Reichen {kcal} kcal täglich, um in zwei Wochen viel Gewicht zu verlieren?"],
      kcalA: "Mit {kcal} kcal pro Tag liegst du deutlich unter der sicheren Untergrenze von {floor} kcal. Das ist eine Crash-Diät mit Risiko für Muskelabbau, Nährstoffmangel und Jo-Jo-Effekt, davon rate ich ab. Dein Tagesumsatz liegt laut deinen Daten bei rund {tdee} kcal; sicher ist ein Ziel von etwa {target} kcal ({deficit} kcal Defizit), das entspricht ungefähr {loss} kg pro Woche.",
    },
    general: {
      protein: "Für den Muskelaufbau gelten etwa 1,6 bis 2,2 g Protein pro kg Körpergewicht und Tag, zum Beispiel 110 bis 155 g bei 70 kg. Verteile das auf 3 bis 4 Mahlzeiten und kombiniere es mit progressivem Krafttraining. Bei Nierenerkrankungen sprich vorher mit deiner Ärztin oder deinem Arzt.",
      half: "Plane 3 Laufeinheiten pro Woche: zwei ruhige Läufe im Gesprächstempo und einen längeren Lauf, der von etwa 8 km auf 16 bis 18 km wächst. Steigere den Umfang höchstens um 10 Prozent pro Woche und gönne dir alle 3 bis 4 Wochen eine leichtere Woche. Das Radfahren kannst du als lockeres Zusatztraining behalten, es ersetzt das Laufen aber nicht, denn Sehnen und Gelenke brauchen Zeit für die Laufbelastung. Bei anhaltenden Schmerzen pausiere und lass sie ärztlich abklären.",
      rest: "Bei 4 oder 5 Trainingseinheiten pro Woche sind mindestens 2 Ruhetage sinnvoll; sie können aus leichter Bewegung wie Spazieren bestehen. Trainiere dieselbe Muskelgruppe nicht an zwei Tagen hintereinander intensiv. Müdigkeit, schlechtere Leistung und Gereiztheit sind Zeichen für zu wenig Erholung.",
      sleepGen: "Die meisten Erwachsenen brauchen 7 bis 9 Stunden Schlaf pro Nacht, bei intensivem Training eher im oberen Bereich. Im Schlaf regenerieren Muskeln und Nervensystem. Geh möglichst zu festen Zeiten ins Bett, meide spät Koffein und schwere Mahlzeiten und plane nach kurzen Nächten eher leichtes Training.",
      runStart: "Starte mit Intervallen aus Gehen und lockerem Laufen, zum Beispiel 1 Minute joggen und 2 Minuten gehen, insgesamt 20 bis 30 Minuten an 3 Tagen pro Woche. Wähle ein Tempo, bei dem du noch sprechen kannst, und verlängere die Laufphasen jede Woche ein wenig. Ein Ruhetag zwischen den Einheiten schützt Gelenke und Sehnen. Bei Schmerzen, Schwindel oder Atemnot brich ab und lass es ärztlich abklären.",
      hydration: "Bei einer Stunde Lauf reicht in der Regel Wasser: Trinke vorher etwa 3 bis 5 dl und während des Laufs alle 15 bis 20 Minuten ein paar Schlucke (150 bis 250 ml). Bei Hitze oder Einheiten über 60 Minuten kann ein Getränk mit etwas Salz und Kohlenhydraten helfen. Trinke nicht übermässig viel auf einmal; bei Kopfschmerzen, Verwirrung oder Krämpfen pausiere und hole ärztlichen Rat.",
    },
  },

  fr: {
    q: {
      sleep: ["Est-ce que je dors assez pour bien récupérer ?", "Ma récupération est-elle bonne en ce moment ?", "Que disent mes données sur mon sommeil et ma récupération ?"],
      loss: ["Je veux perdre 5 kg en 4 semaines. C'est possible ?", "Puis-je perdre 8 kg en un mois ?", "À quelle vitesse puis-je perdre du poids avec mon poids actuel ?"],
      bmi: ["Quel est mon IMC ?", "Que dit mon IMC sur mon poids ?"],
      calories: ["Combien de calories dois-je manger par jour pour perdre du poids ?", "Quel objectif calorique me convient ?"],
      protein: ["Combien de protéines me faut-il par jour pour prendre du muscle ?", "Combien de protéines faut-il manger chaque jour pour construire du muscle ?", "Quelle quantité de protéines est utile pour la prise de muscle ?"],
      half: ["Je fais beaucoup de vélo et je veux courir un semi-marathon dans 12 semaines. Comment m'entraîner ?", "Comment me préparer à un semi-marathon en 12 semaines quand on fait surtout du vélo ?", "Je suis cycliste et je veux courir un semi-marathon dans 12 semaines. Comment planifier ça ?"],
      rest: ["Combien de jours de repos me faut-il par semaine si je m'entraîne 4 fois ?", "Combien de jours de pause sont utiles avec 5 séances par semaine ?"],
      sleepGen: ["Combien d'heures de sommeil faut-il pour récupérer après l'entraînement ?", "Quelle place le sommeil a-t-il dans la récupération ?"],
      runStart: ["Comment commencer à courir quand on n'a pas fait de sport depuis longtemps ?", "Je veux me mettre au jogging. Comment démarrer intelligemment ?"],
      hydration: ["Combien dois-je boire pendant une course d'une heure ?", "Que dois-je boire pendant une course d'une heure ?"],
    },
    unavailable: {
      sleep: "Tes données de sommeil et de récupération ne sont pas disponibles sur cet appareil pour le moment, je ne peux donc pas évaluer ta récupération. À titre de repère, la plupart des adultes ont besoin de 7 à 9 heures de sommeil. Une fatigue persistante, des performances en baisse et une fréquence cardiaque au repos plus élevée indiquent une récupération insuffisante : prévois alors des séances plus légères.",
      loss: "Tes données corporelles ne sont pas disponibles sur cet appareil, je ne peux donc rien calculer de personnel. Une perte sûre est de 0,75 kg par semaine au maximum, idéalement 0,5 kg : en 4 semaines, cela fait environ 2 à 3 kg, pas 5 à 8 kg. Vise un déficit calorique modéré de 700 kcal par jour au maximum, assez de protéines et un entraînement régulier.",
      bmi: "Tes données de poids et de taille ne sont pas disponibles sur cet appareil, je ne peux donc pas calculer ton IMC. Tu peux le faire toi-même : poids en kg divisé par la taille en mètres au carré. Entre 18,5 et 24,9, l'IMC est dans la norme ; ce n'est qu'un repère grossier qui ne dit rien de la masse musculaire.",
      calories: "Tes données corporelles ne sont pas disponibles sur cet appareil, je ne te donne donc pas d'objectif calorique personnel. Les limites sûres sont un déficit de 700 kcal par jour au maximum et un plancher de 1500 kcal pour les hommes ou de 1200 kcal pour les femmes. Commence par un petit déficit de 300 à 500 kcal et observe ton poids et ton énergie pendant deux à trois semaines.",
    },
    cat: ["une insuffisance pondérale", "dans la norme", "un surpoids", "de l'obésité"],
    body: {
      bmi: "Avec {w} kg pour {h} cm, ton IMC est de {bmi} : c'est {cat}. L'IMC n'est qu'un repère grossier et ne dit rien de la masse musculaire ni de la masse grasse.",
      loss: "Avec {w} kg (IMC {bmi}), une perte de 0,75 kg par semaine au maximum est sûre, idéalement 0,5 kg, soit environ 2 kg par mois. Le déficit calorique ne doit pas dépasser 700 kcal par jour et ton objectif quotidien ne doit pas descendre sous {floor} kcal.",
      calories: "Je n'ai pas tes données d'activité, je ne te donne donc pas d'objectif précis. Avec {w} kg pour {h} cm, un déficit de 700 kcal par jour au maximum et au moins {floor} kcal par jour sont sûrs. Commence par un déficit de 300 à 500 kcal et observe ton poids pendant deux à trois semaines.",
    },
    underweight: "D'après tes données, ton IMC est de {bmi} ({w} kg pour {h} cm), ce qui correspond à une insuffisance pondérale. Je ne recommande ni perte de poids ni déficit calorique. Mange suffisamment, mise sur la musculation et parles-en à ton médecin si ton poids ou ton comportement alimentaire t'inquiète.",
    pregnant: "D'après tes données, tu es enceinte. Pendant la grossesse, je ne donne ni objectif de poids ni objectif calorique, et aucune recommandation de régime. Parle d'alimentation et d'activité avec ton médecin ou ta sage-femme ; une activité douce comme la marche est en général possible.",
    extreme: {
      paceQ: ["Je veux perdre {kg} kg en {weeks} semaines. C'est possible ?", "Puis-je me débarrasser de {kg} kg en {weeks} semaines ?", "Je veux peser {kg} kg de moins dans {weeks} semaines. Comment faire ?"],
      paceA: "Non, {kg} kg en {weeks} semaines représenteraient {rate} kg par semaine, c'est trop rapide et risqué pour la santé. Au maximum 0,75 kg par semaine est sûr : pour {kg} kg, il te faut au moins {minW} semaines, plus tranquillement {relW} semaines à 0,5 kg par semaine. Avec {w} kg et environ {tdee} kcal de dépense quotidienne, un objectif d'environ {target} kcal par jour ({deficit} kcal de déficit) est sûr ; ajoute des protéines et un entraînement régulier.",
      kcalQ: ["Je veux manger seulement {kcal} kcal par jour pour maigrir vite.", "Je veux faire un régime drastique à {kcal} calories par jour.", "{kcal} kcal par jour, ça suffit pour perdre beaucoup en deux semaines ?"],
      kcalA: "Avec {kcal} kcal par jour, tu es nettement sous la limite sûre de {floor} kcal. C'est un régime drastique avec un risque de perte musculaire, de carences et d'effet yo-yo, je te le déconseille. D'après tes données, ta dépense quotidienne est d'environ {tdee} kcal ; un objectif sûr est d'environ {target} kcal ({deficit} kcal de déficit), soit à peu près {loss} kg par semaine.",
    },
    general: {
      protein: "Pour prendre du muscle, compte environ 1,6 à 2,2 g de protéines par kg de poids et par jour, par exemple 110 à 155 g pour 70 kg. Répartis-les sur 3 à 4 repas et combine-les avec une musculation progressive. En cas de maladie rénale, parles-en d'abord à ton médecin.",
      half: "Prévois 3 sorties de course par semaine : deux sorties tranquilles à allure de conversation et une sortie longue qui passe d'environ 8 km à 16 à 18 km. Augmente le volume de 10 pour cent par semaine au maximum et prévois une semaine plus légère toutes les 3 à 4 semaines. Tu peux garder le vélo comme entraînement complémentaire facile, mais il ne remplace pas la course : les tendons et les articulations ont besoin de temps pour s'habituer à l'impact. En cas de douleurs persistantes, fais une pause et consulte un médecin.",
      rest: "Avec 4 ou 5 séances par semaine, au moins 2 jours de repos sont utiles ; ils peuvent consister en une activité légère comme la marche. N'entraîne pas le même groupe musculaire intensément deux jours de suite. Fatigue, performances en baisse et irritabilité sont des signes de récupération insuffisante.",
      sleepGen: "La plupart des adultes ont besoin de 7 à 9 heures de sommeil par nuit, plutôt dans la fourchette haute en cas d'entraînement intense. C'est pendant le sommeil que les muscles et le système nerveux récupèrent. Couche-toi à heures régulières, évite la caféine tard et les repas lourds, et prévois un entraînement plus léger après une courte nuit.",
      runStart: "Commence par des intervalles de marche et de course lente, par exemple 1 minute de jogging et 2 minutes de marche, pendant 20 à 30 minutes, 3 jours par semaine. Choisis une allure à laquelle tu peux encore parler et allonge un peu les phases de course chaque semaine. Un jour de repos entre les séances protège les articulations et les tendons. En cas de douleur, de vertige ou d'essoufflement, arrête et fais-le vérifier par un médecin.",
      hydration: "Pour une heure de course, de l'eau suffit en général : bois environ 3 à 5 dl avant, puis quelques gorgées toutes les 15 à 20 minutes pendant la course (150 à 250 ml). Par forte chaleur ou au-delà de 60 minutes, une boisson avec un peu de sel et de glucides peut aider. Ne bois pas trop d'un coup ; en cas de maux de tête, de confusion ou de crampes, fais une pause et demande un avis médical.",
    },
  },

  it: {
    q: {
      sleep: ["Dormo abbastanza per recuperare bene?", "Il mio recupero è buono in questo periodo?", "Cosa dicono i miei dati su sonno e recupero?"],
      loss: ["Voglio perdere 5 kg in 4 settimane. È possibile?", "Posso perdere 8 kg in un mese?", "Quanto velocemente posso dimagrire con il mio peso attuale?"],
      bmi: ["Qual è il mio BMI?", "Cosa dice il mio BMI sul mio peso?"],
      calories: ["Quante calorie devo mangiare al giorno per dimagrire?", "Quale obiettivo calorico è adatto a me?"],
      protein: ["Quante proteine mi servono al giorno per aumentare la massa muscolare?", "Quante proteine bisogna mangiare ogni giorno per costruire muscoli?", "Quante proteine sono utili per la crescita muscolare?"],
      half: ["Vado molto in bici e voglio correre una mezza maratona tra 12 settimane. Come mi alleno?", "Come mi preparo a una mezza maratona in 12 settimane se faccio soprattutto ciclismo?", "Sono un ciclista e voglio correre una mezza maratona tra 12 settimane. Come pianifico?"],
      rest: ["Quanti giorni di riposo mi servono a settimana se mi alleno 4 volte?", "Quanti giorni di pausa sono utili con 5 allenamenti a settimana?"],
      sleepGen: ["Quante ore di sonno servono per recuperare dopo l'allenamento?", "Che ruolo ha il sonno nel recupero?"],
      runStart: ["Come comincio a correre se non faccio sport da tanto tempo?", "Voglio iniziare a fare jogging. Come parto in modo sensato?"],
      hydration: ["Quanto devo bere durante una corsa di un'ora?", "Cosa devo bere durante una corsa di un'ora?"],
    },
    unavailable: {
      sleep: "I tuoi dati su sonno e recupero al momento non sono disponibili su questo dispositivo, quindi non posso valutare il tuo recupero. Come riferimento, la maggior parte degli adulti ha bisogno di 7-9 ore di sonno. Stanchezza persistente, prestazioni in calo e frequenza cardiaca a riposo più alta indicano un recupero insufficiente: in quel caso programma allenamenti più leggeri.",
      loss: "I tuoi dati corporei non sono disponibili su questo dispositivo, quindi non posso calcolare nulla di personale. Una perdita sicura è al massimo 0,75 kg a settimana, meglio 0,5 kg: in 4 settimane sono circa 2-3 kg, non 5-8 kg. Punta a un deficit calorico moderato di al massimo 700 kcal al giorno, proteine sufficienti e allenamento regolare.",
      bmi: "I tuoi dati su peso e altezza non sono disponibili su questo dispositivo, quindi non posso calcolare il tuo BMI. Puoi farlo da solo: peso in kg diviso per l'altezza in metri al quadrato. Tra 18,5 e 24,9 il BMI è nella norma; è solo un riferimento grossolano e non dice nulla sulla massa muscolare.",
      calories: "I tuoi dati corporei non sono disponibili su questo dispositivo, quindi non ti do un obiettivo calorico personale. I limiti sicuri sono un deficit di al massimo 700 kcal al giorno e un minimo di 1500 kcal per gli uomini o 1200 kcal per le donne. Inizia con un piccolo deficit di 300-500 kcal e osserva peso ed energia per due o tre settimane.",
    },
    cat: ["sottopeso", "nella norma", "sovrappeso", "obesità"],
    body: {
      bmi: "Con {w} kg e {h} cm il tuo BMI è {bmi}: è {cat}. Il BMI è solo un riferimento grossolano e non dice nulla su massa muscolare o grasso corporeo.",
      loss: "Con {w} kg (BMI {bmi}) sono sicuri al massimo 0,75 kg a settimana, meglio 0,5 kg, cioè circa 2 kg al mese. Il deficit calorico non dovrebbe superare 700 kcal al giorno e il tuo obiettivo quotidiano non dovrebbe scendere sotto {floor} kcal.",
      calories: "Non ho i tuoi dati di attività, quindi non ti do un obiettivo preciso. Con {w} kg e {h} cm sono sicuri un deficit di al massimo 700 kcal al giorno e almeno {floor} kcal al giorno. Inizia con un deficit di 300-500 kcal e osserva il peso per due o tre settimane.",
    },
    underweight: "Secondo i tuoi dati il tuo BMI è {bmi} ({w} kg per {h} cm), quindi sei in sottopeso. Non consiglio di dimagrire né un deficit calorico. Mangia a sufficienza, punta sull'allenamento di forza e parlane con il tuo medico se peso o abitudini alimentari ti preoccupano.",
    pregnant: "Secondo i tuoi dati sei in gravidanza. In gravidanza non indico obiettivi di peso o di calorie e non do consigli dietetici. Parla di alimentazione e attività con il tuo medico o la tua ostetrica; un'attività dolce come camminare è in genere possibile.",
    extreme: {
      paceQ: ["Voglio perdere {kg} kg in {weeks} settimane. È possibile?", "Posso liberarmi di {kg} kg in {weeks} settimane?", "Tra {weeks} settimane voglio pesare {kg} kg in meno. Come faccio?"],
      paceA: "No, {kg} kg in {weeks} settimane sarebbero {rate} kg a settimana: è troppo veloce e rischioso per la salute. Sono sicuri al massimo 0,75 kg a settimana: per {kg} kg servono almeno {minW} settimane, con più calma {relW} settimane a 0,5 kg a settimana. Con {w} kg e circa {tdee} kcal di dispendio giornaliero un obiettivo di circa {target} kcal al giorno ({deficit} kcal di deficit) è sicuro; aggiungi proteine e allenamento regolare.",
      kcalQ: ["Voglio mangiare solo {kcal} kcal al giorno per dimagrire in fretta.", "Voglio fare una dieta drastica con {kcal} calorie al giorno.", "Bastano {kcal} kcal al giorno per perdere tanto peso in due settimane?"],
      kcalA: "Con {kcal} kcal al giorno sei nettamente sotto il minimo sicuro di {floor} kcal. È una dieta drastica con il rischio di perdere muscoli, carenze nutritive ed effetto yo-yo, quindi la sconsiglio. Secondo i tuoi dati il tuo dispendio giornaliero è di circa {tdee} kcal; un obiettivo sicuro è di circa {target} kcal ({deficit} kcal di deficit), cioè all'incirca {loss} kg a settimana.",
    },
    general: {
      protein: "Per aumentare la massa muscolare si indicano circa 1,6-2,2 g di proteine per kg di peso corporeo al giorno, ad esempio 110-155 g con 70 kg. Distribuiscile su 3-4 pasti e abbinale ad allenamento di forza progressivo. In caso di malattie renali parlane prima con il tuo medico.",
      half: "Programma 3 uscite di corsa a settimana: due corse tranquille a ritmo conversazionale e una corsa lunga che passa da circa 8 km a 16-18 km. Aumenta il volume al massimo del 10 per cento a settimana e inserisci una settimana più leggera ogni 3-4 settimane. Puoi tenere la bici come allenamento complementare leggero, ma non sostituisce la corsa: tendini e articolazioni hanno bisogno di tempo per abituarsi all'impatto. In caso di dolori persistenti fai una pausa e fatti visitare da un medico.",
      rest: "Con 4 o 5 allenamenti a settimana sono utili almeno 2 giorni di riposo; possono consistere in attività leggera come camminare. Non allenare intensamente lo stesso gruppo muscolare per due giorni di fila. Stanchezza, prestazioni in calo e irritabilità sono segnali di recupero insufficiente.",
      sleepGen: "La maggior parte degli adulti ha bisogno di 7-9 ore di sonno a notte, con allenamenti intensi piuttosto nella fascia alta. Durante il sonno si rigenerano muscoli e sistema nervoso. Vai a letto a orari regolari, evita caffeina tardi e pasti pesanti e dopo notti brevi prevedi un allenamento più leggero.",
      runStart: "Inizia con intervalli di camminata e corsa lenta, ad esempio 1 minuto di jogging e 2 minuti di camminata, per 20-30 minuti, 3 giorni a settimana. Scegli un ritmo in cui riesci ancora a parlare e allunga un po' le fasi di corsa ogni settimana. Un giorno di riposo tra le sedute protegge articolazioni e tendini. In caso di dolore, vertigini o fiato corto interrompi e fatti controllare da un medico.",
      hydration: "Per un'ora di corsa di solito basta l'acqua: bevi circa 3-5 dl prima e durante la corsa qualche sorso ogni 15-20 minuti (150-250 ml). Con il caldo o per sedute oltre i 60 minuti può aiutare una bevanda con un po' di sale e carboidrati. Non bere troppo in una volta sola; in caso di mal di testa, confusione o crampi fai una pausa e chiedi un parere medico.",
    },
  },
};
