import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var l10n: LocalizationManager
    @State private var selectedTab: AppTab = .pulse

    enum AppTab: Hashable {
        case pulse
        case sleep
        case coaching
        case settings
    }

    var body: some View {
        Group {
            if !l10n.hasSelectedLanguage {
                LanguagePickerView()
                    .transition(.opacity)
            } else {
                TabView(selection: $selectedTab) {
                    LivePulseView()
                        .tabItem {
                            Label(l10n.t("Pulse", pl: "Puls"), systemImage: "heart.fill")
                        }
                        .tag(AppTab.pulse)

                    SleepTrackerView()
                        .tabItem {
                            Label(l10n.t("Sleep", pl: "Sen"), systemImage: "bed.double.fill")
                        }
                        .tag(AppTab.sleep)

                    SleepCoachingView()
                        .tabItem {
                            Label(l10n.t("Coaching", pl: "Trening"), systemImage: "moon.stars.fill")
                        }
                        .tag(AppTab.coaching)

                    SettingsView()
                        .tabItem {
                            Label(l10n.t("Settings", pl: "Ustawienia"), systemImage: "gearshape.fill")
                        }
                        .tag(AppTab.settings)
                }
                .tint(.red)
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    let ble = BLEManager()
    let store = DataStore()
    return ContentView()
        .environmentObject(ble)
        .environmentObject(store)
        .environmentObject(SleepSessionRecorder(bleManager: ble, dataStore: store))
        .environmentObject(HealthKitManager())
        .environmentObject(LocalizationManager.shared)
}
