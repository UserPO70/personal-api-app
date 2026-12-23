import SwiftUI
import UIKit
import XCTest
@testable import PersonalAPI

/// Fotografiert die wichtigsten Seiten mit den ausgedachten Daten der Demo. Ohne Mac ist das der einzige Weg, das Aussehen
/// vor TestFlight zu sehen: Die Bilder hängen als „bildschirme“ am Lauf bei GitHub. Geprüft wird nur, dass etwas entsteht.
@MainActor
final class BildschirmTests: XCTestCase {
    private let ordner = URL(fileURLWithPath: "/tmp/personal-api-bildschirme")

    private func foto<Inhalt: View>(_ name: String, hoehe: CGFloat = 852, dunkel: Bool = false,
                                    _ inhalt: Inhalt) async throws {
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
