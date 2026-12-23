import SwiftUI

/// GET /api/app/heute, nur die Teile für den Überblick.
struct Tagesueberblick: Codable, Equatable {
    struct Uebersicht: Codable, Equatable {
        struct Schlaf: Codable, Equatable {
            var minuten: Double?
        }

        var schritte: Double?
        var strecke: Double?
        var stockwerke: Double?
        var pcMinuten: Double?
        var schlaf: Schlaf?

        enum CodingKeys: String, CodingKey {
            case schritte, stockwerke, schlaf
            case strecke = "strecke_km"
            case pcMinuten = "pc_minuten"
        }
    }

    struct Essen: Codable, Equatable {
        struct Ziel: Codable, Equatable {
            var kcal: Double
            var gegessen: Double?

            enum CodingKeys: String, CodingKey {
                case kcal
                case gegessen = "gegessen_kcal"
            }
        }

        var tag: String?
        var anzahl: Int?
        var summe: Naehrwerte?
        var ziel: Ziel?
    }

    struct Koerper: Codable, Equatable {
        struct Gewicht: Codable, Equatable {
            var kg: Double
            var tag: String?
        }

        var gewicht: Gewicht?
    }

    struct Vorhersage: Codable, Equatable {
        struct Tag: Codable, Equatable {
            var tempMin: Double?
            var tempMax: Double?
            var regen: Double?

            enum CodingKeys: String, CodingKey {
                case tempMin = "temp_min"
                case tempMax = "temp_max"
                case regen = "regen_wahrscheinlichkeit"
            }

            /// „5 bis 14 °C · Regen 20 %“
            var text: String? {
                guard let tempMin, let tempMax else { return nil }
                var text = "\(Int(tempMin.rounded())) bis \(Int(tempMax.rounded())) °C"
                if let regen { text += " · Regen \(Int(regen.rounded())) %" }
                return text
            }
        }

        var heute: Tag?
    }

    var tag: String
    var uebersicht: Uebersicht?
    var essen: Essen?
    var koerper: Koerper?
    /// Nur für den heutigen Tag: der Rest des Tages.
    var vorhersage: Vorhersage?
}

enum Dauertext {
    /// „9 h 40 min“, „45 min“.
    static func minuten(_ minuten: Double) -> String {
        let ganz = Int(minuten.rounded())
        if ganz < 60 { return "\(ganz) min" }
        return ganz % 60 == 0 ? "\(ganz / 60) h" : "\(ganz / 60) h \(ganz % 60) min"
    }

    static func kilometer(_ km: Double) -> String {
        String(format: "%.1f km", km).replacingOccurrences(of: ".", with: ",")
    }

    static func ganzzahl(_ wert: Double) -> String {
        // Mit Tausenderpunkt wie im Dashboard: 9.151
        let zahl = Int(wert.rounded())
        guard zahl >= 1000 else { return "\(zahl)" }
        return "\(zahl / 1000).\(String(format: "%03d", zahl % 1000))"
    }

    /// „2 Einträge warten auf den Server · 1 wird geschätzt“
    static func wartend(eintraege: Int, analysen: Int) -> String {
        var teile: [String] = []
        if eintraege == 1 { teile.append("1 Eintrag wartet auf den Server") }
        if eintraege > 1 { teile.append("\(eintraege) Einträge warten auf den Server") }
        if analysen == 1 { teile.append("1 wird geschätzt") }
        if analysen > 1 { teile.append("\(analysen) werden geschätzt") }
        return teile.isEmpty ? "Im Tab Essen braucht etwas deinen Blick" : teile.joined(separator: " · ")
    }
}

/// Der Hauptbildschirm: der Tag auf einen Blick, möglichst ohne Scrollen, und unten in Daumenreichweite Essen erfassen.
struct HeuteView: View {
    @EnvironmentObject private var zustand: AppZustand
    @ObservedObject private var schlange = Warteschlange.shared
    @State private var tag: Tagesueberblick?
    /// Die 7 Tage bis zum angezeigten, für die kleinen Verläufe.
    @State private var woche: Tagesverlauf?
    @State private var bilanz: Energiebilanz?
    @State private var traegtGewichtEin = false
    @State private var standVon: Date?
    @State private var fehler: String?

