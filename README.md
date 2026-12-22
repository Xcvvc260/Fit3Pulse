# Fit3Pulse

A native iOS (SwiftUI + CoreBluetooth) companion app that connects directly to the **Samsung Galaxy Fit3 (SM-R390)** over standard Bluetooth Low Energy (GATT `180D` / `2A37`), streams live heart rate, tracks overnight sessions in an OLED-friendly night mode, and generates honest heart-rate-based sleep analytics—with zero external dependencies, zero cloud backend, and full JSON backup/restore for 7-day free Apple ID sideloading.

> [!IMPORTANT]
> **Scientific & Technical Disclaimer:** Fit3Pulse is an independent open-source project and is **not** affiliated with Samsung or Apple. Sleep stages (`Awake`, `Light`, `Deep`, `REM`), nadir detection, and the 0–100 Sleep Score are **heuristic estimates derived solely from BLE `2A37` heart rate (BPM) and skin-contact flags**—they are **not** official Samsung Health sleep staging, EEG/PSG, or HRV/RR-interval telemetry. Fit3Pulse is **not a medical device**.

---

## Key Features

- **Live Pulse (`Pulse` tab):**
  - Scans for peripherals advertising GATT Heart Rate Service (`180D`) matching `Fit3` or `Galaxy`.
  - Subscribes to standard `2A37` Heart Rate Measurement notifications, parsing both 8-bit and 16-bit BPM payloads and `0x06` / `0x04` skin-contact status bits.
  - Real-time `Swift Charts` rolling waveform and collapsible 40-entry timestamped BLE event log.
- **Overnight Sleep Tracker & AMOLED Night Mode (`Sleep` tab):**
  - Records `HeartRateSample` readings every 10 seconds to keep local JSON compact.
  - **Night Mode (AMOLED):** Pure `#000000` full-screen mode hiding the tab bar and status bar, dimmed rounded typography, burn-in pixel shift (`-12...12 pt` every 60s), `UIApplication.shared.isIdleTimerDisabled` support, and hold/double-tap exit.
  - Morning check-in (1–5 quality & energy ratings, factor tags, notes) and 7 / 30 / 90-day interactive `Swift Charts` history (duration vs. goal + raw `2A37` RHR regression trend).
  - External JSON/CSV summary importer (`Source: Import`), isolated from raw `2A37` RHR statistics.
- **Heuristic Sleep Analytics Engine (`SleepAnalyticsEngine`):**
  - Uses a 5-minute sliding window around 1-minute epochs against the night's 5th-percentile RHR (`BPM` mean + `SD`), followed by 1-minute artifact removal and 5-minute modal/median smoothing.
  - Interactive `SleepReportView` with an animated 0–100 score ring, 5-component breakdown (`Duration`, `Continuity SE%`, `Cardiac Recovery`, `Stability`, `Regularity`), interactive `RectangleMark` hypnogram + BPM/Nadir curve (`chartXSelection`), and hour-by-hour breakdown.
- **Sleep Coaching (`Coaching` tab):**
  - Configurable target bedtime, sleep duration, and caffeine cutoff window.
  - Adaptive recommended bedtime window (last 7–14 nights), daily evening checklist, morning routine, and data-driven insights (caffeine impact, bedtime offset, 7-day RHR trend).
- **Backup, Sideload Tracker & Optional HealthKit (`Settings` tab):**
  - Automatic atomic persistence to `Documents/fit3pulse_data.json`.
  - Export (`ShareLink`) and import (`.fileImporter` with UUID deduplication or overwrite) of `Fit3Pulse_Backup_YYYY-MM-DD.json` so 7-day free Apple ID re-signs never lose history.
  - 7-day Sideloadly refresh countdown tracker.
  - Optional manual Apple Health (`HealthKit`) export with an embedded-profile entitlement diagnostic toggle.

---

## Architecture Overview

Pure Apple frameworks only (**SwiftUI**, **CoreBluetooth**, **Charts**, **HealthKit**, **Combine**, **UniformTypeIdentifiers**), targeting **iOS 17.0+** with zero third-party packages:

```text
Fit3Pulse/
├── Fit3PulseApp.swift                # App entry point & shared state injection
├── ContentView.swift                 # 4-tab root TabView (dark mode)
├── BLEManager.swift                  # CBCentralManager & CBPeripheral (180D / 2A37)
├── Info.plist                        # Polish-free EN usage descriptions & portrait lock
├── Fit3Pulse.entitlements            # Optional HealthKit capability (for paid Xcode signing)
├── Models/
│   └── SleepModels.swift             # Codable HeartRateSample, SleepSession, SleepGoal, SleepBackup
├── Services/
│   ├── DataStore.swift               # Documents/fit3pulse_data.json persistence, backup & stats
│   ├── SleepSessionRecorder.swift    # 5-min live buffer + 10s throttled sleep sample recorder
│   ├── SleepAnalyticsEngine.swift    # 5-min sliding-window heuristic staging & 0–100 score
│   ├── SleepStagingEstimator.swift   # Adaptive bedtime window recommendation
│   └── HealthKitManager.swift        # Optional manual Apple Health sync & diagnostics
└── Views/
    ├── LivePulseView.swift           # Live BPM readout, Swift Charts curve, BLE logs
    ├── SleepTrackerView.swift        # Overnight recording, 7/30/90d charts, AMOLED night mode
    ├── SleepReportView.swift         # Animated score ring, hypnogram, hourly breakdown
    ├── SleepCoachingView.swift       # Sleep goal, checklist, data-driven insights
    ├── ExternalSleepImportView.swift # JSON/CSV external sleep summary importer
    ├── SettingsView.swift            # Backup/restore, HealthKit diagnostics, 7-day tracker
    └── SharedComponents.swift        # TactilePressButtonStyle, formatters, card modifier
```

