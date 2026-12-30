import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// Sezione Karaoke a doppia consolle: A e B ai lati, testo del brano in onda al centro,
/// automix con sfumata e i repertori della serata (tuo e della vocalist).
struct KaraokeConsoleView: View {
    @ObservedObject var console: KaraokeConsole
    @ObservedObject var library: Library
    @ObservedObject var mic: MicEngine
    @Environment(\.contentWidth) private var width
    @State private var showMixer = true

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 12) {
                if width >= 1050 {
                    HStack(alignment: .top, spacing: 12) {
                        DeckPanel(console: console, side: .a, player: console.deckA).frame(width: 290)
                        center
                        DeckPanel(console: console, side: .b, player: console.deckB).frame(width: 290)
                    }
                } else {
                    center
                    HStack(alignment: .top, spacing: 12) {
                        DeckPanel(console: console, side: .a, player: console.deckA)
                        DeckPanel(console: console, side: .b, player: console.deckB)
                    }
                }
                AutomixBar(console: console)
                FocusControls(player: console.focusDeck, library: library, side: console.focus, showMixer: $showMixer)
                    .id(console.focus)
                SerataBar(console: console)
                HStack(alignment: .top, spacing: 12) {
                    RepertoirePanel(console: console, index: 0)
                    RepertoirePanel(console: console, index: 1)
                }
                if showMixer {
                    HStack(alignment: .top, spacing: 12) {
                        if console.focusDeck.kind == .midi {
                            MixerPanel(player: console.focusDeck).id(console.focus)
                        }
                        MicPanel(mic: mic)
                    }
                }
            }
            .padding(.trailing, 6)
        }
    }

    private var center: some View {
        ZStack(alignment: .topLeading) {
            LyricsStageView(player: console.liveDeck)
                .id(console.live)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
            HStack(spacing: 6) {
                Circle().fill(console.liveDeck.isPlaying ? Color.red : Theme.soft).frame(width: 8, height: 8)
                Text(console.liveDeck.isPlaying ? "IN ONDA · CONSOLLE \(console.liveDeck.deckName)" : "CONSOLLE \(console.liveDeck.deckName)")
                    .font(.system(size: 10, weight: .heavy)).tracking(1.2)
                if console.fading {
                    Text("SFUMATA \(Int(console.fadeProgress * 100))%").font(.system(size: 10, weight: .heavy)).foregroundColor(Theme.warn)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .padding(10)
        }
        .frame(minHeight: 300)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Consolle

struct DeckPanel: View {
    @ObservedObject var console: KaraokeConsole
    var side: KaraokeConsole.Side
    @ObservedObject var player: KaraokePlayer
    @State private var dropTarget = false

    private var isLive: Bool { console.live == side && player.isPlaying }
    private var accent: Color { side == .a ? Theme.cyan : Theme.magenta }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("CONSOLLE \(player.deckName)").font(.system(size: 13, weight: .heavy)).tracking(1.5).foregroundColor(accent)
                Spacer()
                if isLive {
                    Text("IN ONDA").font(.system(size: 10, weight: .heavy)).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.red)).foregroundColor(.white)
                } else if player.item != nil {
                    Text(player.isPlaying ? "SUONA" : "PRONTA").font(.system(size: 10, weight: .heavy)).foregroundColor(Theme.soft)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(player.item?.title ?? "Trascina qui un brano").font(.system(size: 15, weight: .bold)).lineLimit(2)
                    .foregroundColor(player.item == nil ? Theme.soft : Theme.ink)
                HStack(spacing: 8) {
                    if let a = player.item?.artist, !a.isEmpty { Text(a).lineLimit(1) }
                    if let k = player.kind { Label(k == .midi ? "MIDI" : (k == .video ? "Video" : "Audio"), systemImage: k.icon) }
                    if !player.keyName.isEmpty { Text(player.keyName) }
                    if let b = player.bpm { Text("\(Int((b * player.tempo).rounded())) BPM") }
                }.font(.system(size: 10)).foregroundColor(Theme.soft)
            }
            if player.downloading {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.5).frame(width: 14, height: 14)
                    Text("☁︎ Scarico da iCloud… parte appena arriva").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.warn)
                }
            } else if player.status.hasPrefix("Impossibile") || player.status.hasPrefix("iCloud non") {
                Text(player.status).font(.system(size: 11, weight: .semibold)).foregroundColor(.red).lineLimit(3)
            }
            DeckTimeline(player: player, accent: accent)
            HStack(spacing: 8) {
                Button(action: { player.seek(to: 0) }) { Image(systemName: "backward.end.fill") }.buttonStyle(NeonButtonStyle(prominent: false))
                Button(action: { console.play(side) }) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 34)
                }.buttonStyle(NeonButtonStyle()).disabled(player.item == nil)
                Button(action: { console.stop(side) }) {
                    Image(systemName: console.stopping.contains(side) ? "stop.circle.fill" : "stop.fill")
                }
                .buttonStyle(NeonButtonStyle(prominent: console.stopping.contains(side)))
                .help(console.stopping.contains(side) ? "Sto sfumando: premi di nuovo per fermare subito" : "Stop con dissolvenza")
                Button(action: { player.skip(-5) }) { Image(systemName: "gobackward.5") }.buttonStyle(NeonButtonStyle(prominent: false))
                Button(action: { player.skip(5) }) { Image(systemName: "goforward.5") }.buttonStyle(NeonButtonStyle(prominent: false))
            }
            HStack(spacing: 6) {
                Text("TONO").font(.system(size: 9, weight: .bold)).foregroundColor(Theme.soft)
                Button("−") { player.transpose = max(-12, player.transpose - 1) }.buttonStyle(NeonButtonStyle(prominent: false))
                Text(player.transpose > 0 ? "+\(player.transpose)" : "\(player.transpose)")
                    .font(.system(size: 14, weight: .bold, design: .rounded)).frame(width: 30).foregroundColor(accent)
                Button("+") { player.transpose = min(12, player.transpose + 1) }.buttonStyle(NeonButtonStyle(prominent: false))
                Spacer()
                Text("\(Int((player.tempo * 100).rounded()))%").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.soft)
                Stepper("", value: $player.tempo, in: 0.6...1.4, step: 0.01).labelsHidden()
            }
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 10)).foregroundColor(Theme.soft)
                Slider(value: $player.songVolume, in: 0...1.5).controlSize(.small).accentColor(accent)
                if player.kind == .midi && player.melodyChannel != nil {
                    Toggle("Melodia", isOn: Binding(get: { !player.melodyMuted }, set: { _ in player.toggleMelody() }))
                        .toggleStyle(.switch).controlSize(.mini).font(.system(size: 10))
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(dropTarget ? accent : (console.focus == side ? accent.opacity(0.7) : Theme.line),
                                                          lineWidth: dropTarget ? 3 : (console.focus == side ? 2 : 1)))
        .shadow(color: isLive ? Color.red.opacity(0.35) : .clear, radius: 12)
        .contentShape(Rectangle())
        .onTapGesture { console.focus = side }
        .onDrop(of: [.fileURL], isTargeted: $dropTarget) { providers in
            DropHelper.urls(from: providers) { urls in
                if let u = urls.first(where: { SongKind.of($0) != nil }) { console.load(LibraryItem(url: u), into: side) }
            }
            return true
        }
    }
}

