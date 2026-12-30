import Foundation
import SwiftUI

/// Repertorio della serata di un cantante (per esempio il tuo e quello della vocalist).
struct Repertoire: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var paths: [String] = []
    /// Tonalità e tempo scelti per ogni brano di questo repertorio (si azzerano se il brano viene tolto).
    var transpose: [String: Int] = [:]
    var tempo: [String: Double] = [:]
    var items: [LibraryItem] { paths.map { LibraryItem(url: URL(fileURLWithPath: $0)) } }

    init(name: String) { self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        paths = try c.decodeIfPresent([String].self, forKey: .paths) ?? []
        transpose = try c.decodeIfPresent([String: Int].self, forKey: .transpose) ?? [:]
        tempo = try c.decodeIfPresent([String: Double].self, forKey: .tempo) ?? [:]
    }
}

/// Serata salvata: quale repertorio va nel riquadro di sinistra (di solito il tuo) e quale in quello di destra (la vocalist).
struct Serata: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var left: UUID
    var right: UUID
}

/// Doppia consolle karaoke: due lettori completi (A e B), il testo di quello in onda al centro,
/// i repertori della serata e l'automix con sfumata tra un brano e l'altro.
final class KaraokeConsole: ObservableObject {
    enum Side: String { case a, b }
    enum NextFrom: String, CaseIterable, Identifiable {
        case alternate, first, second
        var id: String { rawValue }
    }

    let deckA: KaraokePlayer
    let deckB: KaraokePlayer
    /// Consolle il cui testo è al centro e sul maxi schermo.
    @Published private(set) var live: Side = .a
    /// Consolle a cui si riferiscono i comandi grandi (tono, mixer, testo…): l'ultima toccata.
    @Published var focus: Side = .a
    /// Tutti i repertori salvati (il tuo, Rossella, Angela…), ognuno con canzoni e tonalità.
    @Published var allRepertoires: [Repertoire] { didSet { save(); prefetchAll() } }
    /// Quali repertori sono aperti nei due riquadri (0 = sinistra, 1 = destra).
    @Published private(set) var slotIDs: [UUID] { didSet { d.set(slotIDs.map { $0.uuidString }, forKey: "kc.posti"); prefetchAll() } }
    /// Serate salvate: coppie di repertori da aprire con un clic.
    @Published var serate: [Serata] { didSet { if let data = try? JSONEncoder().encode(serate) { d.set(data, forKey: "kc.serate") } } }
    @Published private(set) var currentSerata: UUID?

    /// I due repertori aperti (sinistra e destra). Si possono modificare: le modifiche vanno nel repertorio salvato.
    var repertoires: [Repertoire] {
        get { slotIDs.map { id in allRepertoires.first { $0.id == id } ?? Repertoire(name: "Repertorio") } }
        set {
            var all = allRepertoires
            for r in newValue { if let i = all.firstIndex(where: { $0.id == r.id }) { all[i] = r } }
            allRepertoires = all
        }
    }
    @Published var automix: Bool { didSet { d.set(automix, forKey: "kc.automix") } }
    @Published var fadeSeconds: Double { didSet { d.set(fadeSeconds, forKey: "kc.fade") } }
    @Published var nextFrom: NextFrom { didSet { d.set(nextFrom.rawValue, forKey: "kc.next") } }
    /// Scelta automatica del brano successivo dai repertori (spenta: carichi tu, l'automix sfuma su quello).
    @Published var autoSelect: Bool { didSet { d.set(autoSelect, forKey: "kc.autoSelect") } }
    /// Dissolvenze di Play (entrata) e di Stop/Pausa (uscita), in secondi.
    @Published var fadeInSeconds: Double { didSet { d.set(fadeInSeconds, forKey: "kc.fadeIn") } }
    @Published var fadeOutSeconds: Double { didSet { d.set(fadeOutSeconds, forKey: "kc.fadeOut") } }
    /// Consolle che si stanno fermando con la dissolvenza (un secondo Stop le ferma subito).
    @Published private(set) var stopping: Set<Side> = []
    private var ramps: [Side: Timer] = [:]
    @Published private(set) var fading = false
    @Published private(set) var fadeProgress = 0.0
    /// Brani già cantati stasera (spunta nei repertori).
    @Published private(set) var played: Set<String> = []
    /// Da quale repertorio viene ciascun brano caricato (per alternare i cantanti).
    private var origin: [String: Int] = [:]
    @Published private(set) var lastRepertoire = 0
    @Published var status = ""

