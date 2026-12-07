import Foundation
import SwiftUI

/// Repertorio della serata di un cantante (per esempio il tuo e quello della vocalist).
struct Repertoire: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var paths: [String] = []
    var items: [LibraryItem] { paths.map { LibraryItem(url: URL(fileURLWithPath: $0)) } }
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
    @Published var repertoires: [Repertoire] { didSet { save(); prefetchAll() } }
    @Published var automix: Bool { didSet { d.set(automix, forKey: "kc.automix") } }
    @Published var fadeSeconds: Double { didSet { d.set(fadeSeconds, forKey: "kc.fade") } }
    @Published var nextFrom: NextFrom { didSet { d.set(nextFrom.rawValue, forKey: "kc.next") } }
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
        if let data = UserDefaults.standard.data(forKey: "kc.repertori"),
           let r = try? JSONDecoder().decode([Repertoire].self, from: data), r.count >= 2 {
            repertoires = r
        } else {
            repertoires = [Repertoire(name: "Il mio repertorio"), Repertoire(name: "Repertorio vocalist")]
        }
        automix = d.object(forKey: "kc.automix") as? Bool ?? true
        fadeSeconds = d.object(forKey: "kc.fade") as? Double ?? 6
        nextFrom = NextFrom(rawValue: d.string(forKey: "kc.next") ?? "") ?? .alternate
        deckA.onSongEnded = { [weak self] in self?.ended(.a) }
        deckB.onSongEnded = { [weak self] in self?.ended(.b) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
        KaraokeConsole.current = self
        prefetchAll()
    }

    /// I brani dei repertori che stanno su iCloud vengono scaricati subito, così la sera sono già pronti.
    func prefetchAll() {
        ICloudFiles.prefetch(repertoires.flatMap { $0.paths }.map { URL(fileURLWithPath: $0) })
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

    /// Carica un brano su una consolle. Parte da solo se in quel momento non suona niente.
    func load(_ item: LibraryItem, into side: Side, from repertoire: Int? = nil) {
        let dk = deck(side)
        if dk.isPlaying && fading { return }
        let nothingPlaying = !deckA.isPlaying && !deckB.isPlaying
        if let r = repertoire { origin[item.path] = r }
        dk.fadeGain = 1
        dk.load(item, autoplay: nothingPlaying)
        focus = side
        if nothingPlaying { setLive(side); markPlayed(item) }
        if dk === deck(other(live)) { preloaded = true }
    }

    /// Doppio clic: il brano va sulla consolle libera (quella non in onda).
    func loadOnFreeDeck(_ item: LibraryItem, from repertoire: Int? = nil) {
        let target: Side = liveDeck.isPlaying ? other(live) : live
        load(item, into: target, from: repertoire)
        if liveDeck.isPlaying { status = "Pronto sulla consolle \(target == .a ? "A" : "B"): premi Sfuma o aspetta la fine del brano" }
    }

    func play(_ side: Side) {
        let dk = deck(side)
        if dk.isPlaying { dk.pause(); return }
        dk.fadeGain = 1
        dk.play()
        focus = side
        if !deck(other(side)).isPlaying || !fading { setLive(side) }
        if let it = dk.item { markPlayed(it) }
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
        if left < fadeSeconds + 20, !preloaded, !nextDeck.isPlaying {
            preloaded = true
            if nextDeck.item == nil || played.contains(nextDeck.item!.path) {
                if let (it, r) = nextItem() {
                    origin[it.path] = r
                    nextDeck.fadeGain = 1
                    nextDeck.load(it, autoplay: false)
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
        } else if automix, let (it, r) = nextItem() {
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

    func remove(_ path: String, from r: Int) { repertoires[r].paths.removeAll { $0 == path } }

    func move(_ r: Int, from: IndexSet, to: Int) { repertoires[r].paths.move(fromOffsets: from, toOffset: to) }

    func clear(_ r: Int) { repertoires[r].paths = [] }

    private func save() {
        if let data = try? JSONEncoder().encode(repertoires) { d.set(data, forKey: "kc.repertori") }
    }
}
