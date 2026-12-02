import Foundation

/// MP3 velocissimi: LAME nativo (libreria LGPL separata in Contents/Frameworks, caricata all'avvio)
/// e codifica in parallelo su tutti i processori. Il brano viene diviso in pezzi; ogni pezzo è codificato
/// con un po' di audio prima e dopo e poi si tengono solo le sue trame MP3: con la riserva di bit spenta
/// il risultato è uguale (a meno di 1-2 unità su 32767) a una codifica unica, senza giunture udibili.
enum FastMP3 {
    static let frame = 1152
    private static let preRoll = 8 * frame
    private static let postRoll = 8 * frame

    /// Quale codificatore è in uso (per l'interfaccia).
    static var engineName: String { NativeLAME.api != nil ? "LAME nativo" : "LAME (JavaScript)" }

    static func encode(_ audio: RenderedAudio, kbps: Int, progress: @escaping (Double) -> Void) throws -> Data {
        let total = min(audio.left.count, audio.right.count)
        guard total > 0 else { throw RenderError.empty }
        let sr = audio.sampleRate
        // Almeno 8 secondi per pezzo; al massimo un pezzo per processore.
        let cores = max(1, ProcessInfo.processInfo.activeProcessorCount)
        let segments = max(1, min(cores, total / Int(sr * 8)))
        let segLen = Int((Double(total) / Double(segments) / Double(frame)).rounded(.up)) * frame

        var results = [Data?](repeating: nil, count: segments)
        var errors = [Error?](repeating: nil, count: segments)
        var done = [Double](repeating: 0, count: segments)
        let lock = NSLock()

        DispatchQueue.concurrentPerform(iterations: segments) { i in
            let s = i * segLen
            let e = min(total, s + segLen)
            guard s < total else { lock.lock(); results[i] = Data(); lock.unlock(); return }
            let isLast = e >= total
            let from = i == 0 ? 0 : s - preRoll
            let to = isLast ? total : min(total, e + postRoll)
            do {
                let raw = try encodeRange(audio, from: from, to: to, kbps: kbps) { p in
                    lock.lock(); done[i] = p; let avg = done.reduce(0, +) / Double(segments); lock.unlock()
                    progress(avg)
                }
                let frames = MP3Frames.split(raw)
                let first = (s - from) / frame
                let last = isLast ? frames.count : min(frames.count, first + (e - s) / frame)
                var out = Data()
                if first < last { for r in frames[first..<last] { out.append(raw[r]) } }
                lock.lock(); results[i] = out; lock.unlock()
            } catch {
                lock.lock(); errors[i] = error; lock.unlock()
            }
        }
        if let e = errors.compactMap({ $0 }).first { throw e }
        var all = Data()
        for r in results { if let r = r { all.append(r) } }
        progress(1)
        return all
    }

    /// Codifica di un tratto [from, to) con LAME nativo, o con la versione JavaScript se manca.
    private static func encodeRange(_ a: RenderedAudio, from: Int, to: Int, kbps: Int, progress: @escaping (Double) -> Void) throws -> Data {
        if NativeLAME.api != nil {
            return try NativeLAME.encode(a, from: from, to: to, kbps: kbps, progress: progress)
        }
        let part = RenderedAudio(left: Array(a.left[from..<to]), right: Array(a.right[from..<to]), sampleRate: a.sampleRate)
        return try MP3Encoder.encodeJS(part, kbps: kbps, progress: progress)
    }
}

/// Divide un flusso MP3 (MPEG-1 Layer III, CBR) nelle sue trame.
enum MP3Frames {
    private static let bitrates = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
    private static let rates = [44100, 48000, 32000]

    static func split(_ d: Data) -> [Range<Int>] {
        var out: [Range<Int>] = []
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            let b = p.bindMemory(to: UInt8.self)
            var i = 0
            while i + 4 <= b.count {
                guard b[i] == 0xFF, b[i + 1] & 0xE0 == 0xE0 else { i += 1; continue }
                let bi = Int(b[i + 2] >> 4), si = Int((b[i + 2] >> 2) & 3), pad = Int((b[i + 2] >> 1) & 1)
                guard bi > 0, bi < bitrates.count, si < rates.count else { i += 1; continue }
                let len = 144_000 * bitrates[bi] / rates[si] + pad
                guard len > 4, i + len <= b.count else { break }
                out.append((d.startIndex + i)..<(d.startIndex + i + len))
                i += len
            }
        }
        return out
    }
}

