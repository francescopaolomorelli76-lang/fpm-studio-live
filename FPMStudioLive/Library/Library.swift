import Foundation
import AppKit

enum SongKind: String, Codable {
    case midi, audio, video
    var icon: String {
        switch self {
        case .midi: return "pianokeys"
        case .audio: return "waveform"
        case .video: return "film"
        }
    }
    static func of(_ url: URL) -> SongKind? {
        switch url.pathExtension.lowercased() {
        case "mid", "midi", "kar", "rmi": return .midi
        case "mp3", "m4a", "wav", "aif", "aiff", "flac", "caf", "aac", "ogg", "zip", "cdg": return .audio
        case "mp4", "mov", "m4v": return .video
        default: return nil
        }
    }
    static let extensions = ["mid", "midi", "kar", "rmi", "mp3", "m4a", "wav", "aif", "aiff", "flac", "caf", "aac", "ogg", "zip", "cdg", "mp4", "mov", "m4v"]
}

struct LibraryItem: Identifiable, Hashable, Codable {
    var id: String { path }
    var path: String
    var title: String
    var artist: String
    var kind: SongKind
    /// Categoria (per i ballabili: Liscio, Baciata, Lenti…): sottocartella o cartella di provenienza.
    var category: String?
    var url: URL { URL(fileURLWithPath: path) }
    var hasLyrics: Bool { FileManager.default.fileExists(atPath: SongSidecar.url(for: url).path) || kind == .midi }

    init(url: URL) {
        path = url.path
        kind = SongKind.of(url) ?? .audio
        // "Artista - Titolo" come nei nomi file di Win Live.
        let name = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
        let parts = name.components(separatedBy: " - ")
        if parts.count >= 2 {
            artist = parts[0].trimmingCharacters(in: .whitespaces)
            title = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
        } else {
            artist = ""
            title = name
        }
    }
}

/// Archivio dei brani (cartelle scelte dall'utente). Ce ne sono due separati:
/// le canzoni karaoke e i brani ballabili di Atomix, questi ultimi divisi in categorie.
class Library: ObservableObject {
    enum Kind { case karaoke, dance }
    let kind: Kind
    @Published private(set) var items: [LibraryItem] = []
    @Published private(set) var folders: [String] { didSet { saveFolders() } }
    @Published var search = ""
    @Published var kindFilter: SongKind?
    /// Categoria scelta (nil = tutte).
    @Published var categoryFilter: String?
    @Published private(set) var scanning = false
    @Published var setlist: [LibraryItem] = [] { didSet { saveSetlist() } }

    private let settings = AppSettings.shared
    private var cacheURL: URL { AppPaths.support.appendingPathComponent(kind == .karaoke ? "archivio.json" : "archivio-ballabili.json") }
    private var foldersKey: String { kind == .karaoke ? "libraryFolders" : "danceFolders" }

    var title: String { kind == .karaoke ? "Canzoni karaoke" : "Brani ballabili" }

    init(kind: Kind = .karaoke) {
        self.kind = kind
        folders = UserDefaults.standard.stringArray(forKey: kind == .karaoke ? "libraryFolders" : "danceFolders") ?? []
        if let d = try? Data(contentsOf: cacheURL), let list = try? JSONDecoder().decode([LibraryItem].self, from: d) { items = list }
        if kind == .karaoke, let paths = UserDefaults.standard.stringArray(forKey: "setlist") {
            setlist = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { LibraryItem(url: URL(fileURLWithPath: $0)) }
        }
        if !folders.isEmpty && (items.isEmpty || (kind == .dance && items.contains { $0.category == nil })) { rescan() }
    }

    /// Categorie con il numero di brani, in ordine alfabetico.
    var categories: [(name: String, count: Int)] {
        var c: [String: Int] = [:]
        for i in items { c[i.category ?? "Altri", default: 0] += 1 }
        return c.map { ($0.key, $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var filtered: [LibraryItem] {
        let q = search.lowercased().trimmingCharacters(in: .whitespaces)
        return items.filter { i in
            (kindFilter == nil || i.kind == kindFilter) &&
            (categoryFilter == nil || (i.category ?? "Altri") == categoryFilter) &&
            (q.isEmpty || i.title.lowercased().contains(q) || i.artist.lowercased().contains(q))
        }
    }

    func items(inCategory c: String) -> [LibraryItem] { items.filter { ($0.category ?? "Altri") == c } }

    func addFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = true
        p.prompt = kind == .karaoke ? "Aggiungi alle canzoni karaoke" : "Aggiungi ai ballabili"
        p.message = kind == .karaoke
            ? "Scegli le cartelle con le canzoni da cantare (basi MIDI/KAR, MP3 e video karaoke)"
            : "Scegli le cartelle dei brani ballabili: ogni cartella (o sottocartella, es. Liscio, Baciata, Lenti) diventa una categoria"
        if p.runModalRemembering() == .OK {
            for u in p.urls where !folders.contains(u.path) { folders.append(u.path) }
            rescan()
        }
    }

    func removeFolder(_ path: String) {
        folders.removeAll { $0 == path }
        if let c = categoryFilter, !categories.contains(where: { $0.name == c }) { categoryFilter = nil }
        rescan()
    }

    private func saveFolders() {
        UserDefaults.standard.set(folders, forKey: foldersKey)
        if kind == .karaoke && settings.libraryFolders != folders { settings.libraryFolders = folders }
    }

    /// Categoria di un file: la prima sottocartella sotto quella aggiunta, altrimenti il nome della cartella aggiunta.
    static func category(of file: URL, root: URL) -> String {
        let rc = root.standardizedFileURL.pathComponents, fc = file.standardizedFileURL.pathComponents
        if fc.count > rc.count + 1 { return fc[rc.count] }
        return root.lastPathComponent
    }

    func addFiles(_ urls: [URL]) {
        var set = Set(items.map { $0.path })
        for u in urls where SongKind.of(u) != nil && !set.contains(u.path) {
            items.append(LibraryItem(url: u)); set.insert(u.path)
        }
        items.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        save()
    }

    func rescan() {
        scanning = true
        let folders = self.folders
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [LibraryItem] = []
            let fm = FileManager.default
            for f in folders {
                guard let en = fm.enumerator(at: URL(fileURLWithPath: f), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                for case let u as URL in en where SongKind.extensions.contains(u.pathExtension.lowercased()) {
                    let ext = u.pathExtension.lowercased()
                    // Il .cdg compare già tramite il suo MP3; gli ZIP solo se sembrano karaoke (MP3+G).
                    if ext == "cdg" && MediaResolver.sibling(of: u, exts: MediaResolver.audioExts) != nil { continue }
                    var it = LibraryItem(url: u)
                    it.category = Library.category(of: u, root: URL(fileURLWithPath: f))
                    found.append(it)
                }
            }
            found.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            DispatchQueue.main.async {
                self.items = found
                if let c = self.categoryFilter, !found.contains(where: { ($0.category ?? "Altri") == c }) { self.categoryFilter = nil }
                self.scanning = false
                self.save()
            }
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: cacheURL, options: .atomic) }
    }

    private func saveSetlist() { UserDefaults.standard.set(setlist.map { $0.path }, forKey: "setlist") }

    func enqueue(_ item: LibraryItem) { setlist.append(item) }
}

/// Archivio dei brani ballabili (Atomix): tipo distinto per poterlo passare all'interfaccia accanto a quello karaoke.
final class DanceLibrary: Library {
    init() { super.init(kind: .dance) }
}
