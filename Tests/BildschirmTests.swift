import SwiftUI
import UIKit
import XCTest
@testable import PersonalAPI

/// Fotografiert die wichtigsten Seiten mit den ausgedachten Daten der Demo. Ohne Mac ist das der einzige Weg, das Aussehen
/// vor TestFlight zu sehen: Die Bilder hängen als „bildschirme“ am Lauf bei GitHub. Geprüft wird nur, dass etwas entsteht.
@MainActor
final class BildschirmTests: XCTestCase {
    private let ordner = URL(fileURLWithPath: "/tmp/personal-api-bildschirme")

    @discardableResult
    private func foto<Inhalt: View>(_ name: String, hoehe: CGFloat = 852, dunkel: Bool = false,
                                    _ inhalt: Inhalt) async throws -> (bild: UIImage, oben: CGFloat) {
        let szene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let zustand = AppZustand()
        zustand.demo = true
        let fenster = UIWindow(windowScene: szene)
        fenster.frame = CGRect(x: 0, y: 0, width: 393, height: hoehe)
        fenster.overrideUserInterfaceStyle = dunkel ? .dark : .light
        fenster.rootViewController = UIHostingController(
            rootView: inhalt.environmentObject(zustand).environmentObject(Seitenlage()))
        fenster.isHidden = false
        defer { fenster.isHidden = true }
        try await Task.sleep(nanoseconds: 2_500_000_000)
        let bild = UIGraphicsImageRenderer(bounds: fenster.bounds).image { _ in
            fenster.drawHierarchy(in: fenster.bounds, afterScreenUpdates: true)
        }
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let daten = try XCTUnwrap(bild.pngData())
        try daten.write(to: ordner.appendingPathComponent("\(name).png"))
        XCTAssertGreaterThan(daten.count, 10_000)
        return (bild, fenster.safeAreaInsets.top)
    }

    /// Die Helligkeit jedes Bildpunkts im Streifen der Titelleiste, in dem die Tagesauswahl steht.
    private func tagesstreifen(_ foto: (bild: UIImage, oben: CGFloat)) throws -> [UInt8] {
        let breite = 220, hoehe = 44
        var punkte = [UInt8](repeating: 0, count: breite * hoehe)
        let ganz = try XCTUnwrap(foto.bild.cgImage)
        let mass = foto.bild.scale
        let ausschnitt = try XCTUnwrap(ganz.cropping(to: CGRect(
            x: (foto.bild.size.width - CGFloat(breite)) / 2 * mass, y: foto.oben * mass,
            width: CGFloat(breite) * mass, height: CGFloat(hoehe) * mass)))
        try punkte.withUnsafeMutableBytes { speicher in
            let flaeche = try XCTUnwrap(CGContext(data: speicher.baseAddress, width: breite, height: hoehe,
                                                  bitsPerComponent: 8, bytesPerRow: breite,
                                                  space: CGColorSpaceCreateDeviceGray(),
                                                  bitmapInfo: CGImageAlphaInfo.none.rawValue))
            flaeche.draw(ausschnitt, in: CGRect(x: 0, y: 0, width: breite, height: hoehe))
        }
        return punkte
    }

    /// Beim Wechsel des Tabs darf die Tagesauswahl nicht springen: Der Streifen sieht auf allen vier Tabs gleich aus.
    func testTagesauswahlSitztUeberallGleich() async throws {
        let heute = try tagesstreifen(try await foto("tag-heute", HeuteView()))
        let schrift = heute.filter { $0 < 128 }.count
        XCTAssertGreaterThan(schrift, 50, "In der Titelleiste steht kein Tag")
        let andere = [("essen", try tagesstreifen(try await foto("tag-essen", EssenView()))),
                      ("orte", try tagesstreifen(try await foto("tag-orte", OrteView()))),
                      ("auswertungen", try tagesstreifen(try await foto("tag-auswertungen", AuswertungenView())))]
        for (name, streifen) in andere {
            let anders = zip(heute, streifen).filter { abs(Int($0) - Int($1)) > 60 }.count
            // Schon ein Versatz um einen Punkt verändert einen großen Teil der Schrift.
            XCTAssertLessThan(anders, schrift / 10, "Tagesauswahl sitzt auf „\(name)“ anders als auf „Heute“")
        }
    }

    /// Ohne Standortaufzeichnung fehlt „Orte“ in der Leiste, die übrigen vier teilen sich den Platz.
    func testLeisteOhneOrte() async throws {
        let stand = Blaetterstand()
        stand.stelle = 3
        try await foto("leiste-ohne-orte", ZStack(alignment: .bottom) {
            HeuteView()
            Tableiste(tab: .constant(.einstellungen), tabs: Reiter.sichtbar(orte: false), stand: stand)
        })
    }

    /// Beim Wischen wird ein ausgeblendeter Tab übersprungen.
    func testWischenUeberspringtOrte() {
        let bildschirme = Reiter.allCases.map { _ in UIViewController() }
        let blaetterer = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        let koordinator = Seiten.Coordinator(tab: .constant(.heute), tabs: Reiter.sichtbar(orte: false),
                                             bildschirme: bildschirme, stand: Blaetterstand())
        func rechts(_ von: Reiter) -> UIViewController? {
            koordinator.pageViewController(blaetterer, viewControllerAfter: bildschirme[von.rawValue])
        }
        func links(_ von: Reiter) -> UIViewController? {
            koordinator.pageViewController(blaetterer, viewControllerBefore: bildschirme[von.rawValue])
        }
        XCTAssertIdentical(rechts(.essen), bildschirme[Reiter.auswertungen.rawValue])
        XCTAssertIdentical(links(.auswertungen), bildschirme[Reiter.essen.rawValue])
        XCTAssertNil(links(.heute))
        XCTAssertNil(rechts(.einstellungen))
        XCTAssertEqual(koordinator.stelle(.einstellungen), 3)

        koordinator.tabs = Reiter.sichtbar(orte: true)
        XCTAssertIdentical(rechts(.essen), bildschirme[Reiter.orte.rawValue])
        XCTAssertEqual(koordinator.stelle(.einstellungen), 4)
    }

    func testHeute() async throws {
        try await foto("heute-hell", HeuteView())
        try await foto("heute-dunkel", hoehe: 1200, dunkel: true, HeuteView())
    }

    func testAuswertungen() async throws {
        try await foto("auswertungen-hell", hoehe: 1100, AuswertungenView())
        try await foto("auswertungen-dunkel", dunkel: true, AuswertungenView())
    }

    func testGewichtUndKalorien() async throws {
        try await foto("energie-hell", hoehe: 1650, NavigationStack { EnergieView() })
        try await foto("energie-dunkel", hoehe: 1650, dunkel: true, NavigationStack { EnergieView() })
    }
}
