import Charts
import SwiftUI

/// Gewichtsverlauf mit Prognose: Punkte sind Messungen, die Linie das 7-Tage-Mittel, gestrichelt die Schätzung mit Bereich.
struct Gewichtsdiagramm: View {
    let bilanz: Energiebilanz
    @Binding var gewaehlt: Date?
    /// Für die Kachel: ohne Achsen und Messpunkte.
    var klein = false

    var body: some View {
        if klein {
            grund
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
        } else {
            grund
                .chartXSelection(value: $gewaehlt)
                .chartXAxis { Zeitachse.marken }
                .chartYAxis { Zeitachse.werte { "\(Int($0.rounded()))" } }
        }
    }

    private var grund: some View {
        Chart {
            prognose
            verlauf
            if !klein {
                messungen
                Auswahllinie(gewaehlt: gewaehlt)
            }
        }
        .chartXScale(domain: bilanz.zeitraum ?? Zeitachse.leer)
        .chartYScale(domain: bilanz.achse)
        .chartLegend(.hidden)
        .accessibilityLabel("Gewicht, Mittel über 7 Tage und Prognose")
    }

    @ChartContentBuilder
    private var prognose: some ChartContent {
        ForEach(bilanz.prognose.tage) { punkt in
            if let datum = Gewichtsverlauf.datum(punkt.tag) {
                AreaMark(x: .value("Tag", datum), yStart: .value("von", punkt.von), yEnd: .value("bis", punkt.bis))
                    .foregroundStyle(Color.gesundheit.opacity(0.12))
            }
        }
        ForEach(bilanz.prognose.tage) { punkt in
            if let datum = Gewichtsverlauf.datum(punkt.tag) {
                LineMark(x: .value("Tag", datum), y: .value("kg", punkt.kg), series: .value("Reihe", "Prognose"))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .foregroundStyle(Color.gesundheit)
            }
        }
    }

    @ChartContentBuilder
    private var verlauf: some ChartContent {
        ForEach(bilanz.tage) { tag in
            if let datum = Gewichtsverlauf.datum(tag.tag), let mittel = tag.mittel {
                LineMark(x: .value("Tag", datum), y: .value("kg", mittel), series: .value("Reihe", "Mittel"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(Color.gesundheit)
            }
        }
    }

    @ChartContentBuilder
    private var messungen: some ChartContent {
        ForEach(bilanz.tage) { tag in
            if let datum = Gewichtsverlauf.datum(tag.tag), let kg = tag.kg {
                PointMark(x: .value("Tag", datum), y: .value("kg", kg))
                    .symbolSize(28)
                    .foregroundStyle(Color.gesundheit.opacity(0.45))
            }
        }
    }
}

/// Der senkrechte Strich am angetippten Tag, in allen Diagrammen an derselben Stelle.
private struct Auswahllinie: ChartContent {
    let gewaehlt: Date?

    var body: some ChartContent {
        if let gewaehlt {
            RuleMark(x: .value("Tag", gewaehlt))
                .foregroundStyle(Color.text3)
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }
}

/// Achsen, die in allen Diagrammen gleich breit sind, damit dieselben Tage untereinander stehen.
private enum Zeitachse {
    static let breite: CGFloat = 44

    static var leer: ClosedRange<Date> { Date()...Date().addingTimeInterval(86400) }

    @AxisContentBuilder
    static var marken: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
            AxisGridLine().foregroundStyle(Color.rand)
            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
        }
    }

    @AxisContentBuilder
    static func werte(_ beschriften: @escaping (Double) -> String) -> some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { wert in
            AxisGridLine().foregroundStyle(Color.rand)
            AxisValueLabel {
                if let zahl = wert.as(Double.self) {
                    Text(beschriften(zahl))
                        .frame(width: breite, alignment: .leading)
                }
            }
        }
    }
}

/// „Gewicht und Kalorien“: Gewicht, Kalorienbilanz und Bewegung auf derselben Zeitachse untereinander, dazu je Woche,
/// was das Essen erwarten ließ und was die Waage zeigte. Zwei Einheiten in einem Diagramm würden einen Zusammenhang
/// vortäuschen, der nur an der Wahl der Achsen liegt.
struct EnergieView: View {
    private static let ausEssen = "Aus Essen und Bewegung"
    private static let waage = "Auf der Waage"

