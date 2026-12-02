import SwiftUI

@main
struct FitCoachAppApp: App {
    @StateObject private var planStore: PlanStore
    @StateObject private var viewModel: ChatViewModel
    @StateObject private var shoppingStore: ShoppingStore
    @StateObject private var shoppingSettings: ShoppingSettings
    @StateObject private var shoppingViewModel: ShoppingViewModel
    @StateObject private var router = AppRouter()
    @StateObject private var modelDownloader = ModelDownloader()
    @StateObject private var languageSettings = LanguageSettings()

    init() {
        let store = PlanStore()
        let chat = ChatViewModel(planStore: store)
        let basket = ShoppingStore()
        let settings = ShoppingSettings()
        _planStore = StateObject(wrappedValue: store)
        _viewModel = StateObject(wrappedValue: chat)
        _shoppingStore = StateObject(wrappedValue: basket)
        _shoppingSettings = StateObject(wrappedValue: settings)
        _shoppingViewModel = StateObject(
            wrappedValue: ShoppingViewModel(
                store: basket,
                settings: settings,
                searcher: MigrosService(),
                // The chat owns the only model instance; extraction reuses it.
                engineProvider: { chat.engine },
                isChatBusy: { chat.isLoading }
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(viewModel)
                .environmentObject(planStore)
                .environmentObject(shoppingStore)
                .environmentObject(shoppingSettings)
                .environmentObject(shoppingViewModel)
                .environmentObject(router)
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

/// Tabs the app can show; used for a tab switch from code (e.g. after an extraction).
enum AppTab: Hashable {
    case chat, plans, shopping, settings
}

@MainActor
final class AppRouter: ObservableObject {
    @Published var tab: AppTab = .chat
}

struct RootView: View {
    @EnvironmentObject private var lang: LanguageSettings
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            ChatView()
                .tabItem {
                    Label(lang.t(.tabChat), systemImage: "message")
                }
                .tag(AppTab.chat)

            PlansView()
                .tabItem {
                    Label(lang.t(.tabPlans), systemImage: "list.bullet.rectangle")
                }
                .tag(AppTab.plans)

            ShoppingView()
                .tabItem {
                    Label(lang.t(.tabShopping), systemImage: "cart")
                }
                .tag(AppTab.shopping)

            SettingsView()
                .tabItem {
                    Label(lang.t(.tabSettings), systemImage: "gearshape")
                }
                .tag(AppTab.settings)
        }
    }
}
