import SwiftUI

/// TV guide as a time grid: a time ruler, a red "now" line, a channel column and
/// programme blocks laid out on the same axis, like the television build of the app.
struct GuideView: View {
    @EnvironmentObject private var store: Store
    var play: (PlayTarget) -> Void

    private let windowMinutes: Double = 270
    private let trackWidth: CGFloat = 1440
    private let channelColumn: CGFloat = 282

    @State private var focusProgram: Program?
    @State private var focusChannel: Channel?
    @State private var onlyFavorites = false
    @State private var dayOffset = 0
    /// How many 270-minute windows forward the grid is scrolled.
    @State private var windowOffset = 0
    /// Cycles through the playlist's groups; nil shows every channel.
    @State private var groupFilter: String? = nil
    /// Playlists usually carry more channels than the EPG covers; off by default so the
    /// guide is not a wall of empty rows.
    @State private var includeNoEPG = false
    /// Screenshot hook only (`-screen guidenoepg`): show just the channels the EPG misses.
    @State private var noEPGOnly = false

    private var windowStart: Date {
        let now = Date()
        let comps = Calendar.current.dateComponents([.minute], from: now)
        let minutes = Double(comps.minute ?? 0)
        let floored = now.addingTimeInterval(-minutes * 60).addingTimeInterval(-30 * 60)
        let shift = Double(windowOffset) * windowMinutes * 60
        return floored.addingTimeInterval(Double(dayOffset) * 24 * 3600 + shift)
    }

    private var atNow: Bool { dayOffset == 0 && windowOffset == 0 }

    /// Only draw the red line when "now" actually falls inside the window on screen.
    private var showsNowLine: Bool {
        atNow || (windowStart.timeIntervalSinceNow < 0
                  && windowStart.addingTimeInterval(windowMinutes * 60).timeIntervalSinceNow > 0)
    }
    private var scale: CGFloat { trackWidth / CGFloat(windowMinutes) }
    private var nowX: CGFloat {
        CGFloat(Date().timeIntervalSince(windowStart) / 60) * scale
    }

    private var rows: [Channel] {
        var all = store.catalog.channels
        if let groupFilter { all = all.filter { $0.group == groupFilter } }
        if noEPGOnly {
            let missing = all.filter { store.programs(for: $0).isEmpty }
            if !missing.isEmpty { all = missing }
        } else if !includeNoEPG {
            let withEPG = all.filter { !store.programs(for: $0).isEmpty }
            // A playlist whose EPG matched nothing would leave the guide blank; show every channel then.
            if !withEPG.isEmpty { all = withEPG }
        }
        return onlyFavorites ? all.filter { store.isChannelFavorite($0.id) } : all
    }

    /// Channels the playlist lists but the EPG does not cover.
    private var noEPGCount: Int {
        store.catalog.channels.filter { store.programs(for: $0).isEmpty }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ruler
            grid
        }
        .padding(.top, 136)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(T.backdrop.ignoresSafeArea())
        // `-screen guidenoepg` starts with the empty rows showing, so a screenshot proves them.
        .onAppear {
            if Demo.isOn && Demo.startScreen == "guidenoepg" {
                includeNoEPG = true
                noEPGOnly = true
            }
            // `-screen guideoff` starts two windows ahead, so the shifted ruler shows in the screenshot.
            if Demo.isOn && Demo.startScreen == "guideoff" { windowOffset = 2 }
            // `-screen guideback` looks at this morning, where 回看 chips appear.
            if Demo.isOn && Demo.startScreen == "guideback" { windowOffset = -2 }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CapsuleButton(title: onlyFavorites ? "只看收藏的频道" : "收藏频道",
                              icon: onlyFavorites ? "star.fill" : "star",
                              current: onlyFavorites) { onlyFavorites.toggle() }
                if noEPGCount > 0 {
                    CapsuleButton(title: includeNoEPG ? "含 \(noEPGCount) 个无节目单频道" : "只看有节目单的频道",
                                  icon: includeNoEPG ? "list.bullet.rectangle" : "line.3.horizontal.decrease",
                                  current: includeNoEPG) { includeNoEPG.toggle() }
                }
                if let channel = focusChannel {
                    let saved = store.isChannelFavorite(channel.id)
                    CapsuleButton(title: saved ? "已收藏 \(channel.name)" : "收藏 \(channel.name)",
                                  icon: saved ? "star.fill" : "star",
                                  current: false) { store.toggleChannelFavorite(channel.id) }
                }
                if let program = focusProgram, let channel = focusChannel {
                    let set = store.reminder(channel, program) != nil
                    CapsuleButton(title: set ? "已预约" : "预约此节目",
                                  icon: set ? "bell.fill" : "bell",
                                  current: false) { store.toggleReminder(channel, program) }
                }
                CapsuleButton(title: dayLabel(windowStart.addingTimeInterval(30 * 60)),
                              icon: "calendar",
                              current: !atNow) { dayOffset = (dayOffset + 1) % 2 }
                if !store.channelGroups.isEmpty {
                    CapsuleButton(title: groupFilter ?? "全部分组",
                                  icon: "square.grid.2x2",
                                  current: groupFilter != nil) { cycleGroup() }
                }
                CapsuleButton(title: "上一段", icon: "chevron.left") { windowOffset -= 1 }
                CapsuleButton(title: "下一段", icon: "chevron.right") { windowOffset += 1 }
                if !atNow {
                    CapsuleButton(title: "回到现在", icon: "clock.arrow.circlepath") {
                        dayOffset = 0
                        windowOffset = 0
                    }
                }
            }
            .padding(.bottom, 6)

