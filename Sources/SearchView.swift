import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: Store
    var open: (MediaItem) -> Void
    var play: (PlayTarget) -> Void

    @State private var query = ""
    @FocusState private var fieldFocused: Bool

    private var results: (channels: [Channel], movies: [MediaItem], series: [MediaItem]) {
        store.search(query)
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
                                        Button {
                                            play(PlayTarget(title: channel.name,
                                                            subtitle: store.nowPlaying(channel).0?.title ?? "",
                                                            url: channel.url,
                                                            poster: channel.logo,
                                                            channelID: channel.id,
                                                            live: true))
                                        } label: {
                                            ChannelCard(channel: channel)
                                        }
                                        .buttonStyle(.plain).focusEffectDisabled()
                                    }
                                }
                                .padding(.horizontal, 96)
                                .padding(.vertical, 20)
                            }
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

                        if results.channels.isEmpty && results.movies.isEmpty && results.series.isEmpty {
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
                Button { open(item) } label: { PosterCard(item: item) }
                    .buttonStyle(.plain).focusEffectDisabled()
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
                    Text("最近播放")
                        .font(.system(size: 32, weight: .bold))
                        .padding(.leading, 96)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 36) {
                            ForEach(store.recent) { record in
                                Button {
                                    play(PlayTarget(title: record.title,
                                                    subtitle: record.subtitle,
                                                    url: record.url,
                                                    poster: record.poster,
                                                    channelID: record.channelID,
                                                    live: !record.channelID.isEmpty))
                                } label: {
                                    WideCard(title: record.title, subtitle: record.subtitle, art: record.poster,
                                             badge: record.channelID.isEmpty ? nil : "直播")
                                }
                                .buttonStyle(.plain).focusEffectDisabled()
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
                            Button { open(item) } label: { PosterCard(item: item) }
                                .buttonStyle(.plain).focusEffectDisabled()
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
