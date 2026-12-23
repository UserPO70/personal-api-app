import Charts
import SwiftUI

// Bausteine der Startseite und der Auswertungen: Kacheln, die ihren Verlauf gleich mitzeigen.

/// Kopf einer Kachel: Symbol in der Bereichsfarbe, Name, Pfeil, wenn sie sich öffnen lässt.
struct Widgetkopf: View {
    let name: String
    let symbol: String
    let farbe: Color
    var oeffnet = true

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(farbe)
            Text(name)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if oeffnet {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.text3)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Kleine Säulen ohne Achsen, ein Wert je Tag. Der letzte Tag ist kräftig. Tage ohne Daten bleiben ein Strich am Boden.
struct Minisaeulen: View {
    let werte: [Double?]
    let farbe: Color

    var body: some View {
        GeometryReader { flaeche in
            HStack(alignment: .bottom, spacing: werte.count > 14 ? 1.5 : 4) {
                ForEach(werte.indices, id: \.self) { stelle in
                    saeule(werte[stelle], letzte: stelle == werte.count - 1, hoehe: flaeche.size.height)
                }
            }
            .frame(width: flaeche.size.width, height: flaeche.size.height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }

    private var hoechster: Double {
        max(werte.compactMap { $0 }.max() ?? 0, 0.0001)
    }

    private func saeule(_ wert: Double?, letzte: Bool, hoehe: CGFloat) -> some View {
        let anteil = CGFloat((wert ?? 0) / hoechster)
        return UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
            .fill(wert == nil ? Color.rand : farbe.opacity(letzte ? 1 : 0.4))
            .frame(maxWidth: 24)
            .frame(height: wert == nil ? 2 : max(3, hoehe * anteil))
    }
}

/// Kleine Linie ohne Achsen für Werte, die nur wenig schwanken. Der letzte Wert ist ein Punkt.
struct Minilinie: View {
    private struct Punkt: Identifiable {
        let id: Int
        let wert: Double
    }

    let werte: [Double?]
    let farbe: Color

    private var punkte: [Punkt] {
        werte.indices.compactMap { stelle in werte[stelle].map { Punkt(id: stelle, wert: $0) } }
    }

    private var achse: ClosedRange<Double> {
        let zahlen = punkte.map(\.wert)
        let unten = zahlen.min() ?? 0
        let oben = zahlen.max() ?? 1
        let luft = max((oben - unten) * 0.2, 0.01)
        return (unten - luft)...(oben + luft)
    }

    var body: some View {
        Chart {
            ForEach(punkte) { punkt in
                LineMark(x: .value("Tag", punkt.id), y: .value("Wert", punkt.wert))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(farbe.opacity(0.6))
            }
            if let letzter = punkte.last {
                PointMark(x: .value("Tag", letzter.id), y: .value("Wert", letzter.wert))
                    .symbolSize(50)
                    .foregroundStyle(farbe)
            }
        }
        .chartXScale(domain: 0...max(werte.count - 1, 1))
        .chartYScale(domain: achse)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}

/// Halbe Breite: Name, Wert, Verlauf und ein Satz zur Einordnung.
struct Kennzahlwidget: View {
    let kennzahl: Kennzahl
    /// Die große Zahl.
    let wert: String
    /// Darunter, z. B. „Ø 7 Tage 8.120“.
    let zusatz: String
    let verlauf: [Double?]

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.eng) {
            Widgetkopf(name: kennzahl.name, symbol: kennzahl.symbol, farbe: kennzahl.farbe)
            Text(wert)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Group {
                if kennzahl.jeTag {
                    Minisaeulen(werte: verlauf, farbe: kennzahl.farbe)
                } else {
                    Minilinie(werte: verlauf, farbe: kennzahl.farbe)
                }
            }
            .frame(height: 44)
            Text(zusatz)
                .font(.caption)
                .foregroundStyle(Color.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche(innen: Abstand.kachel)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Kalorien des Tages als Ring gegen das Ziel, daneben die Nährwerte.
struct Kalorienwidget: View {
    let essen: Tagesueberblick.Essen?
    let leerText: String

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.kachel) {
            Widgetkopf(name: "Kalorien", symbol: "fork.knife", farbe: .essen)
            HStack(spacing: Abstand.rand) {
                ring
                VStack(alignment: .leading, spacing: Abstand.kachel) {
                    Text(einordnung)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Abstand.kachel) {
                        naehrwert("Eiweiß", essen?.summe?.eiweiss)
                        naehrwert("Kohlenh.", essen?.summe?.kohlenhydrate)
                        naehrwert("Fett", essen?.summe?.fett)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche(innen: Abstand.kachel)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var einordnung: String {
        if (essen?.anzahl ?? 0) == 0 { return leerText }
        guard let ziel = essen?.ziel else { return "Noch kein Kalorienziel festgelegt." }
        return Kalorientext.offen(gegessen: essen?.summe?.kcal, ziel: ziel.kcal)
    }

    private var anteil: Double {
        guard let ziel = essen?.ziel else { return 0 }
        return Kalorientext.anteil(gegessen: essen?.summe?.kcal, ziel: ziel.kcal)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color.essen.opacity(0.18), lineWidth: 10)
            Circle()
                .trim(from: 0, to: anteil)
                .stroke(Color.essen, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(essen?.summe?.kcal.map { Dauertext.ganzzahl($0) } ?? "–")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.text)
                    .contentTransition(.numericText())
                Text(essen?.ziel.map { "von \(Dauertext.ganzzahl($0.kcal))" } ?? "kcal")
                    .font(.caption2)
                    .foregroundStyle(Color.text2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(14)
        }
        .frame(width: 104, height: 104)
        .padding(5)
    }

    private func naehrwert(_ name: String, _ gramm: Double?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(Zahl.gramm(gramm))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.text)
            Text(name)
                .font(.caption2)
                .foregroundStyle(Color.text2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// Gewicht mit Prognose auf einen Blick; führt zur Seite „Gewicht und Kalorien“.
struct Gewichtswidget: View {
    let bilanz: Energiebilanz

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.eng) {
            Widgetkopf(name: "Gewicht und Kalorien", symbol: "scalemass", farbe: .gesundheit)
            HStack(alignment: .firstTextBaseline) {
                Text(bilanz.gewicht.map(Gewichtstext.kg) ?? "Noch nicht gewogen")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.text)
                Spacer(minLength: Abstand.eng)
                if let titel = bilanz.prognoseTitel {
                    Text(titel)
                        .font(.footnote)
                        .foregroundStyle(Color.text2)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if bilanz.hatGewicht {
                Gewichtsdiagramm(bilanz: bilanz, gewaehlt: .constant(nil), klein: true)
                    .frame(height: 84)
            }
            Text(fuss)
                .font(.caption)
                .foregroundStyle(Color.text2)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche(innen: Abstand.kachel)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var fuss: String {
        if bilanz.prognoseTitel != nil { return "Mittel über 7 Tage, gestrichelt die Schätzung" }
        return bilanz.prognose.grund ?? "Mittel über 7 Tage"
    }
}

/// Kachel mit Symbol, Name und einer Zeile Text.
struct Textwidget: View {
    let name: String
    let text: String
    let symbol: String
    var farbe = Color.text2
    var oeffnet = true

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.winzig) {
            Widgetkopf(name: name, symbol: symbol, farbe: farbe, oeffnet: oeffnet)
            Text(text)
                .font(.headline)
                .foregroundStyle(Color.text)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche(innen: Abstand.kachel)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
