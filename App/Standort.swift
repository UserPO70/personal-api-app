import CoreLocation
import Foundation

/// Ein Standortpunkt im Format von OwnTracks, wie der Server es bei `POST /api/owntracks` erwartet.
struct Standortpunkt: Codable, Equatable {
    var lat: Double
    var lon: Double
    /// Unix-Sekunden. Zwei Punkte in derselben Sekunde zählen am Server als einer.
    var tst: Int
    /// Genauigkeit in Metern.
    var acc: Int?
    /// Geschwindigkeit in km/h.
    var vel: Int?
    /// Höhe in Metern.
    var alt: Int?
    /// Richtung in Grad.
    var cog: Int?
    /// Auslöser: „v“ für einen von iOS erkannten Besuch (Ankunft oder Abfahrt).
    var t: String?
    /// Modus wie bei OwnTracks: 1 sparsam, 2 Fahrt.
    var m: Int?

    var json: [String: Any] {
        var inhalt: [String: Any] = ["_type": "location", "lat": lat, "lon": lon, "tst": tst]
        if let acc { inhalt["acc"] = acc }
        if let vel { inhalt["vel"] = vel }
        if let alt { inhalt["alt"] = alt }
        if let cog { inhalt["cog"] = cog }
        if let t { inhalt["t"] = t }
        if let m { inhalt["m"] = m }
        return inhalt
    }
}

/// Die Regeln der Aufzeichnung, ohne CoreLocation, damit sie sich testen lassen.
enum Standortregel {
    /// So viele Punkte gehen höchstens in eine Sendung.
    static let jeSendung = 500
    /// Mehr hebt die App nicht auf; die ältesten fallen dann weg.
    static let pufferHoechstens = 100_000
    /// Während einer Fahrt: frühestens nach so vielen Sekunden und Metern ein neuer Punkt.
    static let fahrtSekunden = 4.0
    static let fahrtMeter = 25.0
    /// Während einer Fahrt zählen nur Punkte, die mindestens so genau sind.
    static let fahrtGenauigkeit = 100.0
    /// Steht das iPhone so lange still, endet die Fahrt von selbst und das GPS geht aus. Fünf Minuten reichen für Ampel,
    /// Bahnübergang und die meisten Staus; steht es länger und geht es dann weiter, weckt der Kreis um den Halt die App,
    /// und es beginnt eine neue Fahrt.
    static let stillstand: TimeInterval = 5 * 60
    /// Als Bewegung während einer Fahrt zählt erst mehr als Gehtempo oder ein deutliches Stück Weg. Sonst hielte der Weg
    /// vom Parkplatz zur Tür das GPS weiter an.
    static let bewegungMeterProSekunde = 3.0
    static let bewegungMeter = 100.0
    /// Eine Fahrt endet spätestens nach dieser Zeit, falls das Beenden vergessen wird.
    static let fahrtHoechstens: TimeInterval = 8 * 3600

    static func aufnehmen(genauigkeit: Double, sekundenSeitLetztem: Double?, meterSeitLetztem: Double?,
                          fahrt: Bool) -> Bool {
        guard genauigkeit >= 0 else { return false }
        if let sekunden = sekundenSeitLetztem, sekunden < 1 { return false }
        guard fahrt else { return true }
        guard genauigkeit <= fahrtGenauigkeit else { return false }
        if let sekunden = sekundenSeitLetztem, sekunden < fahrtSekunden { return false }
        if let meter = meterSeitLetztem, meter < fahrtMeter { return false }
        return true
    }