    private let d = UserDefaults.standard
    private var timer: Timer?
    private var fadeTimer: Timer?
    private var preloaded = false

    /// La console dell'app (per la diagnosi automatica).
    static weak var current: KaraokeConsole?

    init(deckA: KaraokePlayer) {
        self.deckA = deckA
        self.deckB = KaraokePlayer(channel: AudioHub.shared.karaokeB, deckName: "B")
        var all: [Repertoire] = []
        if let data = UserDefaults.standard.data(forKey: "kc.repertori"),
           let r = try? JSONDecoder().decode([Repertoire].self, from: data) { all = r }
        if all.isEmpty { all.append(Repertoire(name: "Il mio repertorio")) }
        if all.count < 2 { all.append(Repertoire(name: "Repertorio vocalist")) }
        allRepertoires = all
        let saved = (UserDefaults.standard.stringArray(forKey: "kc.posti") ?? []).compactMap(UUID.init(uuidString:)).filter { id in all.contains { $0.id == id } }
        slotIDs = saved.count == 2 ? saved : [all[0].id, all[1].id]
        if let data = UserDefaults.standard.data(forKey: "kc.serate"), let s = try? JSONDecoder().decode([Serata].self, from: data) {
            serate = s
        } else {
            serate = []
        }
        automix = d.object(forKey: "kc.automix") as? Bool ?? true
        fadeSeconds = d.object(forKey: "kc.fade") as? Double ?? 6
        nextFrom = NextFrom(rawValue: d.string(forKey: "kc.next") ?? "") ?? .alternate
        autoSelect = d.object(forKey: "kc.autoSelect") as? Bool ?? true
        fadeInSeconds = d.object(forKey: "kc.fadeIn") as? Double ?? 2
        fadeOutSeconds = d.object(forKey: "kc.fadeOut") as? Double ?? 3
        deckA.onSongEnded = { [weak self] in self?.ended(.a) }
        deckB.onSongEnded = { [weak self] in self?.ended(.b) }
        deckA.onKeyChange = { [weak self] k, t in self?.rememberKey(.a, k, t) }
        deckB.onKeyChange = { [weak self] k, t in self?.rememberKey(.b, k, t) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
        KaraokeConsole.current = self
        prefetchAll()
    }

    /// I brani dei repertori che stanno su iCloud vengono scaricati subito, così la sera sono già pronti.
    func prefetchAll() {
        ICloudFiles.prefetch(repertoires.flatMap { $0.paths }.map { URL(fileURLWithPath: $0) })
    }

    // MARK: Repertori salvati e serate

    /// Apre un repertorio salvato in un riquadro (0 = sinistra, 1 = destra).
    func open(_ id: UUID, in slot: Int) {
        guard allRepertoires.contains(where: { $0.id == id }) else { return }
        var s = slotIDs
        if s[1 - slot] == id { s[1 - slot] = s[slot] }   // stesso repertorio nei due riquadri: li scambio
        s[slot] = id
        slotIDs = s
        origin = [:]
        currentSerata = serate.first { $0.left == s[0] && $0.right == s[1] }?.id
    }

    /// Nuovo repertorio vuoto (per esempio per una nuova vocalist), aperto subito nel riquadro indicato.
    func newRepertoire(named name: String, in slot: Int) {
        let r = Repertoire(name: name.isEmpty ? "Nuovo repertorio" : name)
        allRepertoires.append(r)
        open(r.id, in: slot)
    }

    /// Copia del repertorio (canzoni e tonalità), per partire da uno esistente.
    func duplicateRepertoire(in slot: Int, named name: String) {
        var r = repertoires[slot]
        r.id = UUID()
        r.name = name.isEmpty ? r.name + " (copia)" : name
        allRepertoires.append(r)
        open(r.id, in: slot)
    }

    /// Elimina il repertorio aperto nel riquadro (servono sempre almeno due repertori).
    func deleteRepertoire(in slot: Int) {
        let id = slotIDs[slot]
        guard allRepertoires.count > 2 else { status = "Servono almeno due repertori: creane un altro prima di eliminarlo"; return }
        allRepertoires.removeAll { $0.id == id }
        serate.removeAll { $0.left == id || $0.right == id }
        let other = slotIDs[1 - slot]
        let replacement = allRepertoires.first { $0.id != other }!.id
        var s = slotIDs; s[slot] = replacement; slotIDs = s
        origin = [:]
        currentSerata = nil
    }

    /// Salva la coppia di repertori aperti come serata (es. "Serata con Rossella").
    func saveSerata(named name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let i = serate.firstIndex(where: { $0.name.caseInsensitiveCompare(n) == .orderedSame }) {
            serate[i].left = slotIDs[0]; serate[i].right = slotIDs[1]; currentSerata = serate[i].id
        } else {
            let s = Serata(name: n.isEmpty ? "Serata" : n, left: slotIDs[0], right: slotIDs[1])
            serate.append(s); currentSerata = s.id
        }
        status = "Serata salvata"
    }

    /// Apre una serata: i suoi due repertori, con tutte le canzoni e le tonalità memorizzate.
    func loadSerata(_ id: UUID) {
        guard let s = serate.first(where: { $0.id == id }),
              allRepertoires.contains(where: { $0.id == s.left }), allRepertoires.contains(where: { $0.id == s.right }) else { return }
        slotIDs = [s.left, s.right]
        origin = [:]
        played = []
        currentSerata = s.id
        status = "Aperta la serata \"\(s.name)\""
    }

    func deleteSerata(_ id: UUID) {
        serate.removeAll { $0.id == id }
        if currentSerata == id { currentSerata = nil }
    }

    func deck(_ s: Side) -> KaraokePlayer { s == .a ? deckA : deckB }
    func other(_ s: Side) -> Side { s == .a ? .b : .a }
    var liveDeck: KaraokePlayer { deck(live) }
    var focusDeck: KaraokePlayer { deck(focus) }

    func label(_ f: NextFrom) -> String {
        switch f {
        case .alternate: return "Alternati (\(repertoires[0].name) ⇄ \(repertoires[1].name))"
        case .first: return "Solo \(repertoires[0].name)"
        case .second: return "Solo \(repertoires[1].name)"
        }
    }

    // MARK: Caricamento

    /// Repertorio a cui appartiene un brano (quello da cui è stato caricato, altrimenti il primo che lo contiene).
    func repertoireIndex(of path: String) -> Int? {
        if let r = origin[path], repertoires[r].paths.contains(path) { return r }
        return repertoires.firstIndex { $0.paths.contains(path) }
    }

    /// Carica sulla consolle con la tonalità e il tempo memorizzati nel repertorio.
    /// Se parte subito, entra con la dissolvenza (anche quando arriva da iCloud qualche secondo dopo).
    private func loadDeck(_ dk: KaraokePlayer, _ item: LibraryItem, autoplay: Bool) {
        let r = repertoireIndex(of: item.path)
        let side: Side = dk === deckA ? .a : .b
        cancelRamp(side)
        stopping.remove(side)
        dk.fadeGain = autoplay && fadeInSeconds > 0.05 ? 0 : 1
        if autoplay { ramp(side, to: 1, seconds: fadeInSeconds, waitForPlay: true) }
        dk.load(item, autoplay: autoplay,
                transpose: r.flatMap { repertoires[$0].transpose[item.path] },
                tempo: r.flatMap { repertoires[$0].tempo[item.path] })
    }

    /// Carica un brano su una consolle (sostituisce quello che c'era, come in Atomix).
    /// Parte subito se non suonava niente o se quella consolle stava suonando.
    func load(_ item: LibraryItem, into side: Side, from repertoire: Int? = nil) {
        let dk = deck(side)
        if dk.isPlaying && fading { return }
        let wasPlaying = dk.isPlaying
        let otherPlaying = deck(other(side)).isPlaying
        let autoplay = wasPlaying || !otherPlaying
        if let r = repertoire { origin[item.path] = r }
        if wasPlaying {
            // Il brano che suonava esce sfumando (in fretta), poi entra quello nuovo.
            fadeStop(side, pause: false, seconds: min(1.5, fadeOutSeconds)) { [weak self] in self?.loadDeck(dk, item, autoplay: true) }
        } else {
            loadDeck(dk, item, autoplay: autoplay)
        }
        focus = side
        if autoplay { setLive(side); markPlayed(item) }
        if dk === deck(other(live)) { preloaded = true }
    }

    /// Tono o tempo cambiati su una consolle: li memorizzo nel repertorio del brano.
    private func rememberKey(_ side: Side, _ key: Int, _ tempo: Double) {
        guard let path = deck(side).item?.path, let r = repertoireIndex(of: path) else { return }
        if repertoires[r].transpose[path] == key && repertoires[r].tempo[path] == tempo { return }
        repertoires[r].transpose[path] = key == 0 ? nil : key
        repertoires[r].tempo[path] = abs(tempo - 1) < 0.001 ? nil : tempo
    }

    /// Doppio clic: il brano va sulla consolle libera (quella non in onda).
    @discardableResult
    func loadOnFreeDeck(_ item: LibraryItem, from repertoire: Int? = nil) -> KaraokePlayer {
        let target: Side = liveDeck.isPlaying ? other(live) : live
        load(item, into: target, from: repertoire)
        if liveDeck.isPlaying { status = "Pronto sulla consolle \(target == .a ? "A" : "B"): premi Sfuma o aspetta la fine del brano" }
        return deck(target)
    }

    func play(_ side: Side) {
        let dk = deck(side)
        if dk.isPlaying {
            if stopping.contains(side) { cancelRamp(side); stopping.remove(side); dk.pause(); dk.fadeGain = 1 }
            else { fadeStop(side, pause: true) }
            return
        }
        cancelRamp(side)
        stopping.remove(side)
        dk.fadeGain = fadeInSeconds > 0.05 ? 0 : 1
        dk.play()
        ramp(side, to: 1, seconds: fadeInSeconds)
        focus = side
        if !deck(other(side)).isPlaying || !fading { setLive(side) }
        if let it = dk.item { markPlayed(it) }
    }

    /// Stop con dissolvenza; premuto di nuovo durante la dissolvenza ferma subito.
    func stop(_ side: Side) {
        let dk = deck(side)
        if stopping.contains(side) || !dk.isPlaying {
            cancelRamp(side)
            stopping.remove(side)
            dk.stop()
            dk.fadeGain = 1
            return
        }
        fadeStop(side, pause: false)
    }

    private func fadeStop(_ side: Side, pause: Bool, seconds: Double? = nil, then: (() -> Void)? = nil) {
        let dk = deck(side)
        guard dk.isPlaying else { if !pause { dk.stop() }; dk.fadeGain = 1; then?(); return }
        stopping.insert(side)
        ramp(side, to: 0, seconds: seconds ?? fadeOutSeconds) { [weak self] in
            if pause { dk.pause() } else { dk.stop() }
            dk.fadeGain = 1
            self?.stopping.remove(side)
            then?()
        }
    }

    private func cancelRamp(_ side: Side) {
        ramps[side]?.invalidate()
        ramps[side] = nil
    }

    /// Porta il volume della consolle a `target` con una curva morbida.
    /// `waitForPlay`: il tempo parte solo quando la consolle suona davvero (brani in arrivo da iCloud).
    private func ramp(_ side: Side, to target: Double, seconds: Double, waitForPlay: Bool = false, then: (() -> Void)? = nil) {
        cancelRamp(side)
        let dk = deck(side)
        guard seconds > 0.05 else { dk.fadeGain = target; then?(); return }
        var start: Date? = waitForPlay ? nil : Date()
        var from = dk.fadeGain
        let created = Date()
        let t = Timer(timeInterval: 1.0 / 40, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            if start == nil {
                if dk.isPlaying { start = Date(); from = dk.fadeGain }
                else if Date().timeIntervalSince(created) > 300 { t.invalidate(); dk.fadeGain = target; return }
                else { return }
            }
            let x = min(1, Date().timeIntervalSince(start!) / seconds)
            let s = x * x * (3 - 2 * x)          // curva a S: niente scalini all'inizio e alla fine
            dk.fadeGain = from + (target - from) * s
            if x >= 1 { t.invalidate(); self.ramps[side] = nil; then?() }
        }
        RunLoop.main.add(t, forMode: .common)
        ramps[side] = t
    }

    private func setLive(_ s: Side) {
        guard live != s else { return }
        live = s
        preloaded = false
    }

    private func markPlayed(_ item: LibraryItem) {
        played.insert(item.path)
        if let r = origin[item.path] { lastRepertoire = r }
        else if let r = repertoires.firstIndex(where: { $0.paths.contains(item.path) }) { lastRepertoire = r }
    }

    func resetPlayed() { played = [] }

    // MARK: Prossimo brano dei repertori

    func nextItem() -> (LibraryItem, Int)? {
        let loaded = Set([deckA.item?.path, deckB.item?.path].compactMap { $0 })
        func firstFree(_ r: Int) -> LibraryItem? {
            repertoires[r].items.first { !played.contains($0.path) && !loaded.contains($0.path) && FileManager.default.fileExists(atPath: $0.path) }
        }
        let order: [Int]
        switch nextFrom {
        case .first: order = [0]
        case .second: order = [1]
        case .alternate: order = lastRepertoire == 0 ? [1, 0] : [0, 1]
        }
        for r in order { if let it = firstFree(r) { return (it, r) } }
        return nil
    }

    // MARK: Automix

    private func remaining(_ dk: KaraokePlayer) -> Double {
        guard dk.duration > 0 else { return .infinity }
        return (dk.duration - dk.position) / max(0.1, dk.tempo)
    }

    /// Motore audio: messaggio di errore da mostrare (nil = tutto a posto).
    @Published private(set) var audioProblem: String?
    private var lastPos: [Side: (Double, Date)] = [:]
    private var lastRestart = Date.distantPast

    /// Se una consolle "suona" ma il tempo non avanza, il motore audio si è fermato: lo riaccendo.
    private func watchdog() {
        let hub = AudioHub.shared
        var stuck = false
        for s in [Side.a, .b] {
            let d = deck(s)
            guard d.isPlaying, d.duration > 0, d.position < d.duration - 1 else { lastPos[s] = nil; continue }
            if let (p, t) = lastPos[s], abs(d.position - p) < 0.01 {
                if Date().timeIntervalSince(t) > (d.precount ? 5 : 2.5) { stuck = true }
            } else {
                lastPos[s] = (d.position, Date())
            }
        }
        if !hub.engine.isRunning || stuck {
            if Date().timeIntervalSince(lastRestart) > 4 {
                lastRestart = Date()
                hub.forceRestart()
                lastPos = [:]
                status = "Audio riavviato automaticamente"
            }
            audioProblem = hub.engine.isRunning ? (stuck ? "Il suono si era bloccato: riavviato. Se succede ancora premi \"Diagnosi audio\" e mandami il testo." : nil)
                : "Il motore audio è spento" + (hub.lastError.map { ": \($0)" } ?? "") + "."
        } else if audioProblem != nil, hub.engine.isRunning, !stuck {
            audioProblem = nil
        }
    }

    func restartAudio() {
        AudioHub.shared.forceRestart()
        lastPos = [:]
        audioProblem = AudioHub.shared.engine.isRunning ? nil : "Il motore audio non si accende" + (AudioHub.shared.lastError.map { ": \($0)" } ?? "")
    }

    private func tick() {
        watchdog()
        guard !fading else { return }
        let cur = liveDeck
        // Se è stata avviata a mano l'altra consolle mentre questa è ferma, il testo segue quella che suona.
        if !cur.isPlaying, deck(other(live)).isPlaying { setLive(other(live)); return }
        guard automix, cur.isPlaying else { return }
        let left = remaining(cur)
        let nextDeck = deck(other(live))
        // 20 secondi prima prepara il brano successivo sull'altra consolle.
        if autoSelect, left < fadeSeconds + 20, !preloaded, !nextDeck.isPlaying {
            preloaded = true
            if nextDeck.item == nil || played.contains(nextDeck.item!.path) {
                if let (it, r) = nextItem() {
                    origin[it.path] = r
                    loadDeck(nextDeck, it, autoplay: false)
                    status = "Automix: prossimo \"\(it.title)\" sulla consolle \(nextDeck.deckName)"
                } else {
                    status = "Automix: i repertori sono finiti"
                }
            }
        }
        if left <= fadeSeconds, nextDeck.isReady, !nextDeck.isPlaying {
            crossfade()
        }
    }

    /// Sfuma subito dalla consolle in onda all'altra (che deve avere un brano caricato).
    func crossfade() {
        let fromSide = live, toSide = other(live)
        let from = deck(fromSide), to = deck(toSide)
        guard !fading, to.isReady else {
            status = to.downloading ? "Il brano della consolle \(to.deckName) sta arrivando da iCloud: un attimo" : "Carica prima un brano sull'altra consolle"
            return
        }
        guard from.isPlaying else { play(toSide); return }
        cancelRamp(.a); cancelRamp(.b); stopping = []
        fading = true
        fadeProgress = 0
        to.fadeGain = 0
        to.play()
        if let it = to.item { markPlayed(it) }
        live = toSide
        focus = toSide
        let start = Date()
        let dur = max(0.5, fadeSeconds)
        fadeTimer?.invalidate()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            let x = min(1, Date().timeIntervalSince(start) / dur)
            self.fadeProgress = x
            // Sfumata a potenza costante: il volume complessivo non cala a metà.
            from.fadeGain = cos(x * .pi / 2)
            to.fadeGain = sin(x * .pi / 2)
            if x >= 1 {
                t.invalidate()
                from.stop()
                from.fadeGain = 1
                to.fadeGain = 1
                self.fading = false
                self.preloaded = false
                self.status = "In onda: consolle \(to.deckName)"
            }
        }
        RunLoop.main.add(fadeTimer!, forMode: .common)
    }

