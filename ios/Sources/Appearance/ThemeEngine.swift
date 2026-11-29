import SwiftUI
import UIKit

/// Применяет визуальный стиль выбранной темы к карточкам, панелям и хромированным элементам.
/// Один и тот же модификатор работает на всех экранах — темы применяются глобально, а не точечно.
struct ThemedCardModifier: ViewModifier {
    @EnvironmentObject var appearance: AppearanceSettings

    func body(content: Content) -> some View {
        switch appearance.themeStyle {
        case .standard:
            content
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .material3:
            content
                .background(accentTintedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
        case .liquidGlass:
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                // Настоящий Liquid Glass iOS 26: контент сам становится стеклом.
                // Ветвь компилируется только SDK iOS 26+ (Xcode 26).
                content
                    .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
            } else {
                fallbackGlass(appearance)
            }
            #else
            fallbackGlass(appearance)
            #endif
        }
    }

    /// Fallback iOS 16–25: системный материал выбранной интенсивности.
    private func fallbackGlass(_ appearance: AppearanceSettings) -> some View {
        content
            .background(SystemMaterialBackdrop(style: appearance.blurIntensity.systemBlurStyle))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
            )
    }
    }

    /// Material 3: тональная поверхность, окрашенная акцентом (tonal surface из M3-спеков).
    private var accentTintedSurface: some View {
        Color(uiColor: .secondarySystemGroupedBackground)
            .overlay(appearance.accent.color.opacity(0.06))
    }
}

/// Полупрозрачный системный материал нужной плотности (fallback Liquid Glass).
struct SystemMaterialBackdrop: View {
    let style: UIBlurEffect.Style

    var body: some View {
        VisualEffectBlur(effect: UIBlurEffect(style: style))
            .overlay(Color.primary.opacity(0.02))
    }
}

/// UIVisualEffectView-обёртка для настоящих системных материалов.
struct VisualEffectBlur: UIViewRepresentable {
    let effect: UIBlurEffect

    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: effect)
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        view.effect = effect
    }
}

/// Стеклянный фон iOS 26 Liquid Glass.
struct AnyGlassBackdrop: View {
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassBackdrop()
        } else {
            // Компилятор ветки недостижим (iOS 26 check), но SwiftUI требует Body-тип.
            Color.clear
        }
    }
}

@available(iOS 26.0, *)
private struct GlassBackdrop: View {
    var body: some View {
        glassEffect()
            .overlay(Color.primary.opacity(0.02))
    }
}

// MARK: - Хром (панели навигации, таббар)

/// Возвращает стиль хрома для темы: применяется к TabBar/NavigationBar фонам.
extension View {
    func themedChrome(_ appearance: AppearanceSettings) -> some View {
        self
            .toolbarBackground(toolbarVisibility, for: .navigationBar)
            .toolbarBackground(toolbarVisibility, for: .tabBar)
            .toolbarBackground(toolbarMaterial(for: appearance), for: .navigationBar)
            .toolbarBackground(toolbarMaterial(for: appearance), for: .tabBar)
    }

    private var toolbarVisibility: Visibility {
        .visible
    }

    private func toolbarMaterial(for appearance: AppearanceSettings) -> Material? {
        switch appearance.themeStyle {
        case .standard:
            return nil // системные панели как в оригинале
        case .material3:
            return .regular
        case .liquidGlass:
            return .ultraThinMaterial
        }
    }
}

// MARK: - Применение темы

extension View {
    /// Карточка в стиле текущей темы.
    func themedCard() -> some View {
        modifier(ThemedCardModifier())
    }

    /// Стандартная длительность анимации выбранного пресета.
    func themedAnimation(_ appearance: AppearanceSettings, _ value: Bool = false) -> some View {
        animation(appearance.animationPreset.curve, value: value)
    }
}

// MARK: - Палитра тем

/// Единая палитра, из которой читают все экраны.
struct ThemePalette {
    let background: Color
    let cardBackground: Color
    let primaryText: Color
    let secondaryText: Color
    let separator: Color
    let accent: Color

    @MainActor
    static func resolved(_ appearance: AppearanceSettings) -> ThemePalette {
        let accent = appearance.accent.color
        switch appearance.themeStyle {
        case .standard:
            return ThemePalette(
                background: Color(uiColor: .systemGroupedBackground),
                cardBackground: Color(uiColor: .secondarySystemGroupedBackground),
                primaryText: .primary,
                secondaryText: .secondary,
                separator: Color(uiColor: .separator),
                accent: accent
            )
        case .material3, .liquidGlass:
            return ThemePalette(
                background: Color(uiColor: .systemGroupedBackground),
                cardBackground: Color.clear, // фон карточки даёт themedCard
                primaryText: .primary,
                secondaryText: .secondary,
                separator: Color.primary.opacity(0.1),
                accent: accent
            )
        }
    }
}
