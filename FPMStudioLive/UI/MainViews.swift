import SwiftUI
import AVFoundation
import CoreAudioKit
import AppKit
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
    case karaoke, dj, audioLab, games, piano, ai, advanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .karaoke: return "Karaoke"
        case .dj: return "Atomix"
        case .audioLab: return "Audio Lab"
        case .games: return "Giochi"
        case .piano: return "Piano Studio"
        case .ai: return "AI Studio"
        case .advanced: return "Funzioni avanzate"
        }
    }
    var icon: String {
        switch self {
        case .karaoke: return "music.mic"
        case .dj: return "dial.max"
        case .audioLab: return "waveform"
        case .games: return "circle.grid.3x3.fill"
        case .piano: return "pianokeys"
        case .ai: return "wand.and.stars"
        case .advanced: return "slider.horizontal.3"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var player: KaraokePlayer
    @EnvironmentObject var library: Library
    @EnvironmentObject var danceLibrary: DanceLibrary
    @EnvironmentObject var dj: DJController
    @EnvironmentObject var mic: MicEngine
    @EnvironmentObject var piano: PianoStudioModel
    @EnvironmentObject var ai: AIStudioModel
    @EnvironmentObject var sampler: SamplerEngine
    @EnvironmentObject var multitrack: MultitrackPlayer
    @EnvironmentObject var medley: MedleyCreator
    @EnvironmentObject var background: BackgroundMusic
    @EnvironmentObject var web: WebMonitor
    @EnvironmentObject var recorder: VoiceRecorder
    @EnvironmentObject var shortcuts: ShortcutManager
    @EnvironmentObject var tombola: TombolaGame
    @EnvironmentObject var console: KaraokeConsole
    @EnvironmentObject var contest: KaraokeContest
    @EnvironmentObject var audioLab: AudioLabModel
    @State private var section: AppSection = .karaoke
    @State private var showLibrary = true
    /// L'app si apre solo dopo il codice di attivazione (se la versione lo richiede). Va inserito a ogni apertura.
    @State private var activated = !Activation.isRequired

    var body: some View {
        VStack(spacing: 0) {
            header
            // La barra in alto resta sempre visibile; sotto, ogni sezione si adatta alla finestra
            // (colonne affiancate o una sotto l'altra) e scorre in verticale se serve.
            GeometryReader { geo in
                let libWidth: CGFloat = showLibrary ? (geo.size.width < 1000 ? 220 : 270) : 0
                let contentWidth = geo.size.width - libWidth - 24 - (showLibrary ? 12 : 0)
                HStack(alignment: .top, spacing: 12) {
                    if showLibrary {
                        LibraryView(library: section == .dj ? danceLibrary : library, player: player, dj: dj, piano: piano, ai: ai, section: $section)
                            .id(section == .dj ? "ballabili" : "karaoke")
                            .frame(width: libWidth)
                    }
                    Group {
                        switch section {
                        case .karaoke:
                            KaraokeConsoleView(console: console, library: library, mic: mic)
                        case .dj:
                            ScrollView(.vertical) { DJView(dj: dj, library: library).padding(.trailing, 6) }
                        case .audioLab:
                            ScrollView(.vertical) { AudioLabView(model: audioLab).padding(.trailing, 6) }
                        case .games:
                            ScrollView(.vertical) { GamesView(tombola: tombola, contest: contest).padding(.trailing, 6) }
                        case .piano:
                            ScrollView(.vertical) { PianoStudioView(model: piano).padding(.trailing, 6) }
                        case .ai:
                            ScrollView(.vertical) { AIStudioView(model: ai, player: player, library: library) { section = .karaoke }.padding(.trailing, 6) }
                        case .advanced:
                            AdvancedView(player: player, sampler: sampler, multitrack: multitrack, medley: medley,
                                         background: background, web: web, recorder: recorder, shortcuts: shortcuts)
                        }
                    }
                    .environment(\.contentWidth, contentWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .padding(12)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundColor(Theme.ink)
        .preferredColorScheme(.dark)
        .overlay(Group { if !activated { ActivationView { withAnimation { activated = true } } } })
        .frame(minWidth: 720, minHeight: 480)
        // Monitor web e testo per il pubblico seguono la consolle in onda.
        .onReceive(console.$live) { _ in web.player = console.liveDeck }
        .onReceive(NotificationCenter.default.publisher(for: .fpmShowSection)) { n in
            if let s = n.object as? String, let sec = AppSection(rawValue: s) { section = sec }
        }
        .onAppear {
            player.library = library
            shortcuts.player = player
            shortcuts.install()
            web.player = player
            background.bind(to: player)
            player.onPlaySample = { [weak s = sampler] slot in s?.trigger(slot) }
            console.deckB.library = library
            contest.console = console
            contest.library = library
            console.deckB.onPlaySample = { [weak s = sampler] slot in s?.trigger(slot) }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image("Logo").resizable().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 0) {
                Text("FPM Music Live").font(.system(size: 18, weight: .heavy)).foregroundStyle(Theme.gradient)
                Text("Karaoke · DJ · Giochi · Piano · AI").font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundColor(Theme.soft)
            }
            Spacer()
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) {
                ForEach(AppSection.allCases) { s in
                    Button(action: { section = s }) {
                        Label(s.label, systemImage: s.icon).font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .foregroundColor(section == s ? .white : Theme.soft)
                            .background(Group {
                                if section == s { Capsule().fill(Theme.gradient) } else { Capsule().fill(Theme.bg2) }
                            })
                    }.buttonStyle(.plain)
                }
            } }
            Spacer()
            Button(action: { withAnimation { showLibrary.toggle() } }) { Image(systemName: "sidebar.left") }
                .buttonStyle(NeonButtonStyle(prominent: false)).help("Mostra/nascondi archivio")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.bg.opacity(0.9))
        .overlay(Rectangle().fill(Theme.line).frame(height: 1), alignment: .bottom)
    }
}

struct LibraryView: View {
    @ObservedObject var library: Library
    @ObservedObject var player: KaraokePlayer
    var dj: DJController
    var piano: PianoStudioModel
    var ai: AIStudioModel
    @Binding var section: AppSection
    @State private var selection: LibraryItem?
    @EnvironmentObject var console: KaraokeConsole

    private var dance: Bool { library.kind == .dance }

    var body: some View {
        Panel(title: library.title, icon: dance ? "figure.socialdance" : "music.mic") {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.soft)
                TextField(dance ? "Cerca tra i ballabili" : "Cerca titolo o artista", text: $library.search).textFieldStyle(.plain)
            }
            .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg2))
            if dance {
                categoryList
            } else {
                HStack(spacing: 4) {
                    Chip(text: "Tutti", selected: library.kindFilter == nil) { library.kindFilter = nil }
                    Chip(text: "MIDI", selected: library.kindFilter == .midi) { library.kindFilter = .midi }
                    Chip(text: "Audio", selected: library.kindFilter == .audio) { library.kindFilter = .audio }
                    Chip(text: "Video", selected: library.kindFilter == .video) { library.kindFilter = .video }
                }
            }
            List(library.filtered, id: \.self, selection: $selection) { it in
                HStack(spacing: 8) {
                    Image(systemName: it.kind.icon).foregroundColor(it == player.item ? Theme.magenta : Theme.cyan).frame(width: 16)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(it.title).font(.system(size: 12, weight: it == player.item ? .bold : .regular)).lineLimit(1)
                        let sub = [it.artist, (dance && library.categoryFilter == nil) ? (it.category ?? "") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !sub.isEmpty { Text(sub).font(.system(size: 10)).foregroundColor(Theme.soft).lineLimit(1) }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    if dance { dj.load(it.url, into: dj.deckA.isPlaying ? dj.deckB : dj.deckA); section = .dj }
                    else { console.loadOnFreeDeck(it); section = .karaoke }
                }
                .onDrag { NSItemProvider(object: it.url as NSURL) }
                .contextMenu { menu(it) }
            }
            .frame(minHeight: 200)
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        if let u = url { DispatchQueue.main.async { library.addFiles([u]) } }
                    }
                }
                return true
            }
            HStack {
                Text(library.scanning ? "Scansione…" : "\(library.filtered.count) brani").font(.caption).foregroundColor(Theme.soft)
                Spacer()
                Menu {
                    Button(dance ? "Aggiungi cartella di ballabili…" : "Aggiungi cartella di canzoni…") { library.addFolder() }
                    if !library.folders.isEmpty {
                        Divider()
                        Text("Togli dall'archivio:")
                        ForEach(library.folders, id: \.self) { f in
                            Button("✕  " + URL(fileURLWithPath: f).lastPathComponent) { library.removeFolder(f) }
                        }
                    }
                } label: { Label("Cartelle", systemImage: "folder.badge.plus") }
                .menuStyle(.borderlessButton).frame(width: 96)
                .help(dance ? "Le cartelle dei ballabili: ognuna (o ogni sua sottocartella) diventa una categoria" : "Le cartelle delle canzoni karaoke")
                Button(action: { library.rescan() }) { Image(systemName: "arrow.clockwise") }.buttonStyle(NeonButtonStyle(prominent: false))
            }
        }
    }

    /// Categorie dei ballabili (Liscio, Baciata, Lenti…): si tocca per vedere solo quei brani.
    private var categoryList: some View {
        VStack(alignment: .leading, spacing: 4) {
            if library.folders.isEmpty {
                Text("Aggiungi le cartelle dei ballabili con \"Cartelle\": ogni cartella (o sottocartella: Liscio, Baciata, Lenti, Balli di gruppo…) diventa una categoria.")
                    .font(.system(size: 11)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        categoryRow("Tutte le categorie", count: library.items.count, selected: library.categoryFilter == nil) { library.categoryFilter = nil }
                        ForEach(library.categories, id: \.name) { c in
                            categoryRow(c.name, count: c.count, selected: library.categoryFilter == c.name) { library.categoryFilter = c.name }
                                .contextMenu {
                                    Button("Metti tutta la categoria nella playlist automix") {
                                        dj.playlist += library.items(inCategory: c.name).map { $0.url }; section = .dj
                                    }
                                    Button("Sostituisci la playlist con questa categoria") {
                                        dj.playlist = library.items(inCategory: c.name).map { $0.url }; section = .dj
                                    }
                                }
                        }
                    }
                }.frame(maxHeight: 170)
                if let c = library.categoryFilter {
                    Button(action: { dj.playlist += library.items(inCategory: c).map { $0.url }; section = .dj }) {
                        Label("Tutta \"\(c)\" nella playlist", systemImage: "text.badge.plus")
                    }.buttonStyle(NeonButtonStyle(prominent: false)).font(.system(size: 11))
                }
            }
        }
    }

    private func categoryRow(_ name: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: selected ? "folder.fill" : "folder").foregroundColor(selected ? Theme.magenta : Theme.cyan)
                Text(name).font(.system(size: 12, weight: selected ? .bold : .regular)).lineLimit(1)
                Spacer()
                Text("\(count)").font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.soft)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.violet.opacity(0.25) : Color.clear))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func menu(_ it: LibraryItem) -> some View {
        if dance {
            Button("Carica nel deck A") { dj.load(it.url, into: dj.deckA); section = .dj }
            Button("Carica nel deck B") { dj.load(it.url, into: dj.deckB); section = .dj }
            Button("Aggiungi alla playlist automix") { dj.playlist.append(it.url) }
            if let c = it.category {
                Button("Tutta la categoria \"\(c)\" nella playlist") { dj.playlist += library.items(inCategory: c).map { $0.url } }
            }
        } else {
            Button("Canta ora (consolle libera)") { console.loadOnFreeDeck(it); section = .karaoke }
            Button("Carica sulla consolle karaoke A") { console.load(it, into: .a); section = .karaoke }
            Button("Carica sulla consolle karaoke B") { console.load(it, into: .b); section = .karaoke }
            Button("Aggiungi a \(console.repertoires[0].name)") { console.add([it.url], to: 0) }
            Button("Aggiungi a \(console.repertoires[1].name)") { console.add([it.url], to: 1) }
            Divider()
            Button("Carica nel deck A di Atomix") { dj.load(it.url, into: dj.deckA); section = .dj }
            Button("Carica nel deck B di Atomix") { dj.load(it.url, into: dj.deckB); section = .dj }
            if it.kind != .video {
                Divider()
                Button("Apri nel Piano Studio") { piano.open(it.url); section = .piano }
            }
            Button("Usa come traccia in AI Studio") { ai.setReference(it.url); section = .ai }
        }
        Divider()
        Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting([it.url]) }
    }
}

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @EnvironmentObject var player: KaraokePlayer
    @State private var found: [URL] = []
    @StateObject private var sfStore = SoundFontStore()
    @State private var plugins: [AVAudioUnitComponent] = GMSynth.installedInstruments()
    @State private var searching = false

    var body: some View {
        TabView {
            ScrollView { Form {
                Section(header: Text("Suoni professionali: scarica e usa")) {
                    SoundFontStoreView(store: sfStore) { u in
                        settings.soundFontPath = u.path
                        player.reloadSoundFont()
                    }
                    HStack {
                        Button("Installa i SoundFont dalla cartella Download") {
                            if let u = sfStore.importFromDownloads().first { settings.soundFontPath = u.path; player.reloadSoundFont() }
                        }
                        Button("Importa .sf2 / .zip…") {
                            let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedFileTypes = ["sf2", "dls", "zip", "sf3"]
                            if p.runModalRemembering() == .OK, let u = sfStore.importFiles(p.urls).installed.first { settings.soundFontPath = u.path; player.reloadSoundFont() }
                        }
                    }
                }
                Section(header: Text("Strumento professionale (plugin Audio Unit)")) {
                    Text("Per il suono più fedele delle basi MIDI karaoke usa un modulo GM/GS professionale installato sul Mac, per esempio Roland Sound Canvas VA. Compaiono qui tutti gli strumenti Audio Unit installati.")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    Picker("Strumento", selection: Binding(get: { settings.synthPluginID }, set: { id in
                        if id.isEmpty { player.reloadSoundFont(); return }
                        let name = plugins.first { GMSynth.identifier($0.audioComponentDescription) == id }.map { $0.manufacturerName + " " + $0.name } ?? id
                        settings.synthPluginID = id
                        settings.synthPluginName = name
                        player.usePlugin(id: id, name: name)
                    })) {
                        Text("Nessuno (usa il SoundFont qui sotto)").tag("")
                        ForEach(plugins, id: \.self) { c in
                            Text("\(c.manufacturerName) — \(c.name)").tag(GMSynth.identifier(c.audioComponentDescription))
                        }
                    }
                    if !settings.synthPluginID.isEmpty {
                        Button("Apri il pannello del plugin") { PluginWindow.show(AudioHub.shared.synth.node, title: settings.synthPluginName) }
                    }
                }
                Section(header: Text("Suoni (SoundFont)")) {
                    Text("Carica il SoundFont .sf2 di Win Live (o un altro .sf2/.dls). Il file resta sul tuo disco e viene letto solo da questa app.")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text(settings.soundFontName).bold()
                        Spacer()
                        Button("Scegli .sf2…") { chooseSF2() }
                        Button("Suoni inclusi (GeneralUser GS)") { settings.soundFontPath = ""; player.reloadSoundFont() }
                    }
                    HStack {
                        Button(searching ? "Cerco…" : "Cerca SoundFont sul Mac") { search() }.disabled(searching)
                        Spacer()
                    }
                    ForEach(found, id: \.self) { u in
                        HStack {
                            Text(u.lastPathComponent)
                            Text(u.deletingLastPathComponent().path).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            Spacer()
                            Button("Usa") { settings.soundFontPath = u.path; player.reloadSoundFont() }
                        }
                    }
                    HStack {
                        Text("Riverbero sintetizzatore")
                        Slider(value: $settings.synthReverb, in: 0...50)
                    }
                    Toggle("EQ \"professionale\" sulle basi MIDI (bassi pieni, alti chiari)", isOn: $settings.synthEQ)
                }
            } }
            .padding()
            .tabItem { Label("Suoni", systemImage: "speaker.wave.3") }

            Form {
                Picker("Accordi", selection: $settings.notation) { ForEach(ChordNotation.allCases) { Text($0.label).tag($0) } }
                Toggle("Mostra gli accordi sopra il testo", isOn: $settings.showChords)
                HStack { Text("Dimensione testo"); Slider(value: $settings.lyricsFontSize, in: 30...110); Text("\(Int(settings.lyricsFontSize))") }
                Toggle("Passa da solo al brano successivo della scaletta", isOn: $settings.autoAdvance)
                HStack { Text("Pausa tra i brani"); Slider(value: $settings.pauseBetweenSongs, in: 0...20, step: 1); Text("\(Int(settings.pauseBetweenSongs)) s") }
            }
            .padding()
            .tabItem { Label("Karaoke", systemImage: "music.mic") }

            Form {
                HStack { Text("Dissolvenza automix"); Slider(value: $settings.crossfadeSeconds, in: 2...20, step: 1); Text("\(Int(settings.crossfadeSeconds)) s") }
                Section(header: Text("Cartelle dell'archivio")) {
                    ForEach(settings.libraryFolders, id: \.self) { f in Text(f).font(.caption) }
                }
            }
            .padding()
            .tabItem { Label("DJ e archivio", systemImage: "dial.max") }
        }
        .frame(width: 720, height: 620)
    }

    private func chooseSF2() {
        let p = NSOpenPanel()
        p.allowedContentTypes = ["sf2", "sf3", "dls"].compactMap { UTType(filenameExtension: $0) }
        p.message = "Scegli il SoundFont (per esempio quello scaricato con Win Live)"
        if p.runModalRemembering() == .OK, let u = p.url {
            settings.soundFontPath = u.path
            player.reloadSoundFont()
        }
    }

    private func search() {
        searching = true
        DispatchQueue.global(qos: .userInitiated).async {
            let r = AppSettings.findSoundFonts()
            DispatchQueue.main.async { found = r; searching = false }
        }
    }
}

