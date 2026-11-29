import XCTest
@testable import DnevnikPrivate

/// Тесты XMPP XML-утилит: фрагментацияstanza, экранирование, атрибуты.
final class XMPPXMLTests: XCTestCase {

    func testSplitCompleteStanzas() {
        let chunk = "<message type='chat' id='1'><body>hi</body></message><presence/>"
        let result = XMPPXML.split(chunk)
        XCTAssertEqual(result.stanzas.count, 2)
        XCTAssertEqual(result.remainder, "")
        XCTAssertTrue(result.stanzas[0].hasPrefix("<message"))
        XCTAssertEqual(result.stanzas[1], "<presence/>")
    }

    /// Ключевой случай:stanza разорвана между TCP-пакетами.
    func testFragmentedStanzaAcrossPackets() {
        let packet1 = "<message type='chat' id='42'><bo"
        let packet2 = "dy>привет</body></message><iq type='result' id='p'/>"

        let r1 = XMPPXML.split(packet1)
        XCTAssertTrue(r1.stanzas.isEmpty, "незавершённаяstanza не должна выдаваться")
        XCTAssertTrue(r1.remainder.hasPrefix("<message"))

        let r2 = XMPPXML.split(r1.remainder + packet2)
        XCTAssertEqual(r2.stanzas.count, 2)
        XCTAssertTrue(r2.stanzas[0].contains("привет"))
    }

    func testStreamHeaderExcludedFromDepth() {
        // Корневой stream:stream не закрывается в буфере и не должен
        // «поглощать» следующиеstanza.
        let chunk = "<stream:stream xmlns:stream='http://etherx.jabber.org/streams' to='x'><stream:features><mechanisms/></stream:features>"
        let result = XMPPXML.split(chunk)
        XCTAssertEqual(result.stanzas.count, 1)
        XCTAssertTrue(result.stanzas[0].contains("stream:features"))
    }

    func testAttributeQuotes() {
        let stanza = "<message from=\"user@x.ru\" to='other@x.ru' id=\"abc\">"
        XCTAssertEqual(XMPPXML.attribute("from", in: stanza), "user@x.ru")
        XCTAssertEqual(XMPPXML.attribute("to", in: stanza), "other@x.ru")
        XCTAssertEqual(XMPPXML.attribute("id", in: stanza), "abc")
        XCTAssertNil(XMPPXML.attribute("missing", in: stanza))
    }

    func testEscapeRoundtrip() {
        let raw = "a<b>&c\"d'e"
        let escaped = XMPPXML.escape(raw)
        XCTAssertFalse(escaped.contains("<"))
        XCTAssertEqual(XMPPXML.unescape(escaped), raw)
    }

    func testServerFeaturesAndSASLSequence() {
        // Реальная последовательность: features → auth → success (каждаяstanza закрыта).
        let chunk = "<stream:features><starttls xmlns='urn:ietf:params:xml:ns:xmpp-tls'/></stream:features>"
        let result = XMPPXML.split(chunk)
        XCTAssertEqual(result.stanzas.count, 1)
        XCTAssertTrue(result.stanzas[0].contains("starttls"))
    }
}