    /// Ab diesem Tempo gilt eine Bewegung als Fahrt (Auto, aber auch Fahrrad und Bahn).
    static let fahrtempoKmh = 20.0
    /// Schneller ist ein Messfehler.
    static let hoechsttempoKmh = 250.0
    /// Kreis um den letzten Aufenthaltsort; beim Verlassen weckt iOS die App.
    static let zaunMeter = 150.0
    /// So lange misst die App nach dem Verlassen genau, ob daraus eine Fahrt wird.
    static let probeDauer: TimeInterval = 3 * 60
    /// Nach einer Probe ohne Fahrt frühestens dann die nächste, sonst liefe beim Spazieren dauernd das GPS.
    static let probePause: TimeInterval = 15 * 60
    /// Kürzer, wenn schon zwei grobe Punkte nach Fahrtempo aussehen.
    static let probePauseTempo: TimeInterval = 5 * 60
    /// Bewegt sich das iPhone in der Probe so lange kaum, war es kein Aufbruch (Ortssprung im Gebäude).
    static let probeRuhe: TimeInterval = 60
    static let probeRuheMeter = 50.0
    /// Nur so genaue Messungen können belegen, dass gerade gefahren wird.
    static let nachweisGenauigkeit = 50.0
    static let nachweisTempoGenauigkeit = 3.0
    /// Ältere Orte (iOS liefert beim Start oft noch einen gemerkten) sagen nichts über das Tempo jetzt.
    static let hoechstalter: TimeInterval = 30
    /// Von Hand beendet: So lange beginnt keine Fahrt von selbst.
    static let sperre: TimeInterval = 30 * 60
    /// Ungenauere Orte taugen nicht als Mitte des Kreises.
    static let zaunGenauigkeit = 500.0

    static func istFrisch(alter: TimeInterval) -> Bool {
        abs(alter) <= hoechstalter
    }

    /// Taugt die Messung als Beleg für eine Fahrt? In Gebäuden meldet iOS gelegentlich ein falsches Tempo.
    static func verlaesslich(genauigkeit: Double, tempoGenauigkeit: Double) -> Bool {
        genauigkeit >= 0 && genauigkeit <= nachweisGenauigkeit
            && tempoGenauigkeit >= 0 && tempoGenauigkeit <= nachweisTempoGenauigkeit
    }

    /// Radius des Kreises: bei grobem Ort größer, sonst läge das iPhone womöglich gleich außerhalb. `nil`: zu ungenau.
    static func zaunRadius(genauigkeit: Double) -> Double? {
        guard genauigkeit >= 0, genauigkeit <= zaunGenauigkeit else { return nil }
        return max(zaunMeter, 2 * genauigkeit)
    }

    /// Ein grober Ort, der zum bisherigen, engeren Kreis passt, verschiebt ihn nicht.
    static func zaunBehalten(meterVomZaun: Double, zaunRadius: Double, genauigkeit: Double) -> Bool {
        guard genauigkeit >= 0 else { return true }
        return 2 * genauigkeit > zaunRadius && meterVomZaun <= zaunRadius + genauigkeit
    }

    /// Tempo in km/h: gemessen, wenn das iPhone eines liefert und der Ort genau genug ist, sonst aus zwei Punkten
    /// gerechnet. `nil`, wenn sich nichts Verlässliches sagen lässt.
    static func tempo(gemessen: Double, genauigkeit: Double, genauigkeitVorher: Double = 0,
                      meter: Double?, sekunden: Double?) -> Double? {
        if gemessen >= 0, genauigkeit >= 0, genauigkeit <= fahrtGenauigkeit {
            return gemessen * 3.6
        }
        // Aus zwei Punkten nur, wenn sie weit genug auseinanderliegen, dass Messfehler keine Rolle spielen.
        guard let meter, let sekunden, sekunden >= 10, sekunden <= 900,
              genauigkeit >= 0, meter >= max(300, 2 * genauigkeit, 2 * genauigkeitVorher) else { return nil }
        return meter / sekunden * 3.6
    }

    static func istFahrtempo(_ kmh: Double?) -> Bool {
        guard let kmh else { return false }
        return kmh >= fahrtempoKmh && kmh <= hoechsttempoKmh
    }