---

## Samsung Galaxy Fit3 (SM-R390) GATT Map & Protocol Notes

Based on empirical `nRF Connect` inspection and community findings (including [`Astroisback/Fit3Free`](https://github.com/Astroisback/Fit3Free)):

| Service / Characteristic | UUID | Access / Bonding | Notes |
| --- | --- | --- | --- |
| **Heart Rate Service** | `0x180D` | Standard / Unencrypted | Advertised when heart rate broadcasting / workout HR sharing is active on the band |
| **Heart Rate Measurement** | `0x2A37` | Notify | Exposes 8-bit / 16-bit BPM (`flags & 0x01`) and skin-contact status (`flags & 0x06`: `0x06` = detected, `0x04` = no contact). **Does not expose RR intervals (`0x10`) or energy expended.** |
| Generic Access / Attribute / Device Info / Battery | `0x1800`, `0x1801`, `0x180A`, `0x180F` | Standard | Standard BLE profile services |
| Samsung Proprietary / Encrypted Services | `EEDD5E73-...`, `1B7E8251-...` | Bonded / Encrypted / Proprietary | Used by official Galaxy Wearable / Samsung Health sync for accelerometer, sleep staging, SpO2, and firmware sync. Not accessible without Samsung's proprietary auth/encryption. |

Because `2A37` on SM-R390 provides only BPM and skin-contact bits—without RR intervals or raw accelerometer vectors—Fit3Pulse intentionally frames all sleep stages and scores as **heuristic HR estimates** rather than clinical or Samsung-native sleep staging.

---

## Build & Sideload Guide (Windows 11 + iPhone)

No Mac is required. GitHub Actions builds an unsigned `.ipa` automatically on `macos-latest`:

1. **Build the `.ipa` via GitHub Actions:**
   - Push to `main` or manually trigger **Actions → Build Fit3Pulse IPA → Run workflow**.
   - Download the `Fit3Pulse-IPA` artifact and extract `Fit3Pulse.ipa`.
2. **Install on iPhone with Sideloadly (Windows 11):**
   - Connect your iPhone via USB (ensure iTunes/Apple Devices drivers are installed and trust the computer on your iPhone).
   - Open **Sideloadly**, drop in `Fit3Pulse.ipa`, enter your Apple ID, and click **Start**.
   - On iPhone, trust the developer profile under **Settings → General → VPN & Device Management**.
3. **Band setup:**
   - On your **Galaxy Fit3**, enable Heart Rate Broadcast / HR sharing (or start an active HR-broadcasting mode) so the band advertises `180D`.
   - Open **Fit3Pulse → Pulse → Scan for Band**.

### 7-Day Free Apple ID Limit & Optional HealthKit Caveat

- **7-Day Refresh:** Apps signed with a free Apple ID via **Sideloadly**, **AltStore**, or **SideStore** expire after **7 days**. Before re-signing or reinstalling, open **Settings → Export Backup (.json)** and save `Fit3Pulse_Backup_YYYY-MM-DD.json` to **Files** or **iCloud Drive**. You can restore/merge it anytime via **Import & Merge Backup (.json)**.
- **Optional HealthKit:** Free Apple ID provisioning profiles do **not** permit `com.apple.developer.healthkit`. Therefore, the GitHub Actions CI build passes `CODE_SIGN_ENTITLEMENTS=""` so Sideloadly never rejects installation on a free Apple ID. If you build locally in Xcode with a **paid Apple Developer Program** account, `project.yml` already points to `Fit3Pulse/Fit3Pulse.entitlements` so HealthKit works seamlessly. Use **Settings → Entitlement Diagnostics** to verify your active profile's status.

---

## Privacy & Limitations

- **100% Local-First:** All heart rate samples, sleep sessions, notes, and goals are stored strictly in your app's `Documents/fit3pulse_data.json`. There are no analytics SDKs, no network requests, and no cloud servers.
- **iOS Background BLE Reality:** Keeping overnight `2A37` notifications uninterrupted is most reliable with **Keep screen awake during sleep session** enabled in **Night Mode (AMOLED)** while connected to a charger.

## Maintainer & Contact

Maintained by **Xcvvc260** — inquiries & feedback: **krzysztofstrzelewicz07@gmail.com**.

## License

Licensed under the [MIT License](LICENSE).
