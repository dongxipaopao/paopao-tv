import SwiftUI
import AVFoundation

/// Live TV, laid out like the television build of the app it follows:
/// the channel plays behind the page, its programme sits top left, then a row of
/// category capsules, a row of channel cards and the next programmes of the channel.
struct LiveView: View {
    @EnvironmentObject private var store: Store
    var play: (PlayTarget) -> Void
    var multiview: () -> Void

    @State private var group: String? = nil
    @State private var selected: Channel?
    @State private var previewPlayer: AVPlayer?
    @State private var onlyFavorites = false

    private var groups: [String] { store.channelGroups }
    private var channels: [Channel] {
        let all = store.channels(in: group)
        return onlyFavorites ? all.filter { store.isChannelFavorite($0.id) } : all
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop

            VStack(alignment: .leading, spacing: 0) {
                hero
                Spacer(minLength: 20)
                categoryRow
                channelRow
                catchupRow
                upcomingRow
            }
            .padding(.top, 148)
            .padding(.bottom, 44)
        }
        .onAppear {
            if selected == nil { selected = channels.first }
            startPreview()
        }
        .onChange(of: group) { _, _ in
            selected = channels.first
            startPreview()
        }
        .onChange(of: onlyFavorites) { _, _ in
            selected = channels.first
            startPreview()
        }
        .onDisappear {
            previewPlayer?.pause()
            previewPlayer = nil
        }
    }

    // MARK: Video plane

    private var backdrop: some View {
        ZStack {
            Color.black
            if let previewPlayer {
                VideoSurface(player: previewPlayer)
            }
            LinearGradient(colors: [.black.opacity(0.82), .black.opacity(0.35), .black.opacity(0.9)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0.75), .clear, .black.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    // MARK: Programme header

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selected {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.12))
                        if let logo = selected.logo, !logo.isEmpty {
                            Art(url: logo, title: selected.name, seed: selected.name.hashValue)
                        } else {
                            Text(selected.name).font(.system(size: 13, weight: .bold)).lineLimit(2).padding(4)
                        }
                    }
                    .frame(width: 92, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Text("直播")
                        .font(.system(size: 17, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(T.live))

                    Text("\(selected.number)")
                        .font(.system(size: 17, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.18)))

                    Text(selected.name)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))

                    Spacer(minLength: 20)

                    CapsuleButton(title: store.isChannelFavorite(selected.id) ? "已收藏" : "收藏",
                                  icon: store.isChannelFavorite(selected.id) ? "star.fill" : "star",
                                  current: false) { store.toggleChannelFavorite(selected.id) }
                    CapsuleButton(title: "多画面", icon: "square.grid.2x2", current: false) { multiview() }
                }

                let info = store.nowPlaying(selected)
                Text(info.0?.title ?? selected.name)
                    .font(.system(size: 52, weight: .bold))
                    .lineLimit(1)
                    .padding(.top, 4)

                if let now = info.0 {
                    HStack(spacing: 14) {
                        Text("\(hm(now.start)) – \(hm(now.end))")
                            .font(.system(size: 21, weight: .medium))
                            .foregroundColor(.white.opacity(0.9))
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.3))
                            Capsule().fill(Color.white).frame(width: 220 * now.progress)
                        }
                        .frame(width: 220, height: 4)
                        Text(left(now))
                            .font(.system(size: 21, weight: .medium))
                            .foregroundColor(.white.opacity(0.9))
                    }
                }

                Text(info.0?.desc.isEmpty == false ? (info.0?.desc ?? "") : "\(selected.group) · \(selected.name)")
                    .font(.system(size: 21))
                    .foregroundColor(.white.opacity(0.72))
                    .lineLimit(2)
                    .frame(width: 1000, alignment: .leading)
            }
        }
        .padding(.leading, 96)
    }

    private func left(_ program: Program) -> String {
        let minutes = Int(max(0, program.end.timeIntervalSince(Date())) / 60)
        return minutes > 60 ? "还剩 \(minutes / 60) 小时 \(minutes % 60) 分钟" : "还剩 \(minutes) 分钟"
    }

    // MARK: Category capsules

    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                CapsuleButton(title: "全部频道", icon: "line.3.horizontal", current: group == nil) {
                    group = nil
                }
                CapsuleButton(title: "收藏频道", icon: "star", current: onlyFavorites) {
                    onlyFavorites.toggle()
                }
                ForEach(groups, id: \.self) { name in
                    CapsuleButton(title: name, current: group == name) { group = name }
                }
            }
            .padding(.horizontal, 96)
            .padding(.vertical, 10)
        }
        .padding(.bottom, 6)
    }

    // MARK: Channel cards

    private var channelRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 22) {
                ForEach(channels) { channel in
                    FocusableCard(action: {
                        selected = channel
                        startPreview()
                        play(PlayTarget(title: channel.name,
                                        subtitle: store.nowPlaying(channel).0?.title ?? "",
                                        url: channel.url,
                                        poster: channel.logo,
                                        channelID: channel.id,
                                        live: true))
}) { _ in
                        LiveChannelCard(channel: channel, current: selected?.id == channel.id, onFocus: {
                            if selected?.id != channel.id {
                                selected = channel
                                startPreview()
                            }
                        })
}
                }
            }
            .padding(.horizontal, 96)
            .padding(.vertical, 22)
        }
    }

    // MARK: Upcoming programmes

    // MARK: Catch-up (Xtream archive)

    private var catchupRow: some View {
        Group {
            if let selected, (selected.catchup ?? 0) > 0 {
                let past = store.programs(for: selected).filter { $0.end < Date() }.suffix(5)
                if !past.isEmpty {
                    HStack(spacing: 12) {
                        Text("回看")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(T.dim)
                            .fixedSize()
                        ForEach(Array(past)) { program in
                            if let target = store.catchupTarget(selected, program) {
                                CapsuleButton(title: "\(hm(program.start)) \(program.title)") { play(target) }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 96)
                    .padding(.top, 6)
                }
            }
        }
    }

    private var upcomingRow: some View {
        Group {
            if let selected {
                let next = store.programs(for: selected).filter { $0.start > Date() }.prefix(5)
                if !next.isEmpty {
                    HStack(spacing: 12) {
                        Text("接下来")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(T.dim)
                            // Capsule labels are fixed-size now, so this label would be squeezed to nothing.
                            .fixedSize()
                        // Reminders used to be set from the guide; the live page is the place now.
                        ForEach(Array(next)) { program in
                            let set = store.reminder(selected, program) != nil
                            CapsuleButton(title: "\(hm(program.start)) \(program.title)",
                                          icon: set ? "bell.fill" : "bell",
                                          current: set) {
                                store.toggleReminder(selected, program)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 96)
                    .padding(.top, 6)
                }
            }
        }
    }

    private func startPreview() {
        previewPlayer?.pause()
        guard let selected else { previewPlayer = nil; return }
        let p = PlayerFactory.make(url: selected.url)
        p.isMuted = true
        p.play()
        previewPlayer = p
    }
}

struct LiveChannelCard: View {
    @EnvironmentObject private var store: Store
    var channel: Channel
    var current: Bool
    var onFocus: () -> Void
    @Environment(\.isFocused) private var envFocused
    @Environment(\.cardFocused) private var cardFocused
    private var focused: Bool { envFocused || cardFocused }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.10)],
                                         startPoint: .top, endPoint: .bottom))

                if let logo = channel.logo, !logo.isEmpty {
                    Art(url: logo, title: channel.name, seed: channel.name.hashValue)
                        .padding(.horizontal, 34).padding(.top, 22).padding(.bottom, 40)
                } else {
                    Text(channel.name)
                        .font(.system(size: 24, weight: .bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 22).padding(.bottom, 30)
                }

                VStack {
                    HStack {
                        Text("\(channel.number)")
                            .font(.system(size: 15, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.55)))
                        Spacer()
                    }
                    Spacer()
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.28))
                            Capsule().fill(Color.white)
                                .frame(width: geo.size.width * (store.nowPlaying(channel).0?.progress ?? 0))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(10)
            }
            .frame(width: 300, height: 170)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(focused ? T.focusBG : Color.white.opacity(current ? 0.35 : 0.08),
                                  lineWidth: focused ? 3 : 1)
            )
            .scaleEffect(focused ? 1.06 : 1.0)
            .shadow(color: .black.opacity(focused ? 0.6 : 0.2), radius: focused ? 24 : 8, y: focused ? 16 : 4)
            .animation(.spring(response: 0.3, dampingFraction: 0.66), value: focused)

            Text(channel.name)
                .font(.system(size: 21, weight: .semibold))
                .lineLimit(1)
                .frame(width: 300, alignment: .leading)
            Text(store.nowPlaying(channel).0?.title ?? channel.group)
                .font(.system(size: 18))
                .foregroundColor(focused ? Color.white.opacity(0.8) : T.faint)
                .lineLimit(1)
                .frame(width: 300, alignment: .leading)
        }
        .onChange(of: focused) { _, isOn in
            if isOn { onFocus() }
        }
    }
}