    /// `weitester`: größter Abstand vom ersten genauen Ort der Probe, `nil` ohne genauen Ort.
    static func probeVorbei(seitBeginn: TimeInterval, weitester: Double? = nil) -> Bool {
        if let weitester, weitester < probeRuheMeter, seitBeginn >= probeRuhe { return true }
        return seitBeginn >= probeDauer
    }

    static func probeErlaubt(seitLetzter: TimeInterval, wegenTempo: Bool = false) -> Bool {
        seitLetzter >= (wegenTempo ? probePauseTempo : probePause)
    }

    /// `meterVomAnker`: Abstand zum Ort der letzten erkannten Bewegung. Bei grobem Ort muss er größer sein, sonst
    /// hielten Ortssprünge im Gebäude die Fahrt am Laufen.
    static func istBewegung(meterProSekunde: Double, meterVomAnker: Double?, genauigkeit: Double = 0) -> Bool {
        meterProSekunde > bewegungMeterProSekunde || (meterVomAnker ?? 0) > max(bewegungMeter, 2 * genauigkeit)
    }

    static func fahrtZuEnde(seitBewegung: TimeInterval, seitBeginn: TimeInterval) -> Bool {
        seitBewegung >= stillstand || seitBeginn >= fahrtHoechstens
    }

    /// Nach einem misslungenen Senden (unterwegs ist der Server nicht erreichbar): 5, 10, 20, höchstens 30 Minuten warten.
    static func wartezeit(fehlversuche: Int) -> TimeInterval {
        guard fehlversuche > 0 else { return 0 }
        return min(300 * pow(2, Double(min(fehlversuche - 1, 6))), 1800)
    }

    static func koerper(_ punkte: [Standortpunkt]) throws -> Data {
        try JSONSerialization.data(withJSONObject: punkte.map(\.json), options: [.sortedKeys])
    }
}

/// Belegt eine Fahrt: mehrere Messungen mit Fahrtempo hintereinander, zwischen denen das iPhone auch vorankommt.
/// Ein einzelner Ausreißer reicht nicht.
struct Fahrtnachweis {
    static let messungen = 3
    static let sekunden: TimeInterval = 10
    static let meter = 100.0
    /// Nach so langer Pause (Ampel) zählt es von vorn.
    static let luecke: TimeInterval = 60

    private var anzahl = 0
    private var beginn: Date?
    private var letzte: Date?
    private var lat = 0.0
    private var lon = 0.0

    /// Nimmt eine verlässliche Messung auf. `true`, sobald die Fahrt belegt ist.
    mutating func neu(kmh: Double?, zeit: Date, lat: Double, lon: Double) -> Bool {
        guard Standortregel.istFahrtempo(kmh) else { return false }
        if let beginn, let letzte, zeit.timeIntervalSince(letzte) <= Self.luecke {
            anzahl += 1
            self.letzte = zeit
            return anzahl >= Self.messungen && zeit.timeIntervalSince(beginn) >= Self.sekunden
                && Fahrtregel.abstand(self.lat, self.lon, lat, lon) >= Self.meter
        }
        anzahl = 1
        beginn = zeit
        letzte = zeit
        self.lat = lat
        self.lon = lon
        return false
    }
}

/// Zeichnet den Standort auf und schickt ihn an den eigenen Server. Ersetzt die OwnTracks-App.
/// Im Alltag sparsam (iOS meldet größere Ortswechsel und Besuche), während einer Fahrt genau.
@MainActor
final class Standort: NSObject, ObservableObject {
    static let shared = Standort()

    private enum Ablage {
        static let an = "standort-an"
        static let fahrtSeit = "standort-fahrt-seit"
        static let ohneAutomatik = "standort-ohne-automatik"
        static let bewegung = "standort-letzte-bewegung"
        static let vonSelbst = "standort-fahrt-von-selbst"
        static let sperreBis = "standort-sperre-bis"
    }

    private static let zaun = "letzter-ort"

    /// Was iOS erlaubt hat, für die Anzeige.
    enum Erlaubnis {
        case offen, immer, nurBeimVerwenden, abgelehnt
    }