            if let program = focusProgram {
                Text(program.title)
                    .font(.system(size: 44, weight: .bold))
                    .lineLimit(1)
                HStack(spacing: 12) {
                    if let channel = focusChannel {
                        Text("\(channel.number)")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.18)))
                        Text(channel.name).font(.system(size: 19, weight: .medium))
                        Text("·").foregroundColor(T.faint)
                    }
                    Text("\(hm(program.start)) – \(hm(program.end))")
                        .font(.system(size: 19))
                        .foregroundColor(.white.opacity(0.8))
                    if program.now {
                        Text("直播中")
                            .font(.system(size: 15, weight: .bold))
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 4).fill(T.live))
                    }
                }
                if !program.desc.isEmpty {
                    Text(program.desc)
                        .font(.system(size: 19))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                        .frame(width: 1100, alignment: .leading)
                }
            } else {
                Text("电视指南")
                    .font(.system(size: 44, weight: .bold))
                Text(onlyFavorites && rows.isEmpty
                     ? "还没有收藏的频道。把焦点移到节目上，再按上面的「收藏」按钮。"
                     : "把焦点移到节目上，这里显示它的详情。按确认键转到这个频道；带「回看」的节目从服务商的回看地址播放。")
                    .font(.system(size: 19))
                    .foregroundColor(T.dim)
            }
        }
        .padding(.leading, 96)
        .padding(.bottom, 10)
    }

    // MARK: Ruler

    private var ruler: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: channelColumn, height: 22)
            ZStack(alignment: .topLeading) {
                ForEach(0...9, id: \.self) { i in
                    let minutes = Double(i) * 30
                    if minutes <= windowMinutes {
                        Text(hm(windowStart.addingTimeInterval(minutes * 60)))
                            .font(.system(size: 17, weight: .medium))
                            .foregroundColor(T.faint)
                            .offset(x: CGFloat(minutes) * scale + 4)
                    }
                }
            }
            .frame(width: trackWidth, height: 22, alignment: .topLeading)
        }
        .padding(.leading, 96)
        .padding(.trailing, 96)
        .padding(.top, 4)
    }

    // MARK: Grid

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 10) {
                    ForEach(rows) { channel in
                        GuideGridRow(channel: channel,
                                     programs: visiblePrograms(channel),
                                     windowStart: windowStart,
                                     scale: scale,
                                     channelColumn: channelColumn,
                                     trackWidth: trackWidth,
                                     reminded: { program in store.reminder(channel, program) != nil },
                                     rewind: { program in store.catchupTarget(channel, program) != nil },
                                     onFocus: { program in
                                         focusProgram = program
                                         focusChannel = channel
                                     },
                                     onSelect: { program in
                                         // A programme that already ended plays from the provider's catch-up when it has one.
                                         if let program, let target = store.catchupTarget(channel, program) {
                                             play(target)
                                             return
                                         }
                                         play(PlayTarget(title: channel.name,
                                                         subtitle: store.nowPlaying(channel).0?.title ?? "",
                                                         url: channel.url,
                                                         poster: channel.logo,
                                                         channelID: channel.id,
                                                         live: true))
                                     })
                    }
                }
                .padding(.leading, 96)
                .padding(.trailing, 96)

                // Now line over the whole grid.
                if showsNowLine {
                    Rectangle()
                        .fill(T.live)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .offset(x: 96 + channelColumn + nowX)
                        .allowsHitTesting(false)
                }
            }
            .padding(.bottom, 80)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// tvOS has no pickers worth the presses; one button walks 全部 → 第一个分组 → … → 全部.
    private func cycleGroup() {
        let groups = store.channelGroups
        guard !groups.isEmpty else { return }
        if let current = groupFilter, let index = groups.firstIndex(of: current), index + 1 < groups.count {
            groupFilter = groups[index + 1]
        } else {
            groupFilter = nil
        }
    }

    private func visiblePrograms(_ channel: Channel) -> [Program] {
        let end = windowStart.addingTimeInterval(windowMinutes * 60)
        return store.programs(for: channel).filter { $0.end > windowStart && $0.start < end }
    }
}

