import XCTest
@testable import PersonalAPI

private struct Beispiel<T: Decodable>: Decodable {
    let antwort: T
}

final class EnergiebilanzTests: XCTestCase {
    func testAntwortDesServers() throws {
        let datei = try XCTUnwrap(Bundle(for: EnergiebilanzTests.self).url(forResource: "koerper-bilanz", withExtension: "json"))
        let bilanz = try JSONDecoder().decode(Beispiel<Energiebilanz>.self, from: Data(contentsOf: datei)).antwort
        XCTAssertEqual(bilanz.bis, "2026-03-15")
        XCTAssertEqual(bilanz.tage.count, 28)
        XCTAssertEqual(bilanz.prognose.tage.count, 15)
        XCTAssertEqual(bilanz.prognose.tage.first?.tag, "2026-03-15")
        XCTAssertNotNil(bilanz.gewicht)
        XCTAssertNil(bilanz.tage[0].bilanz, "Ein nicht vollständig erfasster Tag hat keine Bilanz, nicht 0")
        XCTAssertNotNil(bilanz.tage[1].bilanz)
        XCTAssertTrue(try XCTUnwrap(bilanz.prognoseTitel).hasPrefix("In 2 Wochen etwa "))
        for punkt in bilanz.prognose.tage {
            XCTAssertTrue(bilanz.achse.contains(punkt.von) && bilanz.achse.contains(punkt.bis))
        }
    }

    func testOhneDatenKeinePrognose() {
        let leer = Energiebilanz(bis: "2026-03-15", tage: [.init(tag: "2026-03-14"), .init(tag: "2026-03-15")],
                                 verbrauch: .init(), wochen: [], gleicheRichtung: .init(wochen: 0, treffer: 0),
                                 prognose: .init(tage: [], grund: "nicht gewogen"))
        XCTAssertNil(leer.gewicht)
        XCTAssertNil(leer.prognoseTitel)
        XCTAssertNotNil(leer.zeitraum)
        XCTAssertTrue(leer.richtungText.contains("mindestens 3 Wochen"))
    }

    func testLetzteWoche() {
        let tage = (1...9).map { Tagesverlauf.Tag(tag: "2026-03-0\($0)", schritte: $0 == 9 ? nil : Double($0) * 1000) }
        let verlauf = Tagesverlauf(bis: "2026-03-09", tage: tage, trends: nil)
        XCTAssertEqual(verlauf.letzteWoche(.schritte), 5500)   // 3 bis 8, Tag 9 ohne Daten
        XCTAssertNil(verlauf.letzteWoche(.schlaf))
    }
}

final class VollstaendigTests: XCTestCase {
    private func tag(_ mahlzeiten: Int, bestaetigt: Bool?) -> Essenstag {
        let liste = (0..<mahlzeiten).map { Mahlzeit(id: $0, bestandteile: []) }
        return Essenstag(tag: "2026-03-14", anzahl: mahlzeiten, summe: nil, mahlzeiten: liste, bestaetigt: bestaetigt)
    }

    func testFragtNurWennUnklarIstObAllesErfasstIst() {
        XCTAssertTrue(tag(1, bestaetigt: false).fragtNachAllem(heute: "2026-03-14"))
        XCTAssertFalse(tag(0, bestaetigt: false).fragtNachAllem(heute: "2026-03-14"))   // der Tag läuft noch
        XCTAssertTrue(tag(0, bestaetigt: false).fragtNachAllem(heute: "2026-03-15"))
        XCTAssertFalse(tag(2, bestaetigt: false).fragtNachAllem(heute: "2026-03-15"))
        XCTAssertTrue(tag(2, bestaetigt: true).fragtNachAllem(heute: "2026-03-15"))     // zurücknehmen geht immer
        XCTAssertFalse(tag(1, bestaetigt: nil).fragtNachAllem(heute: "2026-03-15"))     // älterer Server
    }
}
