import XCTest
@testable import PersonalAPI

final class StandortTests: XCTestCase {
    func testPunktWieOwnTracks() throws {
        let punkt = Standortpunkt(lat: 50.1, lon: 8.2, tst: 1_773_559_800, acc: 8, vel: 42, alt: nil, cog: 270, t: nil, m: 2)
        let daten = try Standortregel.koerper([punkt, Standortpunkt(lat: 50.2, lon: 8.3, tst: 1_773_559_810, acc: 65,
                                                                    vel: nil, alt: nil, cog: nil, t: "v", m: 1)])
        let liste = try XCTUnwrap(JSONSerialization.jsonObject(with: daten) as? [[String: Any]])
        XCTAssertEqual(liste.count, 2)
        XCTAssertEqual(liste[0]["_type"] as? String, "location")
        XCTAssertEqual(liste[0]["lat"] as? Double, 50.1)
        XCTAssertEqual(liste[0]["lon"] as? Double, 8.2)
        XCTAssertEqual(liste[0]["tst"] as? Int, 1_773_559_800)   // ganze Sekunden, sonst verwirft der Server den Punkt
        XCTAssertEqual(liste[0]["acc"] as? Int, 8)
        XCTAssertEqual(liste[0]["vel"] as? Int, 42)
        XCTAssertEqual(liste[0]["cog"] as? Int, 270)
        XCTAssertNil(liste[0]["alt"])
        XCTAssertNil(liste[0]["t"])
        XCTAssertEqual(liste[1]["t"] as? String, "v")            // Besuch: Der Server hält das nicht für eine Durchfahrt
        XCTAssertNil(liste[1]["vel"])
    }

    func testImAlltagZaehltJederGueltigePunkt() {
        XCTAssertTrue(Standortregel.aufnehmen(genauigkeit: 1200, sekundenSeitLetztem: nil, meterSeitLetztem: nil, fahrt: false))
        XCTAssertTrue(Standortregel.aufnehmen(genauigkeit: 65, sekundenSeitLetztem: 300, meterSeitLetztem: 2, fahrt: false))
        // Ungültig oder in derselben Sekunde wie der vorige.
        XCTAssertFalse(Standortregel.aufnehmen(genauigkeit: -1, sekundenSeitLetztem: 300, meterSeitLetztem: 600, fahrt: false))
        XCTAssertFalse(Standortregel.aufnehmen(genauigkeit: 10, sekundenSeitLetztem: 0.4, meterSeitLetztem: 600, fahrt: false))
    }

    func testWaehrendDerFahrtWirdAusgeduennt() {
        XCTAssertTrue(Standortregel.aufnehmen(genauigkeit: 8, sekundenSeitLetztem: nil, meterSeitLetztem: nil, fahrt: true))
        XCTAssertTrue(Standortregel.aufnehmen(genauigkeit: 8, sekundenSeitLetztem: 4, meterSeitLetztem: 60, fahrt: true))
        XCTAssertFalse(Standortregel.aufnehmen(genauigkeit: 8, sekundenSeitLetztem: 2, meterSeitLetztem: 60, fahrt: true))   // zu früh
        XCTAssertFalse(Standortregel.aufnehmen(genauigkeit: 8, sekundenSeitLetztem: 30, meterSeitLetztem: 5, fahrt: true))   // steht an der Ampel
        XCTAssertFalse(Standortregel.aufnehmen(genauigkeit: 150, sekundenSeitLetztem: 30, meterSeitLetztem: 400, fahrt: true)) // zu ungenau
    }

    func testVergesseneFahrtEndetVonSelbst() {
        XCTAssertFalse(Standortregel.fahrtZuEnde(seitBewegung: 120, seitBeginn: 3600))
        XCTAssertFalse(Standortregel.fahrtZuEnde(seitBewegung: 4 * 60, seitBeginn: 3600))   // rote Ampel, kurzer Stau
        XCTAssertTrue(Standortregel.fahrtZuEnde(seitBewegung: 5 * 60, seitBeginn: 3600))    // 5 Minuten Stillstand
        XCTAssertTrue(Standortregel.fahrtZuEnde(seitBewegung: 5, seitBeginn: 8 * 3600))      // läuft schon 8 Stunden
    }

