import Foundation

/// Display text for saved plans: a title and a short summary line.
/// Pure functions so they can be unit-tested without UI.
enum PlanSummary {
    static func title(for plan: TrainingPlan, language: AppLanguage) -> String {
        title(kind: .planTrainingName, createdAt: plan.createdAt, language: language)
    }

    static func title(for plan: FoodPlan, language: AppLanguage) -> String {
        title(kind: .planFoodName, createdAt: plan.createdAt, language: language)
    }

    /// `<n> sessions · Ø <m> min · Focus: <a>, <b>, <c>`
    static func summary(for plan: TrainingPlan, language: AppLanguage) -> String {
        var parts = [
            L10n.plural(one: .summarySessionsOne, other: .summarySessionsOther, count: plan.days.count, language: language)
        ]

        let minutes = plan.days.map(\.duration_minutes).filter { $0 > 0 }
        if !minutes.isEmpty {
            let average = Int((Double(minutes.reduce(0, +)) / Double(minutes.count)).rounded())
            parts.append(L10n.format(.summaryAvgMinutes, [average], language: language))
        }

        var topics = distinct(plan.days.map(\.focus), limit: 3)
        if topics.isEmpty { topics = distinct(plan.days.map(\.title), limit: 3) }
        if !topics.isEmpty {
            parts.append(L10n.format(.summaryFocus, [topics.joined(separator: ", ")], language: language))
        }
        return parts.joined(separator: " · ")
    }

    /// `<n> days · e.g. <breakfast>, <lunch>` (first day with usable meals).
    static func summary(for plan: FoodPlan, language: AppLanguage) -> String {
        var parts = [
            L10n.plural(one: .summaryDaysOne, other: .summaryDaysOther, count: plan.days.count, language: language)
        ]
        if let first = plan.days.first {
            let meals = distinct([first.breakfast, first.lunch], limit: 2)
            if !meals.isEmpty {
                parts.append(L10n.format(.summaryMeals, [meals.joined(separator: ", ")], language: language))
            }
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Helpers

    private static func title(kind: L10n.Key, createdAt: Date?, language: AppLanguage) -> String {
        let name = L10n.text(kind, language)
        guard let createdAt else { return name }
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return "\(name) · \(formatter.string(from: createdAt))"
    }

    /// Trimmed, non-empty, non-placeholder values without case-insensitive duplicates.
    private static func distinct(_ values: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "-", seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
            if result.count == limit { break }
        }
        return result
    }
}