    @Published private(set) var an = UserDefaults.standard.bool(forKey: Ablage.an)
    @Published private(set) var erlaubnis = Erlaubnis.offen
    @Published private(set) var fahrtSeit: Date?
    /// Fahrten selbst erkennen (ohne Kurzbefehl-Automation).
    @Published var automatisch = !UserDefaults.standard.bool(forKey: Ablage.ohneAutomatik) {
        didSet {
            UserDefaults.standard.set(!automatisch, forKey: Ablage.ohneAutomatik)
            sperren(bis: nil)
            if !automatisch {
                probeBeenden()
                if UserDefaults.standard.bool(forKey: Ablage.vonSelbst) { fahrtBeenden(grund: "Erkennung ausgeschaltet") }
            }
        }
    }
    /// Von Hand beendet: Bis dahin beginnt keine Fahrt von selbst.
    @Published private(set) var sperreBis: Date?
    /// Läuft gerade die kurze genaue Messung, ob aus dem Aufbruch eine Fahrt wird?
    @Published private(set) var probeSeit: Date?
    @Published private(set) var wartend = 0
    @Published private(set) var zuletztGesendet: Date?
    @Published private(set) var fehler: String?

    private let dienst = CLLocationManager()
    private let datei: URL
    private var puffer: [Standortpunkt] = []
    private var ungesichert = 0
    private var letzterOrt: CLLocation?
    /// Der vorige Ort von iOS, auch wenn er nicht gespeichert wurde: für das Tempo.
    private var vorigerOrt: CLLocation?
    private var letzteProbe = Date.distantPast
    /// Wo das iPhone vor dem Aufbruch war: Start der Fahrt im Fahrtenbuch.
    private var abfahrtsort: CLLocation?
    private var anker: CLLocation?
    private var letzteBewegung = Date()
    private var bewegungGesichert = Date.distantPast
    private var nachweis = Fahrtnachweis()
    /// Erster genauer Ort der Probe und der größte Abstand davon.
    private var probenort: CLLocation?
    private var probeWeitester: Double?
    private var sendet = false
    private var fehlversuche = 0
    private var naechsterVersuch = Date.distantPast

    override init() {
        datei = Warteschlange.shared.ordner.appendingPathComponent("standort.json")
        super.init()
        if let daten = try? Data(contentsOf: datei),
           let alt = try? JSONDecoder().decode([Standortpunkt].self, from: daten) {
            puffer = alt
        }
        wartend = puffer.count
        let seit = UserDefaults.standard.double(forKey: Ablage.fahrtSeit)
        if seit > 0 {
            fahrtSeit = Date(timeIntervalSince1970: seit)
            letzteBewegung = Date(timeIntervalSince1970: max(seit, UserDefaults.standard.double(forKey: Ablage.bewegung)))
        }
        let sperre = UserDefaults.standard.double(forKey: Ablage.sperreBis)
        if sperre > Date().timeIntervalSince1970 { sperreBis = Date(timeIntervalSince1970: sperre) }
        dienst.delegate = self
        erlaubnis = Self.erlaubnis(dienst.authorizationStatus)
    }

    private static func erlaubnis(_ status: CLAuthorizationStatus) -> Erlaubnis {
        switch status {
        case .authorizedAlways: return .immer
        case .authorizedWhenInUse: return .nurBeimVerwenden
        case .denied, .restricted: return .abgelehnt
        default: return .offen
        }
    }

    // MARK: Ein und aus

    func einschalten() {
        an = true
        UserDefaults.standard.set(true, forKey: Ablage.an)
        switch dienst.authorizationStatus {
        case .notDetermined:
            dienst.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            // iOS fragt „immer“ erst im zweiten Schritt.
            dienst.requestAlwaysAuthorization()
        default:
            break
        }
        starten()
    }

