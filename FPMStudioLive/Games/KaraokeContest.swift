import Foundation
import AppKit
import Network

/// Sfida karaoke con applausometro.
/// I cantanti si iscrivono dal telefono (QR): nome e canzone scelta tra quelle del karaoke.
/// Il DJ chiama un concorrente alla volta: Sara lo annuncia, la base si carica sulla consolle libera
/// e il telefono del concorrente fa da leggio. Dopo l'esibizione l'applausometro dà il punteggio;
/// alla fine la classifica con terzo, secondo e primo posto.
final class KaraokeContest: ObservableObject {
    struct Singer: Identifiable, Codable, Equatable {
        var id = UUID()
        var name: String
        var songPath: String
        var songTitle: String
        var artist: String
        var clientID: String
        var score: Int?
        var item: LibraryItem { LibraryItem(url: URL(fileURLWithPath: songPath)) }
    }
    enum Phase: String { case signup, performing, applause, scored, finished }

    private let d = UserDefaults.standard
    @Published private(set) var singers: [Singer] = [] { didSet { save() } }
    @Published private(set) var currentID: UUID?
    @Published private(set) var phase: Phase = .signup
    @Published private(set) var lastScore: Int?
    /// Classifica finale (dal primo) e quanti posti sono già stati annunciati (3 → terzo, poi secondo, poi primo).
    @Published private(set) var ranking: [Singer] = []
    @Published private(set) var revealed = 0
    @Published var applauseSeconds: Double { didSet { d.set(applauseSeconds, forKey: "gara.secondi") } }
    @Published var prizes: Int { didSet { d.set(prizes, forKey: "gara.premi") } }

    let meter = ApplauseMeter()
    let voice = TombolaVoice()
    let music = ContestMusic()
    /// Consolle su cui è caricata la base del concorrente (per accendere/spegnere la melodia guida).
    @Published private(set) var deck: KaraokePlayer?
    weak var console: KaraokeConsole?
    weak var library: Library?
    var venueName: String { TombolaGame.current?.venueName ?? "" }

    // Pagina per i telefoni
    @Published private(set) var serverRunning = false
    @Published private(set) var url = ""
    @Published private(set) var qr: NSImage?
    @Published var serverError: String?
    let port: UInt16 = 8092
    private var listener: NWListener?
    private var token = ""

    static weak var current: KaraokeContest?

    init() {
        applauseSeconds = d.object(forKey: "gara.secondi") as? Double ?? 8
        prizes = d.object(forKey: "gara.premi") as? Int ?? 3
        if let data = d.data(forKey: "gara.cantanti"), let s = try? JSONDecoder().decode([Singer].self, from: data) { singers = s }
        voice.onSpeaking = { [weak music] on in music?.duck(on) }
        KaraokeContest.current = self
    }

    private func save() { if let data = try? JSONEncoder().encode(singers) { d.set(data, forKey: "gara.cantanti") } }

    private func syncVoice() {
        voice.source = TombolaVoiceSource(rawValue: d.string(forKey: "tmb.voiceSource") ?? "") ?? .recorded
        voice.voiceID = d.string(forKey: "tmb.voice") ?? ""
        voice.elevenVoice = d.string(forKey: "tmb.elevenVoice") ?? TombolaVoice.defaultElevenVoice
    }

    var current: Singer? { singers.first { $0.id == currentID } }
    var waiting: [Singer] { singers.filter { $0.score == nil && $0.id != currentID } }

    // MARK: Iscrizioni

    @discardableResult
    func addSinger(name: String, item: LibraryItem, clientID: String = "") -> Singer {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        if !clientID.isEmpty, let i = singers.firstIndex(where: { $0.clientID == clientID && $0.score == nil && $0.id != currentID }) {
            singers[i].name = n; singers[i].songPath = item.path; singers[i].songTitle = item.title; singers[i].artist = item.artist
            return singers[i]
        }
        let s = Singer(name: n.isEmpty ? "Cantante" : n, songPath: item.path, songTitle: item.title, artist: item.artist, clientID: clientID)
        singers.append(s)
        return s
    }

    func remove(_ id: UUID) {
        singers.removeAll { $0.id == id }
        if currentID == id { currentID = nil; phase = .signup }
    }

    func move(from: IndexSet, to: Int) { singers.move(fromOffsets: from, toOffset: to) }

