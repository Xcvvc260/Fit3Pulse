import SwiftUI

@main
struct Fit3PulseApp: App {
    @StateObject private var bleManager: BLEManager
    @StateObject private var dataStore: DataStore
    @StateObject private var recorder: SleepSessionRecorder
    @StateObject private var healthKitManager: HealthKitManager
    @StateObject private var l10n = LocalizationManager.shared

    init() {
        let ble = BLEManager()
        let store = DataStore()
        _bleManager = StateObject(wrappedValue: ble)
        _dataStore = StateObject(wrappedValue: store)
        _recorder = StateObject(wrappedValue: SleepSessionRecorder(bleManager: ble, dataStore: store))
        _healthKitManager = StateObject(wrappedValue: HealthKitManager())
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bleManager)
                .environmentObject(dataStore)
                .environmentObject(recorder)
                .environmentObject(healthKitManager)
                .environmentObject(l10n)
                .environment(\.locale, l10n.language.locale)
                .preferredColorScheme(.dark)
        }
    }
}