    func ausschalten() {
        // Zuerst aus: Sonst setzt das Beenden noch einmal den Kreis, der die App wieder weckt.
        an = false
        UserDefaults.standard.set(false, forKey: Ablage.an)
        fahrtBeenden(grund: "Aufzeichnung ausgeschaltet")
        probeBeenden()
        dienst.stopUpdatingLocation()
        dienst.stopMonitoringSignificantLocationChanges()
        dienst.stopMonitoringVisits()
        for region in dienst.monitoredRegions { dienst.stopMonitoring(for: region) }
        sichern()
    }

    /// Beim Start der App (auch wenn iOS sie wegen eines Ortswechsels im Hintergrund weckt).
    func starten() {
        guard an, erlaubnis == .immer || erlaubnis == .nurBeimVerwenden else { return }
        dienst.allowsBackgroundLocationUpdates = true
        dienst.pausesLocationUpdatesAutomatically = false
        dienst.startMonitoringSignificantLocationChanges()
        dienst.startMonitoringVisits()
        if let fahrtSeit {
            // War die App zwischendurch beendet, zählt die letzte Bewegung von damals. Sonst liefe eine alte Fahrt
            // weiter, wenn iOS die App Stunden später aus einem anderen Grund weckt (etwa für Health).
            if Standortregel.fahrtZuEnde(seitBewegung: Date().timeIntervalSince(letzteBewegung),
                                         seitBeginn: Date().timeIntervalSince(fahrtSeit)) {
                fahrtBeenden(grund: "alte Fahrt nach Neustart der App")
            } else {
                genauAufzeichnen()
            }
        }
    }

    // MARK: Fahrt

    /// Genaue, laufende Aufzeichnung, etwa wenn sich das iPhone mit dem Auto verbindet.
    /// `vonSelbst`: von der App erkannt, nicht mit Schalter oder Kurzbefehl begonnen.
    func fahrtStarten(grund: String, vonSelbst: Bool = false) {
        guard an else { return }
        if !vonSelbst { sperren(bis: nil) }
        bewegt(Date())
        if fahrtSeit == nil {
            // Aus einer Probe wird eine Fahrt: Sie zählt ab dem Beginn der Probe.
            let beginn = probeSeit ?? Date()
            probeSeit = nil
            fahrtSeit = beginn
            UserDefaults.standard.set(beginn.timeIntervalSince1970, forKey: Ablage.fahrtSeit)
            Fahrtenbuch.shared.beginnen(beginn, ort: abfahrtsort ?? letzterOrt ?? vorigerOrt)
            abfahrtsort = nil
            UserDefaults.standard.set(vonSelbst, forKey: Ablage.vonSelbst)
            Protokoll.shared.neu("Fahrt begonnen: \(grund)", ok: true)
        }
        genauAufzeichnen()
    }

    private func bewegt(_ zeit: Date) {
        letzteBewegung = zeit
        // Nicht bei jedem Punkt schreiben.
        guard abs(zeit.timeIntervalSince(bewegungGesichert)) >= 30 else { return }
        bewegungGesichert = zeit
        UserDefaults.standard.set(zeit.timeIntervalSince1970, forKey: Ablage.bewegung)
    }

    private func sperren(bis: Date?) {
        sperreBis = bis
        UserDefaults.standard.set(bis?.timeIntervalSince1970 ?? 0, forKey: Ablage.sperreBis)
    }

    // MARK: Fahrten selbst erkennen

    /// iOS weckt die App, wenn das iPhone den Kreis um den letzten Aufenthaltsort verlässt.
    private func zaunSetzen(_ ort: CLLocation?) {
        guard an, automatisch, erlaubnis == .immer, let ort,
              let radius = Standortregel.zaunRadius(genauigkeit: ort.horizontalAccuracy),
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        for case let alt as CLCircularRegion in dienst.monitoredRegions where alt.identifier == Self.zaun {
            let mitte = CLLocation(latitude: alt.center.latitude, longitude: alt.center.longitude)
            if Standortregel.zaunBehalten(meterVomZaun: ort.distance(from: mitte), zaunRadius: alt.radius,
                                          genauigkeit: ort.horizontalAccuracy) { return }
        }
        let region = CLCircularRegion(center: ort.coordinate, radius: radius, identifier: Self.zaun)
        region.notifyOnExit = true
        region.notifyOnEntry = false
        dienst.startMonitoring(for: region)
    }