struct GuideGridRow: View {
    var channel: Channel
    var programs: [Program]
    var windowStart: Date
    var scale: CGFloat
    var channelColumn: CGFloat
    var trackWidth: CGFloat
    var reminded: (Program) -> Bool
    var rewind: (Program) -> Bool
    var onFocus: (Program) -> Void
    var onSelect: (Program?) -> Void

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("\(channel.number)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.14)))
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.1))
                    if let logo = channel.logo, !logo.isEmpty {
                        Art(url: logo, title: channel.name, seed: channel.name.hashValue)
                    }
                }
                .frame(width: 46, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                Text(channel.name)
                    .font(.system(size: 18, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(width: channelColumn, height: 62)

            ZStack(alignment: .topLeading) {
                if programs.isEmpty {
                    FocusableCard(action: {
                        onSelect(nil)
}) { _ in
                        GuideEmptyCell(width: trackWidth - 4)
}
                }
                ForEach(programs) { program in
                    // A programme that began before the window starts at 0 and is clipped,
                    // otherwise it draws at full width on top of the one after it.
                    let visibleStart = max(program.start, windowStart)
                    let x = CGFloat(visibleStart.timeIntervalSince(windowStart) / 60) * scale
                    let w = max(40, CGFloat(program.end.timeIntervalSince(visibleStart) / 60) * scale - 4)
                    FocusableCard(action: {
                        onSelect(program)
}) { _ in
                        GuideCell(program: program, width: w, reminded: reminded(program),
                                  rewind: rewind(program), onFocus: { onFocus(program) })
}
                    .offset(x: max(0, x))
                }
            }
            .frame(width: trackWidth, height: 62, alignment: .topLeading)
        }
        .frame(height: 62)
    }
}

/// A channel the EPG knows nothing about: one muted block that still plays it.
struct GuideEmptyCell: View {
    var width: CGFloat
    @Environment(\.isFocused) private var envFocused
    @Environment(\.cardFocused) private var cardFocused
    private var focused: Bool { envFocused || cardFocused }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 17))
            Text("没有节目单信息 · 按确认键直接看这个频道")
                .font(.system(size: 18, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .frame(width: width, height: 58, alignment: .leading)
        .foregroundColor(focused ? T.focusFG : Color.white.opacity(0.55))
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(focused ? T.focusBG : Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(focused ? 0 : 0.06), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
        )
        .animation(.easeOut(duration: 0.12), value: focused)
    }
}

struct GuideCell: View {
    var program: Program
    var width: CGFloat
    var reminded: Bool = false
    /// The programme already ended and the channel offers catch-up.
    var rewind: Bool = false
    var onFocus: () -> Void
    @Environment(\.isFocused) private var envFocused
    @Environment(\.cardFocused) private var cardFocused
    private var focused: Bool { envFocused || cardFocused }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if reminded {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(focused ? T.focusFG : T.imdb)
                }
                Text(program.title)
                    .font(.system(size: 19, weight: .semibold))
                    .lineLimit(1)
                if rewind {
                    Text("回看")
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(focused ? T.focusFG.opacity(0.25) : Color.white.opacity(0.18)))
                }
            }
            Text("\(hm(program.start)) – \(hm(program.end))")
                .font(.system(size: 16))
                .foregroundColor(focused ? T.focusFG.opacity(0.6) : T.faint)
        }
        .padding(.horizontal, 14)
        .frame(width: width, height: 58, alignment: .leading)
        .foregroundColor(focused ? T.focusFG : Color.white.opacity(0.92))
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(focused ? T.focusBG : Color.white.opacity(program.now ? 0.16 : 0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(focused ? 0 : 0.05), lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.12), value: focused)
        .onChange(of: focused) { _, isOn in
            if isOn { onFocus() }
        }
    }
}
