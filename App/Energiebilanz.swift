import Foundation

/// GET /api/koerper/bilanz: Essen und Bewegung gegen das Gewicht, mit Prognose. Gerechnet wird am Server.
struct Energiebilanz: Codable, Equatable {
    struct Tag: Codable, Equatable, Identifiable {
        var tag: String
        var kg: Double?
        var mittel: Double?
        /// Nur vollständig erfasste Tage; sonst nil.
        var gegessen: Double?
        var km: Double?
        var bewegung: Double?
        var verbrauch: Double?
        var bilanz: Double?

        var id: String { tag }

        enum CodingKeys: String, CodingKey {
            case tag, kg, km
            case mittel = "mittel_7_tage"
            case gegessen = "gegessen_kcal"
            case bewegung = "bewegung_kcal"
            case verbrauch = "verbrauch_kcal"
            case bilanz = "bilanz_kcal"
        }
    }

    struct Verbrauch: Codable, Equatable {
        var kcal: Double?
        /// „gemessen“ (aus Essen und Gewicht) oder „formel“ (Kalorienrechner).
        var quelle: String?
        var grund: String?
        var bewegungUeblich: Double?

        enum CodingKeys: String, CodingKey {
            case kcal, quelle, grund
            case bewegungUeblich = "bewegung_ueblich_kcal"
        }
    }

    struct Woche: Codable, Equatable, Identifiable {
        /// Die Essenstage der Woche; gewogen wird 4 Tage später.
        var von: String
        var bis: String
        var erwartet: Double?
        var gemessen: Double?

        var id: String { von }

        enum CodingKeys: String, CodingKey {
            case von, bis
            case erwartet = "erwartet_kg"
            case gemessen = "gemessen_kg"
        }
    }

    struct Richtung: Codable, Equatable {
        var wochen: Int
        var treffer: Int
    }

    struct Prognose: Codable, Equatable {
        struct Punkt: Codable, Equatable, Identifiable {
            var tag: String
            var kg: Double
            var von: Double
            var bis: Double

            var id: String { tag }

            enum CodingKeys: String, CodingKey {
                case tag, kg
                case von = "von_kg"
                case bis = "bis_kg"
            }
        }

        /// „bilanz“ (weiter wie in den letzten 14 Tagen) oder „trend“ (Gewichtsverlauf der letzten 4 Wochen).
        var methode: String?
        var kgProWoche: Double?
        var tage: [Punkt]
        var grund: String?

        enum CodingKeys: String, CodingKey {
            case methode, tage, grund
            case kgProWoche = "kg_pro_woche"
        }
    }

    var bis: String
    var tage: [Tag]
    var verbrauch: Verbrauch
    var wochen: [Woche]
    var gleicheRichtung: Richtung
    var prognose: Prognose

    enum CodingKeys: String, CodingKey {
        case bis, tage, verbrauch, wochen, prognose
        case gleicheRichtung = "gleiche_richtung"
    }

    /// Jüngstes 7-Tage-Mittel, sonst nichts.
    var gewicht: Double? { tage.last { $0.mittel != nil }?.mittel }

    var hatGewicht: Bool { gewicht != nil }

    /// Gewichtsachse über Messungen, Mittel und Prognose, mit etwas Luft, nie ab 0.
    var achse: ClosedRange<Double> {
        let werte = tage.compactMap(\.kg) + tage.compactMap(\.mittel) + prognose.tage.flatMap { [$0.von, $0.bis] }
        guard let unten = werte.min(), let oben = werte.max() else { return 0...1 }
        return (unten - 0.5).rounded(.down)...(oben + 0.5).rounded(.up)
    }

    /// Gemeinsame Zeitachse aller Diagramme: vom ersten Tag bis zum Ende der Prognose.
    var zeitraum: ClosedRange<Date>? {
        guard let von = tage.first.flatMap({ Gewichtsverlauf.datum($0.tag) }),
              let bis = (prognose.tage.last?.tag ?? tage.last?.tag).flatMap({ Gewichtsverlauf.datum($0) }),
              von < bis else { return nil }
        return von.addingTimeInterval(-12 * 3600)...bis.addingTimeInterval(12 * 3600)
    }

    /// „In 4 Wochen etwa 80,4 kg“
    var prognoseTitel: String? {
        guard let ziel = prognose.tage.last, prognose.tage.count > 1 else { return nil }
        let wochen = Int((Double(prognose.tage.count - 1) / 7).rounded())
        return "In \(wochen == 1 ? "1 Woche" : "\(wochen) Wochen") etwa \(Gewichtstext.kg(ziel.kg))"
    }

