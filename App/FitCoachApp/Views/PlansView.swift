import SwiftUI

struct PlansView: View {
    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var lang: LanguageSettings

    @State private var pendingDelete: PendingDelete?

    private enum PendingDelete: Identifiable {
        case training(String)
        case food(String)

        var id: String {
            switch self {
            case .training(let id), .food(let id): return id
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section(lang.t(.plansTrainingHeader)) {
                    if planStore.trainingPlans.isEmpty {
                        EmptyPlanState(text: lang.t(.plansEmptyTraining))
                    }
                    ForEach(planStore.trainingPlans) { plan in
                        NavigationLink {
                            TrainingPlanDetailView(plan: plan)
                        } label: {
                            PlanRow(
                                title: PlanSummary.title(for: plan, language: lang.language),
                                summary: PlanSummary.summary(for: plan, language: lang.language),
                                systemImage: "figure.run",
                                tint: .orange
                            )
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            deleteButton { pendingDelete = .training(plan.id) }
                        }
                        .contextMenu {
                            deleteButton { pendingDelete = .training(plan.id) }
                        }
                    }
                }

                Section(lang.t(.plansFoodHeader)) {
                    if planStore.foodPlans.isEmpty {
                        EmptyPlanState(text: lang.t(.plansEmptyFood))
                    }
                    ForEach(planStore.foodPlans) { plan in
                        NavigationLink {
                            FoodPlanDetailView(plan: plan)
                        } label: {
                            PlanRow(
                                title: PlanSummary.title(for: plan, language: lang.language),
                                summary: PlanSummary.summary(for: plan, language: lang.language),
                                systemImage: "fork.knife",
                                tint: .green
                            )
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            deleteButton { pendingDelete = .food(plan.id) }
                        }
                        .contextMenu {
                            deleteButton { pendingDelete = .food(plan.id) }
                        }
                    }
                }
            }
            .navigationTitle(lang.t(.plansTitle))
            .confirmationDialog(
                lang.t(.deletePlanTitle),
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { pending in
                Button(lang.t(.delete), role: .destructive) {
                    switch pending {
                    case .training(let id): planStore.deleteTrainingPlan(id: id)
                    case .food(let id): planStore.deleteFoodPlan(id: id)
                    }
                }
                Button(lang.t(.cancel), role: .cancel) {}
            } message: { _ in
                Text(lang.t(.deletePlanMessage))
            }
        }
    }

    private func deleteButton(action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Label(lang.t(.delete), systemImage: "trash")
        }
    }
}

private struct PlanRow: View {
    let title: String
    let summary: String
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct EmptyPlanState: View {
    let text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TrainingPlanDetailView: View {
    let plan: TrainingPlan

    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var lang: LanguageSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(plan.days) { day in
            Section(day.day) {
                detailRow(lang.t(.labelTitle), day.title)
                detailRow(lang.t(.labelDuration), day.duration_minutes > 0 ? lang.t(.minutesShort, day.duration_minutes) : "")
                detailRow(lang.t(.labelFrequency), day.frequency)
                detailRow(lang.t(.labelTraining), day.training)
                detailRow(lang.t(.labelFocus), day.focus)
                detailRow(lang.t(.labelNotes), day.notes)
            }
        }
        .navigationTitle(PlanSummary.title(for: plan, language: lang.language))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DeleteButton {
                    planStore.deleteTrainingPlan(id: plan.id)
                    dismiss()
                }
            }
        }
    }
}

private struct FoodPlanDetailView: View {
    let plan: FoodPlan

    @EnvironmentObject private var planStore: PlanStore
    @EnvironmentObject private var lang: LanguageSettings
    @EnvironmentObject private var chat: ChatViewModel
    @EnvironmentObject private var shopping: ShoppingViewModel
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(plan.days) { day in
            Section(day.day) {
                detailRow(lang.t(.labelBreakfast), day.breakfast)
                detailRow(lang.t(.labelLunch), day.lunch)
                detailRow(lang.t(.labelDinner), day.dinner)
            }
        }
        .navigationTitle(PlanSummary.title(for: plan, language: lang.language))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DeleteButton {
                    planStore.deleteFoodPlan(id: plan.id)
                    dismiss()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    shopping.extractIngredients(from: plan)
                    router.tab = .shopping
                } label: {
                    Label(lang.t(.shoppingFromPlan), systemImage: "cart.badge.plus")
                }
                // One model at a time: no extraction while the chat is answering.
                .disabled(chat.isLoading)
            }
        }
    }
}

/// Trash button for the detail screens. Shows the same confirmation as the list.
private struct DeleteButton: View {
    @EnvironmentObject private var lang: LanguageSettings
    @State private var confirm = false
    let onDelete: () -> Void

    var body: some View {
        Button(role: .destructive) {
            confirm = true
        } label: {
            Label(lang.t(.delete), systemImage: "trash")
        }
        .confirmationDialog(
            lang.t(.deletePlanTitle),
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button(lang.t(.delete), role: .destructive, action: onDelete)
            Button(lang.t(.cancel), role: .cancel) {}
        } message: {
            Text(lang.t(.deletePlanMessage))
        }
    }
}

/// Hides empty values and the "-" placeholder the app uses for missing fields.
@ViewBuilder
private func detailRow(_ label: String, _ value: String) -> some View {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty, trimmed != "-" {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(trimmed)
        }
    }
}