    /// Imposta o corregge a mano il punteggio di un cantante.
    func setScore(_ id: UUID, _ score: Int) {
        guard let i = singers.firstIndex(where: { $0.id == id }) else { return }
        singers[i].score = min(100, max(0, score))
        if id == currentID { lastScore = singers[i].score; phase = .scored }
    }

    /// Solo per le schermate dimostrative: applausometro in corso con la lancetta a un livello dato.
    func demoApplause(level: Double) { phase = .applause; meter.demo(level: level, seconds: 4) }

    func newContest() {
        meter.stop(); voice.stopAll(); music.stopAll()
        singers = []; currentID = nil; lastScore = nil; ranking = []; revealed = 0; phase = .signup
    }

    // MARK: Gara

    /// Annuncio di benvenuto (all'apertura delle iscrizioni).
    func welcome() {
        syncVoice()
        voice.say("Benvenuti alla sfida karaoke! Inquadrate il codice QR, scegliete la vostra canzone e iscrivetevi!", clips: ["gara_benvenuti"])
    }

    /// Chiama il concorrente (o il primo in attesa): annuncio e base caricata sulla consolle libera.
    func call(_ id: UUID? = nil) {
        guard let s = id.flatMap({ i in singers.first { $0.id == i } }) ?? waiting.first else { return }
        meter.stop()
        currentID = s.id
        lastScore = nil
        phase = .performing
        syncVoice()
        let nameClip = Self.nameClip(s.name)
        music.stopAll()
        // Tutto con la voce di Sara: il titolo si dice solo se è stato registrato (titoli_sara.py), altrimenti resta scritto.
        let title = Self.titleClip(s.songTitle).map { ["gara_checanta", $0] } ?? []
        voice.say("Sul palco, signore e signori, \(s.name)! Che ci canterà: \(s.songTitle). Un grande applauso!",
                  clips: ["gara_sulpalco", nameClip ?? "gara_prossimo"] + title + ["gara_applauso"])
        deck = console?.loadOnFreeDeck(s.item)
    }

