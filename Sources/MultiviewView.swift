import SwiftUI
import AVFoundation

/// Four live channels at once, like the multi-screen view of the television build.
/// Only the tile marked with the speaker plays audio; the others stay muted so four
/// streams decode without four soundtracks talking over each other.
struct MultiviewView: View {
    @EnvironmentObject private var store: Store
    var close: () -> Void
    var play: (PlayTarget) -> Void
    /// True while the full screen player sits on top of this view.
    var isPlayerOpen: Bool = false

    @State private var slots: [Channel?] = [nil, nil, nil, nil]
    @State private var players: [AVPlayer?] = [nil, nil, nil, nil]
    @State private var active = 0
    @State private var target = 0
    @State private var group: String? = nil

    private var groups: [String] { store.channelGroups }
    private var candidates: [Channel] { store.channels(in: group) }

    var body: some View {
        ZStack {
            T.backdrop.ignoresSafeArea()
            Color.black.opacity(0.55).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                header
                grid
                strip
            }
            .padding(.horizontal, 96)
            .padding(.top, 50)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear { fill() }
        .onDisappear { stopAll() }
        .onChange(of: group) { _, _ in fill() }
        .onChange(of: isPlayerOpen) { _, open in
            for player in players {
                if open { player?.pause() } else { player?.play() }
            }
        }
        .onExitCommand { close() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            Text("多画面")
                .font(.system(size: 38, weight: .bold))
            Text("确认键切换声音 · 播放键全屏 · 返回键退出")
                .font(.system(size: 18))
                .foregroundColor(T.dim)
            Spacer(minLength: 20)
            CapsuleButton(title: "全部频道", current: group == nil) { group = nil }
            ForEach(Array(groups.prefix(4)), id: \.self) { name in
                CapsuleButton(title: name, current: group == name) { group = name }
            }
        }
    }

    // MARK: The four tiles

    private var grid: some View {
        VStack(spacing: 20) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 20) {
                    ForEach(0..<2, id: \.self) { col in
                        let index = row * 2 + col
                        FocusableCard(action: {
                            active = index
                            target = index
                            applyAudio()
                        }) { focused in
                            MultiTile(channel: slots[index],
                                      player: players[index],
                                      isActive: active == index,
                                      focused: focused,
                                      onFocus: { target = index })
                        }
                        .onPlayPauseCommand { fullScreen(index) }
                    }
                }
            }
        }
    }

    // MARK: Channel strip

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 18) {
                ForEach(candidates) { channel in
                    FocusableCard(action: { assign(channel) }) { focused in
                        MultiChannelCard(channel: channel,
                                         current: slots[target]?.id == channel.id,
                                         focused: focused)
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 2)
        }
        .frame(height: 196)
    }

    // MARK: Players

    private func fill() {
        let list = candidates
        active = 0
        target = 0
        for i in 0..<4 {
            slots[i] = list.indices.contains(i) ? list[i] : nil
            start(i)
        }
        applyAudio()
    }

    private func assign(_ channel: Channel) {
        guard slots.indices.contains(target) else { return }
        slots[target] = channel
        active = target
        start(target)
        applyAudio()
    }

    private func start(_ index: Int) {
        players[index]?.pause()
        guard let channel = slots[index] else {
            players[index] = nil
            return
        }
        let player = PlayerFactory.make(url: channel.url)
        player.isMuted = index != active
        player.play()
        players[index] = player
    }

    private func applyAudio() {
        for (index, player) in players.enumerated() { player?.isMuted = index != active }
    }

    private func stopAll() {
        for player in players { player?.pause() }
        players = [nil, nil, nil, nil]
    }

    private func fullScreen(_ index: Int) {
        guard let channel = slots[index] else { return }
        play(PlayTarget(title: channel.name,
                        subtitle: store.nowPlaying(channel).0?.title ?? "",
                        url: channel.url,
                        poster: channel.logo,
                        channelID: channel.id,
                        live: true))
    }
}

// MARK: - One tile

struct MultiTile: View {
    var channel: Channel?
    var player: AVPlayer?
    var isActive: Bool
    var focused: Bool
    var onFocus: () -> Void

    var body: some View {
        ZStack {
            Color.black

            if let player {
                VideoSurface(player: player)
            }

            if channel == nil {
                VStack(spacing: 10) {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.system(size: 42, weight: .light))
                    Text("在下面选一个频道")
                        .font(.system(size: 19))
                }
                .foregroundColor(.white.opacity(0.45))
            }

            // Scrims keep the labels readable over bright video.
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 76)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 92)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if let channel {
                        Text("\(channel.number)")
                            .font(.system(size: 15, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.7)))
                        Text(channel.name)
                            .font(.system(size: 20, weight: .semibold))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if isActive {
                        HStack(spacing: 6) {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 13, weight: .bold))
                            Text("声音")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white))
                        .foregroundColor(T.focusFG)
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 10) {
                    if focused {
                        Text(isActive ? "确认键：声音留在这格" : "确认键：声音换到这格")
                            .font(.system(size: 16, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.78)))
                        Text("播放键全屏")
                            .font(.system(size: 16, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.78)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 14)
        }
        .frame(width: 780, height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(focused ? T.focusBG : Color.white.opacity(isActive ? 0.7 : 0.12),
                              lineWidth: focused ? 4 : 2)
        )
        .shadow(color: .black.opacity(focused ? 0.55 : 0.22), radius: focused ? 22 : 8, y: focused ? 12 : 4)
        .animation(.easeOut(duration: 0.15), value: focused)
        .onChange(of: focused) { _, isOn in
            if isOn { onFocus() }
        }
    }
}

// MARK: - Channel card in the strip

struct MultiChannelCard: View {
    var channel: Channel
    var current: Bool
    var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.10)],
                                         startPoint: .top, endPoint: .bottom))
                if let logo = channel.logo, !logo.isEmpty {
                    Art(url: logo, title: channel.name, seed: channel.name.hashValue)
                        .padding(18)
                } else {
                    Text(channel.name)
                        .font(.system(size: 18, weight: .bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(10)
                }
            }
            .frame(width: 240, height: 135)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(focused ? T.focusBG : Color.white.opacity(current ? 0.45 : 0.08),
                                  lineWidth: focused ? 3 : 1)
            )
            .scaleEffect(focused ? 1.05 : 1.0)

            Text(channel.name)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .frame(width: 240, alignment: .leading)
        }
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}