    private func ended(_ side: Side) {
        guard side == live, !fading else { return }
        // Fine brano senza sfumata (automix spento o brano successivo non pronto).
        let o = other(side)
        if automix, deck(o).isReady, !deck(o).isPlaying {
            play(o)
        } else if automix, autoSelect, let (it, r) = nextItem() {
            load(it, into: o, from: r)
            if !deck(o).isPlaying { play(o) }
        }
    }

    // MARK: Repertori

    func add(_ urls: [URL], to r: Int, at index: Int? = nil) {
        let paths = urls.filter { SongKind.of($0) != nil }.map { $0.path }.filter { !repertoires[r].paths.contains($0) }
        guard !paths.isEmpty else { return }
        let i = min(index ?? repertoires[r].paths.count, repertoires[r].paths.count)
        repertoires[r].paths.insert(contentsOf: paths, at: i)
    }

    /// Togliendo un brano dal repertorio si azzerano anche la sua tonalità e il suo tempo.
    func remove(_ path: String, from r: Int) {
        repertoires[r].paths.removeAll { $0 == path }
        repertoires[r].transpose[path] = nil
        repertoires[r].tempo[path] = nil
    }

    func move(_ r: Int, from: IndexSet, to: Int) { repertoires[r].paths.move(fromOffsets: from, toOffset: to) }

    func clear(_ r: Int) { repertoires[r].paths = []; repertoires[r].transpose = [:]; repertoires[r].tempo = [:] }

    private func save() {
        if let data = try? JSONEncoder().encode(allRepertoires) { d.set(data, forKey: "kc.repertori") }
    }
}