/// Barra del tempo della consolle (osserva solo l'orologio, per non ridisegnare tutto).
struct DeckTimeline: View {
    @ObservedObject var player: KaraokePlayer
    @ObservedObject var clock: PlaybackClock
    var accent: Color
    @State private var scrub: Double?

    init(player: KaraokePlayer, accent: Color) {
        self.player = player
        self.clock = player.clock
        self.accent = accent
    }

    var body: some View {
        VStack(spacing: 2) {
            Slider(value: Binding(get: { scrub ?? clock.position }, set: { scrub = $0 }), in: 0...max(1, player.duration),
                   onEditingChanged: { editing in if !editing, let s = scrub { player.seek(to: s); scrub = nil } })
                .controlSize(.small).accentColor(accent)
            HStack {
                Text(formatTime(scrub ?? clock.position))
                Spacer()
                Text("-" + formatTime(max(0, player.duration - (scrub ?? clock.position))))
                    .foregroundColor(player.isPlaying && player.duration - clock.position < 20 ? Theme.warn : Theme.soft)
            }.font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundColor(Theme.soft)
        }
    }
}

// MARK: Automix

struct AutomixBar: View {
    @ObservedObject var console: KaraokeConsole
    @State private var report: String?

    var body: some View {
        Panel {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    Toggle(isOn: $console.automix) {
                        Text("AUTOMIX").font(.system(size: 12, weight: .heavy)).tracking(1.2)
                    }.toggleStyle(.switch)
                    Button(action: { console.crossfade() }) {
                        Label(console.fading ? "Sfumo… \(Int(console.fadeProgress * 100))%" : "Sfuma A ⇄ B", systemImage: "arrow.left.arrow.right")
                    }
                    .buttonStyle(NeonButtonStyle()).disabled(console.fading || console.deck(console.other(console.live)).item == nil)
                    .help("Passa dalla consolle in onda all'altra con una sfumata")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SFUMATA \(Int(console.fadeSeconds)) s").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.soft)
                        Slider(value: $console.fadeSeconds, in: 2...15, step: 1).frame(width: 130).controlSize(.small)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ENTRATA " + String(format: "%.1f s", console.fadeInSeconds)).font(.system(size: 10, weight: .bold)).foregroundColor(Theme.soft)
                        Slider(value: $console.fadeInSeconds, in: 0...8, step: 0.5).frame(width: 110).controlSize(.small)
                    }.help("Dissolvenza in entrata quando un brano parte")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("USCITA " + String(format: "%.1f s", console.fadeOutSeconds)).font(.system(size: 10, weight: .bold)).foregroundColor(Theme.soft)
                        Slider(value: $console.fadeOutSeconds, in: 0...8, step: 0.5).frame(width: 110).controlSize(.small)
                    }.help("Dissolvenza in uscita con Stop e Pausa")
                    Toggle("Scelta automatica", isOn: $console.autoSelect).toggleStyle(.switch)
                        .help("Spenta: scegli tu il prossimo brano (trascinalo o doppio clic) e l'automix sfuma su quello")
                    Picker("Prossimo da", selection: $console.nextFrom) {
                        ForEach(KaraokeConsole.NextFrom.allCases) { f in Text(console.label(f)).tag(f) }
                    }.frame(width: 330).disabled(!console.autoSelect)
                    if console.autoSelect, let (it, _) = console.nextItem() {
                        Text("Prossimo: \(it.title)").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.cyan).lineLimit(1)
                    }
                }
            }
            if let p = console.audioProblem {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.white)
                    Text(p).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    Spacer()
                    Button("Riavvia audio") { console.restartAudio() }.buttonStyle(NeonButtonStyle(prominent: false))
                }
                .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Color.red.opacity(0.85)))
            }
            HStack {
                if !console.status.isEmpty {
                    Text(console.status).font(.system(size: 11)).foregroundColor(Theme.soft)
                }
                Spacer()
                Button(action: { AudioDiagnostics.report(console) { report = $0 } }) { Label("Diagnosi audio", systemImage: "stethoscope") }
                    .buttonStyle(.borderless).font(.system(size: 11))
                    .help("Mentre una consolle dovrebbe suonare, premi qui e mandami il testo")
            }
        }
        .sheet(isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Diagnosi audio").font(.system(size: 18, weight: .heavy)).foregroundStyle(Theme.gradient)
                Text("Premi Copia e incolla il testo nella chat con Claude.").font(.caption).foregroundColor(Theme.soft)
                ScrollView {
                    Text(report ?? "").font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button("Copia") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report ?? "", forType: .string)
                    }.buttonStyle(NeonButtonStyle())
                    Spacer()
                    Button("Chiudi") { report = nil }.buttonStyle(NeonButtonStyle(prominent: false))
                }
            }
            .padding(18).frame(width: 720, height: 440).background(Theme.bg)
        }
    }
}

