import SwiftUI
import AppKit

/// Maxi schermo della Sfida karaoke: cantante sul palco, applausometro con lancetta, cantanti e punteggi, podio finale.
struct ContestStageView: View {
    @ObservedObject var contest: KaraokeContest
    @ObservedObject private var meter: ApplauseMeter
    private let gold = Color(red: 1, green: 0.82, blue: 0.4)

    init(contest: KaraokeContest) {
        self.contest = contest
        self._meter = ObservedObject(wrappedValue: contest.meter)
    }

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / 1600, geo.size.height / 900)
            ZStack {
                Theme.background
                RadialGradient(gradient: Gradient(colors: [Theme.violet.opacity(0.35), .clear]), center: .top, startRadius: 10, endRadius: 900 * s)
                VStack(spacing: 18 * s) {
                    topBar(s)
                    if contest.phase == .finished { podium(s) } else {
                        HStack(alignment: .top, spacing: 30 * s) {
                            onStage(s).frame(width: geo.size.width * 0.58)
                            board(s)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 44 * s).padding(.top, 34 * s).padding(.bottom, 20 * s)
            }
            .frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .background(Color.black)
    }

    private func topBar(_ s: CGFloat) -> some View {
        HStack(spacing: 20 * s) {
            Image("Logo").resizable().scaledToFit().frame(width: 92 * s, height: 92 * s)
            VStack(alignment: .leading, spacing: 4 * s) {
                Text("🎤 Sfida Karaoke").font(.system(size: 58 * s, weight: .black, design: .rounded)).foregroundStyle(Theme.gradient)
                Text(contest.venueName.isEmpty ? "Vince chi riceve più applausi!" : contest.venueName + " · vince chi riceve più applausi!")
                    .font(.system(size: 24 * s, weight: .semibold)).foregroundColor(Theme.ink.opacity(0.85))
            }
            Spacer()
            if let qr = contest.qr, contest.phase != .finished {
                HStack(spacing: 14 * s) {
                    VStack(alignment: .trailing, spacing: 4 * s) {
                        Text("Vuoi cantare?").font(.system(size: 24 * s, weight: .heavy)).foregroundColor(gold)
                        Text("Inquadra il QR, scegli la canzone\ne scrivi il tuo nome").font(.system(size: 17 * s)).foregroundColor(Theme.ink.opacity(0.8)).multilineTextAlignment(.trailing)
                    }
                    Image(nsImage: qr).interpolation(.none).resizable().frame(width: 140 * s, height: 140 * s)
                        .padding(8 * s).background(RoundedRectangle(cornerRadius: 12 * s).fill(Color.white))
                }
            }
        }
    }

    private func onStage(_ s: CGFloat) -> some View {
        VStack(spacing: 14 * s) {
            if let c = contest.current {
                Text("SUL PALCO").font(.system(size: 20 * s, weight: .heavy)).tracking(4 * s).foregroundColor(Theme.soft)
                Text(c.name).font(.system(size: 110 * s, weight: .black, design: .rounded)).foregroundStyle(Theme.gradient)
                    .lineLimit(1).minimumScaleFactor(0.4).shadow(color: Theme.violet.opacity(0.7), radius: 20 * s)
                Text("🎵 " + c.songTitle + (c.artist.isEmpty ? "" : " · " + c.artist))
                    .font(.system(size: 34 * s, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1).minimumScaleFactor(0.5)
                if contest.phase == .applause || contest.phase == .scored {
                    ApplauseGauge(value: contest.phase == .applause ? meter.level : Double(contest.lastScore ?? 0) / 100,
                                  score: contest.phase == .scored ? contest.lastScore : nil,
                                  seconds: contest.phase == .applause ? meter.secondsLeft : nil, scale: s)
                        .frame(height: 380 * s)
                } else if let d = contest.deck, !d.lyrics.lines.isEmpty {
                    StageLyrics(deck: d, scale: s).padding(.top, 16 * s)
                } else {
                    Text("👏").font(.system(size: 150 * s)).padding(.top, 20 * s)
                    Text("Alla fine dell'esibizione parte l'applausometro").font(.system(size: 26 * s)).foregroundColor(Theme.soft)
                }
            } else {
                Text("🎤").font(.system(size: 200 * s))
                Text(contest.singers.isEmpty ? "Iscrizioni aperte!" : "Tra poco il prossimo cantante!")
                    .font(.system(size: 64 * s, weight: .heavy, design: .rounded)).foregroundStyle(Theme.gradient)
                Text("Inquadra il QR e partecipa").font(.system(size: 30 * s)).foregroundColor(Theme.soft)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func board(_ s: CGFloat) -> some View {
        let scored = contest.singers.filter { $0.score != nil }.sorted { ($0.score ?? 0) > ($1.score ?? 0) }
        return VStack(alignment: .leading, spacing: 10 * s) {
            if !scored.isEmpty {
                Text("CLASSIFICA").font(.system(size: 18 * s, weight: .heavy)).tracking(3 * s).foregroundColor(Theme.soft)
                ForEach(Array(scored.prefix(6).enumerated()), id: \.element.id) { i, x in
                    HStack {
                        Text("\(i + 1)").font(.system(size: 26 * s, weight: .black)).foregroundColor(i < 3 ? gold : Theme.soft).frame(width: 40 * s)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(x.name).font(.system(size: 26 * s, weight: .bold)).foregroundColor(Theme.ink).lineLimit(1)
                            Text(x.songTitle).font(.system(size: 15 * s)).foregroundColor(Theme.soft).lineLimit(1)
                        }
                        Spacer()
                        Text("\(x.score ?? 0)").font(.system(size: 32 * s, weight: .black, design: .rounded)).foregroundColor(gold)
                    }
                    .padding(.horizontal, 14 * s).padding(.vertical, 8 * s)
                    .background(RoundedRectangle(cornerRadius: 14 * s).fill(Theme.panel.opacity(0.9)))
                }
            }
            let next = contest.waiting
            if !next.isEmpty {
                Text("PROSSIMI").font(.system(size: 18 * s, weight: .heavy)).tracking(3 * s).foregroundColor(Theme.soft).padding(.top, 8 * s)
                ForEach(next.prefix(6)) { x in
                    HStack {
                        Text(x.name).font(.system(size: 22 * s, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
                        Spacer()
                        Text(x.songTitle).font(.system(size: 16 * s)).foregroundColor(Theme.soft).lineLimit(1)
                    }
                }
                if next.count > 6 { Text("…e altri \(next.count - 6)").font(.system(size: 16 * s)).foregroundColor(Theme.soft) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func podium(_ s: CGFloat) -> some View {
        let r = contest.ranking
        let places = min(contest.prizes, r.count)
        func shown(_ p: Int) -> Bool { contest.revealed >= places - p + 1 }
        return VStack(spacing: 20 * s) {
            Text("🏆 Classifica finale").font(.system(size: 64 * s, weight: .black, design: .rounded)).foregroundColor(gold)
                .shadow(color: gold.opacity(0.7), radius: 20 * s)
            HStack(alignment: .bottom, spacing: 30 * s) {
                if places >= 2 { step(r[1], place: 2, height: 260, shown: shown(2), s) }
                if places >= 1 { step(r[0], place: 1, height: 340, shown: shown(1), s) }
                if places >= 3 { step(r[2], place: 3, height: 200, shown: shown(3), s) }
            }
            .animation(.spring(response: 0.6, dampingFraction: 0.7), value: contest.revealed)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ x: KaraokeContest.Singer, place: Int, height: CGFloat, shown: Bool, _ s: CGFloat) -> some View {
        let medal = place == 1 ? "🥇" : (place == 2 ? "🥈" : "🥉")
        return VStack(spacing: 10 * s) {
            if shown {
                Text(x.name).font(.system(size: (place == 1 ? 56 : 42) * s, weight: .black, design: .rounded)).foregroundStyle(Theme.gradient)
                    .lineLimit(1).minimumScaleFactor(0.4)
                Text(x.songTitle).font(.system(size: 20 * s)).foregroundColor(Theme.soft).lineLimit(1)
                Text("\(x.score ?? 0) punti").font(.system(size: 30 * s, weight: .heavy)).foregroundColor(gold)
            } else {
                Text("?").font(.system(size: 80 * s, weight: .black)).foregroundColor(Theme.soft)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 18 * s).fill(LinearGradient(gradient: Gradient(colors: [Theme.violet, Theme.panel]), startPoint: .top, endPoint: .bottom))
                Text(medal).font(.system(size: 90 * s))
            }
            .frame(width: 320 * s, height: height * s)
        }
        .transition(.scale.combined(with: .opacity))
    }
}

/// Testo del karaoke sul maxi schermo durante l'esibizione: riga che si colora mentre si canta, poi la successiva.
struct StageLyrics: View {
    @ObservedObject var deck: KaraokePlayer
    var scale: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.08)) { _ in
            let r = LyricsSnapshot.parts(deck)
            let sung = String(r.line.prefix(r.sung)), rest = String(r.line.dropFirst(r.sung))
            VStack(spacing: 18 * scale) {
                Text(r.chord.isEmpty ? " " : r.chord).font(.system(size: 34 * scale, weight: .heavy)).foregroundColor(Theme.cyan)
                (Text(sung).foregroundColor(Theme.cyan) + Text(rest).foregroundColor(.white))
                    .font(.system(size: 66 * scale, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.4)
                    .shadow(color: Theme.violet.opacity(0.8), radius: 14 * scale)
                    .frame(minHeight: 90 * scale)
                Text(r.next).font(.system(size: 40 * scale, weight: .semibold, design: .rounded)).foregroundColor(Theme.soft)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
            }
            .padding(.horizontal, 20 * scale).padding(.vertical, 24 * scale)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 24 * scale).fill(Color.black.opacity(0.35)))
        }
    }
}

/// Applausometro a lancetta: arco dal verde al rosso, lancetta, punteggio.
struct ApplauseGauge: View {
    var value: Double        // 0…1
    var score: Int?
    var seconds: Int?
    var scale: CGFloat

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width, g.size.height * 1.7)
            let r = w * 0.45
            let center = CGPoint(x: g.size.width / 2, y: g.size.height * 0.78)
            ZStack {
                arc(center: center, radius: r, from: 0, to: 1).stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 46 * scale, lineCap: .round))
                arc(center: center, radius: r, from: 0, to: max(0.001, value))
                    .stroke(AngularGradient(gradient: Gradient(colors: [Color(red: 0.02, green: 0.84, blue: 0.63), Color(red: 1, green: 0.82, blue: 0.4), Color(red: 0.9, green: 0.22, blue: 0.27)]),
                                            center: .init(x: center.x / g.size.width, y: center.y / g.size.height),
                                            startAngle: .degrees(180), endAngle: .degrees(360)),
                            style: StrokeStyle(lineWidth: 46 * scale, lineCap: .round))
                    .shadow(color: Theme.magenta.opacity(0.6), radius: 16 * scale)
                needle(center: center, radius: r * 0.92)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 8 * scale, lineCap: .round))
                    .shadow(color: .white.opacity(0.8), radius: 6 * scale)
                Circle().fill(Color.white).frame(width: 30 * scale, height: 30 * scale).position(center)
                VStack(spacing: 2 * scale) {
                    if let sc = score {
                        Text("\(sc)").font(.system(size: 120 * scale, weight: .black, design: .rounded)).foregroundColor(Color(red: 1, green: 0.82, blue: 0.4))
                        Text("PUNTI").font(.system(size: 24 * scale, weight: .heavy)).tracking(4 * scale).foregroundColor(Theme.soft)
                    } else {
                        Text("APPLAUSI!").font(.system(size: 52 * scale, weight: .black, design: .rounded)).foregroundStyle(Theme.gradient)
                        if let sec = seconds { Text("\(sec)").font(.system(size: 40 * scale, weight: .heavy, design: .monospaced)).foregroundColor(Theme.ink) }
                    }
                }
                .position(x: center.x, y: center.y - r * 0.42)
            }
            .animation(.easeOut(duration: 0.15), value: value)
        }
    }

    private func arc(center: CGPoint, radius: CGFloat, from: Double, to: Double) -> Path {
        var p = Path()
        p.addArc(center: center, radius: radius, startAngle: .degrees(180 + 180 * from), endAngle: .degrees(180 + 180 * to), clockwise: false)
        return p
    }

    private func needle(center: CGPoint, radius: CGFloat) -> Path {
        let a = Double.pi * (1 + min(1, max(0, value)))
        var p = Path()
        p.move(to: center)
        p.addLine(to: CGPoint(x: center.x + radius * CGFloat(cos(a)), y: center.y + radius * CGFloat(sin(a))))
        return p
    }
}

/// Finestra del maxi schermo della gara.
final class ContestDisplay: ObservableObject {
    static let shared = ContestDisplay()
    @Published private(set) var isOpen = false
    private var window: NSWindow?

    func toggle(_ c: KaraokeContest) { isOpen ? close() : open(c) }

    func open(_ c: KaraokeContest) {
        let screens = NSScreen.screens
        let target = screens.count > 1 ? screens[1] : (NSScreen.main ?? screens[0])
        let w = NSWindow(contentRect: target.frame, styleMask: screens.count > 1 ? [.borderless] : [.titled, .resizable, .closable],
                         backing: .buffered, defer: false, screen: target)
        w.title = "FPM Music Live – Sfida karaoke"
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.contentView = NSHostingView(rootView: ContestStageView(contest: c))
        if screens.count > 1 { w.setFrame(target.frame, display: true) } else { w.setContentSize(NSSize(width: 1280, height: 720)); w.center() }
        w.makeKeyAndOrderFront(nil)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
            self?.isOpen = false; self?.window = nil
        }
        window = w
        isOpen = true
    }

    func close() { window?.close(); window = nil; isOpen = false }
}
