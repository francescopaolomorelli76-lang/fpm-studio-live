import Foundation

/// File su iCloud Drive con "Ottimizza spazio": sul Mac c'è solo un segnaposto finché non si scaricano.
/// Qui si scaricano da soli e si aspetta che arrivino.
enum ICloudFiles {
    /// Segnaposto di macOS 12 e precedenti: ".Nome.mp3.icloud" nella stessa cartella.
    static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
    }

    static func needsDownload(_ url: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: placeholder(for: url).path) { return true }
        if let v = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
           v.isUbiquitousItem == true, let st = v.ubiquitousItemDownloadingStatus, st != .current { return true }
        return false
    }

    static func startDownload(_ url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    /// Avvia lo scaricamento dei file che ne hanno bisogno (in sottofondo, senza attendere).
    static func prefetch(_ urls: [URL]) {
        DispatchQueue.global(qos: .utility).async {
            for u in urls where needsDownload(u) { startDownload(u) }
        }
    }

    /// Scarica il file e chiama `completion(true)` sul thread principale quando è pronto (massimo 4 minuti).
    static func ensure(_ url: URL, completion: @escaping (Bool) -> Void) {
        guard needsDownload(url) else { completion(true); return }
        startDownload(url)
        let start = Date()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { t in
            let fm = FileManager.default
            if !needsDownload(url), fm.fileExists(atPath: url.path), fm.isReadableFile(atPath: url.path) {
                t.invalidate(); completion(true)
            } else if Date().timeIntervalSince(start) > 240 {
                t.invalidate(); completion(false)
            } else if Int(Date().timeIntervalSince(start) * 2) % 20 == 0 {
                startDownload(url)   // ogni 10 secondi lo richiedo di nuovo
            }
        }
    }
}
