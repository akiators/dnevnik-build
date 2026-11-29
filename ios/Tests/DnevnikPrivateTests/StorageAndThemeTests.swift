import XCTest
@testable import DnevnikPrivate

/// Keychain: запись/чтение/удаление/перезапись (симулятор/устройство).
final class KeychainStoreTests: XCTestCase {

    private let testKey = "test.keychain.\(UUID().uuidString)"

    override func tearDown() {
        KeychainStore.shared.remove(testKey)
        super.tearDown()
    }

    func testSetGetRoundtrip() throws {
        try KeychainStore.shared.set("секретное-значение- токен", for: testKey)
        XCTAssertEqual(KeychainStore.shared.get(testKey), "секретное-значение- токен")
    }

    func testOverwrite() throws {
        try KeychainStore.shared.set("first", for: testKey)
        try KeychainStore.shared.set("second", for: testKey)
        XCTAssertEqual(KeychainStore.shared.get(testKey), "second")
    }

    func testRemove() throws {
        try KeychainStore.shared.set("gone", for: testKey)
        KeychainStore.shared.remove(testKey)
        XCTAssertNil(KeychainStore.shared.get(testKey))
    }

    func testMissingReturnsNil() {
        XCTAssertNil(KeychainStore.shared.get(testKey))
    }
}

/// Настройки внешнего вида: сохранение между инстансами (UserDefaults).
@MainActor
final class AppearanceSettingsTests: XCTestCase {

    func testThemePersistence() {
        let defaults = UserDefaults.standard
        defaults.set(ThemeStyle.material3.rawValue, forKey: "appearance.themeStyle")
        defaults.set(ColorSchemeMode.dark.rawValue, forKey: "appearance.colorScheme")
        defaults.set(AccentColorOption.teal.rawValue, forKey: "appearance.accent")

        let settings = AppearanceSettings.shared
        XCTAssertEqual(settings.themeStyle, .material3)
        XCTAssertEqual(settings.colorSchemeMode, .dark)
        XCTAssertEqual(settings.accent, .teal)

        // Возврат к дефолту, чтобы не влиять на UI-тесты.
        defaults.set(ThemeStyle.standard.rawValue, forKey: "appearance.themeStyle")
        defaults.set(ColorSchemeMode.system.rawValue, forKey: "appearance.colorScheme")
        defaults.set(AccentColorOption.dnevnikGreen.rawValue, forKey: "appearance.accent")
    }

    func testAllThemeCasesProvideTitles() {
        for style in ThemeStyle.allCases {
            XCTAssertFalse(style.title.isEmpty)
            XCTAssertFalse(style.subtitle.isEmpty)
        }
        for mode in ColorSchemeMode.allCases {
            XCTAssertFalse(mode.title.isEmpty)
        }
        for preset in AnimationPreset.allCases {
            XCTAssertFalse(preset.title.isEmpty)
            XCTAssertGreaterThan(preset.duration, 0)
        }
    }

    func testColorSchemeResolution() {
        XCTAssertEqual(ColorSchemeMode.system.resolved, nil)
        XCTAssertEqual(ColorSchemeMode.light.resolved, .light)
        XCTAssertEqual(ColorSchemeMode.dark.resolved, .dark)
    }
}

/// Оценки: агрегация «важных работ».
final class GradesAggregationTests: XCTestCase {

    func testAggregateFromMarksShape() {
        let json = """
        {"marks":[{"subjectName":"Математика","value":"5"},
                  {"subjectName":"Математика","value":"4"},
                  {"subjectName":"Физика","value":"3"}]}
        """
        let result = GradesView.aggregate(from: Data(json.utf8))
        XCTAssertEqual(result.count, 2)
        let math = result.first { $0.name == "Математика" }
        XCTAssertEqual(math?.marks, ["5", "4"])
        XCTAssertEqual(math?.average ?? 0, 4.5, accuracy: 0.001)
    }

    func testAggregateEmptyData() {
        XCTAssertEqual(GradesView.aggregate(from: Data("{}".utf8)), [])
        XCTAssertEqual(GradesView.aggregate(from: Data("[]".utf8)), [])
    }

    /// Толерантный парсинг рейтинга (позиция/имя/балл).
    func testRatingParse() {
        let json = """
        {"rating":[{"name":"Ученик А","position":1,"score":"4.9"},{"name":"Ученик Б","position":2,"score":"4.7"}]}
        """
        let entries = RatingView.parse(Data(json.utf8))
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].place, 1)
        XCTAssertEqual(entries[0].score ?? 0, 4.9, accuracy: 0.001)
    }

    /// Толерантный парсинг событий.
    func testEventsParse() {
        let json = """
        {"events":[{"id":1,"title":"Олимпиада","date":"2026-12-01"}]}
        """
        let events = EventsView.parse(Data(json.utf8))
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].title, "Олимпиада")
    }
}
