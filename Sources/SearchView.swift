import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: Store
    var open: (MediaItem) -> Void
    var play: (PlayTarget) -> Void

    // `-screen searchdemo` starts with a query typed in, so the 节目单 results can be screenshotted.
    @State private var query = (Demo.isOn && Demo.startScreen == "searchdemo") ? "新闻" : ""
    @FocusState private var fieldFocused: Bool

    private var results: (channels: [Channel], movies: [MediaItem], series: [MediaItem]) {
        store.search(query)
    }

    private var programHits: [(channel: Channel, program: Program)] {
        store.searchPrograms(query)
    }

    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 240), spacing: 36)]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 16) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(T.dim)
                TextField("搜索频道、电影、剧集", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26))
                    .focused($fieldFocused)
                    .frame(width: 720)
                Spacer()
            }
            .padding(.horizontal, 24)
            .frame(height: 66)
            .glass(33)
            .padding(.leading, 96)
            .padding(.trailing, 400)

            if query.trimmed.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("输入名字开始搜索")
                        .font(.system(size: 24))
                        .foregroundColor(T.dim)
                    Text("搜索范围是已加载的播放列表：直播频道、电影、剧集。")
                        .font(.system(size: 19))
                        .foregroundColor(T.faint)
                }
                .padding(.leading, 96)
                .padding(.top, 30)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 34) {
                        if !results.channels.isEmpty {
                            Text("频道 (\(results.channels.count))")
                                .font(.system(size: 28, weight: .bold))
                                .padding(.leading, 96)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 30) {
                                    ForEach(results.channels.prefix(20)) { channel in
                                        FocusableCard(action: {
                                            play(PlayTarget(title: channel.name,
                                                            subtitle: store.nowPlaying(channel).0?.title ?? "",
                                                            url: channel.url,
                                                            poster: channel.logo,
                                                            channelID: channel.id,
                                                            live: true))
}) { _ in
                                            ChannelCard(channel: channel)
}
                                    }
                                }
                                .padding(.horizontal, 96)
                                .padding(.vertical, 20)
                            }
                        }

                        if !programHits.isEmpty {
                            Text("节目单 (\(programHits.count))")
                                .font(.system(size: 28, weight: .bold))
                                .padding(.leading, 96)
                            VStack(spacing: 10) {
                                ForEach(Array(programHits.enumerated()), id: \.offset) { _, hit in
                                    FocusableCard(action: {
                                        play(PlayTarget(title: hit.channel.name,
                                                        subtitle: hit.program.title,
                                                        url: hit.channel.url,
                                                        poster: hit.channel.logo,
                                                        channelID: hit.channel.id,
                                                        live: true))
}) { _ in
                                        HStack(spacing: 16) {
                                            Text(hit.program.now ? "正在播" : hm(hit.program.start))
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundColor(hit.program.now ? T.live : T.dim)
                                                .frame(width: 92, alignment: .leading)
                                            Text(hit.program.title)
                                                .font(.system(size: 21, weight: .medium))
                                                .lineLimit(1)
                                            Text(hit.channel.name)
                                                .font(.system(size: 19))
                                                .foregroundColor(T.dim)
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                            Text("\(hm(hit.program.start)) – \(hm(hit.program.end))")
                                                .font(.system(size: 17))
                                                .foregroundColor(T.faint)
                                                .monospacedDigit()
                                        }
                                        .padding(.horizontal, 22)
                                        .frame(width: 1500, height: 64, alignment: .leading)
                                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .fill(Color.white.opacity(0.06)))
                                    }
                                }
                            }
                            .padding(.horizontal, 96)
                        }

                        if !results.movies.isEmpty {
                            Text("电影 (\(results.movies.count))")
                                .font(.system(size: 28, weight: .bold))
                                .padding(.leading, 96)
                            grid(results.movies)
                        }

                        if !results.series.isEmpty {
                            Text("剧集 (\(results.series.count))")
                                .font(.system(size: 28, weight: .bold))
                                .padding(.leading, 96)
                            grid(results.series)
                        }

                        if results.channels.isEmpty && results.movies.isEmpty && results.series.isEmpty
                            && programHits.isEmpty {
                            Text("没有找到「\(query)」")
                                .font(.system(size: 24))
                                .foregroundColor(T.dim)
                                .padding(.leading, 96)
                                .padding(.top, 20)
                        }
                    }
                    .padding(.bottom, 90)
                }
            }
        }
        .padding(.top, 150)
    }

    private func grid(_ items: [MediaItem]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
            ForEach(items.prefix(24)) { item in
                FocusableCard(action: {
 open(item) 
}) { _ in
 PosterCard(item: item) 
}
            }
        }
        .padding(.horizontal, 96)
    }
}

struct MyListView: View {
    @EnvironmentObject private var store: Store
    var open: (MediaItem) -> Void
    var play: (PlayTarget) -> Void

    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 240), spacing: 36)]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 30) {
                if !store.recent.isEmpty {
                    HStack(spacing: 20) {
                        Text("最近播放")
                            .font(.system(size: 32, weight: .bold))
                        CapsuleButton(title: "清除记录", icon: "trash") { store.clearRecent() }
                        Spacer()
                    }
                    .padding(.leading, 96)
                    .padding(.trailing, 96)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 36) {
                            ForEach(store.recent) { record in
                                FocusableCard(action: {
                                    play(PlayTarget(title: record.title,
                                                    subtitle: record.subtitle,
                                                    url: record.url,
                                                    poster: record.poster,
                                                    channelID: record.channelID,
                                                    live: !record.channelID.isEmpty))
}) { _ in
                                    WideCard(title: record.title, subtitle: record.subtitle, art: record.poster,
                                             badge: record.channelID.isEmpty ? nil : "直播",
                                             progress: record.progress)
}
                            }
                        }
                        .padding(.horizontal, 96)
                        .padding(.vertical, 20)
                    }
                }

                if !store.reminders.isEmpty {
                    Text("预约")
                        .font(.system(size: 32, weight: .bold))
                        .padding(.leading, 96)
                    VStack(spacing: 12) {
                        ForEach(store.reminders) { item in
                            HStack(spacing: 18) {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(T.imdb)
                                Text(hm(item.start))
                                    .font(.system(size: 21, weight: .bold))
                                    .monospacedDigit()
                                Text(item.title)
                                    .font(.system(size: 21))
                                    .lineLimit(1)
                                Text(item.channelName)
                                    .font(.system(size: 19))
                                    .foregroundColor(T.dim)
                                Spacer(minLength: 0)
                                CapsuleButton(title: "取消预约", icon: "bell.slash") {
                                    store.removeReminder(item.id)
                                }
                            }
                            .padding(.horizontal, 24)
                            .frame(height: 76)
                            .glass(24)
                        }
                    }
                    .padding(.horizontal, 96)
                }

                Text("收藏")
                    .font(.system(size: 32, weight: .bold))
                    .padding(.leading, 96)

                let items = store.favoriteItems()
                if items.isEmpty {
                    Text("还没有收藏。在电影或剧集的详情页按「收藏」。")
                        .font(.system(size: 22))
                        .foregroundColor(T.dim)
                        .padding(.leading, 96)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
                        ForEach(items) { item in
                            FocusableCard(action: {
 open(item) 
}) { _ in
 PosterCard(item: item) 
}
                        }
                    }
                    .padding(.horizontal, 96)
                }
            }
            .padding(.top, 160)
            .padding(.bottom, 90)
        }
    }
}