    /// Kurz genau messen: Wird daraus Fahrtempo, beginnt eine Fahrt, sonst endet die Probe von selbst.
    /// `wegenTempo`: Zwei grobe Punkte sehen nach Fahrtempo aus; sonst hat das iPhone den Kreis verlassen.
    private func probeStarten(wegenTempo: Bool = false) {
        guard an, automatisch, fahrtSeit == nil, probeSeit == nil, Date() >= sperreBis ?? .distantPast,
              Standortregel.probeErlaubt(seitLetzter: Date().timeIntervalSince(letzteProbe), wegenTempo: wegenTempo)
        else { return }
        probeSeit = Date()
        nachweis = Fahrtnachweis()
        probenort = nil
        probeWeitester = nil
        Protokoll.shared.neu(wegenTempo ? "GPS-Prüfung: Ortswechsel mit Fahrtempo" : "GPS-Prüfung: Umkreis verlassen", ok: true)
        abfahrtsort = letzterOrt ?? vorigerOrt
        genauAufzeichnen()
    }

    private func probeBeenden() {
        guard probeSeit != nil else { return }
        probeSeit = nil
        letzteProbe = Date()
        if fahrtSeit == nil {
            dienst.stopUpdatingLocation()
            dienst.showsBackgroundLocationIndicator = false
        }
        sichern()
        zaunSetzen(vorigerOrt)
    }

    private func genauAufzeichnen() {
        anker = nil
        dienst.desiredAccuracy = kCLLocationAccuracyBest
        dienst.distanceFilter = kCLDistanceFilterNone
        dienst.activityType = .automotiveNavigation
        dienst.showsBackgroundLocationIndicator = true
        dienst.startUpdatingLocation()
    }

    /// `vonHand`: mit dem Schalter in der App. Dann beginnt eine Weile keine Fahrt von selbst.
    func fahrtBeenden(grund: String, vonHand: Bool = false) {
        if vonHand { sperren(bis: Date().addingTimeInterval(Standortregel.sperre)) }
        guard fahrtSeit != nil else { return }
        fahrtSeit = nil
        UserDefaults.standard.removeObject(forKey: Ablage.fahrtSeit)
        UserDefaults.standard.removeObject(forKey: Ablage.vonSelbst)
        Protokoll.shared.neu("Fahrt beendet: \(grund)", ok: true)
        Fahrtenbuch.shared.beenden()
        dienst.stopUpdatingLocation()
        dienst.showsBackgroundLocationIndicator = false
        sichern()
        zaunSetzen(vorigerOrt)
        Task { await senden(sofort: true) }
    }

    // MARK: Punkte aufnehmen

