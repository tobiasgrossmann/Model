import Foundation
import Combine
import NaturalLanguage

/// Languages the app (UI and coach) supports. German is the source language
/// and the fallback for anything else.
enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case de, fr, it

    var id: String { rawValue }

    /// Name shown in the language picker, always in the language itself.
    var nativeName: String {
        switch self {
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .it: return "Italiano"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }

    static let storageKey = "app.language"

    /// Picks the stored language when valid, else the device language when
    /// supported, else German.
    static func resolve(stored: String?, deviceCode: String?) -> AppLanguage {
        if let stored, let language = AppLanguage(rawValue: stored) { return language }
        if let deviceCode, let language = AppLanguage(rawValue: deviceCode.lowercased()) { return language }
        return .de
    }

    static var deviceLanguageCode: String? {
        Locale.current.language.languageCode?.identifier
    }

    /// The language currently selected in the app.
    static var current: AppLanguage {
        resolve(stored: UserDefaults.standard.string(forKey: storageKey), deviceCode: deviceLanguageCode)
    }

    /// Language the user wrote `text` in, if it is clearly German, French or
    /// Italian. Short, ambiguous or other-language text returns `fallback`.
    static func detect(in text: String, fallback: AppLanguage) -> AppLanguage {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.split(whereSeparator: \.isWhitespace).count >= 2 else { return fallback }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 5)
        guard let top = hypotheses.max(by: { $0.value < $1.value }),
              top.value >= 0.6,
              let language = AppLanguage(rawValue: top.key.rawValue) else {
            return fallback
        }
        return language
    }
}

/// Observable holder of the selected language. Views read it through the
/// environment so they refresh when the user switches language.
@MainActor
final class LanguageSettings: ObservableObject {
    @Published var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            defaults.set(language.rawValue, forKey: AppLanguage.storageKey)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, deviceCode: String? = AppLanguage.deviceLanguageCode) {
        self.defaults = defaults
        self.language = AppLanguage.resolve(
            stored: defaults.string(forKey: AppLanguage.storageKey),
            deviceCode: deviceCode
        )
    }

    /// Localized string in the selected language.
    func t(_ key: L10n.Key, _ args: CVarArg...) -> String {
        L10n.format(key, args, language: language)
    }

    func plural(one: L10n.Key, other: L10n.Key, count: Int) -> String {
        L10n.plural(one: one, other: other, count: count, language: language)
    }
}

/// Typed, three-language string table. The table is an exhaustive `switch`,
/// so a key without translations does not compile.
enum L10n {
    static func string(_ key: Key, _ args: CVarArg..., language: AppLanguage = .current) -> String {
        format(key, args, language: language)
    }

    static func format(_ key: Key, _ args: [CVarArg], language: AppLanguage) -> String {
        let template = text(key, language)
        return args.isEmpty ? template : String(format: template, locale: language.locale, arguments: args)
    }

    /// Picks the singular template for 1 and the other template otherwise; both take the count as `%d`.
    static func plural(one: Key, other: Key, count: Int, language: AppLanguage = .current) -> String {
        format(count == 1 ? one : other, [count], language: language)
    }

    static func text(_ key: Key, _ language: AppLanguage) -> String {
        let entry = entry(key)
        switch language {
        case .de: return entry.de
        case .fr: return entry.fr
        case .it: return entry.it
        }
    }

    typealias Entry = (de: String, fr: String, it: String)

