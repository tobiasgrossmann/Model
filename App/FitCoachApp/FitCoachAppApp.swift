import SwiftUI

@main
struct FitCoachAppApp: App {
    @StateObject private var planStore: PlanStore
    @StateObject private var viewModel: ChatViewModel
    @StateObject private var modelDownloader = ModelDownloader()
    @StateObject private var languageSettings = LanguageSettings()

    init() {
        let store = PlanStore()
        _planStore = StateObject(wrappedValue: store)
        _viewModel = StateObject(wrappedValue: ChatViewModel(planStore: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(viewModel)
                .environmentObject(planStore)
                .environmentObject(modelDownloader)
                .environmentObject(languageSettings)
                .environment(\.locale, languageSettings.language.locale)
                .task {
                    // Download the on-device model on first launch (or whenever
                    // it is missing). No-op when the model already exists.
                    modelDownloader.startIfNeeded()
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var lang: LanguageSettings

    var body: some View {
        TabView {
            ChatView()
                .tabItem {
                    Label(lang.t(.tabChat), systemImage: "message")
                }

            PlansView()
                .tabItem {
                    Label(lang.t(.tabPlans), systemImage: "list.bullet.rectangle")
                }

            SettingsView()
                .tabItem {
                    Label(lang.t(.tabSettings), systemImage: "gearshape")
                }
        }
    }
}
