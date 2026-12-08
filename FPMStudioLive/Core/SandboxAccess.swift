import Foundation
import AppKit

/// Versione App Store (sandbox): l'app può aprire solo i file e le cartelle che l'utente ha scelto.
/// Qui si salvano i "segnalibri di sicurezza" di ogni file o cartella scelti o trascinati,
/// così all'apertura successiva archivio, repertori, SoundFont e musiche sono ancora accessibili.
/// Fuori dalla sandbox (versione Developer ID) non fa nulla.
enum SandboxAccess {
    private static let key = "sandbox.segnalibri"
    private static var active: [URL] = []

    static var isSandboxed: Bool { ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil }

    static func remember(_ urls: [URL]) {
        guard isSandboxed, !urls.isEmpty else { return }
        var dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        for u in urls where u.isFileURL {
            let p = u.standardizedFileURL.path
            // Già coperto da una cartella ricordata.
            if dict.keys.contains(where: { p == $0 || p.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }) { continue }
            guard let d = try? u.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) else { continue }
            dict[p] = d
            if u.startAccessingSecurityScopedResource() { active.append(u) }
        }
        UserDefaults.standard.set(dict, forKey: key)
    }

    /// All'avvio: riapre l'accesso a tutto ciò che l'utente aveva scelto.
    static func restoreAll() {
        guard isSandboxed else { return }
        let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        var fresh = dict
        for (p, d) in dict {
            var stale = false
            guard let u = try? URL(resolvingBookmarkData: d, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                fresh[p] = nil; continue
            }
            if u.startAccessingSecurityScopedResource() { active.append(u) }
            if stale, let nd = try? u.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
                fresh[p] = nd
            }
        }
        UserDefaults.standard.set(fresh, forKey: key)
    }
}

extension NSSavePanel {
    /// Come runModal(), ma ricorda i file e le cartelle scelti (necessario nella versione App Store).
    func runModalRemembering() -> NSApplication.ModalResponse {
        let r = runModal()
        if r == .OK, let open = self as? NSOpenPanel { SandboxAccess.remember(open.urls) }
        return r
    }
}