    var prognoseBereich: String? {
        guard let ziel = prognose.tage.last else { return nil }
        return "wahrscheinlich \(Gewichtstext.zahl(ziel.von)) bis \(Gewichtstext.kg(ziel.bis))"
    }

    var prognoseGrundlage: String {
        prognose.methode == "bilanz"
            ? "Wenn du weiter so isst und dich so bewegst wie in den letzten 2 Wochen."
            : "Wenn dein Gewicht so weiterläuft wie in den letzten 4 Wochen."
    }

    /// Satz zum Wochenvergleich. Unter drei Wochen sagt eine Quote nichts.
    var richtungText: String {
        guard gleicheRichtung.wochen >= 3 else {
            return "Für einen Vergleich braucht es mindestens 3 Wochen mit genug Essenstagen und Messungen."
        }
        return "In \(gleicheRichtung.treffer) von \(gleicheRichtung.wochen) Wochen ging dein Gewicht in die Richtung, "
            + "die dein Essen und deine Bewegung erwarten ließen."
    }

    /// Ausgedachte Daten für die Demo: abwechselnd drei Wochen weniger und drei Wochen mehr gegessen als verbraucht.
    static func demo(tage anzahl: Int, bis: String = Kalendertag.heute()) -> Energiebilanz {
        let grund = 2450.0
        var mittel = 82.6
        var liste: [Tag] = []
        for i in 0..<anzahl {
            let rueck = anzahl - 1 - i
            let phase: Double = (rueck / 21) % 2 == 0 ? -430 : 260
            let km: Double = 4.5 + 2.5 * sin(Double(rueck) * 0.8)
            let bewegung: Double = km * mittel * 0.5
            let verbrauch: Double = grund + bewegung - 4.5 * mittel * 0.5
            let gegessen: Double = grund + phase + sin(Double(rueck) * 1.7) * 260
            mittel += (gegessen - verbrauch) / 7700
            let laeuftNoch = rueck == 0
            var tag = Tag(tag: Kalendertag.verschoben(bis, um: -rueck))
            tag.kg = rueck % 2 == 0 ? mittel + sin(Double(rueck) * 2.3) * 0.5 : nil
            tag.mittel = mittel
            tag.km = km
            tag.bewegung = bewegung.rounded()
            if !laeuftNoch {
                tag.gegessen = gegessen.rounded()
                tag.verbrauch = verbrauch.rounded()
                tag.bilanz = (gegessen - verbrauch).rounded()
            }
            liste.append(tag)
        }
        var wochen: [Woche] = []
        for nummer in stride(from: max(1, (anzahl - 1) / 7) - 1, through: 0, by: -1) {
            let erwartet: Double = ((nummer * 7 + 7) / 21) % 2 == 0 ? -0.39 : 0.24
            wochen.append(Woche(von: Kalendertag.verschoben(bis, um: -7 * nummer - 10),
                                bis: Kalendertag.verschoben(bis, um: -7 * nummer - 4),
                                erwartet: erwartet, gemessen: erwartet + sin(Double(nummer) * 2.1) * 0.18))
        }
        let treffer = wochen.filter { ($0.erwartet ?? 0) * ($0.gemessen ?? 0) > 0 }.count
        var punkte: [Prognose.Punkt] = []
        for i in 0...28 {
            let kg: Double = mittel - 0.055 * Double(i)
            let rand: Double = 0.25 + 0.03 * Double(i)
            punkte.append(Prognose.Punkt(tag: Kalendertag.verschoben(bis, um: i), kg: kg, von: kg - rand, bis: kg + rand))
        }
        return Energiebilanz(bis: bis, tage: liste,
                             verbrauch: Verbrauch(kcal: grund, quelle: "gemessen", grund: nil, bewegungUeblich: 185),
                             wochen: wochen, gleicheRichtung: Richtung(wochen: wochen.count, treffer: treffer),
                             prognose: Prognose(methode: "bilanz", kgProWoche: -0.39, tage: punkte, grund: nil))
    }
}

extension Gewichtstext {
    /// Ohne Einheit: „80,4“
    static func zahl(_ wert: Double) -> String {
        String(format: "%.1f", wert).replacingOccurrences(of: ".", with: ",")
    }
}
