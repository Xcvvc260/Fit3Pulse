import SwiftUI

/// First-launch (and settings-accessible) language picker with Polish and English flag cards.
struct LanguagePickerView: View {
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    var isModalFromSettings: Bool = false

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.red.opacity(0.14))
                            .frame(width: 72, height: 72)

                        Image(systemName: "heart.text.square.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(.red)
                    }

                    Text("Fit3Pulse")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .tracking(-0.5)

                    VStack(spacing: 6) {
                        Text("Choose Language • Wybierz język")
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Text("Select your preferred interface language.\nWybierz preferowany język aplikacji.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }

                VStack(spacing: 14) {
                    ForEach(AppLanguage.allCases) { option in
                        let isSelected = l10n.hasSelectedLanguage && l10n.language == option
                        Button {
                            withAnimation(
                                reduceMotion
                                    ? .easeInOut(duration: 0.15)
                                    : .spring(response: 0.4, dampingFraction: 0.85)
                            ) {
                                l10n.selectLanguage(option)
                            }
                            if isModalFromSettings {
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 16) {
                                Text(option.flag)
                                    .font(.system(size: 36))
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(option.nativeName)
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(.primary)

                                    Text(option.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(systemName: isSelected ? "checkmark.circle.fill" : "chevron.right")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(isSelected ? Color.red : Color.secondary.opacity(0.6))
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .background(
                                Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? Color.red.opacity(0.6) : Color.white.opacity(0.08),
                                        lineWidth: isSelected ? 1.5 : 1
                                    )
                            )
                        }
                        .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
                        .accessibilityLabel(option.nativeName)
                        .accessibilityHint(option.subtitle)
                    }
                }

                Spacer()

                Text("You can switch between Polski and English anytime in Settings.\nJęzyk możesz zmienić w każdej chwili w Ustawieniach.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 24)
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: l10n.language)
    }
}

#Preview {
    LanguagePickerView()
        .environmentObject(LocalizationManager.shared)
}
