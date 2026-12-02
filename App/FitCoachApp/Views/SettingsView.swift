import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var lang: LanguageSettings
    @EnvironmentObject private var shoppingSettings: ShoppingSettings
    @State private var snapshot: UserHealthData?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(lang.t(.settingsLanguagePicker), selection: $lang.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.nativeName).tag(language)
                        }
                    }
                } header: {
                    Text(lang.t(.settingsLanguageSection))
                } footer: {
                    Text(lang.t(.settingsLanguageFooter))
                }

                Section(lang.t(.settingsHealthSection)) {
                    if let snapshot {
                        LabeledContent(lang.t(.healthAge), value: "\(snapshot.age)")
                        LabeledContent(lang.t(.healthWeight), value: String(format: "%.1f kg", snapshot.weight_kg))
                        LabeledContent(lang.t(.healthHeight), value: String(format: "%.0f cm", snapshot.height_cm))
                        LabeledContent(lang.t(.healthSleep), value: String(format: "%.1f h", snapshot.sleep_duration_hours))
                        LabeledContent(lang.t(.healthHRV), value: "\(snapshot.hrv_ms) ms")
                        LabeledContent(lang.t(.healthRestingHR), value: "\(snapshot.resting_heart_rate_bpm) bpm")
                    } else {
                        Text(lang.t(.healthEmpty))
                            .foregroundStyle(.secondary)
                    }

                    Button(lang.t(.healthRefresh)) {
                        Task {
                            snapshot = await HealthDataService.shared.get_user_health_data()
                        }
                    }
                }

                Section {
                    Toggle(lang.t(.settingsShoppingSwitch), isOn: $shoppingSettings.searchConsent)
                    Toggle(lang.t(.settingsShoppingAuto), isOn: $shoppingSettings.autoSearch)
                        .disabled(!shoppingSettings.searchConsent)
                } header: {
                    Text(lang.t(.settingsShoppingSection))
                } footer: {
                    Text(lang.t(.shoppingConsentMessage))
                }

                Section(lang.t(.settingsModelSection)) {
                    Text(lang.t(.modelRuntime))
                    Text(lang.t(.modelPrivacy))
                        .foregroundStyle(.secondary)
                    DisclosureGroup(lang.t(.technicalDetails)) {
                        Text("Context: 4096 tokens")
                        Text("Tools: get_user_health_data(), save_food_plan(), save_training_plan()")
                    }
                    .font(.footnote)
                }

                Section(lang.t(.settingsAboutSection)) {
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.heart.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("HEICO Fitness AI")
                                .font(.headline)
                            Text(lang.t(.companyTagline))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(lang.t(.aboutText))
                    Text(lang.t(.medicalDisclaimer))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(lang.t(.settingsTitle))
        }
    }
}
