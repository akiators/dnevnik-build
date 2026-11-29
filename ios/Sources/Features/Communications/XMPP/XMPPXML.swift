import Foundation

/// Чистые XML-утилиты XMPP-транспорта — выделены для юнит-тестов
/// (фрагментацияstanza по TCP-пакетам, экранирование, атрибуты).
enum XMPPXML {

    /// Экранирование текстаstanza.
    static func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Обратное экранирование.
    static func unescape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Значение атрибута stanza (в одинарных или двойных кавычках).
    static func attribute(_ name: String, in stanza: String) -> String? {
        for quote in ["'", "\""] {
            let pattern = "\(name)=\(quote)"
            if let start = stanza.range(of: pattern) {
                let afterQuote = start.upperBound
                if let end = stanza[afterQuote...].firstIndex(of: Character(quote)) {
                    return String(stanza[afterQuote..<end])
                }
            }
        }
        return nil
    }

    /// Результат разбиения потока.
    struct SplitResult {
        /// Полностью закрытые top-levelstanza (в порядке поступления).
        let stanzas: [String]
        /// Хвост, ожидающий продолжения (незакрытые теги).
        let remainder: String
    }

    /// Разбиение входящего фрагмента потока на закрытыеstanza.
    /// Корневой `<stream:stream>` исключён из подсчёта глубины (не закрывается).
    /// Устойчив к разрыву XML между TCP-пакетами: неполные теги уходят в remainder.
    static func split(_ chunk: String) -> SplitResult {
        var stanzas: [String] = []
        var depth = 0
        var topStart: String.Index?
        var i = chunk.startIndex
        var processedUpTo = chunk.startIndex

        while i < chunk.endIndex {
            if chunk[i] != "<" {
                i = chunk.index(after: i)
                continue
            }
            guard let tagEnd = tagEndIndex(from: i, in: chunk) else {
                break // незавершённый тег — в remainder
            }
            let tag = String(chunk[i...tagEnd])

            if tag.hasPrefix("</") {
                depth -= 1
                if depth == 0, let start = topStart {
                    stanzas.append(String(chunk[start...tagEnd]))
                    topStart = nil
                    processedUpTo = chunk.index(after: tagEnd)
                }
            } else if tag.hasPrefix("<stream:stream") || tag.hasPrefix("<stream ") {
                // Корневой заголовок потока.
            } else if tag.hasPrefix("</stream") {
                // Закрытие потока.
            } else if tag.hasPrefix("<!") || tag.hasPrefix("<?") {
                // Объявления.
            } else if tag.hasSuffix("/>") {
                if depth == 0 {
                    stanzas.append(tag)
                    processedUpTo = chunk.index(after: tagEnd)
                }
            } else {
                if depth == 0 { topStart = i }
                depth += 1
            }
            i = chunk.index(after: tagEnd)
        }

        return SplitResult(stanzas: stanzas, remainder: String(chunk[processedUpTo...]))
    }

    /// Конец тега с учётом кавычек в атрибутах.
    private static func tagEndIndex(from start: String.Index, in chunk: String) -> String.Index? {
        var i = chunk.index(after: start)
        var quote: Character?
        while i < chunk.endIndex {
            let char = chunk[i]
            if let openQuote = quote {
                if char == openQuote { quote = nil }
            } else if char == "'" || char == "\"" {
                quote = char
            } else if char == ">" {
                return i
            }
            i = chunk.index(after: i)
        }
        return nil
    }
}
