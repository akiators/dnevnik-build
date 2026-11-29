import SwiftUI
import UIKit

/// Стиль оформления интерфейса.
enum ThemeStyle: String, CaseIterable, Identifiable {
    case standard
    case material3
    case liquidGlass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Стандартный"
        case .material3: return "Material 3"
        case .liquidGlass: return "Liquid Glass"
        }
    }

    var subtitle: String {
        switch self {
        case .standard: return "Интерфейс, близкий к оригинальному Дневник.ру"
        case .material3: return "Скруглённые карточки, динамический цвет, современная типографика"
        case .liquidGlass: return "Полупрозрачные панели, размытие фона, слои и глубина"
        }
    }
}

/// Режим светлой/тёмной темы.
enum ColorSchemeMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Системная"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }

    var resolved: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Акцентный цвет приложения.
enum AccentColorOption: String, CaseIterable, Identifiable {
    case dnevnikGreen, blue, indigo, purple, pink, red, orange, teal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dnevnikGreen: return "Дневник"
        case .blue: return "Синий"
        case .indigo: return "Индиго"
        case .purple: return "Фиолетовый"
        case .pink: return "Розовый"
        case .red: return "Красный"
        case .orange: return "Оранжевый"
        case .teal: return "Бирюзовый"
        }
    }

    var color: Color {
        switch self {
        case .dnevnikGreen: return Color(red: 0.29, green: 0.71, blue: 0.24)
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .teal: return .teal
        }
    }
}

/// Интенсивность размытия для Liquid Glass.
enum BlurIntensity: String, CaseIterable, Identifiable {
    case light, medium, strong

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "Лёгкое"
        case .medium: return "Среднее"
        case .strong: return "Сильное"
        }
    }

    var systemBlurStyle: UIBlurEffect.Style {
        switch self {
        case .light: return .systemUltraThinMaterial
        case .medium: return .systemMaterial
        case .strong: return .systemThickMaterial
        }
    }
}

/// Скорость анимаций интерфейса.
enum AnimationPreset: String, CaseIterable, Identifiable {
    case reduced, normal, smooth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reduced: return "Быстрые"
        case .normal: return "Обычные"
        case .smooth: return "Плавные"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .reduced: return 0.12
        case .normal: return 0.25
        case .smooth: return 0.42
        }
    }

    var curve: Animation {
        switch self {
        case .reduced: return .easeOut(duration: duration)
        case .normal: return .easeInOut(duration: duration)
        case .smooth: return Animation.spring(response: 0.55, dampingFraction: 0.85)
        }
    }
}

/// Пользовательские настройки внешнего вида. Сохраняются между запусками.
@MainActor
final class AppearanceSettings: ObservableObject {
    static let shared = AppearanceSettings()

    @Published var themeStyle: ThemeStyle {
        didSet { UserDefaults.standard.set(themeStyle.rawValue, forKey: Self.Keys.themeStyle) }
    }
    @Published var colorSchemeMode: ColorSchemeMode {
        didSet { UserDefaults.standard.set(colorSchemeMode.rawValue, forKey: Self.Keys.colorScheme) }
    }
    @Published var accent: AccentColorOption {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: Self.Keys.accent) }
    }
    @Published var blurIntensity: BlurIntensity {
        didSet { UserDefaults.standard.set(blurIntensity.rawValue, forKey: Self.Keys.blur) }
    }
    @Published var animationPreset: AnimationPreset {
        didSet { UserDefaults.standard.set(animationPreset.rawValue, forKey: Self.Keys.animation) }
    }

    private enum Keys {
        static let themeStyle = "appearance.themeStyle"
        static let colorScheme = "appearance.colorScheme"
        static let accent = "appearance.accent"
        static let blur = "appearance.blurIntensity"
        static let animation = "appearance.animationPreset"
    }

    private init() {
        let d = UserDefaults.standard
        themeStyle = ThemeStyle(rawValue: d.string(forKey: Keys.themeStyle) ?? "") ?? .standard
        colorSchemeMode = ColorSchemeMode(rawValue: d.string(forKey: Keys.colorScheme) ?? "") ?? .system
        accent = AccentColorOption(rawValue: d.string(forKey: Keys.accent) ?? "") ?? .dnevnikGreen
        blurIntensity = BlurIntensity(rawValue: d.string(forKey: Keys.blur) ?? "") ?? .medium
        animationPreset = AnimationPreset(rawValue: d.string(forKey: Keys.animation) ?? "") ?? .normal
    }
}