    /// Der Weg vom Parkplatz zur Tür hält das GPS nicht an, langsames Kriechen im Stau schon.
    func testBewegungWaehrendDerFahrt() {
        XCTAssertFalse(Standortregel.istBewegung(meterProSekunde: 1.6, meterVomAnker: 40))   // zu Fuß zur Tür
        XCTAssertFalse(Standortregel.istBewegung(meterProSekunde: -1, meterVomAnker: nil))   // kein Tempo, kein Anker
        XCTAssertTrue(Standortregel.istBewegung(meterProSekunde: 8, meterVomAnker: 10))      // fährt wieder an
        XCTAssertTrue(Standortregel.istBewegung(meterProSekunde: 2, meterVomAnker: 120))     // Stau: langsam, aber weiter
    }

    func testTempoGemessenOderGerechnet() throws {
        // Das iPhone liefert ein Tempo und der Ort ist genau: 10 m/s sind 36 km/h.
        XCTAssertEqual(try XCTUnwrap(Standortregel.tempo(gemessen: 10, genauigkeit: 8, meter: nil, sekunden: nil)), 36, accuracy: 0.001)
        // Kein Tempo (grober Punkt aus dem Mobilfunknetz): aus zwei Punkten, 1000 m in 60 s sind 60 km/h.
        XCTAssertEqual(try XCTUnwrap(Standortregel.tempo(gemessen: -1, genauigkeit: 65, meter: 1000, sekunden: 60)), 60, accuracy: 0.001)
        // Zu nah beieinander für die Genauigkeit, zu kurz oder zu lange her: lieber keine Aussage.
        XCTAssertNil(Standortregel.tempo(gemessen: -1, genauigkeit: 800, meter: 1000, sekunden: 60))
        XCTAssertNil(Standortregel.tempo(gemessen: -1, genauigkeit: 65, meter: 200, sekunden: 30))
        XCTAssertNil(Standortregel.tempo(gemessen: -1, genauigkeit: 65, meter: 1000, sekunden: 3))
        XCTAssertNil(Standortregel.tempo(gemessen: -1, genauigkeit: 65, meter: 5000, sekunden: 7200))
        XCTAssertNil(Standortregel.tempo(gemessen: -1, genauigkeit: 65, meter: nil, sekunden: nil))
        // Ein gemessenes Tempo bei ungenauem Ort zählt nicht.
        XCTAssertNil(Standortregel.tempo(gemessen: 30, genauigkeit: 500, meter: nil, sekunden: nil))
    }

    func testFahrtenSelbstErkennen() {
        XCTAssertFalse(Standortregel.istFahrtempo(nil))
        XCTAssertFalse(Standortregel.istFahrtempo(5))       // zu Fuß
        XCTAssertFalse(Standortregel.istFahrtempo(19.9))
        XCTAssertTrue(Standortregel.istFahrtempo(20))
        XCTAssertTrue(Standortregel.istFahrtempo(130))
        XCTAssertFalse(Standortregel.istFahrtempo(900))     // Messfehler
        // Die Probe nach dem Aufbruch dauert drei Minuten, die nächste gibt es frühestens nach 15.
        XCTAssertFalse(Standortregel.probeVorbei(seitBeginn: 120))
        XCTAssertTrue(Standortregel.probeVorbei(seitBeginn: 180))
        XCTAssertFalse(Standortregel.probeErlaubt(seitLetzter: 600))
        XCTAssertTrue(Standortregel.probeErlaubt(seitLetzter: 900))
    }

    /// Zuhause springt der Ort zwischen grobem Funkmast und WLAN: Das ist kein Tempo.
    func testOrtssprungIstKeinTempo() {
        XCTAssertNil(Standortregel.tempo(gemessen: -1, genauigkeit: 65, genauigkeitVorher: 1500, meter: 1000, sekunden: 60))
        XCTAssertNotNil(Standortregel.tempo(gemessen: -1, genauigkeit: 65, genauigkeitVorher: 65, meter: 1000, sekunden: 60))
    }

    func testAlteUndUngenaueMessungenBelegenNichts() {
        XCTAssertTrue(Standortregel.istFrisch(alter: 2))
        XCTAssertFalse(Standortregel.istFrisch(alter: 300))
        XCTAssertTrue(Standortregel.verlaesslich(genauigkeit: 8, tempoGenauigkeit: 0.5))
        XCTAssertFalse(Standortregel.verlaesslich(genauigkeit: 65, tempoGenauigkeit: 0.5))
        XCTAssertFalse(Standortregel.verlaesslich(genauigkeit: 8, tempoGenauigkeit: -1))
        XCTAssertFalse(Standortregel.verlaesslich(genauigkeit: 8, tempoGenauigkeit: 9))
    }