/// Finestra con l'interfaccia del plugin (per scegliere kit, effetti, modalità GS del modulo).
enum PluginWindow {
    static func show(_ unit: AVAudioUnit, title: String) {
        unit.auAudioUnit.requestViewController { vc in
            DispatchQueue.main.async {
                guard let vc = vc else { return }
                let w = NSWindow(contentViewController: vc)
                w.title = title
                w.makeKeyAndOrderFront(nil)
            }
        }
    }
}

/// Schermata di attivazione all'apertura: codice a 6 cifre che cambia ogni 30 secondi,
/// generato sull'iPhone del titolare (app Password di Apple, Google Authenticator o simili).
struct ActivationView: View {
    var onSuccess: () -> Void
    @State private var code = ""
    @State private var message = ""
    @State private var attempts = 0
    @State private var lockedUntil: Date?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Image("Logo").resizable().scaledToFit().frame(width: 150, height: 150).clipShape(RoundedRectangle(cornerRadius: 30))
                    .shadow(color: Theme.violet.opacity(0.6), radius: 24)
                Text("FPM Music Live").font(.system(size: 30, weight: .heavy)).foregroundStyle(Theme.gradient)
                Text("Inserisci il codice di attivazione").font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                Text("Il codice ha 6 cifre e cambia ogni 30 secondi. Chiedilo al titolare della licenza.")
                    .font(.system(size: 12)).foregroundColor(Theme.soft).multilineTextAlignment(.center).frame(maxWidth: 360)
                TextField("000 000", text: $code)
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .padding(12)
                    .frame(width: 260)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.bg2))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.violet, lineWidth: 1))
                    .onChange(of: code) { v in
                        let digits = String(v.filter { $0.isNumber }.prefix(6))
                        if digits != v { code = digits }
                        if digits.count == 6 { submit() }
                    }
                    .onSubmit { submit() }
                Button("Attiva") { submit() }.buttonStyle(NeonButtonStyle()).keyboardShortcut(.defaultAction)
                    .disabled(code.count != 6)
                Text(message).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.warn).frame(height: 18)
                Text("Aggiornamento e integrazione a cura di FPM WebDesignTech © 2027. Tutti i diritti riservati sulle modifiche originali, nei limiti delle licenze dei componenti utilizzati. “FPM Music Live”").font(.system(size: 10)).foregroundColor(Theme.soft).multilineTextAlignment(.center).frame(maxWidth: 420)
            }
            .padding(40)
        }
        .preferredColorScheme(.dark)
    }

    private func submit() {
        if let l = lockedUntil, l > Date() {
            message = "Troppi tentativi: riprova tra \(Int(l.timeIntervalSinceNow.rounded(.up))) secondi"; return
        }
        if Activation.check(code) {
            message = ""
            onSuccess()
        } else {
            attempts += 1
            code = ""
            if attempts >= 5 { lockedUntil = Date().addingTimeInterval(60); attempts = 0; message = "Troppi tentativi: attendi un minuto" }
            else { message = "Codice non valido o scaduto: usa quello che vedi adesso sull'iPhone" }
        }
    }
}