    enum Key: CaseIterable {
        // Common
        case cancel, delete
        // Tabs
        case tabChat, tabPlans, tabSettings
        // Chat
        case chatWelcome, chatPlaceholder, chatSend
        case chatNewChat, chatNewChatTitle, chatNewChatMessage
        case chatExamplesTitle, chatExample1, chatExample2, chatExample3
        case referenceFallbackTitle, documentNotFound, showReasoning
        // Live status
        case statusWorking, statusStarting, statusLoadingModel
        case statusReadingPromptNew, statusReadingPrompt
        case statusPreparingTool, statusThinking, statusWriting, statusStats
        case statusSavingPlan, statusRunningTool
        // Chat errors and notices
        case errModelUnavailable, errModelLoad, errBadResponse, errGeneric, errNoEngine
        case saveFailed, toolFlowFailed
        case noticeFoodSaved, noticeTrainingSaved
        // Model download gate
        case dlDownloading, dlFreeSpace, dlEstimatedSize, dlFailedTitle, dlPartialResume
        case dlUpdateAvailable, dlUpdateNow, dlKeepCurrent, dlPreparing, dlRetry
        case dlErrSpace, dlErrUpdatePrompt, dlErrFolder, dlErrNetwork, dlErrGiveUp
        case dlErrDelete, dlErrInvalid, dlErrWrite, dlErrEarly, dlErrSave
        // Plans
        case plansTitle, plansTrainingHeader, plansFoodHeader, plansEmptyTraining, plansEmptyFood
        case planTrainingName, planFoodName, deletePlanTitle, deletePlanMessage
        case labelTitle, labelDuration, labelFrequency, labelTraining, labelFocus, labelNotes
        case labelBreakfast, labelLunch, labelDinner
        case minutesShort, dayN
        case summarySessionsOne, summarySessionsOther, summaryDaysOne, summaryDaysOther
        case summaryAvgMinutes, summaryFocus, summaryMeals
        // Settings
        case settingsTitle, settingsLanguageSection, settingsLanguagePicker, settingsLanguageFooter
        case settingsHealthSection, healthAge, healthWeight, healthHeight, healthSleep, healthHRV, healthRestingHR
        case healthEmpty, healthRefresh
        case settingsAboutSection, companyTagline, aboutText, medicalDisclaimer
        case settingsModelSection, modelRuntime, modelPrivacy, technicalDetails
        // Shopping
        case tabShopping, shoppingTitle, shoppingEmpty, shoppingToBuy, shoppingBought
        case shoppingAddItem, shoppingFromPlan, shoppingClearBought, shoppingClearAll, shoppingClearMessage
        case shoppingFindProducts, shoppingChoose, shoppingOpenInMigros, shoppingInStoreOnly
        case shoppingSearchOnMigros, shoppingRefreshPrices, shoppingPriceUpdating, shoppingPriceUnknown
        case shoppingNoProducts, shoppingRetry
        case shoppingErrOffline, shoppingErrBlocked, shoppingErrBadResponse, shoppingExtractFailed
        case shoppingExtractReading
        case shoppingConsentTitle, shoppingConsentMessage, shoppingConsentAllow
        case settingsShoppingSection, settingsShoppingSwitch, settingsShoppingAuto
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private static func entry(_ key: Key) -> Entry {
        switch key {
        // MARK: Common
        case .cancel: return ("Abbrechen", "Annuler", "Annulla")
        case .delete: return ("Löschen", "Supprimer", "Elimina")

        // MARK: Tabs
        case .tabChat: return ("Chat", "Chat", "Chat")
        case .tabPlans: return ("Pläne", "Plans", "Piani")
        case .tabSettings: return ("Einstellungen", "Réglages", "Impostazioni")

        // MARK: Chat
        case .chatWelcome:
            return ("Ich bin dein lokaler Fitness-Coach. Frag mich zu Training, Erholung oder Ernährung.",
                    "Je suis ton coach fitness local. Pose-moi tes questions sur l'entraînement, la récupération ou l'alimentation.",
                    "Sono il tuo coach fitness locale. Chiedimi di allenamento, recupero o alimentazione.")
        case .chatPlaceholder:
            return ("Frag zu Training, Ernährung, Erholung…",
                    "Pose une question sur l'entraînement, la nutrition…",
                    "Fai una domanda su allenamento, alimentazione…")
        case .chatSend: return ("Senden", "Envoyer", "Invia")
        case .chatNewChat: return ("Neuer Chat", "Nouveau chat", "Nuova chat")
        case .chatNewChatTitle:
            return ("Neuen Chat starten?", "Démarrer un nouveau chat ?", "Iniziare una nuova chat?")
        case .chatNewChatMessage:
            return ("Der aktuelle Verlauf wird gelöscht. Gespeicherte Pläne bleiben erhalten.",
                    "L'historique actuel sera effacé. Les plans enregistrés sont conservés.",
                    "La cronologia attuale verrà eliminata. I piani salvati vengono conservati.")
        case .chatExamplesTitle: return ("Zum Beispiel", "Par exemple", "Ad esempio")
        case .chatExample1:
            return ("Gib mir einen 3-Tage-Trainingsplan für zu Hause.",
                    "Donne-moi un plan d'entraînement de 3 jours à faire à la maison.",
                    "Dammi un piano di allenamento di 3 giorni da fare a casa.")
        case .chatExample2:
            return ("Was soll ich vor dem Training essen?",
                    "Que dois-je manger avant l'entraînement ?",
                    "Cosa dovrei mangiare prima dell'allenamento?")
        case .chatExample3:
            return ("Wie kann ich meinen Schlaf verbessern?",
                    "Comment améliorer mon sommeil ?",
                    "Come posso migliorare il mio sonno?")
        case .referenceFallbackTitle: return ("Quelle", "Source", "Fonte")
        case .documentNotFound:
            return ("Dokument nicht gefunden.", "Document introuvable.", "Documento non trovato.")
        case .showReasoning:
            return ("Überlegungen anzeigen", "Afficher le raisonnement", "Mostra il ragionamento")

        // MARK: Live status
        case .statusWorking: return ("Arbeite…", "Traitement…", "Elaborazione…")
        case .statusStarting: return ("Starte…", "Démarrage…", "Avvio…")
        case .statusLoadingModel:
            return ("Modell wird geladen…", "Chargement du modèle…", "Caricamento del modello…")
        case .statusReadingPromptNew:
            return ("Lese Eingabe (%d neue von %d Tokens)…",
                    "Lecture de la requête (%d nouveaux sur %d tokens)…",
                    "Lettura della richiesta (%d nuovi su %d token)…")
        case .statusReadingPrompt:
            return ("Lese Eingabe (%d Tokens)…",
                    "Lecture de la requête (%d tokens)…",
                    "Lettura della richiesta (%d token)…")
        case .statusPreparingTool:
            return ("Bereite Aktion vor…", "Préparation de l'action…", "Preparazione dell'azione…")
        case .statusThinking: return ("Überlege…", "Réflexion…", "Sto riflettendo…")
        case .statusWriting:
            return ("Schreibe Antwort…", "Rédaction de la réponse…", "Scrittura della risposta…")
        case .statusStats:
            return ("%d Tokens · %.1f Tok/s", "%d tokens · %.1f tok/s", "%d token · %.1f tok/s")
        case .statusSavingPlan:
            return ("Speichere Plan…", "Enregistrement du plan…", "Salvataggio del piano…")
        case .statusRunningTool:
            return ("Führe Aktion aus…", "Exécution de l'action…", "Esecuzione dell'azione…")

        // MARK: Chat errors and notices
        case .errModelUnavailable:
            return ("Das lokale Modell ist noch nicht verfügbar. Es wird beim ersten Start automatisch heruntergeladen – bitte versuche es nach dem Download erneut.",
                    "Le modèle local n'est pas encore disponible. Il est téléchargé automatiquement au premier lancement – réessaie une fois le téléchargement terminé.",
                    "Il modello locale non è ancora disponibile. Viene scaricato automaticamente al primo avvio: riprova a download completato.")
        case .errModelLoad:
            return ("Das lokale Modell konnte nicht geladen werden (%@). Bitte starte die App neu.",
                    "Le modèle local n'a pas pu être chargé (%@). Redémarre l'application.",
                    "Impossibile caricare il modello locale (%@). Riavvia l'app.")
        case .errBadResponse:
            return ("Das Modell hat eine unerwartete Antwort geliefert. Bitte versuche es erneut.",
                    "Le modèle a renvoyé une réponse inattendue. Réessaie.",
                    "Il modello ha restituito una risposta imprevista. Riprova.")
        case .errGeneric:
            return ("Das lokale Modell konnte nicht verwendet werden. Bitte versuche es erneut.",
                    "Le modèle local n'a pas pu être utilisé. Réessaie.",
                    "Impossibile usare il modello locale. Riprova.")
        case .errNoEngine:
            return ("Das lokale Modell ist in dieser Version nicht enthalten (App ohne llama.cpp gebaut).",
                    "Le modèle local n'est pas inclus dans cette version (application compilée sans llama.cpp).",
                    "Il modello locale non è incluso in questa versione (app compilata senza llama.cpp).")
        case .saveFailed:
            return ("Ich konnte den Plan nicht speichern. Bitte versuche es erneut, z. B. mit «Speichere den Ernährungsplan».",
                    "Je n'ai pas pu enregistrer le plan. Réessaie, par ex. avec « Enregistre le plan alimentaire ».",
                    "Non sono riuscito a salvare il piano. Riprova, ad es. con «Salva il piano alimentare».")
        case .toolFlowFailed:
            return ("Ich konnte die Aktion nicht abschliessen. Bitte versuche es erneut.",
                    "Je n'ai pas pu terminer l'action. Réessaie.",
                    "Non sono riuscito a completare l'azione. Riprova.")
        case .noticeFoodSaved:
            return ("Ernährungsplan gespeichert. Du findest ihn im Tab «Pläne».",
                    "Plan alimentaire enregistré. Tu le trouves dans l'onglet « Plans ».",
                    "Piano alimentare salvato. Lo trovi nella scheda «Piani».")
        case .noticeTrainingSaved:
            return ("Trainingsplan gespeichert. Du findest ihn im Tab «Pläne».",
                    "Plan d'entraînement enregistré. Tu le trouves dans l'onglet « Plans ».",
                    "Piano di allenamento salvato. Lo trovi nella scheda «Piani».")

        // MARK: Model download gate
        case .dlDownloading:
            return ("Lokales Modell wird heruntergeladen… %d%%",
                    "Téléchargement du modèle local… %d %%",
                    "Download del modello locale… %d%%")
        case .dlFreeSpace:
            return ("Freier Speicher: %@", "Espace libre : %@", "Spazio libero: %@")
        case .dlEstimatedSize:
            return ("Geschätzte Modellgrösse: ~%@", "Taille estimée du modèle : ~%@", "Dimensione stimata del modello: ~%@")
        case .dlFailedTitle:
            return ("Modell-Download fehlgeschlagen", "Échec du téléchargement du modèle", "Download del modello non riuscito")
        case .dlPartialResume:
            return ("Ein Teil wurde gespeichert, der Download wird automatisch fortgesetzt.",
                    "Un téléchargement partiel a été conservé et reprendra automatiquement.",
                    "Un download parziale è stato salvato e riprenderà automaticamente.")
        case .dlUpdateAvailable:
            return ("Eine neuere Modellversion ist verfügbar.",
                    "Une version plus récente du modèle est disponible.",
                    "È disponibile una versione più recente del modello.")
        case .dlUpdateNow: return ("Jetzt aktualisieren", "Mettre à jour", "Aggiorna ora")
        case .dlKeepCurrent: return ("Aktuelles behalten", "Garder l'actuel", "Mantieni attuale")
        case .dlPreparing:
            return ("Lokales Modell wird vorbereitet…", "Préparation du modèle local…", "Preparazione del modello locale…")
        case .dlRetry: return ("Versuch %d/%d", "Tentative %d/%d", "Tentativo %d/%d")
        case .dlErrSpace:
            return ("Nicht genug freier Speicher. Es werden etwa %@ benötigt, aktuell sind nur %@ frei. Bitte Speicher freigeben und erneut versuchen.",
                    "Espace insuffisant. Environ %@ sont nécessaires, seulement %@ sont libres. Libère de l'espace et réessaie.",
                    "Spazio insufficiente. Servono circa %@, ne sono liberi solo %@. Libera spazio e riprova.")
        case .dlErrUpdatePrompt:
            return ("Eine neuere Modellversion ist verfügbar. Jetzt aktualisieren?",
                    "Une version plus récente du modèle est disponible. Mettre à jour maintenant ?",
                    "È disponibile una versione più recente del modello. Aggiornare ora?")
        case .dlErrFolder:
            return ("Der Speicherordner für das Modell konnte nicht erstellt werden: %@",
                    "Impossible de créer le dossier de stockage du modèle : %@",
                    "Impossibile creare la cartella di archiviazione del modello: %@")
        case .dlErrNetwork:
            return ("Netzwerkverbindung unterbrochen. Ein automatischer neuer Versuch ist geplant.",
                    "Connexion réseau perdue. Une nouvelle tentative automatique est prévue.",
                    "Connessione di rete persa. È previsto un nuovo tentativo automatico.")
        case .dlErrGiveUp:
            return ("Das Modell konnte nach mehreren Versuchen nicht heruntergeladen werden. Bitte stelle die Internetverbindung her und öffne die App erneut.",
                    "Le modèle n'a pas pu être téléchargé après plusieurs tentatives. Reconnecte-toi à Internet et rouvre l'application.",
                    "Impossibile scaricare il modello dopo vari tentativi. Ricollegati a Internet e riapri l'app.")
        case .dlErrDelete:
            return ("Das vorherige Modell konnte nicht gelöscht werden: %@",
                    "Impossible de supprimer l'ancien modèle : %@",
                    "Impossibile eliminare il modello precedente: %@")
        case .dlErrInvalid:
            return ("Die heruntergeladene Datei ist kein gültiges GGUF-Modell.",
                    "Le fichier téléchargé n'est pas un modèle GGUF valide.",
                    "Il file scaricato non è un modello GGUF valido.")
        case .dlErrWrite:
            return ("Die Modelldatei konnte nicht geschrieben werden: %@",
                    "Impossible d'écrire le fichier du modèle : %@",
                    "Impossibile scrivere il file del modello: %@")
        case .dlErrEarly:
            return ("Download vorzeitig beendet (%lld von %lld Bytes).",
                    "Téléchargement interrompu prématurément (%lld sur %lld octets).",
                    "Download terminato prematuramente (%lld di %lld byte).")
        case .dlErrSave:
            return ("Das Modell konnte nicht gespeichert werden: %@",
                    "Impossible d'enregistrer le modèle : %@",
                    "Impossibile salvare il modello: %@")

        // MARK: Plans
        case .plansTitle: return ("Pläne", "Plans", "Piani")
        case .plansTrainingHeader:
            return ("Trainingspläne", "Plans d'entraînement", "Piani di allenamento")
        case .plansFoodHeader:
            return ("Ernährungspläne", "Plans alimentaires", "Piani alimentari")
        case .plansEmptyTraining:
            return ("Noch keine Trainingspläne gespeichert. Lass dir im Chat einen Plan erstellen und bitte den Coach, ihn zu speichern.",
                    "Aucun plan d'entraînement enregistré. Demande un plan au coach dans le chat, puis demande-lui de l'enregistrer.",
                    "Nessun piano di allenamento salvato. Chiedi un piano al coach nella chat e poi chiedigli di salvarlo.")
        case .plansEmptyFood:
            return ("Noch keine Ernährungspläne gespeichert. Lass dir im Chat einen Plan erstellen und bitte den Coach, ihn zu speichern.",
                    "Aucun plan alimentaire enregistré. Demande un plan au coach dans le chat, puis demande-lui de l'enregistrer.",
                    "Nessun piano alimentare salvato. Chiedi un piano al coach nella chat e poi chiedigli di salvarlo.")
        case .planTrainingName:
            return ("Trainingsplan", "Plan d'entraînement", "Piano di allenamento")
        case .planFoodName:
            return ("Ernährungsplan", "Plan alimentaire", "Piano alimentare")
        case .deletePlanTitle: return ("Plan löschen?", "Supprimer le plan ?", "Eliminare il piano?")
        case .deletePlanMessage:
            return ("Dieser Plan wird dauerhaft gelöscht.",
                    "Ce plan sera définitivement supprimé.",
                    "Questo piano verrà eliminato definitivamente.")
        case .labelTitle: return ("Titel", "Titre", "Titolo")
        case .labelDuration: return ("Dauer", "Durée", "Durata")
        case .labelFrequency: return ("Häufigkeit", "Fréquence", "Frequenza")
        case .labelTraining: return ("Training", "Entraînement", "Allenamento")
        case .labelFocus: return ("Fokus", "Objectif", "Obiettivo")
        case .labelNotes: return ("Notizen", "Notes", "Note")
        case .labelBreakfast: return ("Frühstück", "Petit-déjeuner", "Colazione")
        case .labelLunch: return ("Mittagessen", "Déjeuner", "Pranzo")
        case .labelDinner: return ("Abendessen", "Dîner", "Cena")
        case .minutesShort: return ("%d Min.", "%d min", "%d min")
        case .dayN: return ("Tag %d", "Jour %d", "Giorno %d")
        case .summarySessionsOne: return ("%d Einheit", "%d séance", "%d sessione")
        case .summarySessionsOther: return ("%d Einheiten", "%d séances", "%d sessioni")
        case .summaryDaysOne: return ("%d Tag", "%d jour", "%d giorno")
        case .summaryDaysOther: return ("%d Tage", "%d jours", "%d giorni")
        case .summaryAvgMinutes: return ("Ø %d Min.", "≈ %d min", "≈ %d min")
        case .summaryFocus: return ("Fokus: %@", "Objectif : %@", "Obiettivo: %@")
        case .summaryMeals: return ("z. B. %@", "p. ex. %@", "ad es. %@")

        // MARK: Settings
        case .settingsTitle: return ("Einstellungen", "Réglages", "Impostazioni")
        case .settingsLanguageSection: return ("Sprache", "Langue", "Lingua")
        case .settingsLanguagePicker: return ("Sprache", "Langue", "Lingua")
        case .settingsLanguageFooter:
            return ("Gilt für die App und die Antworten des Coachs.",
                    "Valable pour l'application et les réponses du coach.",
                    "Vale per l'app e per le risposte del coach.")
        case .settingsHealthSection: return ("Gesundheitsdaten", "Données de santé", "Dati sanitari")
        case .healthAge: return ("Alter", "Âge", "Età")
        case .healthWeight: return ("Gewicht", "Poids", "Peso")
        case .healthHeight: return ("Grösse", "Taille", "Altezza")
        case .healthSleep: return ("Schlaf", "Sommeil", "Sonno")
        case .healthHRV: return ("HRV", "VFC", "HRV")
        case .healthRestingHR: return ("Ruhepuls", "FC au repos", "FC a riposo")
        case .healthEmpty:
            return ("Tippe auf «Aktualisieren», um die Werte aus Apple Health zu laden.",
                    "Touche « Actualiser » pour charger les valeurs d'Apple Santé.",
                    "Tocca «Aggiorna» per caricare i valori di Apple Salute.")
        case .healthRefresh: return ("Aktualisieren", "Actualiser", "Aggiorna")
        case .settingsAboutSection: return ("Über uns", "À propos", "Chi siamo")
        case .companyTagline:
            return ("Lokaler, persönlicher KI-Fitnesscoach für das iPhone.",
                    "Coach fitness IA personnel et local pour iPhone.",
                    "Coach fitness IA personale e locale per iPhone.")
        case .aboutText:
            return ("Wir entwickeln datenschutzfreundliche Coaching-Erlebnisse, die lokale KI, fundiertes Wissen und Apple-Health-Daten verbinden. Der Assistent unterstützt dich bei Training, Ernährung, Erholung und Stress.",
                    "Nous créons des expériences de coaching respectueuses de la vie privée, qui associent IA locale, connaissances fondées et données d'Apple Santé. L'assistant t'accompagne pour l'entraînement, l'alimentation, la récupération et le stress.",
                    "Creiamo esperienze di coaching rispettose della privacy, che uniscono IA locale, conoscenze fondate e dati di Apple Salute. L'assistente ti supporta in allenamento, alimentazione, recupero e stress.")
        case .medicalDisclaimer:
            return ("Der Coach ersetzt keine ärztliche Beratung.",
                    "Le coach ne remplace pas un avis médical.",
                    "Il coach non sostituisce una consulenza medica.")
        case .settingsModelSection: return ("Modell", "Modèle", "Modello")
        case .modelRuntime:
            return ("Läuft lokal auf deinem Gerät (llama.cpp).",
                    "Fonctionne localement sur ton appareil (llama.cpp).",
                    "Funziona in locale sul tuo dispositivo (llama.cpp).")
        case .modelPrivacy:
            return ("Gespräche und Gesundheitsdaten werden auf dem Gerät verarbeitet. Nur Produktsuchanfragen gehen an Migros, wenn du es erlaubst.",
                    "Les conversations et les données de santé sont traitées sur l'appareil. Seules les recherches de produits contactent Migros, si tu l'autorises.",
                    "Le conversazioni e i dati sanitari vengono elaborati sul dispositivo. Solo le ricerche di prodotti contattano Migros, se lo consenti.")
        case .technicalDetails: return ("Technische Details", "Détails techniques", "Dettagli tecnici")

        // MARK: Shopping
        case .tabShopping: return ("Einkauf", "Courses", "Spesa")
        case .shoppingTitle: return ("Einkaufsliste", "Liste de courses", "Lista della spesa")
        case .shoppingEmpty:
            return ("Noch keine Artikel. Erstelle einen Essensplan und öffne ihn mit «Zur Einkaufsliste».",
                    "Aucun article pour l'instant. Crée un plan repas et ouvre-le avec « À la liste de courses ».",
                    "Ancora nessun articolo. Crea un piano pasti e aprilo con «Alla lista della spesa».")
        case .shoppingToBuy: return ("Zu kaufen", "À acheter", "Da comprare")
        case .shoppingBought: return ("Gekauft", "Acheté", "Acquistato")
        case .shoppingAddItem: return ("Artikel hinzufügen", "Ajouter un article", "Aggiungi un articolo")
        case .shoppingFromPlan: return ("Zur Einkaufsliste", "À la liste de courses", "Alla lista della spesa")
        case .shoppingClearBought: return ("Gekaufte Artikel löschen", "Effacer les articles achetés", "Elimina gli acquistati")
        case .shoppingClearAll: return ("Liste leeren", "Vider la liste", "Svuota la lista")
        case .shoppingClearMessage:
            return ("Das lässt sich nicht rückgängig machen.",
                    "Cette action est irréversible.",
                    "Questa azione non può essere annullata.")
        case .shoppingFindProducts: return ("Produkte suchen", "Chercher des produits", "Cerca prodotti")
        case .shoppingChoose: return ("Auswählen", "Choisir", "Scegli")
        case .shoppingOpenInMigros: return ("In Migros öffnen", "Ouvrir dans Migros", "Apri in Migros")
        case .shoppingSearchOnMigros: return ("In Migros suchen", "Chercher sur Migros", "Cerca su Migros")
        case .shoppingRefreshPrices:
            return ("Preise aktualisieren", "Actualiser les prix", "Aggiorna i prezzi")
        case .shoppingPriceUpdating:
            return ("Preis wird geprüft …", "Vérification du prix …", "Verifica del prezzo …")
        case .shoppingPriceUnknown:
            return ("Preis nicht verfügbar", "Prix non disponible", "Prezzo non disponibile")
        case .shoppingInStoreOnly: return ("Nur im Laden", "Uniquement en magasin", "Solo in negozio")
        case .shoppingNoProducts:
            return ("Keine Produkte gefunden. Artikelnamen anpassen und erneut suchen.",
                    "Aucun produit trouvé. Modifie le nom de l'article et cherche à nouveau.",
                    "Nessun prodotto trovato. Modifica il nome dell'articolo e riprova.")
        case .shoppingRetry: return ("Erneut versuchen", "Réessayer", "Riprova")
        case .shoppingErrOffline:
            return ("Keine Verbindung zu migros.ch.",
                    "Pas de connexion à migros.ch.",
                    "Nessuna connessione a migros.ch.")
        case .shoppingErrBlocked:
            return ("Migros antwortet gerade nicht.",
                    "Migros ne répond pas pour le moment.",
                    "Migros non risponde al momento.")
        case .shoppingErrBadResponse:
            return ("Die Antwort von Migros konnte nicht gelesen werden.",
                    "La réponse de Migros n'a pas pu être lue.",
                    "La risposta di Migros non è leggibile.")
        case .shoppingExtractFailed:
            return ("Die Zutaten konnten nicht gelesen werden. Füge die Artikel manuell hinzu.",
                    "Les ingrédients n'ont pas pu être lus. Ajoute les articles manuellement.",
                    "Gli ingredienti non sono leggibili. Aggiungi gli articoli manualmente.")
        case .shoppingExtractReading:
            return ("Zutaten werden gelesen …",
                    "Lecture des ingrédients …",
                    "Lettura degli ingredienti …")
        case .shoppingConsentTitle:
            return ("Produkte bei Migros suchen?",
                    "Chercher des produits chez Migros ?",
                    "Cercare prodotti da Migros?")
        case .shoppingConsentMessage:
            return ("Für die Produktsuche wird der Artikelname an migros.ch gesendet. Es werden keine Gesundheitsdaten und keine Pläne gesendet.",
                    "Pour la recherche de produits, le nom de l'article est envoyé à migros.ch. Aucune donnée de santé et aucun plan ne sont envoyés.",
                    "Per la ricerca di prodotti, il nome dell'articolo viene inviato a migros.ch. Nessun dato sanitario e nessun piano vengono inviati.")
        case .shoppingConsentAllow: return ("Erlauben", "Autoriser", "Consenti")
        case .settingsShoppingSection: return ("Einkauf", "Courses", "Spesa")
        case .settingsShoppingSwitch:
            return ("Produktsuche mit Migros",
                    "Recherche de produits avec Migros",
                    "Ricerca prodotti con Migros")
        case .settingsShoppingAuto:
            return ("Produkte automatisch suchen",
                    "Chercher les produits automatiquement",
                    "Cerca i prodotti automaticamente")
        }
    }
}