    /// Der angezeigte Tag, für alle Tabs derselbe. Erfasst wird immer jetzt.
    private var gewaehlt: String { zustand.tagauswahl.tag(heute: Kalendertag.heute()) }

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
                    if !schlange.eintraege.isEmpty || schlange.analysen.contains(where: \.laeuft) {
                        Label(Dauertext.wartend(eintraege: schlange.eintraege.count,
                                                analysen: schlange.analysen.filter(\.laeuft).count),
                              systemImage: "tray.and.arrow.up")
                            .font(.footnote)
                            .foregroundStyle(Color.text2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let tag {
                        NavigationLink {
                            KalorienView().alsUnterseite()
                        } label: {
                            Kalorienwidget(essen: tag.essen, leerText: gewaehlt == Kalendertag.heute()
                                           ? "Heute ist noch nichts eingetragen." : "An diesem Tag ist nichts eingetragen.")
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(!zustand.demo)
                        if let bilanz, bilanz.hatGewicht {
                            NavigationLink {
                                EnergieView().alsUnterseite()
                            } label: {
                                Gewichtswidget(bilanz: bilanz)
                            }
                            .buttonStyle(.plain)
                        }
                        LazyVGrid(columns: spalten, spacing: Abstand.kachel) {
                            ForEach(kennzahlen(tag)) { kennzahl in
                                NavigationLink {
                                    KennzahlView(kennzahl: kennzahl)
                                        .alsUnterseite()
                                } label: {
                                    Kennzahlwidget(kennzahl: kennzahl, wert: tageswert(kennzahl, tag).map(kennzahl.text) ?? "–",
                                                   zusatz: schnittText(kennzahl), verlauf: wochenwerte(kennzahl, tag))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if let wetter = tag.vorhersage?.heute?.text {
                            Textwidget(name: "Wetter, Rest des Tages", text: wetter, symbol: "cloud.sun", farbe: .wetter,
                                       oeffnet: false)
                        }
                        if let standVon {
                            Text("Server nicht erreichbar. Stand von \(standVon.formatted(date: .abbreviated, time: .shortened)).")
                                .font(.footnote)
                                .foregroundStyle(Color.text2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if let fehler {
                        Label(fehler, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.warnung)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ProgressView()
                            .padding(.top, 24)
                    }
                }
                .padding(.horizontal, Abstand.rand)
                .padding(.vertical, Abstand.kachel)
            }
            .background(Color.grund)
            // Erfassen sitzt unten direkt über der Tab-Leiste, damit der Daumen den Foto-Knopf mit einer Hand erreicht.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: Abstand.eng) {
                    Erfassen(umfang: .foto)
                    // Gewicht ist seltener als Essen: ein kleiner Knopf neben dem großen.
                    Button {
                        traegtGewichtEin = true
                    } label: {
                        Image(systemName: "scalemass")
                            .font(.headline)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(zustand.demo)
                    .accessibilityLabel("Gewicht eintragen")
                }
                    .padding(.horizontal, Abstand.rand)
                    .padding(.vertical, Abstand.eng)
                    .background(Color.grund)
            }
            .navigationTitle(Kalendertag.name(gewaehlt, heute: Kalendertag.heute()))
            .navigationBarTitleDisplayMode(.inline)
            // In der Titelleiste statt im Inhalt: Die Seite soll möglichst ohne Scrollen auskommen.
            .toolbar {
                ToolbarItem(placement: .principal) {
                    TagWahl(tag: zustand.tagBinding(heute: Kalendertag.heute()), heute: Kalendertag.heute(), schlicht: true)
                        .frame(width: 260)
                }
            }
            .sheet(isPresented: $traegtGewichtEin) {
                GewichtBlatt(vorschlag: tag?.koerper?.gewicht?.kg)
            }
            .refreshable {
                await schlange.senden(alle: true)
                await laden()
                await verlaufLaden()
            }
            .task(id: gewaehlt) { await laden() }
            .task(id: gewaehlt) { await verlaufLaden() }
            .onChange(of: schlange.neuesAmServer) {
                Task {
                    await laden()
                    await verlaufLaden()
                }
            }
        }
    }

    /// Kacheln mit einem Wert an diesem Tag oder in der Woche davor. Was es gar nicht gibt, nimmt keinen Platz weg.
    private func kennzahlen(_ tag: Tagesueberblick) -> [Kennzahl] {
        [Kennzahl.schritte, .schlaf, .strecke, .stockwerke, .pcZeit].filter {
            tageswert($0, tag) != nil || woche?.schnitt($0) != nil
        }
    }

    private func tageswert(_ kennzahl: Kennzahl, _ tag: Tagesueberblick) -> Double? {
        switch kennzahl {
        case .schritte: return tag.uebersicht?.schritte
        case .strecke: return tag.uebersicht?.strecke
        case .stockwerke: return tag.uebersicht?.stockwerke
        case .schlaf: return tag.uebersicht?.schlaf?.minuten
        case .pcZeit:
            guard let minuten = tag.uebersicht?.pcMinuten, minuten > 0 else { return nil }
            return minuten
        case .gehtempo, .schrittlaenge: return nil
        }
    }

    /// Die letzten 7 Tage bis zum angezeigten. Der letzte Wert kommt aus der Übersicht, damit Zahl und Säule passen.
    private func wochenwerte(_ kennzahl: Kennzahl, _ tag: Tagesueberblick) -> [Double?] {
        let davor: [Double?] = (woche?.tage ?? []).dropLast().map { kennzahl.wert($0) }
        let fehlend: [Double?] = Array(repeating: nil, count: max(0, 6 - davor.count))
        return fehlend + davor + [tageswert(kennzahl, tag)]
    }

    private func schnittText(_ kennzahl: Kennzahl) -> String {
        guard let schnitt = woche?.schnitt(kennzahl) else { return "noch kein Vergleich" }
        return "Ø 7 Tage \(kennzahl.text(schnitt.wert))"
    }

    /// Verlauf der Woche und Gewicht. Fehlt etwas davon, bleibt die Übersicht trotzdem stehen.
    private func verlaufLaden() async {
        if zustand.demo {
            woche = Tagesverlauf.demo(tage: 7)
            bilanz = Energiebilanz.demo(tage: 30)
            return
        }
        let gewaehlt = self.gewaehlt
        if woche?.bis != gewaehlt { woche = nil }
        if bilanz?.bis != gewaehlt { bilanz = nil }
        let neueWoche = await holen(Tagesverlauf.self, "/api/dashboard/verlauf?tage=7&bis=\(gewaehlt)", "woche-\(gewaehlt)")
        guard !Task.isCancelled, gewaehlt == self.gewaehlt else { return }
        withAnimation(.snappy) { woche = neueWoche }
        let neueBilanz = await holen(Energiebilanz.self, "/api/koerper/bilanz?tage=30&bis=\(gewaehlt)", "bilanz-\(gewaehlt)")
        guard !Task.isCancelled, gewaehlt == self.gewaehlt else { return }
        withAnimation(.snappy) { bilanz = neueBilanz }
    }

    /// Vom Server, sonst der gemerkte Stand.
    private func holen<T: Codable>(_ typ: T.Type, _ pfad: String, _ merkname: String) async -> T? {
        if let neu = try? await zustand.api().lesen(typ, "GET", pfad) {
            schlange.merken(neu, als: merkname)
            return neu
        }
        return schlange.gemerkt(typ, merkname)?.0
    }

    private func laden() async {
        if zustand.demo {
            tag = Tagesueberblick(
                tag: "Demo",
                uebersicht: .init(schritte: 6240, strecke: 4.6, stockwerke: 8, pcMinuten: 95, schlaf: .init(minuten: 452)),
                essen: .init(tag: "Demo", anzahl: 2, summe: Naehrwerte(kcal: 789, eiweiss: 24.5, kohlenhydrate: 137, fett: 12.7),
                             ziel: .init(kcal: 2100, gegessen: 789)),
                koerper: nil)
            return
        }
        let gewaehlt = self.gewaehlt
        // Heute ohne Datum: Dann zeigt der Server beim Essen bis 4 Uhr früh noch den Vortag.
        let istHeute = gewaehlt == Kalendertag.heute()
        let merkname = istHeute ? "heute" : "heute-\(gewaehlt)"
        // Nie die Werte eines anderen Tages unter dem neuen Datum zeigen.
        if tag?.tag != gewaehlt {
            tag = nil
            standVon = nil
            fehler = nil
        }
        do {
            let neu = try await zustand.api().lesen(Tagesueberblick.self, "GET",
                                                    istHeute ? "/api/app/heute" : "/api/app/heute?tag=\(gewaehlt)")
            schlange.merken(neu, als: merkname)
            guard gewaehlt == self.gewaehlt else { return }
            tag = neu
            standVon = nil
            fehler = nil
        } catch {
            if Task.isCancelled || gewaehlt != self.gewaehlt { return }
            if let (alt, wann) = schlange.gemerkt(Tagesueberblick.self, merkname) {
                tag = alt
                standVon = wann
            } else {
                fehler = Api.text(error)
            }
        }
    }
}

/// Für die Einstellungen: Name und Version des Servers und ob die Fotoanalyse bereit ist.
struct ServerAuskunft: View {
    @EnvironmentObject private var zustand: AppZustand
    @State private var info: Info?
    @State private var fehler: String?

    var body: some View {
        Group {
            if let info {
                LabeledContent("Name", value: info.name)
                LabeledContent("Version", value: info.version)
                LabeledContent("Fotoanalyse", value: info.claude?.bereit == true ? "bereit" : "nicht bereit")
            } else if let fehler {
                Label(fehler, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Color.warnung)
            } else {
                LabeledContent("Server", value: "wird abgefragt …")
            }
        }
        .task {
            do {
                info = try await zustand.api().lesen(Info.self, "GET", "/api/info")
                fehler = nil
            } catch {
                if Task.isCancelled { return }
                fehler = Api.text(error)
            }
        }
    }
}