    func testFahrtBrauchtMehrereMessungenUndStrecke() {
        let null = Date(timeIntervalSince1970: 1_773_559_800)
        // 0,001 Grad Breite sind rund 111 m.
        var fahrt = Fahrtnachweis()
        XCTAssertFalse(fahrt.neu(kmh: 40, zeit: null, lat: 50, lon: 8))
        XCTAssertFalse(fahrt.neu(kmh: 40, zeit: null + 5, lat: 50.0005, lon: 8))
        XCTAssertTrue(fahrt.neu(kmh: 40, zeit: null + 11, lat: 50.0011, lon: 8))
        // Falsches Tempo am selben Fleck.
        var ruhe = Fahrtnachweis()
        for i in 0..<30 { XCTAssertFalse(ruhe.neu(kmh: 40, zeit: null + Double(i), lat: 50, lon: 8)) }
        // Einzelne Ausreißer mit langer Pause dazwischen.
        var einzeln = Fahrtnachweis()
        for i in 0..<5 {
            XCTAssertFalse(einzeln.neu(kmh: 40, zeit: null + Double(i) * 90, lat: 50 + Double(i) * 0.002, lon: 8))
        }
        // Zu Fuß.
        var fuss = Fahrtnachweis()
        for i in 0..<5 { XCTAssertFalse(fuss.neu(kmh: 5, zeit: null + Double(i) * 30, lat: 50 + Double(i) * 0.001, lon: 8)) }
    }

    func testProbeOhneBewegungEndetFrueher() {
        XCTAssertFalse(Standortregel.probeVorbei(seitBeginn: 30, weitester: 10))
        XCTAssertTrue(Standortregel.probeVorbei(seitBeginn: 60, weitester: 10))
        XCTAssertFalse(Standortregel.probeVorbei(seitBeginn: 60, weitester: 80))
        XCTAssertFalse(Standortregel.probeVorbei(seitBeginn: 60, weitester: nil))
        XCTAssertTrue(Standortregel.probeErlaubt(seitLetzter: 300, wegenTempo: true))
        XCTAssertFalse(Standortregel.probeErlaubt(seitLetzter: 300))
    }

    func testKreisPasstZurGenauigkeit() {
        XCTAssertEqual(Standortregel.zaunRadius(genauigkeit: 20), 150)
        XCTAssertEqual(Standortregel.zaunRadius(genauigkeit: 300), 600)
        XCTAssertNil(Standortregel.zaunRadius(genauigkeit: 1500))
        XCTAssertNil(Standortregel.zaunRadius(genauigkeit: -1))
        // Grober Ort in der Nähe verschiebt den engen Kreis nicht, ein genauer oder weit entfernter schon.
        XCTAssertTrue(Standortregel.zaunBehalten(meterVomZaun: 400, zaunRadius: 150, genauigkeit: 400))
        XCTAssertFalse(Standortregel.zaunBehalten(meterVomZaun: 400, zaunRadius: 150, genauigkeit: 20))
        XCTAssertFalse(Standortregel.zaunBehalten(meterVomZaun: 3000, zaunRadius: 150, genauigkeit: 400))
    }

    func testOrtssprungHaeltFahrtNichtAmLaufen() {
        XCTAssertFalse(Standortregel.istBewegung(meterProSekunde: -1, meterVomAnker: 120, genauigkeit: 80))
        XCTAssertTrue(Standortregel.istBewegung(meterProSekunde: -1, meterVomAnker: 200, genauigkeit: 80))
    }

    func testWartezeitNachFehlversuchen() {
        XCTAssertEqual(Standortregel.wartezeit(fehlversuche: 0), 0)
        XCTAssertEqual(Standortregel.wartezeit(fehlversuche: 1), 300)
        XCTAssertEqual(Standortregel.wartezeit(fehlversuche: 2), 600)
        XCTAssertEqual(Standortregel.wartezeit(fehlversuche: 3), 1200)
        XCTAssertEqual(Standortregel.wartezeit(fehlversuche: 4), 1800)
        XCTAssertEqual(Standortregel.wartezeit(fehlversuche: 40), 1800)
    }

    func testPufferUeberlebtAlsDatei() throws {
        let punkte = [Standortpunkt(lat: 50.1, lon: 8.2, tst: 10, acc: 8, vel: 42, alt: 120, cog: 90, t: nil, m: 2)]
        let zurueck = try JSONDecoder().decode([Standortpunkt].self, from: JSONEncoder().encode(punkte))
        XCTAssertEqual(zurueck, punkte)
    }
}
