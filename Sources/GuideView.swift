import SwiftUI

struct GuideView: View {
    @EnvironmentObject private var store: Store
    var play: (PlayTarget) -> Void

    private var channelsWithGuide: [Channel] {
        store.catalog.channels.filter { !store.programs(for: $0).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Text("电视指南")
                    .font(.system(size: 40, weight: .bold))
                Text(dayLabel(Date()))
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(T.dim)
                Spacer()
            }
            .padding(.leading, 96)

            if channelsWithGuide.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 46))
                        .foregroundColor(T.faint)
                    Text("这个播放列表没有节目单")
                        .font(.system(size: 24))
                        .foregroundColor(T.dim)
                    Text("Xtream 账号会带上 XMLTV 节目表，有节目单后这里会显示每个频道正在播什么。")
                        .font(.system(size: 19))
                        .foregroundColor(T.faint)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 140)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(channelsWithGuide) { channel in
                            GuideRow(channel: channel, programs: store.programs(for: channel)) {
                                play(PlayTarget(title: channel.name,
                                                subtitle: store.nowPlaying(channel).0?.title ?? "",
                                                url: channel.url,
                                                poster: channel.logo,
                                                channelID: channel.id,
                                                live: true))
                            }
                        }
                    }
                    .padding(.horizontal, 96)
                    .padding(.bottom, 90)
                }
            }
        }
        .padding(.top, 150)
    }
}

struct GuideRow: View {
    var channel: Channel
    var programs: [Program]
    var play: () -> Void

    private var window: [Program] {
        let now = Date()
        let start = now.addingTimeInterval(-15 * 60)
        let end = now.addingTimeInterval(5 * 3600)
        return programs.filter { $0.end > start && $0.start < end }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(channel.name)
                    .font(.system(size: 21, weight: .semibold))
                    .lineLimit(1)
                Text(channel.group)
                    .font(.system(size: 17))
                    .foregroundColor(T.faint)
                    .lineLimit(1)
            }
            .frame(width: 210, alignment: .leading)
            .padding(.top, 14)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(window) { p in
                        Button(action: play) {
                            ProgrammeBlock(program: p)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

struct ProgrammeBlock: View {
    var program: Program
    @Environment(\.isFocused) private var focused

    private var width: CGFloat {
        let minutes = max(15, program.end.timeIntervalSince(program.start) / 60)
        return min(520, CGFloat(minutes) * 2.6)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(hm(program.start))
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(focused ? T.focusFG.opacity(0.6) : T.faint)
            Text(program.title)
                .font(.system(size: 20, weight: .semibold))
                .lineLimit(2)
            if program.now {
                ProgressView(value: program.progress)
                    .tint(focused ? T.focusFG : .white)
                    .frame(width: width - 32)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: width, height: 96, alignment: .leading)
        .foregroundColor(focused ? T.focusFG : Color.white.opacity(0.9))
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(focused ? T.focusBG : (program.now ? Color.white.opacity(0.16) : Color.white.opacity(0.06)))
        )
        .scaleEffect(focused ? 1.03 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.7), value: focused)
    }
}
