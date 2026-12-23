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
