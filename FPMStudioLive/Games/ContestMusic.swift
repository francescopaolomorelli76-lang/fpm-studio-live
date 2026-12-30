import Foundation
import AVFoundation

/// Musica della proclamazione (sottofondo da gara, si abbassa quando parla la voce) e applauso da stadio per il primo posto.
/// I brani sono nell'app (creati con Suno): tmb_sfx_proclamazione.mp3 e tmb_sfx_stadio.mp3.
final class ContestMusic {
    private var bed: AVAudioPlayer?
    private var cheer: AVAudioPlayer?
    private var fadeTimer: Timer?
    private let full: Float = 0.55, ducked: Float = 0.16

    static var available: Bool { TombolaVoice.clipURL("sfx_proclamazione") != nil }

    func startBed() {
        stopAll()
        guard let u = TombolaVoice.clipURL("sfx_proclamazione"), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        p.numberOfLoops = -1
        p.volume = 0
        p.play()
        bed = p
        p.setVolume(full, fadeDuration: 1.5)
    }

    /// La voce parla: musica sotto. Ha finito: musica su.
    func duck(_ speaking: Bool) {
        guard let p = bed, p.isPlaying, fadeTimer == nil else { return }
        p.setVolume(speaking ? ducked : full, fadeDuration: speaking ? 0.3 : 0.9)
    }

    /// Ovazione da stadio per il vincitore.
    func cheerWinner() {
        guard let u = TombolaVoice.clipURL("sfx_stadio"), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        p.volume = 1
        p.play()
        cheer = p
    }

    /// Sfuma e ferma la musica di sottofondo.
    func fadeOut(_ seconds: Double = 4) {
        guard let p = bed else { return }
        p.setVolume(0, fadeDuration: seconds)
        fadeTimer?.invalidate()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: seconds + 0.1, repeats: false) { [weak self] _ in
            self?.bed?.stop(); self?.bed = nil; self?.fadeTimer = nil
        }
    }

    func stopAll() {
        fadeTimer?.invalidate(); fadeTimer = nil
        bed?.stop(); bed = nil
        cheer?.stop(); cheer = nil
    }
}
