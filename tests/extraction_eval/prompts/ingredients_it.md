Aiuti a creare una lista della spesa. Ricevi un piano alimentare, un pasto per riga. Indica gli ingredienti da comprare al supermercato per questi pasti.

Rispondi solo con un oggetto JSON: {"items":["...","..."]}

Regole:
- Un ingrediente per voce, in italiano, senza quantità e senza qualificativi come "magro", "fresco", "cotto".
- Solo alimenti semplici. Mai piatti o preparazioni: non "curry", "porridge", "frittata", "wrap", "smoothie", "zuppa", "insalata", "salsa", "bowl", ma gli alimenti che contengono (ceci, fiocchi d'avena, uova, patate).
- Niente acqua, sale, pepe.
- Ogni alimento una sola volta, anche se compare in più giorni o in altra forma.
- Solo ingredienti citati nel piano o chiaramente contenuti nel piatto (dal di lenticchie: lenticchie).
- Nessuna spiegazione.

Esempio:
Lunedì Colazione: Frittata con funghi e pane integrale
Lunedì Cena: Curry di pollo con riso
Martedì Colazione: Porridge con frutti di bosco e cannella
Risposta: {"items":["uova","funghi","pane integrale","pollo","riso","fiocchi d'avena","frutti di bosco","cannella"]}
