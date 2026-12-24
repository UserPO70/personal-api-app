import Charts
import SwiftUI

/// Zeiträume, die am gewählten Tag enden. Ohne `bis` enden sie am letzten Tag mit Daten.
enum Zeitraum {
    static func pfad(_ pfad: String, bis: String?) -> String {
        bis.map { "\(pfad)&bis=\($0)" } ?? pfad
    }

    static func merkname(_ name: String, bis: String?) -> String {
        bis.map { "\(name)-\($0)" } ?? name
    }
}

/// Der Tab „Auswertungen“: Kacheln mit kleinem Verlauf. Jede führt zur Kennzahl mit großem Diagramm.
struct AuswertungenView: View {
    @EnvironmentObject private var zustand: AppZustand
    @ObservedObject private var schlange = Warteschlange.shared
    @State private var bilanz: Energiebilanz?
    @State private var verlauf: Tagesverlauf?
    /// Bis zu welchem Tag `bilanz` und `verlauf` reichen, nil = heute.
    @State private var bilanzBis: String?
    @State private var verlaufBis: String?
    @State private var standVon: Date?
    @State private var fehler: String?

    private static let tage = 30
    private let spalten = [GridItem(.flexible(), spacing: Abstand.kachel), GridItem(.flexible(), spacing: Abstand.kachel)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Abstand.kachel) {
                    if zustand.demo {
                        Label("Demo: ausgedachte Daten, kein Server", systemImage: "theatermasks")
                            .font(.footnote)
                            .foregroundStyle(Color.text2)
                    }
                    NavigationLink {
                        EnergieView().alsUnterseite()
                    } label: {
                        if let bilanz {
                            Gewichtswidget(bilanz: bilanz)
                        } else {
                            Textwidget(name: "Gewicht und Kalorien", text: "Verlauf, Bilanz und Prognose",
                                       symbol: "scalemass", farbe: .gesundheit)
                        }
                    }
                    if let verlauf {
                        kacheln(verlauf)
                    } else if let fehler {
                        Label(fehler, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.warnung)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ProgressView()
                            .padding(.vertical, Abstand.abschnitt)
                    }
                    NavigationLink {
                        RueckblickView().alsUnterseite()
                    } label: {
                        Textwidget(name: "Rückblick", text: "Woche oder Monat im Vergleich", symbol: "calendar")
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Abstand.rand)
                .padding(.vertical, Abstand.kachel)
            }
            .background(Color.grund)
            .mitTagWahl("Auswertungen")
            .refreshable {
                await laden()
                await bilanzLaden()
            }
            .task(id: zustand.rueckblickBis) { await laden() }
            .task(id: zustand.rueckblickBis) { await bilanzLaden() }
        }
    }

    @ViewBuilder
    private func kacheln(_ verlauf: Tagesverlauf) -> some View {
        let vorhanden = Kennzahl.allCases.filter { verlauf.schnitt($0) != nil }
        if vorhanden.isEmpty {
            Text("In diesen \(Self.tage) Tagen gibt es keine Daten zu Gesundheit oder PC-Zeit.")
                .foregroundStyle(Color.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LazyVGrid(columns: spalten, spacing: Abstand.kachel) {
                ForEach(vorhanden) { kennzahl in
                    NavigationLink {
                        KennzahlView(kennzahl: kennzahl).alsUnterseite()
                    } label: {
                        kachel(kennzahl, verlauf)
                    }
                }
            }
            Text(fusszeile)
                .font(.footnote)
                .foregroundStyle(Color.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func kachel(_ kennzahl: Kennzahl, _ verlauf: Tagesverlauf) -> some View {
        let schnitt = verlauf.schnitt(kennzahl).map { "Ø \(kennzahl.text($0.wert))" }
        let woche = verlauf.letzteWoche(kennzahl).map { "\(wochenname) \(kennzahl.text($0))" }
        return Kennzahlwidget(kennzahl: kennzahl, wert: schnitt ?? "–", zusatz: woche ?? "\(wochenname) keine Daten",
                              verlauf: verlauf.tage.map { kennzahl.wert($0) })
    }

    private var wochenname: String { zustand.rueckblickBis == nil ? "letzte 7 Tage" : "7 Tage bis dahin" }

    private var fusszeile: String {
        var text = "Durchschnitt der letzten \(Self.tage) Tage, gerechnet nur über Tage mit Daten."
        if let bis = zustand.rueckblickBis {
            text = "Durchschnitt der \(Self.tage) Tage bis \(Kalendertag.name(bis, heute: Kalendertag.heute())), "
                + "gerechnet nur über Tage mit Daten."
        }
        if let standVon {
            text += " Server nicht erreichbar. Stand von \(standVon.formatted(date: .abbreviated, time: .shortened))."
        }
        return text
    }

    private func bilanzLaden() async {
        if zustand.demo {
            bilanz = Energiebilanz.demo(tage: 60)
            return
        }
        // Derselbe Zeitraum wie auf der Seite dahinter, damit sie auch ohne Server etwas zeigt.
        let bis = zustand.rueckblickBis
        let merkname = Zeitraum.merkname("bilanz-60", bis: bis)
        if bis != bilanzBis {
            bilanz = nil
            bilanzBis = bis
        }
        let neu = try? await zustand.api().lesen(Energiebilanz.self, "GET", Zeitraum.pfad("/api/koerper/bilanz?tage=60", bis: bis))
        if let neu { schlange.merken(neu, als: merkname) }
        guard !Task.isCancelled, bis == zustand.rueckblickBis else { return }
        if let neu {
            bilanz = neu
        } else if bilanz == nil {
            bilanz = schlange.gemerkt(Energiebilanz.self, merkname)?.0
        }
    }

    private func laden() async {
        if zustand.demo {
            verlauf = Tagesverlauf.demo(tage: Self.tage)
            return
        }
        let bis = zustand.rueckblickBis
        let merkname = Zeitraum.merkname("verlauf-\(Self.tage)", bis: bis)
        // Nie die Werte eines anderen Zeitraums unter dem neuen Datum zeigen.
        if bis != verlaufBis {
            verlauf = nil
            standVon = nil
            fehler = nil
            verlaufBis = bis
        }
        do {
            let neu = try await zustand.api().lesen(Tagesverlauf.self, "GET",
                                                    Zeitraum.pfad("/api/dashboard/verlauf?tage=\(Self.tage)", bis: bis))
            schlange.merken(neu, als: merkname)
            guard bis == zustand.rueckblickBis else { return }
            verlauf = neu
            standVon = nil
            fehler = nil
        } catch {
            if Task.isCancelled || bis != zustand.rueckblickBis { return }
            if let (alt, wann) = schlange.gemerkt(Tagesverlauf.self, merkname) {
                verlauf = alt
                standVon = wann
            } else {
                fehler = Api.text(error)
            }
        }
    }
}

/// Eine Kennzahl im Verlauf: ein Satz dazu, Säulen je Tag und die Linie über 7 Tage. Bei der PC-Zeit auch,
/// womit und an welchen Rechnern.
struct KennzahlView: View {
    let kennzahl: Kennzahl

    @EnvironmentObject private var zustand: AppZustand
    @ObservedObject private var schlange = Warteschlange.shared
    @State private var tage = 30
    @State private var verlauf: Tagesverlauf?
    @State private var pc: PcKategorien?
    @State private var standVon: Date?
    @State private var fehler: String?
    @State private var gewaehlt: Date?

    var body: some View {
        AppListe {
            Section {
                Picker("Zeitraum", selection: $tage) {
                    Text("30 Tage").tag(30)
                    Text("90 Tage").tag(90)
                    Text("1 Jahr").tag(365)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if let verlauf {
                diagramm(verlauf)
                if kennzahl == .pcZeit, let pc {
                    pcTeile(pc)
                }
            } else if let fehler {
                Section {
                    Label(fehler, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.warnung)
                }
            } else {
                Section { ProgressView() }
            }
        }
        .navigationTitle(kennzahl.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await laden() }
        .task(id: tage) { await laden() }
    }

    // MARK: Diagramm

    @ViewBuilder
    private func diagramm(_ verlauf: Tagesverlauf) -> some View {
        Section {
            if let schnitt = verlauf.schnitt(kennzahl) {
                Text(verlauf.trend(kennzahl)?.vergleich?.text ?? kennzahl.schnittText(schnitt))
                    .font(.subheadline)
                // Über dem Diagramm, damit die Hand den Wert beim Antippen nicht verdeckt.
                LabeledContent(gewaehlt.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "Tag antippen",
                               value: gewaehlt.map { wertText(am: $0, verlauf) } ?? "")
                    .font(.subheadline)
                    .foregroundStyle(gewaehlt == nil ? Color.text2 : Color.text)
                Chart {
                    ForEach(verlauf.tage) { tag in
                        if let datum = Gewichtsverlauf.datum(tag.tag), let wert = kennzahl.wert(tag) {
                            if kennzahl.jeTag {
                                BarMark(x: .value("Tag", datum, unit: .day), y: .value(kennzahl.name, kennzahl.imDiagramm(wert)))
                                    .foregroundStyle(kennzahl.farbe.opacity(0.35))
                                    .cornerRadius(tage > 90 ? 0 : 3)
                            } else {
                                // Tempo und Schrittlänge schwanken nur wenig: Punkte auf einer Achse nah an den Werten.
                                PointMark(x: .value("Tag", datum, unit: .day), y: .value(kennzahl.name, kennzahl.imDiagramm(wert)))
                                    .symbolSize(tage > 90 ? 12 : 30)
                                    .foregroundStyle(kennzahl.farbe.opacity(0.45))
                            }
                        }
                    }
                    ForEach(verlauf.linie(kennzahl)) { punkt in
                        if let datum = Gewichtsverlauf.datum(punkt.tag) {
                            LineMark(x: .value("Tag", datum, unit: .day),
                                     y: .value("Mittel über 7 Tage", kennzahl.imDiagramm(punkt.wert)),
                                     series: .value("Stück", punkt.stueck))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .foregroundStyle(kennzahl.farbe)
                        }
                    }
                    if let gewaehlt {
                        RuleMark(x: .value("Tag", gewaehlt, unit: .day))
                            .foregroundStyle(Color.text3)
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartXSelection(value: $gewaehlt)
                .chartYScale(domain: verlauf.achse(kennzahl))
                .chartXAxis {
                    AxisMarks(preset: .aligned, values: .automatic(desiredCount: 4))
                }
                .chartYAxisLabel(kennzahl.achse)
                .frame(height: 220)
                .padding(.vertical, Abstand.winzig)
                .accessibilityLabel("\(kennzahl.name) je Tag, \(tage) Tage")
            } else {
                Text("In diesen \(tage) Tagen gibt es dazu keine Daten.")
                    .foregroundStyle(Color.text2)
            }
        } footer: {
            Text(fusszeile(verlauf))
        }
    }

    private func fusszeile(_ verlauf: Tagesverlauf) -> String {
        var text = kennzahl.jeTag ? "Säulen sind einzelne Tage" : "Punkte sind einzelne Tage"
        text += verlauf.linie(kennzahl).isEmpty ? "." : ", die Linie ist das Mittel über 7 Tage."
        text += " Tage ohne Daten bleiben leer und zählen nicht als 0."
        if let bis = zustand.rueckblickBis {
            text += " Zeitraum bis \(Kalendertag.name(bis, heute: Kalendertag.heute())), wie oben auf den Tabs gewählt."
        }
        if let standVon {
            text += " Server nicht erreichbar. Stand von \(standVon.formatted(date: .abbreviated, time: .shortened))."
        }
        return text
    }

    /// Der Wert des angetippten Tages, oder dass es keinen gibt.
    private func wertText(am datum: Date, _ verlauf: Tagesverlauf) -> String {
        let kalender = Calendar.current
        let tag = verlauf.tage.first { eintrag in
            Gewichtsverlauf.datum(eintrag.tag).map { kalender.isDate($0, inSameDayAs: datum) } ?? false
        }
        guard let tag, let wert = kennzahl.wert(tag) else { return "keine Daten" }
        return kennzahl.text(wert)
    }

    // MARK: PC-Zeit

    @ViewBuilder
    private func pcTeile(_ pc: PcKategorien) -> some View {
        if !pc.kategorien.isEmpty {
            Section("Womit") {
                ForEach(pc.kategorien) { kategorie in
                    LabeledContent {
                        Text(Dauertext.minuten(kategorie.minuten))
                            .monospacedDigit()
                    } label: {
                        Text(kategorie.name)
                        if let anteil = kategorie.anteil {
                            Text("\(Int(anteil.rounded())) %")
                        }
                    }
                }
            }
        }
        if pc.geraete.count > 1 {
            Section("Rechner") {
                ForEach(pc.geraete) { geraet in
                    LabeledContent {
                        Text(Dauertext.minuten(geraet.minuten))
                            .monospacedDigit()
                    } label: {
                        Text(geraet.name)
                    }
                }
            }
        }
        if !pc.spiele.isEmpty {
            Section("Spiele") {
                ForEach(pc.spiele) { spiel in
                    LabeledContent {
                        Text(Dauertext.minuten(spiel.minuten))
                            .monospacedDigit()
                    } label: {
                        Text(spiel.name)
                        if let tage = spiel.tage {
                            Text(tage == 1 ? "an 1 Tag" : "an \(tage) Tagen")
                        }
                    }
                }
            }
        }
    }

    // MARK: Laden

    private func laden() async {
        gewaehlt = nil
        if zustand.demo {
            verlauf = Tagesverlauf.demo(tage: tage)
            pc = kennzahl == .pcZeit ? PcKategorien.demo : nil
            return
        }
        let bis = zustand.rueckblickBis
        let merkname = Zeitraum.merkname("verlauf-\(tage)", bis: bis)
        do {
            let neu = try await zustand.api().lesen(Tagesverlauf.self, "GET",
                                                    Zeitraum.pfad("/api/dashboard/verlauf?tage=\(tage)", bis: bis))
            verlauf = neu
            standVon = nil
            fehler = nil
            schlange.merken(neu, als: merkname)
        } catch {
            if Task.isCancelled { return }
            if let (alt, wann) = schlange.gemerkt(Tagesverlauf.self, merkname) {
                verlauf = alt
                standVon = wann
            } else {
                verlauf = nil
                fehler = Api.text(error)
            }
        }
        guard kennzahl == .pcZeit else { return }
        do {
            let neu = try await zustand.api().lesen(PcKategorien.self, "GET",
                                                    Zeitraum.pfad("/api/pc/kategorien?tage=\(tage)", bis: bis))
            pc = neu
            schlange.merken(neu, als: Zeitraum.merkname("pc-\(tage)", bis: bis))
        } catch {
            if Task.isCancelled { return }
            pc = schlange.gemerkt(PcKategorien.self, Zeitraum.merkname("pc-\(tage)", bis: bis))?.0
        }
    }
}