    /// Applausometro per il concorrente sul palco.
    func startApplause() {
        guard let id = currentID, !meter.running else { return }
        phase = .applause
        syncVoice()
        voice.say("E ora, l'applausometro! Fate sentire i vostri applausi!", clips: ["gara_applausometro"])
        // La misura parte quando la voce ha finito la frase.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { [weak self] in
            guard let self = self else { return }
            self.meter.measure(seconds: self.applauseSeconds) { score in
                if let i = self.singers.firstIndex(where: { $0.id == id }) { self.singers[i].score = score }
                self.lastScore = score
                self.phase = .scored
                self.voice.say("Stop! Ha conquistato \(score) punti!", clips: ["gara_stop", "gara_hapreso", "n_\(score)", "gara_punti"])
            }
        }
    }

    /// Chiude la gara: classifica e annuncio dei premiati (dal terzo al primo), con musica da gara e ovazione per il primo.
    func finish() {
        meter.stop()
        let done = singers.filter { $0.score != nil }
        ranking = done.enumerated().sorted { a, b in
            (a.element.score ?? 0, -a.offset) > (b.element.score ?? 0, -b.offset)
        }.map { $0.element }
        revealed = 0
        currentID = nil
        phase = .finished
        syncVoice()
        // La base del karaoke sfuma, parte la musica della proclamazione.
        if let c = console { for side in [KaraokeConsole.Side.a, .b] where c.deck(side).isPlaying { c.stop(side) } }
        music.startBed()
        voice.say("Ed ecco la classifica finale della serata!", clips: ["gara_classifica"], after: 2)
        announce(place: min(prizes, ranking.count), places: min(prizes, ranking.count))
    }

    /// Annuncia un posto e, appena la voce ha finito, il successivo (dal terzo al primo).
    private func announce(place: Int, places: Int) {
        guard phase == .finished else { return }
        guard place >= 1 else {
            voice.say("Complimenti a tutti i cantanti!", clips: ["gara_complimenti"], after: 3)
            waitVoice { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if self?.phase == .finished { self?.music.fadeOut(5) } }
            }
            return
        }
        let s = ranking[place - 1]
        let intro = place == 1 ? "gara_primo" : (place == 2 ? "gara_secondo" : "gara_terzo")
        let introText = place == 1 ? "E il vincitore della sfida karaoke è…" : (place == 2 ? "Al secondo posto…" : "Al terzo posto…")
        voice.say(introText, clips: [intro], after: place == places ? 1.5 : 2.5)
        // Nome sul maxi schermo mentre la voce lo dice; per il primo, ovazione da stadio.
        waitVoice { [weak self] in
            guard let self = self, self.phase == .finished else { return }
            self.revealed = places - place + 1
            if place == 1 { self.music.cheerWinner() }
            let pts = s.score ?? 0
            self.voice.say("\(s.name), con \(pts) punti, cantando \(s.songTitle)!",
                           clips: (Self.nameClip(s.name).map { [$0] } ?? []) + ["gara_con", "n_\(pts)", "gara_punti"]
                                + (Self.titleClip(s.songTitle).map { ["gara_cantando", $0] } ?? []),
                           after: place == 1 ? 1.2 : 0.3)
            self.waitVoice { [weak self] in self?.announce(place: place - 1, places: places) }
        }
    }

    /// Chiama `then` quando la voce ha detto tutto quello che ha in coda.
    private func waitVoice(_ then: @escaping () -> Void) {
        let started = Date()
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            if Date().timeIntervalSince(started) > 0.6 && !self.voice.isBusy || Date().timeIntervalSince(started) > 25 {
                t.invalidate(); then()
            }
        }
    }

    /// Frase registrata da Sara con il titolo della canzone, se c'è.
    static func titleClip(_ title: String) -> String? {
        let c = "titolo_" + TombolaVoice.titleKey(title)
        return TombolaVoice.clipURL(c) != nil ? c : nil
    }

    /// Quanti titoli dell'archivio karaoke Sara sa già dire.
    var titlesRecorded: (done: Int, total: Int) {
        let items = library?.items ?? []
        return (items.filter { Self.titleClip($0.title) != nil }.count, items.count)
    }

    /// Frase registrata con il nome (se è tra i nomi italiani registrati), altrimenti nil.
    static func nameClip(_ name: String) -> String? {
        guard let first = name.split(whereSeparator: { $0 == " " || $0 == "-" }).first else { return nil }
        let k = first.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "it"))
            .lowercased().filter { $0 >= "a" && $0 <= "z" }
        let clip = "nome_" + k
        return TombolaVoice.clipURL(clip) != nil ? clip : nil
    }

    // MARK: Server per i telefoni

    func toggleServer() { serverRunning ? stopServer() : startServer() }

    func startServer() {
        guard !serverRunning else { return }
        token = String(UUID().uuidString.prefix(8)).lowercased()
        do {
            let l = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
            l.newConnectionHandler = { [weak self] c in self?.handle(c) }
            l.stateUpdateHandler = { [weak self] st in
                DispatchQueue.main.async {
                    if case .failed(let e) = st { self?.serverError = "Iscrizioni non avviate: \(e.localizedDescription)"; self?.stopServer() }
                }
            }
            l.start(queue: .global(qos: .userInitiated))
            listener = l
        } catch { serverError = "Iscrizioni non avviate: \(error.localizedDescription)"; return }
        url = "http://\(WebMonitor.localIPv4() ?? "localhost"):\(port)/g/\(token)"
        qr = WebMonitor.qrImage(url)
        serverRunning = true
        serverError = nil
    }

    func stopServer() {
        listener?.cancel(); listener = nil
        serverRunning = false; url = ""; qr = nil
    }

    private func handle(_ c: NWConnection) {
        c.start(queue: .global(qos: .userInitiated))
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self = self, let data = data, let req = String(data: data, encoding: .utf8) else { c.cancel(); return }
            let parts = (req.components(separatedBy: "\r\n").first ?? "").split(separator: " ")
            let path = parts.count > 1 ? String(parts[1]) : "/"
            DispatchQueue.main.async {
                let (status, type, body) = self.route(path)
                var head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n"
                head += "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
                c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
            }
        }
    }

    private static func query(_ q: String) -> [String: String] {
        var out: [String: String] = [:]
        for kv in q.split(separator: "&") {
            let a = kv.split(separator: "=", maxSplits: 1).map(String.init)
            guard a.count == 2 else { continue }
            out[a[0]] = a[1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? a[1]
        }
        return out
    }

    private func json(_ o: Any) -> (String, String, Data) {
        ("200 OK", "application/json; charset=utf-8", (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8))
    }

    private func route(_ path: String) -> (String, String, Data) {
        let comps = path.split(separator: "?", maxSplits: 1)
        let seg = String(comps.first ?? "").split(separator: "/").map(String.init)
        let q = comps.count > 1 ? Self.query(String(comps[1])) : [:]
        guard seg.count >= 2, seg[0] == "g", seg[1] == token else {
            return ("404 Not Found", "text/plain; charset=utf-8", Data("Link scaduto: inquadra di nuovo il QR".utf8))
        }
        switch seg.count > 2 ? seg[2] : "" {
        case "":
            return ("200 OK", "text/html; charset=utf-8", Data(ContestWeb.html.utf8))
        case "songs":
            let items = library?.items ?? []
            return json(items.enumerated().map { ["i": $0.offset, "t": $0.element.title, "a": $0.element.artist] })
        case "join":
            let cid = q["cid"] ?? ""
            let name = q["name"] ?? ""
            guard phase != .finished, !cid.isEmpty, !name.trimmingCharacters(in: .whitespaces).isEmpty,
                  let i = Int(q["song"] ?? ""), let items = library?.items, i >= 0, i < items.count else {
                return json(["error": "Scrivi il tuo nome e scegli una canzone"])
            }
            let s = addSinger(name: name, item: items[i], clientID: cid)
            return json(["ok": true, "id": s.id.uuidString])
        case "leave":
            let cid = q["cid"] ?? ""
            singers.removeAll { $0.clientID == cid && $0.score == nil && $0.id != currentID }
            return json(["ok": true])
        case "state":
            return json(state(clientID: q["cid"] ?? ""))
        default:
            return ("404 Not Found", "text/plain", Data())
        }
    }

    private func state(clientID: String) -> [String: Any] {
        func info(_ s: Singer) -> [String: Any] { ["name": s.name, "song": s.songTitle, "artist": s.artist, "score": s.score ?? -1] }
        var o: [String: Any] = ["phase": phase.rawValue, "venue": venueName,
                                "queue": waiting.map(info), "done": singers.filter { $0.score != nil }.map(info),
                                "level": meter.level, "seconds": meter.secondsLeft, "last": lastScore ?? -1]
        if let c = current { o["current"] = info(c) }
        if phase == .finished { o["ranking"] = Array(ranking.prefix(max(prizes, 3))).map(info); o["revealed"] = revealed }
        if let me = singers.last(where: { !clientID.isEmpty && $0.clientID == clientID }) {
            var m = info(me)
            m["onStage"] = me.id == currentID
            m["position"] = (waiting.firstIndex { $0.id == me.id }).map { $0 + 1 } ?? 0
            o["me"] = m
        }
        // Leggio: testo del brano in onda.
        if let p = deck ?? console?.liveDeck, p.isPlaying || phase == .performing {
            o["lyrics"] = LyricsSnapshot.make(p)
        }
        return o
    }
}