// MARK: Repertori

struct RepertoirePanel: View {
    @ObservedObject var console: KaraokeConsole
    var index: Int
    @State private var dropTarget = false

    var body: some View {
        let rep = console.repertoires[index]
        Panel {
            HStack {
                Image(systemName: index == 0 ? "person.fill" : "person.crop.circle.badge.plus").foregroundColor(index == 0 ? Theme.cyan : Theme.magenta)
                Menu {
                    Text("Apri un repertorio salvato:")
                    ForEach(console.allRepertoires) { r in
                        Button((r.id == rep.id ? "✓ " : "") + r.name + "  (\(r.paths.count))") { console.open(r.id, in: index) }
                    }
                    Divider()
                    Button("Nuovo repertorio…") {
                        if let n = askName("Nuovo repertorio", "Nome del cantante o della vocalist (es. Rossella):") { console.newRepertoire(named: n, in: index) }
                    }
                    Button("Duplica \"\(rep.name)\"…") {
                        if let n = askName("Duplica repertorio", "Nome della copia (canzoni e tonalità vengono copiate):", value: rep.name + " (copia)") { console.duplicateRepertoire(in: index, named: n) }
                    }
                    Button("Rinomina \"\(rep.name)\"…") {
                        if let n = askName("Rinomina repertorio", "Nuovo nome:", value: rep.name), !n.isEmpty { console.repertoires[index].name = n }
                    }
                    Divider()
                    Button("Elimina \"\(rep.name)\"") { if confirm("Eliminare il repertorio \"\(rep.name)\" con le sue tonalità?") { console.deleteRepertoire(in: index) } }
                } label: {
                    Text(rep.name).font(.system(size: 13, weight: .heavy))
                }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Scegli quale repertorio aprire qui, o creane uno nuovo")
                Spacer()
                Text("\(rep.paths.filter { console.played.contains($0) }.count)/\(rep.paths.count)").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.soft)
            }
            if rep.paths.isEmpty {
                Text("Trascina qui i brani dall'archivio o dal Finder (MIDI, KAR, MP3, video).")
                    .font(.caption).foregroundColor(Theme.soft).frame(maxWidth: .infinity, minHeight: 90)
            } else {
                List {
                    ForEach(Array(rep.items.enumerated()), id: \.element.path) { i, it in
                        row(i, it)
                    }
                    .onMove { console.move(index, from: $0, to: $1) }
                    .onInsert(of: [.fileURL]) { at, providers in
                        DropHelper.urls(from: providers) { console.add($0, to: index, at: at) }
                    }
                }
                .frame(minHeight: 180, maxHeight: 320)
            }
            HStack {
                Button("Aggiungi…") { addFiles() }.buttonStyle(NeonButtonStyle(prominent: false))
                Button("Azzera spunte") { console.resetPlayed() }.buttonStyle(.borderless).font(.system(size: 11))
                Spacer()
                Button("Svuota") { console.clear(index) }.buttonStyle(.borderless).font(.system(size: 11)).disabled(rep.paths.isEmpty)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTarget) { providers in
            DropHelper.urls(from: providers) { console.add($0, to: index) }
            return true
        }
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(index == 0 ? Theme.cyan : Theme.magenta, lineWidth: dropTarget ? 2 : 0))
    }

    private func row(_ i: Int, _ it: LibraryItem) -> some View {
        let onA = console.deckA.item?.path == it.path, onB = console.deckB.item?.path == it.path
        let done = console.played.contains(it.path)
        return HStack(spacing: 8) {
            Text("\(i + 1)").font(.system(size: 10, weight: .bold)).frame(width: 20).foregroundColor(Theme.soft)
            let cloud = ICloudFiles.needsDownload(it.url)
            Image(systemName: done ? "checkmark.circle.fill" : (cloud ? "icloud.and.arrow.down" : it.kind.icon))
                .foregroundColor(done ? .green : (cloud ? Theme.warn : Theme.cyan))
                .help(cloud ? "Sta arrivando da iCloud" : "")
            VStack(alignment: .leading, spacing: 0) {
                Text(it.title).font(.system(size: 12, weight: onA || onB ? .bold : .regular)).lineLimit(1)
                    .foregroundColor(done ? Theme.soft : Theme.ink)
                if !it.artist.isEmpty { Text(it.artist).font(.system(size: 10)).foregroundColor(Theme.soft).lineLimit(1) }
            }
            Spacer()
            if let k = console.repertoires[index].transpose[it.path] {
                Text(k > 0 ? "+\(k)" : "\(k)").font(.system(size: 10, weight: .heavy)).foregroundColor(Theme.warn)
                    .help("Tonalità memorizzata in questo repertorio")
            }
            if let t = console.repertoires[index].tempo[it.path] {
                Text("\(Int((t * 100).rounded()))%").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.soft)
            }
            if onA { Text("A").font(.system(size: 10, weight: .heavy)).foregroundColor(Theme.cyan) }
            if onB { Text("B").font(.system(size: 10, weight: .heavy)).foregroundColor(Theme.magenta) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { console.loadOnFreeDeck(it, from: index) }
        .onDrag { NSItemProvider(object: it.url as NSURL) }
        .contextMenu {
            Button("Carica sulla consolle A") { console.load(it, into: .a, from: index) }
            Button("Carica sulla consolle B") { console.load(it, into: .b, from: index) }
            Divider()
            Button("Togli dal repertorio") { console.remove(it.path, from: index) }
            Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting([it.url]) }
        }
    }

    private func addFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.allowedContentTypes = SongKind.extensions.compactMap { UTType(filenameExtension: $0) }
        p.message = "Scegli i brani per \(console.repertoires[index].name)"
        guard p.runModalRemembering() == .OK else { return }
        console.add(p.urls, to: index)
    }
}