    private func neuerOrt(_ ort: CLLocation) {
        guard an else { return }
        // Tempo gegen den vorigen Ort von iOS, nicht gegen den zuletzt gespeicherten.
        let kmh = Standortregel.tempo(
            gemessen: ort.speed, genauigkeit: ort.horizontalAccuracy,
            genauigkeitVorher: vorigerOrt?.horizontalAccuracy ?? 0,
            meter: vorigerOrt.map { ort.distance(from: $0) },
            sekunden: vorigerOrt.map { ort.timestamp.timeIntervalSince($0.timestamp) })
        if ort.horizontalAccuracy >= 0, ort.timestamp >= vorigerOrt?.timestamp ?? .distantPast { vorigerOrt = ort }
        if fahrtSeit == nil, automatisch { fahrtErkennen(ort, kmh: kmh) }
        let genau = fahrtSeit != nil || probeSeit != nil
        let fahrt = fahrtSeit != nil
        if fahrt {
            // Bewegung erkennen, damit eine vergessene Fahrt von selbst endet.
            if ort.horizontalAccuracy >= 0, ort.horizontalAccuracy <= Standortregel.fahrtGenauigkeit,
               ort.timestamp >= letzteBewegung {
                if anker == nil { anker = ort }
                let tempoGilt = Standortregel.verlaesslich(genauigkeit: ort.horizontalAccuracy,
                                                           tempoGenauigkeit: ort.speedAccuracy)
                if Standortregel.istBewegung(meterProSekunde: tempoGilt ? ort.speed : -1,
                                             meterVomAnker: anker.map { ort.distance(from: $0) },
                                             genauigkeit: ort.horizontalAccuracy) {
                    bewegt(ort.timestamp)
                    anker = ort
                }
            }
            if let fahrtSeit, Standortregel.fahrtZuEnde(seitBewegung: ort.timestamp.timeIntervalSince(letzteBewegung),
                                                        seitBeginn: ort.timestamp.timeIntervalSince(fahrtSeit)) {
                fahrtBeenden(grund: "Stillstand")
                return
            }
        }
        let sekunden = letzterOrt.map { ort.timestamp.timeIntervalSince($0.timestamp) }
        let meter = letzterOrt.map { ort.distance(from: $0) }
        guard Standortregel.aufnehmen(genauigkeit: ort.horizontalAccuracy, sekundenSeitLetztem: sekunden,
                                      meterSeitLetztem: meter, fahrt: genau) else { return }
        letzterOrt = ort
        if fahrt { Fahrtenbuch.shared.punkt(ort, ziel: anker ?? ort, bewegt: letzteBewegung) }
        // Im sparsamen Betrieb liegt der Kreis immer um den letzten bekannten Ort.
        if !genau { zaunSetzen(ort) }
        aufnehmen(Standortpunkt(
            lat: ort.coordinate.latitude, lon: ort.coordinate.longitude,
            tst: Int(ort.timestamp.timeIntervalSince1970),
            acc: Int(ort.horizontalAccuracy.rounded()),
            vel: ort.speed >= 0 ? Int((ort.speed * 3.6).rounded()) : nil,
            alt: ort.verticalAccuracy >= 0 ? Int(ort.altitude.rounded()) : nil,
            cog: ort.course >= 0 ? Int(ort.course.rounded()) : nil,
            t: nil, m: genau ? 2 : 1))
    }

    /// Grobe Punkte lösen höchstens eine Probe aus. Eine Fahrt beginnt erst, wenn genaue Messungen sie belegen.
    private func fahrtErkennen(_ ort: CLLocation, kmh: Double?) {
        let frisch = Standortregel.istFrisch(alter: Date().timeIntervalSince(ort.timestamp))
        guard let probeSeit else {
            if frisch, Standortregel.istFahrtempo(kmh) { probeStarten(wegenTempo: true) }
            return
        }
        if frisch, Standortregel.verlaesslich(genauigkeit: ort.horizontalAccuracy, tempoGenauigkeit: ort.speedAccuracy),
           nachweis.neu(kmh: kmh, zeit: ort.timestamp, lat: ort.coordinate.latitude, lon: ort.coordinate.longitude) {
            fahrtStarten(grund: "von selbst erkannt", vonSelbst: true)
            return
        }
        if frisch, ort.horizontalAccuracy >= 0, ort.horizontalAccuracy <= Standortregel.nachweisGenauigkeit {
            let start = probenort ?? ort
            probenort = start
            probeWeitester = max(probeWeitester ?? 0, ort.distance(from: start))
        }
        if Standortregel.probeVorbei(seitBeginn: Date().timeIntervalSince(probeSeit), weitester: probeWeitester) {
            probeBeenden()
        }
    }

    private func neuerBesuch(lat: Double, lon: Double, genauigkeit: Double, zeit: Date) {
        guard an, genauigkeit >= 0 else { return }
        aufnehmen(Standortpunkt(lat: lat, lon: lon, tst: Int(zeit.timeIntervalSince1970),
                                acc: Int(genauigkeit.rounded()), vel: nil, alt: nil, cog: nil, t: "v", m: 1))
    }

