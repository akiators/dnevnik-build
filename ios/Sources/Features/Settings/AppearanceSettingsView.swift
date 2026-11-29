import SwiftUI

/// Настройки → Внешний вид. Полностью рабочий экран: выбор темы, режима цвета,
/// акцента, интенсивности размытия и скорости анимаций. Сохраняется между запусками.
struct AppearanceSettingsView: View {
    @EnvironmentObject private var appearance: AppearanceSettings

    var body: some View {
        Form {
            Section("Стиль интерфейса") {
                ForEach(ThemeStyle.allCases) { style in
                    Button {
                        withAnimation(appearance.animationPreset.curve) {
                            appearance.themeStyle = style
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(style.title)
                                    .foregroundColor(.primary)
                                Text(style.subtitle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            if appearance.themeStyle == style {
                                Image(systemName: "checkmark")
                                    .foregroundColor(appearance.accent.color)
                            }
                        }
                    }
                    .listRowBackground(styleRowBackground(style))
                }
            }

            Section("Тема цвета") {
                Picker("Тема", selection: $appearance.colorSchemeMode) {
                    ForEach(ColorSchemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }

            Section("Акцентный цвет") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                    ForEach(AccentColorOption.allCases) { option in
                        accentSwatch(option)
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.clear)
            }

            if appearance.themeStyle == .liquidGlass {
                Section("Liquid Glass") {
                    Picker("Интенсивность размытия", selection: $appearance.blurIntensity) {
                        ForEach(BlurIntensity.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                }
            }

            Section("Анимации") {
                Picker("Плавность", selection: $appearance.animationPreset) {
                    ForEach(AnimationPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
            }

            Section {
                Text("Выбор сохраняется автоматически и применяется ко всем экранам приложения.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Внешний вид")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Живой предпросмотр: фон строки в выбранном стиле.
    @ViewBuilder
    private func styleRowBackground(_ style: ThemeStyle) -> some View {
        if appearance.themeStyle == style {
            appearance.accent.color.opacity(0.12)
        } else {
            Color(uiColor: .secondarySystemGroupedBackground)
        }
    }

    private func accentSwatch(_ option: AccentColorOption) -> some View {
        Button {
            withAnimation(appearance.animationPreset.curve) {
                appearance.accent = option
            }
        } label: {
            ZStack {
                Circle()
                    .fill(option.color)
                    .frame(width: 36, height: 36)
                if appearance.accent == option {
                    Circle()
                        .strokeBorder(Color.primary, lineWidth: 1.5)
                        .frame(width: 42, height: 42)
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
