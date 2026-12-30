import Foundation
import AVFoundation
import Accelerate

/// Applausometro: ascolta la sala dal microfono per alcuni secondi e dà un punteggio da 0 a 100.
/// Conta quanto è forte l'applauso e quanto dura (la media su tutto il tempo: un applauso breve vale meno).
/// I fischi (e le urla) non contano: sono note isolate nello spettro, l'applauso è un fruscio su tutte le frequenze.
/// Di ogni istante si misura solo la parte "a fruscio", anche quando qualcuno fischia sopra l'applauso.
final class ApplauseMeter: ObservableObject {
    /// Livello istantaneo 0…1 (per la lancetta).
    @Published private(set) var level = 0.0
    @Published private(set) var running = false
    @Published private(set) var secondsLeft = 0
    @Published var error: String?

    private var engine: AVAudioEngine?
    private var values: [Double] = []
    private var smooth = 0.0
    private var timer: Timer?
    private var fft: FFTSetup?
    private let n = 4096
    private let lock = NSLock()

    /// Ascolta per `seconds` e poi chiama `completion` con il punteggio 0…100 (sul thread principale).
    func measure(seconds: Double, completion: @escaping (Int) -> Void) {
        guard !running else { return }
        let e = AVAudioEngine()
        let input = e.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { error = "Nessun microfono disponibile"; return }
        if fft == nil { fft = vDSP_create_fftsetup(vDSP_Length(log2(Double(n))), FFTRadix(kFFTRadix2)) }
        lock.lock(); values = []; lock.unlock()
        smooth = 0
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(n), format: fmt) { [weak self] buf, _ in
            self?.analyze(buf, sampleRate: fmt.sampleRate)
        }
        do { try e.start() } catch { self.error = "Il microfono non si avvia: \(error.localizedDescription)"; return }
        engine = e
        error = nil
        running = true
        let end = Date().addingTimeInterval(seconds)
        secondsLeft = Int(seconds.rounded(.up))
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            self.lock.lock(); let v = self.values.last ?? 0; self.lock.unlock()
            self.smooth = self.smooth * 0.8 + v * 0.2
            self.level = self.smooth
            self.secondsLeft = max(0, Int(end.timeIntervalSinceNow.rounded(.up)))
            if Date() >= end {
                t.invalidate()
                self.stop()
                self.lock.lock(); let all = self.values; self.lock.unlock()
                let score = all.isEmpty ? 0 : Int((all.reduce(0, +) / Double(all.count) * 100).rounded())
                completion(min(100, max(0, score)))
            }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    /// Solo per le schermate dimostrative: mostra la lancetta a un livello dato.
    func demo(level: Double, seconds: Int) { self.level = level; secondsLeft = seconds; running = false }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        running = false
        level = 0
    }

    /// Valore 0…1 di un blocco audio: forza dell'applauso × quanto somiglia a un applauso.
    private func analyze(_ buf: AVAudioPCMBuffer, sampleRate: Double) {
        guard let ch = buf.floatChannelData?[0], let fft = fft else { return }
        let count = min(Int(buf.frameLength), n)
        guard count == n else { return }
        var rms: Float = 0
        vDSP_rmsqv(ch, 1, &rms, vDSP_Length(n))

        // Spettro con finestra di Hann.
        var win = [Float](repeating: 0, count: n)
        vDSP_hann_window(&win, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        var x = [Float](repeating: 0, count: n)
        vDSP_vmul(ch, 1, win, 1, &x, 1, vDSP_Length(n))
        var re = [Float](repeating: 0, count: n / 2), im = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                x.withUnsafeBufferPointer { xp in
                    xp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
                }
                vDSP_fft_zrip(fft, &split, 1, vDSP_Length(log2(Double(n))), FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }
        // Parte "a fruscio" (applauso) tra 300 Hz e 8 kHz: la mediana dello spettro ignora le note isolate
        // (fischi, urla, voce), che stanno in pochi punti. Frazione di energia che è applauso.
        let hz = sampleRate / Double(n)
        let lo = max(1, Int(300 / hz)), hi = min(n / 2 - 1, Int(8000 / hz))
        guard hi > lo else { return }
        let band = Array(mags[lo...hi]).map { Double($0) + 1e-20 }
        let total = band.reduce(0, +)
        let median = band.sorted()[band.count / 2]
        let applauseFraction = min(1, median * 1.44 * Double(band.count) / total)
        let db = 20 * log10(max(Double(rms) * applauseFraction.squareRoot(), 1e-7))
        let loud = min(1, max(0, (db + 50) / 40))          // applauso a -50 dBFS → 0, a -10 dBFS → 1
        lock.lock(); values.append(loud); lock.unlock()
    }

    deinit { if let f = fft { vDSP_destroy_fftsetup(f) } }
}
