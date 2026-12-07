import Foundation
import AVFoundation

/// Un canale karaoke completo: sintetizzatore SoundFont con sequencer MIDI, lettore MP3/video
/// con tono e tempo, e volume. Il karaoke ne ha due (consolle A e B) per suonare due brani e sfumarli.
final class KaraokeChannel {
    let name: String
    private(set) var synth = GMSynth()
    lazy var sequencer = MIDISequencer(synth: synth)
    let synthEQ = AVAudioUnitEQ(numberOfBands: 4)
    let synthReverb = AVAudioUnitReverb()
    let filePlayer = AVAudioPlayerNode()
    let fileTimePitch = AVAudioUnitTimePitch()
    let mixer = AVAudioMixerNode()
    private unowned let engine: AVAudioEngine

    init(name: String, engine: AVAudioEngine, format stereo: AVAudioFormat) {
        self.name = name
        self.engine = engine
        let nodes: [AVAudioNode] = [synth.node, synthEQ, synthReverb, filePlayer, fileTimePitch, mixer]
        nodes.forEach { engine.attach($0) }
        AudioHub.configureSynthEQ(synthEQ)
        synthReverb.loadFactoryPreset(.mediumHall)
        synthReverb.wetDryMix = 12
        engine.connect(synth.node, to: synthEQ, format: stereo)
        engine.connect(synthEQ, to: synthReverb, format: stereo)
        engine.connect(synthReverb, to: mixer, format: stereo)
        engine.connect(filePlayer, to: fileTimePitch, format: stereo)
        engine.connect(fileTimePitch, to: mixer, format: stereo)
        engine.connect(mixer, to: engine.mainMixerNode, format: stereo)
        sequencer.sampleRate = stereo.sampleRate
    }

    /// Sostituisce lo strumento delle basi MIDI (SoundFont di sistema o plugin Audio Unit).
    func useSynth(_ new: GMSynth) {
        sequencer.pause()
        let fmt = synthEQ.inputFormat(forBus: 0)
        engine.detach(synth.node)
        engine.attach(new.node)
        engine.connect(new.node, to: synthEQ, format: fmt.channelCount > 0 ? fmt : nil)
        synth = new
        sequencer.retarget(new)
    }

    func loadSoundBank(path: String) -> Bool {
        guard !path.isEmpty else { return false }
        return synth.loadSoundBank(URL(fileURLWithPath: path))
    }
}

/// Grafo audio unico dell'app:
///
///   karaoke A: synth → EQ → riverbero + lettore file → tono/tempo → volume A ─┐
///   karaoke B: synth → EQ → riverbero + lettore file → tono/tempo → volume B ─┤
///   deck A → tono/tempo → EQ → volume ────────────────────────────────────────┼→ uscita
///   deck B → tono/tempo → EQ → volume ────────────────────────────────────────┘
final class AudioHub {
    static let shared = AudioHub()

    let engine = AVAudioEngine()
    private(set) var karaokeA: KaraokeChannel!
    private(set) var karaokeB: KaraokeChannel!
    var karaokeChannels: [KaraokeChannel] { [karaokeA, karaokeB] }
    // Compatibilità: le altre sezioni usano il canale A.
    var synth: GMSynth { karaokeA.synth }
    var sequencer: MIDISequencer { karaokeA.sequencer }
    var synthEQ: AVAudioUnitEQ { karaokeA.synthEQ }
    var synthReverb: AVAudioUnitReverb { karaokeA.synthReverb }
    var filePlayer: AVAudioPlayerNode { karaokeA.filePlayer }
    var fileTimePitch: AVAudioUnitTimePitch { karaokeA.fileTimePitch }
    var karaokeMixer: AVAudioMixerNode { karaokeA.mixer }
    let djMixer = AVAudioMixerNode()
    private(set) var deckA: DeckNodes!
    private(set) var deckB: DeckNodes!
    private(set) var started = false
    /// Formato fisso di tutti i collegamenti (stereo alla frequenza della scheda audio): non si ricollega mai mentre suona.
    private(set) var engineFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    static let restartedNotification = Notification.Name("FPMAudioEngineRestarted")
    var lastError: String?

