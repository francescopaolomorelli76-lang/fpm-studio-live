import Foundation
import AVFoundation

/// Diagnosi automatica dell'audio del karaoke (si avvia solo con la variabile FPM_DIAGNOSI_AUDIO=1):
/// carica una base di prova sulle due consolle, le fa suonare e scrive cosa succede, poi chiude l'app.
enum AudioDiagnostics {
    static var enabled: Bool { ProcessInfo.processInfo.environment["FPM_DIAGNOSI_AUDIO"] == "1" }

    static func log(_ s: String) {
        FileHandle.standardOutput.write(Data(("[DIAGNOSI] " + s + "\n").utf8))
    }

    static func testMIDI() -> URL {
        var w = MIDIWriter(ppq: 480)
        var ev: [MIDIWriter.TrackEvent] = [MIDIWriter.TrackEvent(tick: 0, bytes: MIDIWriter.tempo(bpm: 120)),
                                           MIDIWriter.TrackEvent(tick: 0, bytes: [0xC0, 0])]
        for i in 0..<80 {
            let n = UInt8(60 + (i % 8))
            ev.append(MIDIWriter.TrackEvent(tick: i * 480, bytes: [0x90, n, 100]))
            ev.append(MIDIWriter.TrackEvent(tick: i * 480 + 400, bytes: [0x80, n, 0]))
        }
        w.addTrack("Piano", ev)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("diagnosi-karaoke.mid")
        try? w.data().write(to: u)
        return u
    }

    /// Livello medio dell'uscita per un secondo.
    static func measure(_ label: String, done: @escaping () -> Void) {
        let hub = AudioHub.shared
        let mixer = hub.engine.mainMixerNode
        var peak: Float = 0
        mixer.installTap(onBus: 0, bufferSize: 4096, format: nil) { buf, _ in
            guard let d = buf.floatChannelData else { return }
            for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(d[0][i])) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            mixer.removeTap(onBus: 0)
            log("\(label): picco in uscita = \(peak)")
            done()
        }
    }

    static func state(_ c: KaraokeConsole) {
        let h = AudioHub.shared
        log("motore acceso: \(h.engine.isRunning) · errore: \(h.lastError ?? "nessuno") · formato: \(h.engineFormat)")
        for d in [c.deckA, c.deckB] {
            log("consolle \(d.deckName): brano=\(d.item?.title ?? "-") suona=\(d.isPlaying) posizione=\(String(format: "%.2f", d.position)) durata=\(String(format: "%.1f", d.duration)) volume=\(d.ch.mixer.outputVolume) fade=\(d.fadeGain) stato=\(d.status)")
            log("   sequencer suona=\(d.ch.sequencer.isPlaying) pos=\(String(format: "%.2f", d.ch.sequencer.position)) · synth collegato=\(h.engine.attachedNodes.contains(d.ch.synth.node)) · mixer→uscita=\(!h.engine.outputConnectionPoints(for: d.ch.mixer, outputBus: 0).isEmpty)")
        }
        log("in onda: \(c.live) · main mixer volume=\(h.engine.mainMixerNode.outputVolume)")
    }

    static func run() {
        guard enabled else { return }
        log("avvio")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard let c = KaraokeConsole.current else { log("console non trovata"); exit(2) }
            state(c)
            let item = LibraryItem(url: testMIDI())
            c.load(item, into: .a)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                log("— dopo 2 s di consolle A —")
                state(c)
                measure("solo A") {
                    c.load(item, into: .b)
                    c.play(.b)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        log("— dopo 2 s con anche la consolle B —")
                        state(c)
                        measure("A + B") {
                            c.crossfade()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                                log("— dopo la sfumata —")
                                state(c)
                                log("fine")
                                exit(0)
                            }
                        }
                    }
                }
            }
        }
    }
}