/// Riga attuale del testo (per il leggio sul telefono), come nel monitor web del karaoke.
enum LyricsSnapshot {
    struct Parts { var line = "", next = "", sung = 0, chord = "" }

    static func parts(_ p: KaraokePlayer) -> Parts {
        let t = p.lyricsTime
        var r = Parts()
        if let li = p.lyrics.lineIndex(at: t) {
            let l = p.lyrics.lines[li]
            r.line = l.text
            let pr = p.lyrics.progress(line: li, at: t)
            if pr.syllable >= 0 {
                let done = l.syllables.prefix(pr.syllable).map { $0.text }.joined()
                let cur = pr.syllable < l.syllables.count ? l.syllables[pr.syllable].text : ""
                r.sung = min(r.line.count, done.count + Int(Double(cur.count) * pr.fraction))
            }
            if li + 1 < p.lyrics.lines.count { r.next = p.lyrics.lines[li + 1].text }
        } else if let first = p.lyrics.lines.first {
            r.next = first.text
        }
        if let ci = p.currentChordIndex(at: t), AppSettings.shared.showChords { r.chord = p.displayChord(p.chords[ci].chord) }
        return r
    }

    static func make(_ p: KaraokePlayer) -> [String: Any] {
        let r = parts(p)
        return ["title": p.item?.title ?? "", "line": r.line, "next": r.next, "sung": r.sung, "chord": r.chord]
    }
}
