import SwiftUI

@main
struct PaopaoTVApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case home, live, guide, movies, series, sports, search, mylist, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "首页"
        case .live: return "直播"
        case .guide: return "指南"
        case .movies: return "电影"
        case .series: return "剧集"
        case .sports: return "体育"
        case .search: return "搜索"
        case .mylist: return "我的"
        case .settings: return "设置"
        }
    }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .live: return "dot.radiowaves.left.and.right"
        case .guide: return "calendar"
        case .movies: return "film.fill"
        case .series: return "rectangle.stack.fill"
        case .sports: return "sportscourt.fill"
        case .search: return "magnifyingglass"
        case .mylist: return "heart.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// What the player is showing.
struct PlayTarget: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var subtitle: String
    var url: String
    var poster: String?
    var channelID: String = ""
    var live: Bool = false
    /// Matches `PlayRecord.id`, so the player finds the right 继续观看 entry.
    var recordID: String { "\(url)|\(title)" }
    static func == (a: PlayTarget, b: PlayTarget) -> Bool { a.id == b.id }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @State private var tab: Tab = {
        if Demo.startScreen == "posters" { return .movies }
        if Demo.startScreen == "guidenoepg" || Demo.startScreen == "guideoff" { return .guide }
        if Demo.startScreen == "searchdemo" { return .search }
        return Tab(rawValue: Demo.startScreen) ?? .home
    }()
    @State private var detail: MediaItem?
    @State private var playing: PlayTarget?
    @State private var showMultiview = false
    @State private var reminderAlert: Reminder?
    @State private var selectedChannel: Channel?
    @State private var now = Date()

    private let clock = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            T.backdrop.ignoresSafeArea()

            if store.catalog.isEmpty && store.sources.isEmpty {
                WelcomeView { tab = .settings }
            } else {
                page
            }

            if !(Demo.isOn && Demo.startScreen == "posters") {
                VStack {
                    TopBar(tab: $tab, now: now)
                    Spacer()
                }
            }

            if store.phase == .loading {
                LoadingOverlay(text: store.progress)
            }

            if showMultiview {
                MultiviewView(close: { showMultiview = false },
                             play: { playing = $0 },
                             isPlayerOpen: playing != nil)
            }

            if let item = detail {
                DetailView(item: item,
                           close: { detail = nil },
                           play: { target in
                               detail = nil
                               playing = target
                           })
            }

            if let alert = reminderAlert {
                VStack {
                    Spacer()
                    HStack {
                        Spacer(minLength: 0)
                        ReminderBanner(reminder: alert,
                                       watch: {
                                           if let channel = store.channel(alert.channelID) {
                                               playing = PlayTarget(title: channel.name,
                                                                    subtitle: alert.title,
                                                                    url: channel.url,
                                                                    poster: channel.logo,
                                                                    channelID: channel.id,
                                                                    live: true)
                                           }
                                           store.markFired(alert.id)
                                           reminderAlert = nil
                                       },
                                       close: {
                                           store.markFired(alert.id)
                                           reminderAlert = nil
                                       })
                    }
                    .padding(.trailing, 96)
                    .padding(.bottom, 60)
                }
            }

            if let target = playing {
                PlayerView(target: target, close: {
                    playing = nil
                })
            }
        }
        .onReceive(clock) { now in
            self.now = now
            if reminderAlert == nil, let due = store.dueReminder(now) { reminderAlert = due }
        }
        .onAppear {
            if Demo.isOn && Demo.startScreen == "multiview" { showMultiview = true }
            // `-screen player` opens the player on a demo film, so the controls can be screenshotted.
            if Demo.isOn && (Demo.startScreen == "player" || Demo.startScreen == "playersettings"), playing == nil,
               let film = store.catalog.movies.first {
                playing = PlayTarget(title: film.name, subtitle: film.group, url: film.streamURL,
                                     poster: film.poster, live: false)
            }
            // `-screen playerchannel` opens a live channel with the 频道 list showing.
            if Demo.isOn && Demo.startScreen == "playerchannel", playing == nil,
               let channel = store.catalog.channels.first {
                playing = PlayTarget(title: channel.name, subtitle: channel.group, url: channel.url,
                                     poster: channel.logo, channelID: channel.id, live: true)
            }
            // A reminder can already be due when the app comes back to the foreground.
            if reminderAlert == nil, let due = store.dueReminder(Date()) { reminderAlert = due }
        }
        .task {
            if SelfTest.isOn {
                await SelfTest.run()
                return
            }
            if store.phase == .idle { await store.refresh() }
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .home:
            HomeView(open: { detail = $0 }, play: { playing = $0 })
        case .live:
            LiveView(play: { playing = $0 }, multiview: { showMultiview = true })
        case .guide:
            GuideView(play: { playing = $0 })
        case .movies:
            BrowseView(kind: .movie, open: { detail = $0 })
        case .series:
            BrowseView(kind: .series, open: { detail = $0 })
        case .sports:
            SportsView(play: { playing = $0 })
        case .search:
            SearchView(open: { detail = $0 }, play: { playing = $0 })
        case .mylist:
            MyListView(open: { detail = $0 }, play: { playing = $0 })
        case .settings:
            SettingsView()
        }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @Binding var tab: Tab
    var now: Date

    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 4) {
                ForEach(Tab.allCases) { item in
                    CapsuleButton(title: item.title, icon: item.icon, current: tab == item) {
                        tab = item
                    }
                }
            }
            .padding(6)
            .glass(40)

            HStack {
                Spacer()
                HStack(spacing: 10) {
                    Text(hm(now))
                        .font(.system(size: 26, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 24)
                .frame(height: 60)
                .glass(30)
                .padding(.trailing, 42)
            }
            .padding(.top, 6)
        }
        .padding(.top, 44)
    }
}