    @EnvironmentObject private var zustand: AppZustand
    @ObservedObject private var schlange = Warteschlange.shared
    @State private var tage = 60
    @State private var bilanz: Energiebilanz?
    @State private var gewaehlt: Date?
    @State private var standVon: Date?
    @State private var fehler: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Abstand.kachel) {
                Picker("Zeitraum", selection: $tage) {
                    Text("30 Tage").tag(30)
                    Text("60 Tage").tag(60)
                    Text("120 Tage").tag(120)
                }
                .pickerStyle(.segmented)
                if let bis = zustand.rueckblickBis {
                    Text("Stand \(Kalendertag.name(bis, heute: Kalendertag.heute())), wie auf den Tabs gewählt")
                        .font(.footnote)
                        .foregroundStyle(Color.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let bilanz {
                    inhalt(bilanz)
                } else if let fehler {
                    Label(fehler, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.warnung)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ProgressView()
                        .padding(.top, Abstand.abschnitt)
                }
            }
            .padding(.horizontal, Abstand.rand)
            .padding(.vertical, Abstand.kachel)
        }
        .background(Color.grund)
        .navigationTitle("Gewicht und Kalorien")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await laden() }
        .task(id: tage) { await laden() }
        .onChange(of: schlange.neuesAmServer) {
            Task { await laden() }
        }
    }

    @ViewBuilder
    private func inhalt(_ bilanz: Energiebilanz) -> some View {
        prognose(bilanz)
        verlauf(bilanz)
        wochen(bilanz)
        if !zustand.demo { wege }
        erklaerung(bilanz)
        if let standVon {
            Text("Server nicht erreichbar. Stand von \(standVon.formatted(date: .abbreviated, time: .shortened)).")
                .font(.footnote)
                .foregroundStyle(Color.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Prognose

    private func prognose(_ bilanz: Energiebilanz) -> some View {
        VStack(alignment: .leading, spacing: Abstand.winzig) {
            Text("Wohin es geht")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.text2)
            if let titel = bilanz.prognoseTitel, let bereich = bilanz.prognoseBereich {
                Text(titel)
                    .font(.title2.weight(.semibold))
                Text([bereich, bilanz.prognose.kgProWoche.map(Gewichtstext.proWoche)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Color.text2)
                Text(bilanz.prognoseGrundlage)
                    .font(.footnote)
                    .foregroundStyle(Color.text2)
            } else {
                Text("Noch keine Prognose")
                    .font(.title3.weight(.semibold))
                Text(bilanz.prognose.grund ?? "Dafür reichen die Daten noch nicht.")
                    .font(.subheadline)
                    .foregroundStyle(Color.text2)
            }
        }
        .foregroundStyle(Color.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche()
    }

    // MARK: Verlauf

    private func verlauf(_ bilanz: Energiebilanz) -> some View {
        VStack(alignment: .leading, spacing: Abstand.kachel) {
            // Über den Diagrammen, damit die Hand die Werte beim Antippen nicht verdeckt.
            auswahl(bilanz)
            if bilanz.hatGewicht {
                ueberschrift("Gewicht in kg", "Punkte: Messungen · Linie: Mittel über 7 Tage · gestrichelt: Prognose")
                Gewichtsdiagramm(bilanz: bilanz, gewaehlt: $gewaehlt)
                    .frame(height: 200)
            } else {
                Text("Noch kein Gewicht in diesem Zeitraum.")
                    .foregroundStyle(Color.text2)
            }
            if bilanz.tage.contains(where: { $0.bilanz != nil }) {
                ueberschrift("Gegessen minus verbraucht, in kcal",
                             "Über der Linie mehr gegessen als verbraucht, darunter weniger")
                bilanzdiagramm(bilanz)
                    .frame(height: 150)
            } else {
                Text(bilanz.verbrauch.grund ?? "In diesem Zeitraum ist kein Tag vollständig erfasst. "
                     + "Dafür braucht es mindestens zwei Mahlzeiten mit Kalorien.")
                    .font(.footnote)
                    .foregroundStyle(Color.text2)
            }
            if bilanz.tage.contains(where: { $0.bewegung != nil }) {
                ueberschrift("Bewegung zu Fuß, in kcal", "In der Bilanz zählt, was mehr oder weniger war als üblich")
                bewegungsdiagramm(bilanz)
                    .frame(height: 100)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche()
    }

    private func ueberschrift(_ titel: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.text)
            Text(text)
                .font(.caption)
                .foregroundStyle(Color.text2)
        }
    }

    private func bilanzdiagramm(_ bilanz: Energiebilanz) -> some View {
        Chart {
            ForEach(bilanz.tage) { tag in
                if let datum = Gewichtsverlauf.datum(tag.tag), let kcal = tag.bilanz {
                    BarMark(x: .value("Tag", datum, unit: .day), y: .value("kcal", kcal))
                        .foregroundStyle(Color.essen)
                        .cornerRadius(2)
                }
            }
            RuleMark(y: .value("kcal", 0))
                .foregroundStyle(Color.text3)
                .lineStyle(StrokeStyle(lineWidth: 1))
            Auswahllinie(gewaehlt: gewaehlt)
        }
        .chartXSelection(value: $gewaehlt)
        .chartXScale(domain: bilanz.zeitraum ?? Zeitachse.leer)
        .chartXAxis { Zeitachse.marken }
        .chartYAxis { Zeitachse.werte { "\(Int($0.rounded()))" } }
        .accessibilityLabel("Gegessene minus verbrauchte Kalorien je Tag")
    }

    private func bewegungsdiagramm(_ bilanz: Energiebilanz) -> some View {
        Chart {
            ForEach(bilanz.tage) { tag in
                if let datum = Gewichtsverlauf.datum(tag.tag), let kcal = tag.bewegung {
                    BarMark(x: .value("Tag", datum, unit: .day), y: .value("kcal", kcal))
                        .foregroundStyle(Color.orte)
                        .cornerRadius(2)
                }
            }
            Auswahllinie(gewaehlt: gewaehlt)
        }
        .chartXSelection(value: $gewaehlt)
        .chartXScale(domain: bilanz.zeitraum ?? Zeitachse.leer)
        .chartXAxis { Zeitachse.marken }
        .chartYAxis { Zeitachse.werte { "\(Int($0.rounded()))" } }
        .accessibilityLabel("Kalorien durch Bewegung zu Fuß je Tag")
    }

    private func auswahl(_ bilanz: Energiebilanz) -> some View {
        let name = gewaehlt.map { Kalendertag.heute(jetzt: $0) }
        let tag = bilanz.tage.first { $0.tag == name }
        let punkt = tag == nil ? bilanz.prognose.tage.first { $0.tag == name } : nil
        return VStack(alignment: .leading, spacing: 2) {
            Text(gewaehlt?.formatted(date: .abbreviated, time: .omitted) ?? "Tag antippen für die Werte")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(gewaehlt == nil ? Color.text2 : Color.text)
            Text(zeile(tag, punkt))
                .font(.footnote)
                .foregroundStyle(Color.text2)
                .lineLimit(2, reservesSpace: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func zeile(_ tag: Energiebilanz.Tag?, _ punkt: Energiebilanz.Prognose.Punkt?) -> String {
        if let punkt {
            return "Prognose \(Gewichtstext.kg(punkt.kg)) (\(Gewichtstext.zahl(punkt.von)) bis \(Gewichtstext.zahl(punkt.bis)))"
        }
        guard let tag else { return gewaehlt == nil ? "Alle Diagramme zeigen dieselben Tage." : "keine Daten" }
        var teile: [String] = []
        if let kg = tag.kg {
            teile.append(Gewichtstext.kg(kg))
        } else if let mittel = tag.mittel {
            teile.append("Ø \(Gewichtstext.kg(mittel))")
        }
        if let gegessen = tag.gegessen {
            teile.append("gegessen \(Dauertext.ganzzahl(gegessen)) kcal")
        } else {
            teile.append("Essen nicht vollständig")
        }
        if let verbrauch = tag.verbrauch { teile.append("verbraucht \(Dauertext.ganzzahl(verbrauch)) kcal") }
        if let km = tag.km { teile.append("\(Dauertext.kilometer(km)) zu Fuß") }
        return teile.joined(separator: " · ")
    }

    // MARK: Wochen

    private func wochen(_ bilanz: Energiebilanz) -> some View {
        VStack(alignment: .leading, spacing: Abstand.kachel) {
            ueberschrift("Spiegelt sich das Essen im Gewicht?", "Veränderung je Woche in kg")
            if bilanz.wochen.contains(where: { $0.erwartet != nil || $0.gemessen != nil }) {
                wochendiagramm(bilanz)
                    .frame(height: 200)
            }
            Text(bilanz.richtungText)
                .font(.subheadline)
                .foregroundStyle(Color.text)
            Text("Das Gewicht hinkt nach: Verglichen wird, was du in einer Woche gegessen hast, mit der Waage 4 Tage später.")
                .font(.footnote)
                .foregroundStyle(Color.text2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche()
    }

    private func wochendiagramm(_ bilanz: Energiebilanz) -> some View {
        // Bei vielen Wochen nur jede zweite oder dritte beschriften.
        let schritt = max(1, (bilanz.wochen.count + 4) / 5)
        let beschriftet = bilanz.wochen.indices.filter { $0 % schritt == 0 }.map { wochenname(bilanz.wochen[$0]) }
        return Chart {
            ForEach(bilanz.wochen) { woche in
                if let erwartet = woche.erwartet {
                    balken(woche, erwartet, Self.ausEssen)
                }
                if let gemessen = woche.gemessen {
                    balken(woche, gemessen, Self.waage)
                }
            }
            RuleMark(y: .value("kg", 0))
                .foregroundStyle(Color.text3)
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartForegroundStyleScale([Self.ausEssen: Color.essen, Self.waage: Color.gesundheit])
        .chartXScale(domain: bilanz.wochen.map { wochenname($0) })
        .chartLegend(position: .top, alignment: .leading)
        .chartXAxis { AxisMarks(values: beschriftet) }
        .chartYAxis { Zeitachse.werte { Gewichtstext.zahl($0) } }
        .accessibilityLabel("Erwartete und gemessene Veränderung des Gewichts je Woche")
    }

    private func balken(_ woche: Energiebilanz.Woche, _ kg: Double, _ reihe: String) -> some ChartContent {
        BarMark(x: .value("Woche", wochenname(woche)), y: .value("kg", kg))
            .foregroundStyle(by: .value("Reihe", reihe))
            .position(by: .value("Reihe", reihe))
            .cornerRadius(3)
    }

    /// „3.12.“, der erste Essenstag der Woche.
    private func wochenname(_ woche: Energiebilanz.Woche) -> String {
        let teile = woche.von.split(separator: "-").compactMap { Int($0) }
        return teile.count == 3 ? "\(teile[2]).\(teile[1])." : woche.von
    }

    // MARK: Weiter

    private var wege: some View {
        HStack(spacing: Abstand.kachel) {
            NavigationLink {
                GewichtView().alsUnterseite()
            } label: {
                Textwidget(name: "Gewicht", text: "Messungen", symbol: "scalemass", farbe: .gesundheit)
            }
            NavigationLink {
                KalorienView().alsUnterseite()
            } label: {
                Textwidget(name: "Kalorien", text: "Ziel, Angaben", symbol: "target", farbe: .essen)
            }
        }
        .buttonStyle(.plain)
    }

    private func erklaerung(_ bilanz: Energiebilanz) -> some View {
        VStack(alignment: .leading, spacing: Abstand.eng) {
            Text("So wird gerechnet")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.text)
            if let kcal = bilanz.verbrauch.kcal {
                Text(verbrauchText(kcal, gemessen: bilanz.verbrauch.quelle == "gemessen"))
            }
            Text("7.700 kcal entsprechen etwa 1 kg. Es zählen nur Tage mit mindestens zwei Mahlzeiten und Tage, bei denen du unter „Essen“ bestätigt hast, dass es alles war. Wasser lässt das Gewicht von Tag zu Tag um 1 bis 2 kg schwanken, und Kalorien aus Fotos sind selbst Schätzungen. Radfahren, Krafttraining und Schwimmen fehlen in der Bewegung.")
            Text("Eine Schätzung, keine medizinische Beratung.")
        }
        .font(.footnote)
        .foregroundStyle(Color.text2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .alsFlaeche()
    }

    private func verbrauchText(_ kcal: Double, gemessen: Bool) -> String {
        let wert = "\(Dauertext.ganzzahl(kcal)) kcal"
        if gemessen {
            return "Dein Verbrauch liegt bei etwa \(wert) am Tag, zurückgerechnet aus Essen und Gewicht der letzten 4 Wochen."
        }
        return "Dein Verbrauch ist mit \(wert) am Tag aus der Formel geschätzt. Nach 14 vollständig erfassten Tagen "
            + "und genug Messungen zählt dein eigener Wert."
    }

    // MARK: Laden

    private func laden() async {
        gewaehlt = nil
        let tage = self.tage
        if zustand.demo {
            bilanz = Energiebilanz.demo(tage: tage)
            return
        }
        let bis = zustand.rueckblickBis
        let merkname = Zeitraum.merkname("bilanz-\(tage)", bis: bis)
        do {
            let neu = try await zustand.api().lesen(Energiebilanz.self, "GET",
                                                    Zeitraum.pfad("/api/koerper/bilanz?tage=\(tage)", bis: bis))
            schlange.merken(neu, als: merkname)
            guard tage == self.tage else { return }
            bilanz = neu
            standVon = nil
            fehler = nil
        } catch {
            if Task.isCancelled || tage != self.tage { return }
            if let (alt, wann) = schlange.gemerkt(Energiebilanz.self, merkname) {
                bilanz = alt
                standVon = wann
            } else {
                bilanz = nil
                fehler = Api.text(error)
            }
        }
    }
}