    struct DeckNodes {
        let player = AVAudioPlayerNode()
        let timePitch = AVAudioUnitTimePitch()
        let eq = AVAudioUnitEQ(numberOfBands: 3)
        let volume = AVAudioMixerNode()
    }

    private init() {
        let e = engine
        let format = e.outputNode.outputFormat(forBus: 0)
        let sr = format.sampleRate > 0 ? format.sampleRate : 44100
        let stereo = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
        engineFormat = stereo

        karaokeA = KaraokeChannel(name: "A", engine: e, format: stereo)
        karaokeB = KaraokeChannel(name: "B", engine: e, format: stereo)
        e.attach(djMixer)

        deckA = makeDeck(stereo)
        deckB = makeDeck(stereo)
        e.connect(djMixer, to: e.mainMixerNode, format: stereo)

        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            self?.restart()
        }
    }

    private func makeDeck(_ f: AVAudioFormat) -> DeckNodes {
        let d = DeckNodes()
        let nodes: [AVAudioNode] = [d.player, d.timePitch, d.eq, d.volume]
        nodes.forEach { engine.attach($0) }
        let bands = d.eq.bands
        bands[0].filterType = .lowShelf; bands[0].frequency = 120; bands[0].gain = 0
        bands[1].filterType = .parametric; bands[1].frequency = 1000; bands[1].bandwidth = 1.5; bands[1].gain = 0
        bands[2].filterType = .highShelf; bands[2].frequency = 7000; bands[2].gain = 0
        bands.forEach { $0.bypass = false }
        engine.connect(d.player, to: d.timePitch, format: f)
        engine.connect(d.timePitch, to: d.eq, format: f)
        engine.connect(d.eq, to: d.volume, format: f)
        engine.connect(d.volume, to: djMixer, format: f)
        return d
    }

    /// EQ "professionale" dell'app originale: taglio sotto 28 Hz, +4 dB a 90 Hz, -1,5 dB a 320 Hz, +2 dB a 8,5 kHz.
    static func configureSynthEQ(_ eq: AVAudioUnitEQ, enabled: Bool = true) {
        let b = eq.bands
        b[0].filterType = .highPass; b[0].frequency = 28; b[0].bandwidth = 0.7
        b[1].filterType = .lowShelf; b[1].frequency = 90; b[1].gain = 4
        b[2].filterType = .parametric; b[2].frequency = 320; b[2].bandwidth = 1.2; b[2].gain = -1.5
        b[3].filterType = .highShelf; b[3].frequency = 8500; b[3].gain = 2
        b.forEach { $0.bypass = !enabled }
    }

    func start() {
        guard !engine.isRunning else { return }
        do {
            engine.prepare()
            try engine.start()
            started = true
            lastError = nil
        } catch {
            lastError = "Audio non disponibile: \(error.localizedDescription)"
        }
    }

    /// Riaccende il motore audio (se una consolle risulta ferma o dopo un errore).
    func forceRestart() { restart() }

    private func restart() {
        engine.stop()
        start()
        // I lettori riprendono dal punto in cui erano (cambio cuffie/scheda audio).
        NotificationCenter.default.post(name: AudioHub.restartedNotification, object: nil)
    }

    func useSynth(_ new: GMSynth) { karaokeA.useSynth(new) }
    func loadSoundBank(path: String) -> Bool { karaokeA.loadSoundBank(path: path) }
}

/// Una sola riproduzione alla volta: quando parte il karaoke si fermano Atomix e le anteprime, e viceversa.
enum ExclusivePlayback {
    static let notification = Notification.Name("FPMExclusivePlayback")
    static func announce(_ source: String) {
        NotificationCenter.default.post(name: notification, object: nil, userInfo: ["source": source])
    }
    /// Esegue `stop` quando parte un'altra sorgente diversa da `source`.
    @discardableResult
    static func observe(_ source: @escaping () -> String, stop: @escaping () -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: notification, object: nil, queue: .main) { n in
            if let s = n.userInfo?["source"] as? String, s != source() { stop() }
        }
    }
}