// MARK: - Empty state

struct WelcomeView: View {
    var openSettings: () -> Void

    var body: some View {
        VStack(spacing: 26) {
            Image(systemName: "play.tv.fill")
                .font(.system(size: 90, weight: .semibold))
                .foregroundColor(.white.opacity(0.9))
            Text("Paopao TV")
                .font(.system(size: 64, weight: .bold))
            Text("你自己的播放列表，在 Apple TV 上。\n添加一个 M3U 链接或 Xtream 账号就能开始。")
                .font(.system(size: 26))
                .multilineTextAlignment(.center)
                .foregroundColor(T.dim)
                .lineSpacing(6)
            CapsuleButton(title: "添加播放列表", icon: "plus", current: true, action: openSettings)
                .padding(.top, 10)
        }
        .padding(.bottom, 60)
    }
}

/// Shown when a programme the user asked about starts.
struct ReminderBanner: View {
    var reminder: Reminder
    var watch: () -> Void
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("预约的节目开始了")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(T.dim)
            Text(reminder.title)
                .font(.system(size: 30, weight: .bold))
                .lineLimit(1)
            Text("\(reminder.channelName) · \(hm(reminder.start))")
                .font(.system(size: 19))
                .foregroundColor(.white.opacity(0.75))
            HStack(spacing: 12) {
                CapsuleButton(title: "观看", icon: "play.fill", primary: true, action: watch)
                CapsuleButton(title: "忽略", action: close)
            }
            .padding(.top, 4)
        }
        .padding(28)
        .frame(width: 620, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(red: 0.07, green: 0.08, blue: 0.11).opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 26, y: 16)
    }
}

struct LoadingOverlay: View {
    var text: String
    var body: some View {
        VStack(spacing: 18) {
            ProgressView()
            Text(text.isEmpty ? "正在加载" : text)
                .font(.system(size: 22, weight: .medium))
                .foregroundColor(T.dim)
        }
        .padding(.horizontal, 46)
        .padding(.vertical, 34)
        .glass(34)
    }
}