    private func aufnehmen(_ punkt: Standortpunkt) {
        if puffer.last?.tst == punkt.tst { return }
        puffer.append(punkt)
        if puffer.count > Standortregel.pufferHoechstens {
            puffer.removeFirst(puffer.count - Standortregel.pufferHoechstens)
        }
        wartend = puffer.count
        ungesichert += 1
        // Während einer Fahrt nicht bei jedem Punkt auf die Platte schreiben.
        if (fahrtSeit == nil && probeSeit == nil) || ungesichert >= 15 { sichern() }
        Task { await senden() }
    }

    private func sichern() {
        ungesichert = 0
        if let daten = try? JSONEncoder().encode(puffer) {
            try? daten.write(to: datei, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    // MARK: Senden

    /// `sofort`: nicht auf die Wartezeit nach einem Fehlversuch achten (App geöffnet, Netz gewechselt, Knopf).
    func senden(sofort: Bool = false) async {
        guard !sendet, !puffer.isEmpty else { return }
        guard sofort || Date() >= naechsterVersuch else { return }
        guard let api = AppZustand.gespeicherteApi() else { return }
        sendet = true
        defer { sendet = false }
        // Während einer Fahrt höchstens einmal je Minute, sonst entstünde je Punkt eine Sendung.
        naechsterVersuch = Date().addingTimeInterval(fahrtSeit == nil ? 5 : 60)
        while !puffer.isEmpty {
            let teil = Array(puffer.prefix(Standortregel.jeSendung))
            do {
                let anfrage = Anfrage(pfad: "/api/owntracks", typ: "application/json",
                                      koerper: try Standortregel.koerper(teil))
                let (status, daten) = try await api.senden(anfrage, zeitlimit: 20)
                guard (200..<300).contains(status) else {
                    throw ApiFehler.status(status, Api.fehlertext(daten))
                }
                // Inzwischen können neue Punkte dazugekommen sein: nur die gesendeten entfernen.
                puffer.removeFirst(min(teil.count, puffer.count))
                wartend = puffer.count
                fehlversuche = 0
                fehler = nil
                zuletztGesendet = Date()
                sichern()
            } catch {
                fehlversuche += 1
                naechsterVersuch = Date().addingTimeInterval(Standortregel.wartezeit(fehlversuche: fehlversuche))
                if let abgelehnt = error as? ApiFehler, case .status = abgelehnt {
                    fehler = Api.text(error)
                } else {
                    fehler = nil  // Unterwegs ist der Server nicht erreichbar: kein Fehler, die Punkte warten.
                }
                return
            }
        }
    }
}

extension Standort: CLLocationManagerDelegate {
    // iOS ruft diese Methoden auf dem Hauptthread auf (dort wurde der Dienst angelegt). Übergeben werden nur Werte.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let orte = locations
        Task { @MainActor in
            for ort in orte { Standort.shared.neuerOrt(ort) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let lat = visit.coordinate.latitude
        let lon = visit.coordinate.longitude
        let genauigkeit = visit.horizontalAccuracy
        // Bei der Ankunft steht die Abfahrt noch aus (ferne Zukunft), dann gilt die Ankunft.
        let zeit = visit.departureDate == Date.distantFuture ? visit.arrivalDate : visit.departureDate
        guard zeit != Date.distantPast else { return }
        Task { @MainActor in
            Standort.shared.neuerBesuch(lat: lat, lon: lon, genauigkeit: genauigkeit, zeit: zeit)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            let dienst = Standort.shared
            dienst.erlaubnis = Standort.erlaubnis(status)
            if status == .authorizedWhenInUse, dienst.an {
                dienst.dienst.requestAlwaysAuthorization()
            }
            dienst.starten()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier == "letzter-ort" else { return }
        Task { @MainActor in
            Standort.shared.probeStarten()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
