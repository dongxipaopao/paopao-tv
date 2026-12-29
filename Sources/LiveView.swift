import SwiftUI
import AVFoundation

struct LiveView: View {
    @EnvironmentObject private var store: Store
    var play: (PlayTarget) -> Void

    @State private var group: String? = nil
    @State private var selected: Channel?
    @State private var previewPlayer: AVPlayer?

    private var groups: [String] { store.channelGroups }
    private var channels: [Channel] { store.channels(in: group) }

    var body: some View {
        HStack(alignment: .top, spacing: 34) {
            categories
            channelList
            preview
        }
        .padding(.horizontal, 60)
        .padding(.top, 152)
        .padding(.bottom, 50)
        .onAppear {
            if selected == nil { selected = channels.first }
        }
        .onChange(of: group) { _, _ in
            selected = channels.first
            startPreview()
        }
        .onDisappear {
            previewPlayer?.pause()
            previewPlayer = nil
        }
    }

    // MARK: Categories

    private var categories: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 8) {
                Button { group = nil; selected = channels.first } label: {
                    GlassRow(title: "全部频道", count: store.catalog.channels.count, current: group == nil)
                }
                .buttonStyle(.plain)

                ForEach(groups, id: \.self) { name in
                    Button {
                        group = name
                        selected = channels.first
                        startPreview()
                    } label: {
                        GlassRow(title: name,
                                 count: store.catalog.channels.filter { $0.group == name }.count,
                                 current: group == name)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
        }
        .frame(width: 380)
    }

    // MARK: Channels

    private var channelList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(channels) { channel in
                    Button {
                        selected = channel
                        startPreview()
                        play(PlayTarget(title: channel.name,
                                        subtitle: store.nowPlaying(channel).0?.title ?? "",
                                        url: channel.url,
                                        poster: channel.logo,
                                        channelID: channel.id,
                                        live: true))
                    } label: {
                        ChannelRow(channel: channel, onFocus: {
                            if selected?.id != channel.id {
                                selected = channel
                                startPreview()
                            }
                        })
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
        }
        .frame(width: 760)
    }

    // MARK: Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: 22) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.black.opacity(0.6))
                if let previewPlayer {
                    VideoSurface(player: previewPlayer)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                } else if let selected {
                    VStack(spacing: 14) {
                        Art(url: selected.logo, title: selected.name, seed: selected.name.hashValue)
                            .frame(width: 320, height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(selected.name).font(.system(size: 26, weight: .semibold))
                    }
                } else {
                    Text("选一个频道")
                        .font(.system(size: 24))
                        .foregroundColor(T.faint)
                }
            }
            .frame(height: 420)
            .overlay(alignment: .topLeading) {
                if selected != nil {
                    Text("直播")
                        .font(.system(size: 17, weight: .bold))
                        .padding(.horizontal, 11).padding(.vertical, 4)
                        .background(Capsule().fill(T.live))
                        .padding(16)
                }
            }

            if let selected {
                let info = store.nowPlaying(selected)
                VStack(alignment: .leading, spacing: 10) {
                    Text(selected.name).font(.system(size: 32, weight: .bold)).lineLimit(1)
                    if let now = info.0 {
                        Text("正在播：\(now.title)")
                            .font(.system(size: 24))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                        ProgressView(value: now.progress)
                            .tint(.white)
                            .frame(width: 420)
                        HStack(spacing: 12) {
                            Text(hm(now.start)).font(.system(size: 20)).foregroundColor(T.dim)
                            Text("-").foregroundColor(T.faint)
                            Text(hm(now.end)).font(.system(size: 20)).foregroundColor(T.dim)
                        }
                    } else {
                        Text("没有节目单").font(.system(size: 22)).foregroundColor(T.dim)
                    }
                    if let next = info.1 {
                        Text("接下来：\(hm(next.start))  \(next.title)")
                            .font(.system(size: 21))
                            .foregroundColor(T.faint)
                            .lineLimit(1)
                    }
                }
                .padding(.top, 4)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func startPreview() {
        previewPlayer?.pause()
        guard let selected, let url = URL(string: Net.normalize(selected.url)) else {
            previewPlayer = nil
            return
        }
        _ = url
        let p = PlayerFactory.make(url: selected.url)
        p.isMuted = true
        p.play()
        previewPlayer = p
    }
}

struct ChannelRow: View {
    @EnvironmentObject private var store: Store
    var channel: Channel
    var onFocus: () -> Void
    @Environment(\.isFocused) private var focused

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                if let logo = channel.logo, !logo.isEmpty {
                    Art(url: logo, title: channel.name, seed: channel.name.hashValue)
                } else {
                    Text(channel.name)
                        .font(.system(size: 16, weight: .bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(6)
                }
            }
            .frame(width: 124, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(channel.name)
                    .font(.system(size: 24, weight: .semibold))
                    .lineLimit(1)
                Text(store.nowPlaying(channel).0?.title ?? channel.group)
                    .font(.system(size: 19))
                    .foregroundColor(focused ? T.focusFG.opacity(0.65) : T.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("\(channel.number)")
                .font(.system(size: 18, weight: .medium))
                .monospacedDigit()
                .foregroundColor(focused ? T.focusFG.opacity(0.5) : T.faint)
        }
        .padding(.horizontal, 18)
        .frame(height: 96)
        .foregroundColor(focused ? T.focusFG : Color.white.opacity(0.9))
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(focused ? T.focusBG : Color.white.opacity(0.05))
        )
        .scaleEffect(focused ? 1.02 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.7), value: focused)
        .onChange(of: focused) { _, isOn in
            if isOn { onFocus() }
        }
    }
}