/// LAME in C, caricato con dlopen da Contents/Frameworks/libmp3lame.dylib (LGPL: libreria separata e sostituibile).
enum NativeLAME {
    typealias InitFn = @convention(c) () -> OpaquePointer?
    typealias SetFn = @convention(c) (OpaquePointer?, Int32) -> Int32
    typealias ParamsFn = @convention(c) (OpaquePointer?) -> Int32
    typealias EncodeFn = @convention(c) (OpaquePointer?, UnsafePointer<Float>?, UnsafePointer<Float>?, Int32, UnsafeMutablePointer<UInt8>?, Int32) -> Int32
    typealias FlushFn = @convention(c) (OpaquePointer?, UnsafeMutablePointer<UInt8>?, Int32) -> Int32
    typealias CloseFn = @convention(c) (OpaquePointer?) -> Int32

    struct API {
        let initFn: InitFn
        let setRate, setOutRate, setChannels, setBrate, setQuality, setMode, setVbrTag, setReservoir: SetFn
        let params: ParamsFn
        let encode: EncodeFn
        let flush: FlushFn
        let close: CloseFn
    }

    static let api: API? = {
        var paths: [String] = []
        if let f = Bundle.main.privateFrameworksURL { paths.append(f.appendingPathComponent("libmp3lame.dylib").path) }
        paths += ["/opt/homebrew/lib/libmp3lame.dylib", "/usr/local/lib/libmp3lame.dylib"]
        for path in paths where FileManager.default.fileExists(atPath: path) {
            guard let h = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { continue }
            func sym<T>(_ n: String, _: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: T.self) } }
            guard let i = sym("lame_init", InitFn.self),
                  let r = sym("lame_set_in_samplerate", SetFn.self), let o = sym("lame_set_out_samplerate", SetFn.self),
                  let c = sym("lame_set_num_channels", SetFn.self), let b = sym("lame_set_brate", SetFn.self),
                  let q = sym("lame_set_quality", SetFn.self), let m = sym("lame_set_mode", SetFn.self),
                  let v = sym("lame_set_bWriteVbrTag", SetFn.self), let res = sym("lame_set_disable_reservoir", SetFn.self),
                  let p = sym("lame_init_params", ParamsFn.self),
                  let e = sym("lame_encode_buffer_ieee_float", EncodeFn.self),
                  let f = sym("lame_encode_flush", FlushFn.self), let cl = sym("lame_close", CloseFn.self) else { continue }
            return API(initFn: i, setRate: r, setOutRate: o, setChannels: c, setBrate: b, setQuality: q, setMode: m,
                       setVbrTag: v, setReservoir: res, params: p, encode: e, flush: f, close: cl)
        }
        return nil
    }()

    static func encode(_ a: RenderedAudio, from: Int, to: Int, kbps: Int, progress: (Double) -> Void) throws -> Data {
        guard let L = api, let g = L.initFn() else { throw RenderError.encoder("LAME nativo non disponibile") }
        defer { _ = L.close(g) }
        _ = L.setRate(g, Int32(a.sampleRate)); _ = L.setOutRate(g, Int32(a.sampleRate))
        _ = L.setChannels(g, 2); _ = L.setBrate(g, Int32(kbps))
        _ = L.setQuality(g, 2)          // alta qualità
        _ = L.setMode(g, 1)             // joint stereo
        _ = L.setVbrTag(g, 0)
        _ = L.setReservoir(g, 1)        // pezzi indipendenti: si possono unire senza giunture
        guard L.params(g) >= 0 else { throw RenderError.encoder("parametri MP3 non validi") }

        let chunk = 1152 * 32
        var out = Data()
        var buf = [UInt8](repeating: 0, count: chunk * 5 / 4 + 7200)
        var s = from
        try a.left.withUnsafeBufferPointer { lp in
            try a.right.withUnsafeBufferPointer { rp in
                while s < to {
                    let n = min(chunk, to - s)
                    let w = buf.withUnsafeMutableBufferPointer { bp in
                        L.encode(g, lp.baseAddress! + s, rp.baseAddress! + s, Int32(n), bp.baseAddress, Int32(bp.count))
                    }
                    guard w >= 0 else { throw RenderError.encoder("LAME errore \(w)") }
                    out.append(buf, count: Int(w))
                    s += n
                    progress(Double(s - from) / Double(max(1, to - from)))
                }
            }
        }
        let w = buf.withUnsafeMutableBufferPointer { L.flush(g, $0.baseAddress, Int32($0.count)) }
        if w > 0 { out.append(buf, count: Int(w)) }
        return out
    }
}
