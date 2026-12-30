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

    /// Brano audio di prova (tono di 30 s) in MP3 e M4A.
    static func testAudio(_ ext: String) -> URL {
        let sr = 44100.0, n = Int(sr * 30)
        var L = [Float](repeating: 0, count: n), R = [Float](repeating: 0, count: n)
        for i in 0..<n { let v = Float(0.3 * sin(2 * Double.pi * 330 * Double(i) / sr)); L[i] = v; R[i] = v }
        let a = RenderedAudio(left: L, right: R, sampleRate: sr)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("diagnosi-karaoke-\(ext).\(ext)")
        do { try AudioLabDSP.write(a, to: u, format: ext == "mp3" ? .mp3_320 : .m4a) } catch { log("file di prova \(ext) non creato: \(error)") }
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

    static func audioTest(_ c: KaraokeConsole, _ ext: String, done: @escaping () -> Void) {
        log("===== prova \(ext.uppercased()) =====")
        let item = LibraryItem(url: testAudio(ext))
        c.deckA.stop(); c.deckB.stop()
        c.load(item, into: .a)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            state(c)
            measure("\(ext) solo A") {
                c.load(item, into: .b)
                c.play(.b)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    state(c)
                    measure("\(ext) A + B") {
                        c.deckA.stop()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            measure("\(ext) solo B") { c.deckB.stop(); done() }
                        }
                    }
                }
            }
        }
    }

    /// Rapporto per l'utente (pulsante "Diagnosi audio"): stato attuale e livello dell'uscita, senza toccare i brani.
    static func report(_ c: KaraokeConsole, completion: @escaping (String) -> Void) {
        var lines: [String] = []
        let h = AudioHub.shared
        let out = h.engine.outputNode.outputFormat(forBus: 0)
        lines.append("FPM Music Live – diagnosi audio")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let dev = BluetoothAudio.defaultOutput()
        let name = BluetoothAudio.outputDevices().first { $0.id == dev }?.name ?? "?"
        lines.append("Uscita del Mac: \(name) · uscita motore: \(Int(out.sampleRate)) Hz, \(out.channelCount) canali")
        lines.append("Motore acceso: \(h.engine.isRunning) · errore: \(h.lastError ?? "nessuno") · formato interno: \(Int(h.engineFormat.sampleRate)) Hz")
        lines.append("Suoni: \(AppSettings.shared.soundFontName)")
        for d in [c.deckA, c.deckB] {
            lines.append("Consolle \(d.deckName): \(d.item?.title ?? "vuota") [\(d.kind?.rawValue ?? "-")] suona=\(d.isPlaying) pos=\(String(format: "%.1f", d.position))/\(String(format: "%.1f", d.duration)) volume=\(String(format: "%.2f", d.ch.mixer.outputVolume)) sequencer=\(d.ch.sequencer.isPlaying) lettore=\(d.ch.filePlayer.isPlaying) synth=\(d.ch.synth.isPlugin ? "plugin" : "SoundFont")")
            if !d.status.isEmpty { lines.append("   stato: \(d.status)") }
        }
        lines.append("In onda: \(c.live) · automix: \(c.automix) · sfumata in corso: \(c.fading)")
        let mixer = h.engine.mainMixerNode
        var peak: Float = 0
        mixer.installTap(onBus: 0, bufferSize: 4096, format: nil) { buf, _ in
            guard let d = buf.floatChannelData else { return }
            for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(d[0][i])) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            mixer.removeTap(onBus: 0)
            lines.append("Livello in uscita (1 s): \(String(format: "%.3f", peak))" + (peak < 0.0005 ? "  ← SILENZIO" : ""))
            completion(lines.joined(separator: "\n"))
        }
    }

    /// Tonalità memorizzata nel repertorio: +3, ricarico, tolgo dal repertorio, ricarico.
    static func keyMemoryTest(_ c: KaraokeConsole, done: @escaping () -> Void) {
        log("===== prova tonalità nel repertorio =====")
        c.deckA.stop(); c.deckB.stop()
        let u = testAudio("mp3")
        let item = LibraryItem(url: u)
        c.add([u], to: 1)
        c.load(item, into: .a, from: 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            c.deckA.transpose = 3
            log("tono impostato: \(c.deckA.transpose) · memorizzato nel repertorio 2: \(c.repertoires[1].transpose[u.path].map(String.init) ?? "nessuno")")
            c.load(LibraryItem(url: FileManager.default.temporaryDirectory.appendingPathComponent("diagnosi-karaoke.mid")), into: .a)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                c.load(item, into: .a, from: 1)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    log("ricaricato dal repertorio: tono = \(c.deckA.transpose) (atteso 3) · suona = \(c.deckA.isPlaying)")
                    c.remove(u.path, from: 1)
                    c.load(item, into: .a)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        log("tolto dal repertorio e ricaricato: tono = \(c.deckA.transpose) (atteso 0)")
                        log("===== prova Stop con dissolvenza (\(c.fadeOutSeconds) s) =====")
                        c.stop(.a)
                        DispatchQueue.main.asyncAfter(deadline: .now() + c.fadeOutSeconds / 2) {
                            log("a metà: volume = \(String(format: "%.2f", c.deckA.fadeGain)) suona = \(c.deckA.isPlaying)")
                            DispatchQueue.main.asyncAfter(deadline: .now() + c.fadeOutSeconds / 2 + 0.5) {
                                log("alla fine: volume = \(String(format: "%.2f", c.deckA.fadeGain)) suona = \(c.deckA.isPlaying) (atteso: fermo)")
                                c.play(.a)
                                DispatchQueue.main.asyncAfter(deadline: .now() + c.fadeInSeconds / 2) {
                                    log("Play, a metà dell'entrata: volume = \(String(format: "%.2f", c.deckA.fadeGain))")
                                    c.stop(.a); c.stop(.a)
                                    log("doppio Stop: suona = \(c.deckA.isPlaying) (atteso: fermo subito)")
                                    done()
                                }
                            }
                        }
                    }
                }
            }
        }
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
                log("melodia spenta all'avvio: \(c.deckA.melodyMuted ? "sì" : "NO")")
                if c.deckA.melodyMuted { c.deckA.toggleMelody() }
                state(c)
                measure("solo A") {
                    c.load(item, into: .b)
                    if c.deckB.melodyMuted { c.deckB.toggleMelody() }
                    c.play(.b)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        log("— dopo 2 s con anche la consolle B —")
                        state(c)
                        measure("A + B") {
                            c.crossfade()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                                log("— dopo la sfumata —")
                                state(c)
                                c.deckA.stop(); c.deckB.stop()
                                audioTest(c, "mp3") { audioTest(c, "m4a") { keyMemoryTest(c) { log("fine"); exit(0) } } }
                            }
                        }
                    }
                }
            }
        }
    }
}
