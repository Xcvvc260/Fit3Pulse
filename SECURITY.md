# Security & Privacy Policy

## Data Storage & Privacy

**Fit3Pulse** is a strictly local-first iOS application:
- All recorded heart rate samples, sleep sessions, notes, goals, and imported summaries are stored solely on-device in `Documents/fit3pulse_data.json`.
- Fit3Pulse contains **no** analytics, **no** tracking SDKs, **no** network clients, and **no** remote servers.
- Optional Apple Health (`HealthKit`) writes occur only when manually triggered by the user.
- JSON backup exports (`Fit3Pulse_Backup_YYYY-MM-DD.json`) are created locally in your temporary directory solely for user-initiated sharing via iOS `ShareLink` to Files or iCloud Drive.

## Supported Versions

Security and compatibility fixes are applied to the latest commit on the `main` branch.

## Reporting a Vulnerability

If you discover a security or privacy issue (for example, unintended data exposure, backup parsing vulnerability, or unsafe entitlement handling), please **do not** open a public issue with sensitive details. Instead:
- Open a private **GitHub Security Advisory** via the repository's **Security → Advisories → New draft security advisory** tab, or
- Contact the repository maintainer directly at **krzysztofstrzelewicz07@gmail.com**.

Please include reproduction steps and the affected file(s) so the issue can be reviewed promptly.