// MARK: Serate salvate

/// Barra delle serate: con un clic apre il tuo repertorio e quello della vocalist della serata, con tutte le tonalità.
struct SerataBar: View {
    @ObservedObject var console: KaraokeConsole

    var body: some View {
        Panel {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.clock").foregroundColor(Theme.magenta)
                Text("SERATA").font(.system(size: 12, weight: .heavy)).tracking(1.2)
                Menu {
                    if console.serate.isEmpty { Text("Nessuna serata salvata") }
                    ForEach(console.serate) { s in
                        Button((s.id == console.currentSerata ? "✓ " : "") + s.name) { console.loadSerata(s.id) }
                    }
                } label: {
                    Text(console.serate.first { $0.id == console.currentSerata }?.name ?? "Scegli una serata…")
                        .font(.system(size: 13, weight: .semibold))
                }
                .menuStyle(.borderlessButton).fixedSize()
                Text("\(console.repertoires[0].name) + \(console.repertoires[1].name)").font(.system(size: 11)).foregroundColor(Theme.soft).lineLimit(1)
                Spacer()
                Button(action: {
                    if let n = askName("Salva serata", "Nome della serata (es. Serata con Rossella):", value: "Serata con " + console.repertoires[1].name) { console.saveSerata(named: n) }
                }) { Label("Salva serata", systemImage: "square.and.arrow.down") }
                .buttonStyle(NeonButtonStyle(prominent: false))
                .help("Salva la coppia di repertori aperti: la riapri con un clic")
                if let id = console.currentSerata, let s = console.serate.first(where: { $0.id == id }) {
                    Button(action: { if confirm("Eliminare la serata \"\(s.name)\"? I repertori restano.") { console.deleteSerata(id) } }) {
                        Image(systemName: "trash")
                    }.buttonStyle(NeonButtonStyle(prominent: false)).help("Elimina questa serata (i repertori restano)")
                }
            }
        }
    }
}

/// Finestrella per scrivere un nome.
func askName(_ title: String, _ message: String, value: String = "") -> String? {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = message
    a.addButton(withTitle: "OK")
    a.addButton(withTitle: "Annulla")
    let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
    f.stringValue = value
    a.accessoryView = f
    a.window.initialFirstResponder = f
    guard a.runModal() == .alertFirstButtonReturn else { return nil }
    return f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
}

func confirm(_ message: String) -> Bool {
    let a = NSAlert()
    a.messageText = message
    a.addButton(withTitle: "Elimina")
    a.addButton(withTitle: "Annulla")
    return a.runModal() == .alertFirstButtonReturn
}
