import Foundation
import AppKit
import SwiftUI

extension Notification.Name {
    /// Cambia sezione dell'app (oggetto: rawValue di AppSection). Usato dalla modalità fotografia.
    static let fpmShowSection = Notification.Name("FPMShowSection")
}

/// Modalità fotografia (solo con FPM_SCREENSHOTS=1): riempie l'app con contenuti dimostrativi
/// (basi karaoke con testi originali, repertori, Atomix, tombola) e salva le schermate principali in PNG.
enum ScreenshotTour {
    static var enabled: Bool { ProcessInfo.processInfo.environment["FPM_SCREENSHOTS"] == "1" }
    static var outDir: URL {
        let p = ProcessInfo.processInfo.environment["FPM_SCREENSHOTS_DIR"] ?? NSTemporaryDirectory() + "fpm-schermate"
        let u = URL(fileURLWithPath: p, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func log(_ s: String) { FileHandle.standardOutput.write(Data(("[FOTO] " + s + "\n").utf8)) }

    // MARK: Basi dimostrative (musica e testi originali)

    struct Demo { let file: String; let title: String; let artist: String; let bpm: Double; let root: Int; let minor: Bool; let lines: [String] }

    static let demos: [Demo] = [
        Demo(file: "FPM Band - Luci sul porto.kar", title: "Luci sul porto", artist: "FPM Band", bpm: 112, root: 60, minor: false,
             lines: ["Stasera il porto brilla di luci", "e la città canta insieme a noi", "alza la voce, non fermarti mai",
                     "questa è la notte che ricorderai", "luci sul porto, luci nel cuore", "balla con me fino al nuovo sole"]),
        Demo(file: "FPM Band - Cuore elettrico.kar", title: "Cuore elettrico", artist: "FPM Band", bpm: 124, root: 57, minor: true,
             lines: ["Batte forte un cuore elettrico", "dentro un ritmo che non dorme mai", "accendi il palco, siamo qui",
                     "un'altra canzone e poi così", "cuore elettrico, scintille blu", "tutta la sala canta con te"]),
        Demo(file: "Giulia - Notte a Napoli.kar", title: "Notte a Napoli", artist: "Giulia", bpm: 96, root: 62, minor: false,
             lines: ["Sotto la luna di Napoli", "il mare racconta di noi", "una chitarra, un sorriso",
                     "e la notte non finisce mai", "canta Napoli, canta con me", "questa voce è tutta per te"]),
        Demo(file: "Giulia - Stelle d'inverno.kar", title: "Stelle d'inverno", artist: "Giulia", bpm: 88, root: 65, minor: false,
             lines: ["Cadono stelle d'inverno", "sulle finestre accese", "e il cuore si fa più grande",
                     "quando la musica scende", "stelle d'inverno, restate qui", "fino a domani, fino a così"]),
    ]

    /// Scrive una base .kar: batteria, basso, accordi, melodia e testo sillabato con gli a capo KAR.
    static func writeDemo(_ d: Demo, to url: URL) {
        let ppq = 480
        var w = MIDIWriter(ppq: ppq)
        let prog = d.minor ? [0, 8, 3, 7] : [0, 7, 9, 5]        // giro di accordi (gradi in semitoni)
        let bars = d.lines.count * 2 + 2
        var conductor = [MIDIWriter.TrackEvent(tick: 0, bytes: MIDIWriter.tempo(bpm: d.bpm)),
                         MIDIWriter.TrackEvent(tick: 0, bytes: MIDIWriter.text(0x01, "@T" + d.title)),
                         MIDIWriter.TrackEvent(tick: 0, bytes: MIDIWriter.text(0x01, "@T" + d.artist))]
        conductor.append(MIDIWriter.TrackEvent(tick: 0, bytes: MIDIWriter.meta(0x58, [4, 2, 24, 8])))
        w.addTrack("Tempo", conductor)
        var drums: [MIDIWriter.TrackEvent] = [], bass: [MIDIWriter.TrackEvent] = [], pad: [MIDIWriter.TrackEvent] = [], mel: [MIDIWriter.TrackEvent] = []
        bass.append(.init(tick: 0, bytes: [0xC1, 33])); pad.append(.init(tick: 0, bytes: [0xC2, 48])); mel.append(.init(tick: 0, bytes: [0xC3, 73]))
        for bar in 0..<bars {
            let t0 = bar * ppq * 4
            for b in 0..<4 {
                let t = t0 + b * ppq
                drums.append(.init(tick: t, bytes: [0x99, UInt8(b % 2 == 0 ? 36 : 38), 100])); drums.append(.init(tick: t + 120, bytes: [0x89, UInt8(b % 2 == 0 ? 36 : 38), 0]))
                for h in 0..<2 { drums.append(.init(tick: t + h * 240, bytes: [0x99, 42, 70])); drums.append(.init(tick: t + h * 240 + 100, bytes: [0x89, 42, 0])) }
            }
            let deg = prog[bar % 4]
            let r = d.root + deg
            let third = (d.minor && (deg == 0 || deg == 7) ? 3 : 4)
            bass.append(.init(tick: t0, bytes: [0x91, UInt8(r - 24), 100])); bass.append(.init(tick: t0 + ppq * 4 - 20, bytes: [0x81, UInt8(r - 24), 0]))
            for n in [r, r + third, r + 7] { pad.append(.init(tick: t0, bytes: [0x92, UInt8(n), 70])); pad.append(.init(tick: t0 + ppq * 4 - 10, bytes: [0x82, UInt8(n), 0])) }
        }
        // Testo e melodia: due battute per riga, una parola per mezzo battito circa.
        var lyr: [MIDIWriter.TrackEvent] = []
        let scale = d.minor ? [0, 2, 3, 5, 7, 8, 10, 12] : [0, 2, 4, 5, 7, 9, 11, 12]
        for (li, line) in d.lines.enumerated() {
            let words = line.split(separator: " ").map(String.init)
            let start = (2 + li * 2) * ppq * 4
            let step = (ppq * 8) / max(1, words.count + 1)
            for (wi, word) in words.enumerated() {
                let t = start + wi * step
                let text = (wi == 0 ? (li % 2 == 0 ? "\\" : "/") : "") + word + (wi == words.count - 1 ? "" : " ")
                lyr.append(.init(tick: t, bytes: MIDIWriter.text(0x05, text)))
                let n = UInt8(d.root + 12 + scale[(wi + li) % scale.count])
                mel.append(.init(tick: t, bytes: [0x93, n, 96])); mel.append(.init(tick: t + step - 30, bytes: [0x83, n, 0]))
            }
        }
        w.addTrack("Batteria", drums); w.addTrack("Basso", bass); w.addTrack("Archi", pad)
        w.addTrack("Melodia", mel); w.addTrack("Words", lyr)
        try? w.data().write(to: url)
    }

    // MARK: Fotografie

    static func snap(_ window: NSWindow?, _ name: String) {
        guard let v = window?.contentView else { log("finestra mancante per \(name)"); return }
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        let u = outDir.appendingPathComponent(name + ".png")
        try? rep.representation(using: .png, properties: [:])?.write(to: u)
        log("salvata \(u.lastPathComponent) \(rep.pixelsWide)x\(rep.pixelsHigh)")
    }

    /// Finestra a 1920×1080 anche se lo schermo è più piccolo (senza barra del titolo non viene ridimensionata).
    static func fullHD(_ w: NSWindow?) {
        guard let w = w else { return }
        w.styleMask = [.borderless]
        w.setFrame(NSRect(x: 0, y: 0, width: 1920, height: 1080), display: true)
    }

    static func show(_ s: AppSection) { NotificationCenter.default.post(name: .fpmShowSection, object: s.rawValue) }

    static func after(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }

    static func run() {
        guard enabled else { return }
        log("avvio · schermo \(NSScreen.main?.frame.size ?? .zero)")
        after(3) {
            guard let c = KaraokeConsole.current,
                  let main = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && !$0.title.contains("Schermo") }) else { log("finestra principale non trovata"); exit(2) }
            fullHD(main)
            let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("FPM demo", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let urls = demos.map { d -> URL in let u = dir.appendingPathComponent(d.file); writeDemo(d, to: u); return u }
            c.deckA.library?.addFiles(urls)
            c.repertoires[0].name = "Francesco"
            c.repertoires[1].name = "Giulia (vocalist)"
            c.clear(0); c.clear(1)
            c.add([urls[0], urls[1]], to: 0)
            c.add([urls[2], urls[3]], to: 1)
            c.repertoires[1].transpose[urls[2].path] = 2
            c.load(LibraryItem(url: urls[0]), into: .a, from: 0)
            after(1.5) { c.load(LibraryItem(url: urls[2]), into: .b, from: 1) }
            // 1) Karaoke a doppia consolle, con il testo che scorre.
            after(14) {
                show(.karaoke)
                after(2.5) {
                    snap(main, "01-karaoke-doppia-consolle")
                    // 2) Sfumata in corso tra le due consolle.
                    c.fadeSeconds = 8
                    c.crossfade()
                    after(3.5) {
                        snap(main, "02-karaoke-sfumata-automix")
                        // 3) Schermo per il pubblico.
                        ExternalDisplay.shared.toggle(console: c)
                        after(3) {
                            let stage = NSApp.windows.first { $0.title.contains("Schermo karaoke") }
                            fullHD(stage)
                            after(1.5) {
                                snap(stage, "03-schermo-karaoke-pubblico")
                                ExternalDisplay.shared.close()
                                atomix(main, urls, c)
                            }
                        }
                    }
                }
            }
        }
    }

    static func sfida(_ main: NSWindow) {
        guard let g = KaraokeContest.current, let c = KaraokeConsole.current else { log("Sfida non trovata"); exit(0) }
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("FPM demo", isDirectory: true)
        let songs = demos.map { LibraryItem(url: dir.appendingPathComponent($0.file)) }
        g.newContest()
        g.startServer()
        let names = ["Mario", "Rossella", "Luca", "Angela", "Peppe", "Sofia", "Tonino"]
        var ids: [UUID] = []
        for (i, n) in names.enumerated() { ids.append(g.addSinger(name: n, item: songs[i % songs.count], clientID: "demo-\(i)").id) }
        g.setScore(ids[0], 72); g.setScore(ids[1], 88); g.setScore(ids[2], 64)
        g.call(ids[3])
        g.voice.stopAll()
        UserDefaults.standard.set("gara", forKey: "giochi.scelto")
        show(.games)
        after(4) {
            g.demoApplause(level: 0.78)
            after(1.5) {
                snap(main, "08-sfida-regia")
                ContestDisplay.shared.open(g)
                after(2.5) {
                    let stage = NSApp.windows.first { $0.title.contains("Sfida") }
                    fullHD(stage)
                    after(1.5) {
                        snap(stage, "09-sfida-applausometro")
                        g.setScore(ids[3], 91)
                        g.call(ids[4]); g.setScore(ids[4], 55)
                        g.finish()
                        g.voice.stopAll()
                        after(25) {
                            snap(stage, "10-sfida-podio")
                            log("fine")
                            exit(0)
                        }
                    }
                }
            }
        }
    }

    static func atomix(_ main: NSWindow, _ urls: [URL], _ c: KaraokeConsole) {
        c.stop(.a); c.stop(.b)
        guard let dj = DJController.current else { log("Atomix non trovato"); tombola(main); return }
        dj.load(urls[1], into: dj.deckA)
        dj.load(urls[3], into: dj.deckB)
        after(10) {
            dj.deckA.play()
            show(.dj)
            after(4) {
                snap(main, "04-atomix-doppio-deck")
                dj.deckA.stop(); dj.deckB.stop()
                tombola(main)
            }
        }
    }

    static func tombola(_ main: NSWindow) {
        guard let t = TombolaGame.current else { log("Tombola non trovata"); exit(0) }
        t.venueName = "Bar Centrale"
        t.newGame()
        t.voice.stopAll()
        t.startServer()
        t.addDemoPlayers(["Mario", "Anna", "Luca", "Sofia", "Peppe", "Chiara", "Tonino", "Rosa"])
        for _ in 0..<14 { t.drawNow() }
        t.voice.stopAll()
        t.music.stop()
        show(.games)
        after(3) {
            snap(main, "05-tombola-regia")
            TombolaDisplay.shared.open(game: t)
            after(3) {
                let stage = NSApp.windows.first { $0.title.contains("Tombola") }
                fullHD(stage)
                after(2) {
                    snap(stage, "06-tombola-maxischermo-vincita")
                    after(15) {
                        snap(stage, "07-tombola-maxischermo")
                        TombolaDisplay.shared.close()
                        t.voice.stopAll()
                        sfida(main)
                    }
                }
            }
        }
    }
}
