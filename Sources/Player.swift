import SwiftUI
import AVFoundation
import AVKit

/// AVPlayerLayer host: the video plane under the interface.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.attach(player, gravity: gravity)
        return v
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.attach(player, gravity: gravity)
    }

    final class PlayerUIView: UIView {
        private var layerHost: AVPlayerLayer?
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

        func attach(_ player: AVPlayer, gravity: AVLayerVideoGravity) {
            playerLayer.player = player
            playerLayer.videoGravity = gravity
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
    /// The channel or film playing right now; 换台 replaces it without leaving the player.
    @State private var current: PlayTarget
    var close: () -> Void

    init(target: PlayTarget, close: @escaping () -> Void) {
        _current = State(initialValue: target)
        self.close = close
    }

    @State private var player: AVPlayer?
    @State private var showControls = true
    @State private var progress: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = true
    @State private var hideTask: Task<Void, Never>?
    @State private var errorText: String?
    @State private var legibleGroup: AVMediaSelectionGroup?
    @State private var audioGroup: AVMediaSelectionGroup?
    @State private var trackMenu = false
    @State private var playMenu = false
    @State private var channelMenu = false
    @State private var startedAt = Date()
    @State private var reportedStall = false
    @State private var speed: Float = 1
    @State private var gravity: AVLayerVideoGravity = .resizeAspect
    @State private var hint: String?
    @State private var hintTask: Task<Void, Never>?
    @State private var lastSaved: Double = 0

    private let tick = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                VideoSurface(player: player, gravity: gravity).ignoresSafeArea()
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

            if trackMenu {
                trackPanel
            }

            if playMenu {
                playPanel
            }

            if channelMenu {
                channelPanel
            }

            if let hint {
                VStack {
                    Spacer()
                    Text(hint)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 28).padding(.vertical, 13)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(.bottom, 132)
                }
                .transition(.opacity)
            }

            if showControls {
                VStack {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(current.title).font(.system(size: 34, weight: .bold))
                            if !current.subtitle.isEmpty {
                                Text(current.subtitle).font(.system(size: 22)).foregroundColor(T.dim)
                            }
                        }
                        Spacer()
                        if current.live {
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
                        if legibleGroup != nil || audioGroup != nil {
                            CapsuleButton(title: "字幕/音轨", icon: "captions.bubble") { trackMenu = true }
                                .padding(.trailing, 12)
                        }
                        if current.live {
                            CapsuleButton(title: "频道", icon: "list.number") { channelMenu = true }
                                .padding(.trailing, 12)
                        }
                        CapsuleButton(title: speed == 1 ? "播放设置" : "播放设置 \(speedText)", icon: "slider.horizontal.3") {
                            playMenu = true
                        }
                        .padding(.trailing, 12)
                        Text(clock(progress)).font(.system(size: 20, weight: .medium)).monospacedDigit()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.3))
                                Capsule().fill(Color.white)
                                    .frame(width: max(0, geo.size.width * (duration > 0 ? progress / duration : 0)))
                            }
                        }
                        .frame(height: 6)
                        Text(current.live ? "直播" : clock(duration))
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
            store.saveProgress(id: current.recordID, position: progress, length: duration)
            player?.pause()
            player = nil
        }
        .onReceive(tick) { _ in
            updateProgress()
            checkHealth()
        }
        .onExitCommand {
            store.saveProgress(id: current.recordID, position: progress, length: duration)
            close()
        }
        .onPlayPauseCommand { togglePlay() }
        .onMoveCommand { direction in
            switch direction {
            case .left: seek(by: -10)
            case .right: seek(by: 10)
            case .up: zap(1)
            case .down: zap(-1)
            default: flashControls()
            }
        }
    }

    // MARK: Tracks (subtitles and audio)

    private var trackPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("字幕").font(.system(size: 22, weight: .bold)).foregroundColor(T.dim)
            if let group = legibleGroup, let item = player?.currentItem {
                CapsuleButton(title: "关闭字幕", current: item.currentMediaSelection.selectedMediaOption(in: group) == nil) {
                    item.select(nil, in: group)
                }
                ForEach(group.options, id: \.self) { option in
                    CapsuleButton(title: option.displayName,
                                  current: item.currentMediaSelection.selectedMediaOption(in: group) == option) {
                        item.select(option, in: group)
                    }
                }
            } else {
                Text("这个频道没有字幕").font(.system(size: 20)).foregroundColor(T.faint)
            }

            if let group = audioGroup, let item = player?.currentItem {
                Text("音轨").font(.system(size: 22, weight: .bold)).foregroundColor(T.dim).padding(.top, 10)
                ForEach(group.options, id: \.self) { option in
                    CapsuleButton(title: option.displayName,
                                  current: item.currentMediaSelection.selectedMediaOption(in: group) == option) {
                        item.select(option, in: group)
                    }
                }
            }

            CapsuleButton(title: "关闭", icon: "xmark") { trackMenu = false }
                .padding(.top, 10)
        }
        .padding(34)
        .frame(width: 620, alignment: .leading)
        .glass(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 70)
    }

    private var speedText: String { Self.speedLabel(speed) }

    /// 1× and 2× without a decimal, 1.25× with one.
    static func speedLabel(_ value: Float) -> String {
        value == round(value) ? "\(Int(value))×" : String(format: "%g×", value)
    }

    private var playPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("播放速度").font(.system(size: 21, weight: .bold)).foregroundColor(T.dim)
            if current.live {
                Text("直播不能调速度").font(.system(size: 19)).foregroundColor(T.faint)
            } else {
                HStack(spacing: 10) {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { option in
                        CapsuleButton(title: Self.speedLabel(option), current: speed == option) {
                            speed = option
                            player?.rate = option
                            isPlaying = true
                        }
                    }
                }
            }

            Text("画面比例").font(.system(size: 21, weight: .bold)).foregroundColor(T.dim).padding(.top, 8)
            HStack(spacing: 10) {
                CapsuleButton(title: "适应", current: gravity == .resizeAspect) { gravity = .resizeAspect }
                CapsuleButton(title: "填充", current: gravity == .resizeAspectFill) { gravity = .resizeAspectFill }
                CapsuleButton(title: "拉伸", current: gravity == .resize) { gravity = .resize }
                Text(gravity == .resizeAspect ? "留黑边" : (gravity == .resizeAspectFill ? "裁掉两边" : "铺满整个画面"))
                    .font(.system(size: 17)).foregroundColor(T.faint)
                    .padding(.leading, 6)
            }

            HStack {
                CapsuleButton(title: "关闭", icon: "xmark") { playMenu = false }
                Spacer()
            }
            .padding(.top, 8)
        }
        .padding(28)
        .frame(width: 700, alignment: .leading)
        .glass(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 60)
    }

    private var channelPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("频道").font(.system(size: 22, weight: .bold)).foregroundColor(T.dim)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(store.catalog.channels) { channel in
                        FocusableCard(action: {
                            switchTo(channel)
}) { _ in
                            HStack(spacing: 12) {
                                Text("\(channel.number)")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.6))
                                    .frame(width: 34, alignment: .leading)
                                Text(channel.name)
                                    .font(.system(size: 19, weight: channel.id == current.channelID ? .bold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if channel.id == current.channelID {
                                    Text("正在播")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundColor(T.live)
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(width: 470, height: 52, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(Color.white.opacity(0.08)))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(width: 470, height: 480)

            CapsuleButton(title: "关闭", icon: "xmark") { channelMenu = false }
        }
        .padding(26)
        .glass(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 60)
    }

    /// 换台: same player, another channel, no trip back to the guide.
    private func switchTo(_ channel: Channel) {
        channelMenu = false
        guard channel.id != current.channelID else { return }
        if !current.live {
            store.saveProgress(id: current.recordID, position: progress, length: duration)
        }
        player?.pause()
        player = nil
        progress = 0
        duration = 0
        lastSaved = 0
        errorText = nil
        reportedStall = false
        legibleGroup = nil
        audioGroup = nil
        current = PlayTarget(title: channel.name,
                             subtitle: store.nowPlaying(channel).0?.title ?? "",
                             url: channel.url,
                             poster: channel.logo,
                             channelID: channel.id,
                             live: true)
        flash("\(channel.number)  \(channel.name)", seconds: 2.5)
        start()
    }

    /// The remote's up/down walks the channel list while a live channel plays.
    private func zap(_ delta: Int) {
        guard current.live, !channelMenu else { flashControls(); return }
        let list = store.catalog.channels
        guard !list.isEmpty else { return }
        let index = list.firstIndex { $0.id == current.channelID } ?? 0
        let next = (index + delta + list.count) % list.count
        switchTo(list[next])
    }

    private func start() {
        let p = PlayerFactory.make(url: current.url)
        player = p
        let resume = current.live ? nil : store.resumePosition(for: current.recordID)
        p.play()
        if !current.live { p.rate = speed }
        if let resume {
            p.seek(to: CMTime(seconds: resume, preferredTimescale: 600),
                   toleranceBefore: .zero, toleranceAfter: .zero)
            flash("从 \(clock(resume)) 继续播放", seconds: 3.5)
        }
        isPlaying = true
        startedAt = Date()
        reportedStall = false
        store.remember(PlayRecord(title: current.title,
                                  subtitle: current.subtitle,
                                  url: current.url,
                                  poster: current.poster,
                                  channelID: current.channelID))
        NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: p.currentItem, queue: .main) { note in
            let err = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            errorText = err ?? "这个频道暂时打不开"
        }
        Task { [weak p] in
            guard let item = p?.currentItem else { return }
            if let g = try? await item.asset.loadMediaSelectionGroup(for: .legible) { legibleGroup = g }
            if let g = try? await item.asset.loadMediaSelectionGroup(for: .audible) { audioGroup = g }
        }
        if Demo.isOn && (Demo.startScreen == "player" || Demo.startScreen == "playersettings"
                         || Demo.startScreen == "playerchannel") {
            showControls = true
            hideTask?.cancel()
            if Demo.startScreen == "playersettings" { playMenu = true }
            if Demo.startScreen == "playerchannel" { channelMenu = true }
        } else {
            flashControls()
        }
    }

    /// Turns AVFoundation's error into something a person can act on.
    private func explain(_ error: Error?) -> String {
        let host = URL(string: current.url)?.host ?? "这个地址"
        guard let error else { return "连不上 \(host)" }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet: return "网络没有连上，检查 Apple TV 的 Wi-Fi"
            case NSURLErrorTimedOut: return "\(host) 没有响应，超时了"
            case NSURLErrorCannotFindHost: return "找不到 \(host)，地址可能写错了"
            case NSURLErrorCannotConnectToHost: return "连不上 \(host) 的服务器"
            case NSURLErrorAppTransportSecurityRequiresSecureConnection: return "\(host) 用的是 http，被系统拦住了"
            case NSURLErrorNetworkConnectionLost: return "连接被服务器断开了"
            default: break
            }
        }
        if ns.domain == AVFoundationErrorDomain {
            switch ns.code {
            case AVError.fileFormatNotRecognized.rawValue: return "\(host) 返回的不是认识的视频格式"
            case AVError.fileFailedToParse.rawValue: return "\(host) 的视频流解析失败，地址可能变了"
            case AVError.contentIsUnavailable.rawValue: return "\(host) 说这个内容现在不可用（可能要登录或换了地址）"
            case AVError.serverIncorrectlyConfigured.rawValue: return "\(host) 的服务器配置有问题"
            case AVError.mediaServicesWereReset.rawValue: return "系统播放服务重启了，按返回键重开一次"
            default: break
            }
        }
        return error.localizedDescription
    }

    private func checkHealth() {
        guard errorText == nil, let item = player?.currentItem else { return }
        if item.status == .failed {
            errorText = explain(item.error)
            return
        }
        // Nothing to show after 15 seconds usually means a geo-block or a missing header.
        if !reportedStall, item.status != .readyToPlay, Date().timeIntervalSince(startedAt) > 15 {
            reportedStall = true
            errorText = "15 秒还没有画面：\(URL(string: current.url)?.host ?? "这个地址") 可能限制了地区，或者需要特定的请求头"
        }
    }

    private func togglePlay() {
        guard let player else { return }
        if isPlaying {
            player.pause()
        } else {
            player.play()
            player.rate = speed
        }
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

    /// The remote's left/right skip through the title, like apl-tv does.
    private func seek(by delta: Double) {
        guard let player, duration > 1 else {
            flash(current.live ? "直播不能拖动" : "还在加载，稍等一下", seconds: 1.4)
            return
        }
        let to = min(max(0, progress + delta), max(0, duration - 1))
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        progress = to
        flash(delta > 0 ? "快进 10 秒 · \(clock(to))" : "快退 10 秒 · \(clock(to))", seconds: 1.6)
        flashControls()
    }

    private func flash(_ text: String, seconds: Double = 1.8) {
        hintTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { hint = text }
        hintTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.25)) { hint = nil }
            }
        }
    }

    private func updateProgress() {
        guard let item = player?.currentItem else { return }
        let d = item.duration.seconds
        if d.isFinite && d > 0 { duration = d }
        let t = item.currentTime().seconds
        if t.isFinite { progress = t }
        // Save every 10 seconds as well, so leaving with the Home button keeps the place.
        if abs(progress - lastSaved) >= 10 {
            lastSaved = progress
            store.saveProgress(id: current.recordID, position: progress, length: duration)
        }
    }

    private func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let s = Int(seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}
