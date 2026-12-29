import SwiftUI
import AVFoundation
import AVKit

/// AVPlayerLayer host: the video plane under the interface.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.attach(player)
        return v
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.attach(player)
    }

    final class PlayerUIView: UIView {
        private var layerHost: AVPlayerLayer?
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

        func attach(_ player: AVPlayer) {
            playerLayer.player = player
            playerLayer.videoGravity = .resizeAspect
            backgroundColor = .black
        }
    }
}

/// Builds players with the headers most provider streams expect.
enum PlayerFactory {
    static func make(url: String) -> AVPlayer {
        var headers: [String: String] = ["User-Agent": "VLC/3.0.20 LibVLC/3.0.20"]
        if let u = URL(string: url) {
            headers["Referer"] = "\(u.scheme ?? "http")://\(u.host ?? "")/"
        }
        let asset = AVURLAsset(url: URL(string: url) ?? URL(string: "about:blank")!,
                               options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = false
        return player
    }
}

// MARK: - Full screen player

struct PlayerView: View {
    @EnvironmentObject private var store: Store
    var target: PlayTarget
    var close: () -> Void

    @State private var player: AVPlayer?
    @State private var showControls = true
    @State private var progress: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = true
    @State private var hideTask: Task<Void, Never>?
    @State private var errorText: String?

    private let tick = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                VideoSurface(player: player).ignoresSafeArea()
            }

            if let errorText {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 48))
                    Text(errorText).font(.system(size: 24)).multilineTextAlignment(.center)
                    Text("按返回键退出").font(.system(size: 20)).foregroundColor(T.dim)
                }
                .padding(40)
                .glass(30)
            }

            if showControls {
                VStack {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(target.title).font(.system(size: 34, weight: .bold))
                            if !target.subtitle.isEmpty {
                                Text(target.subtitle).font(.system(size: 22)).foregroundColor(T.dim)
                            }
                        }
                        Spacer()
                        if target.live {
                            Text("直播")
                                .font(.system(size: 18, weight: .bold))
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(T.live))
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.top, 54)

                    Spacer()

                    HStack(spacing: 20) {
                        Text(clock(progress)).font(.system(size: 20, weight: .medium)).monospacedDigit()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.3))
                                Capsule().fill(Color.white)
                                    .frame(width: max(0, geo.size.width * (duration > 0 ? progress / duration : 0)))
                            }
                        }
                        .frame(height: 6)
                        Text(target.live ? "直播" : clock(duration))
                            .font(.system(size: 20, weight: .medium)).monospacedDigit()
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 60)
                    .padding(.bottom, 60)
                }
                .background(
                    LinearGradient(colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.75)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .transition(.opacity)
            }
        }
        .onAppear(perform: start)
        .onDisappear {
            player?.pause()
            player = nil
        }
        .onReceive(tick) { _ in updateProgress() }
        .onExitCommand { close() }
        .onPlayPauseCommand { togglePlay() }
        .onMoveCommand { _ in flashControls() }
    }

    private func start() {
        let p = PlayerFactory.make(url: target.url)
        player = p
        p.play()
        isPlaying = true
        store.remember(PlayRecord(title: target.title,
                                  subtitle: target.subtitle,
                                  url: target.url,
                                  poster: target.poster,
                                  channelID: target.channelID))
        NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: p.currentItem, queue: .main) { note in
            let err = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            errorText = err ?? "这个频道暂时打不开"
        }
        flashControls()
    }

    private func togglePlay() {
        guard let player else { return }
        if isPlaying { player.pause() } else { player.play() }
        isPlaying.toggle()
        flashControls()
    }

    private func flashControls() {
        withAnimation(.easeOut(duration: 0.2)) { showControls = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.3)) { showControls = false }
            }
        }
    }

    private func updateProgress() {
        guard let item = player?.currentItem else { return }
        let d = item.duration.seconds
        if d.isFinite && d > 0 { duration = d }
        let t = item.currentTime().seconds
        if t.isFinite { progress = t }
    }

    private func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let s = Int(seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}
