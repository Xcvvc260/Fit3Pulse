# Contributing to Fit3Pulse

Thank you for your interest in contributing to **Fit3Pulse**!

## Guidelines

1. **Zero External Dependencies:** Fit3Pulse strictly uses native Apple frameworks (`SwiftUI`, `CoreBluetooth`, `Charts`, `HealthKit`, `Combine`, `UniformTypeIdentifiers`) targeting **iOS 17.0+**. Do not introduce Swift Package Manager, CocoaPods, or Carthage dependencies.
2. **Preserve Sideload Compatibility:** Keep `project.yml` and `.github/workflows/build.yml` compatible with unsigned `xcodebuild` (`CODE_SIGNING_ALLOWED=NO`) on `macos-latest` so contributors on Windows/Linux can continue building `.ipa` artifacts via GitHub Actions.
3. **Be Honest About Telemetry:** Any new analytics or sleep heuristics must clearly distinguish between raw BLE `2A37` observations (BPM + skin-contact flags), externally imported summaries (`Source: Import`), and heuristic estimates. Never label heart-rate estimates as official Samsung Health sleep stages or medical measurements.
4. **Keep Backups Backward-Compatible:** Changes to `SleepModels.swift` or `DataStore.swift` must decode existing `SleepBackup` (`version: 1`) JSON files without data loss.

## Real-Hardware BLE Testing Notes

Because CoreBluetooth peripheral behavior varies across Galaxy Fit3 firmware updates and iOS versions, please test BLE changes on physical hardware when possible and note:
- Galaxy Fit3 (SM-R390) firmware version
- iOS version & iPhone model
- Whether HR Broadcast / workout mode was active on the band
- Relevant entries from the in-app **BLE Event Log**

## Pull Requests

- Use clear, focused commits (Conventional Commits style preferred, e.g., `feat:`, `fix:`, `docs:`).
- Verify that the **Build Fit3Pulse IPA** GitHub Actions workflow passes on your branch.

## Maintainer Contact

For questions or coordination before opening a large PR, you can reach the maintainer at **krzysztofstrzelewicz07@gmail.com**.
