import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    var open: (MediaItem) -> Void
    var play: (PlayTarget) -> Void

    private var featured: MediaItem? {
        store.catalog.series.first { ($0.poster ?? "").isEmpty == false }
            ?? store.catalog.movies.first { ($0.poster ?? "").isEmpty == false }
            ?? store.catalog.series.first
            ?? store.catalog.movies.first
    }

    /// `-screen watching` drops the hero so 继续观看 sits at the top of the frame.
    private var watchingOnly: Bool { Demo.isOn && Demo.startScreen == "watching" }

    private var movies: [MediaItem] { Array(store.catalog.movies.prefix(24)) }
    private var series: [MediaItem] { Array(store.catalog.series.prefix(24)) }
    private var channels: [Channel] { Array(store.catalog.channels.prefix(20)) }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if watchingOnly { Color.clear.frame(height: 56) }
                if let featured, !watchingOnly {
                    Hero(item: featured) { open(featured) }
                }

                if !store.recent.isEmpty {
                    Row(title: "继续观看", subtitle: nil) {
                        ForEach(store.recent) { record in
                            FocusableCard(action: {
                                play(PlayTarget(title: record.title,
                                                subtitle: record.subtitle,
                                                url: record.url,
                                                poster: record.poster,
                                                channelID: record.channelID,
                                                live: record.channelID.isEmpty == false))
}) { _ in
                                WideCard(title: record.title,
                                         subtitle: record.subtitle,
                                         art: record.poster,
                                         badge: record.channelID.isEmpty ? nil : "直播",
                                         progress: record.progress)
}
                        }
                    }
                }

                if !channels.isEmpty {
                    Row(title: "直播频道", subtitle: "\(store.catalog.channels.count) 个频道") {
                        ForEach(channels) { channel in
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
                }

                if !movies.isEmpty {
                    Row(title: "电影", subtitle: "\(store.catalog.movies.count) 部") {
                        ForEach(movies) { item in
                            FocusableCard(action: {
 open(item) 
}) { _ in
 PosterCard(item: item) 
}
                        }
                    }
                }

                if !series.isEmpty {
                    Row(title: "剧集", subtitle: "\(store.catalog.series.count) 部") {
                        ForEach(series) { item in
                            FocusableCard(action: {
 open(item) 
}) { _ in
 PosterCard(item: item) 
}
                        }
                    }
                }

                if featured == nil && movies.isEmpty && series.isEmpty {
                    Text("播放列表里没有可显示的内容")
                        .font(.system(size: 26))
                        .foregroundColor(T.dim)
                        .padding(.leading, 96)
                        .padding(.top, 240)
                }
            }
            .padding(.bottom, 120)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Hero

struct Hero: View {
    @EnvironmentObject private var store: Store
    var item: MediaItem
    var open: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let poster = item.poster, let url = URL(string: poster) {
                    AsyncImage(url: url) { img in
                        img.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: { T.backdrop }
                } else {
                    T.backdrop
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(
                LinearGradient(stops: [
                    .init(color: Color.black.opacity(0.80), location: 0.00),
                    .init(color: Color.black.opacity(0.34), location: 0.16),
                    .init(color: Color.black.opacity(0.06), location: 0.44),
                    .init(color: Color.black.opacity(0.30), location: 0.74),
                    .init(color: Color.black.opacity(0.82), location: 0.92),
                    .init(color: Color(red: 0.024, green: 0.027, blue: 0.043), location: 1.00)
                ], startPoint: .top, endPoint: .bottom)
            )
            .overlay(alignment: .leading) {
                LinearGradient(colors: [Color.black.opacity(0.66), Color.black.opacity(0.0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 980)
            }

            info
                .padding(.leading, 96)
                .padding(.bottom, 54)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 940, alignment: .bottomLeading)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.kind == .series ? "剧集" : "电影")
                .font(.system(size: 24, weight: .bold))
                .tracking(2)
                .foregroundColor(.white.opacity(0.75))
                .padding(.bottom, 14)

            Text(item.name)
                .font(.system(size: 84, weight: .bold))
                .lineLimit(2)
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 4)
                .padding(.bottom, 22)

            HStack(spacing: 16) {
                if !item.rating.isEmpty, item.rating != "0" {
                    Text(item.rating)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(T.imdb))
                }
                if !item.group.isEmpty { Text(item.group) }
                Text("\(store.catalog.channels.count) 个直播频道")
            }
            .font(.system(size: 25, weight: .medium))
            .foregroundColor(.white.opacity(0.86))
            .padding(.bottom, 20)

            Text(item.plot.isEmpty ? "\(item.name)，来自 \(item.sourceName)。" : item.plot)
                .font(.system(size: 27))
                .lineLimit(3)
                .lineSpacing(5)
                .foregroundColor(.white.opacity(0.84))
                .frame(width: 900, alignment: .leading)
                .padding(.bottom, 34)

            HStack(spacing: 22) {
                CapsuleButton(title: "播放", icon: "play.fill", primary: true, action: open)
                CapsuleButton(title: "详情", icon: "info.circle", action: open)
            }
        }
        .frame(width: 1100, alignment: .leading)
    }
}

// MARK: - Rows and cards

struct Row<Content: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text(title).font(.system(size: 31, weight: .bold))
                if let subtitle {
                    Text(subtitle).font(.system(size: 23, weight: .medium)).foregroundColor(T.faint)
                }
                Spacer()
            }
            .padding(.leading, 96)
            .padding(.bottom, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 36) {
                    content()
                }
                .padding(.horizontal, 96)
                .padding(.vertical, 26)
            }
        }
        .padding(.bottom, 12)
    }
}

struct PosterCard: View {
    var item: MediaItem
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ArtCard(width: 230, height: 345) {
                ZStack(alignment: .topTrailing) {
                    Art(url: item.poster, title: item.name, seed: item.name.hashValue)
                    if !item.rating.isEmpty, item.rating != "0" {
                        HStack(spacing: 3) {
                            Text("IMDb")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundColor(.black)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 3).fill(T.imdb))
                            Text(item.rating)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.62)))
                        .padding(10)
                    }
                }
            }
            Text(item.name)
                .font(.system(size: 23, weight: .semibold))
                .lineLimit(1)
                .frame(width: 230, alignment: .leading)
            Text(item.year.isEmpty ? item.group : item.year)
                .font(.system(size: 20))
                .foregroundColor(T.faint)
                .lineLimit(1)
                .frame(width: 230, alignment: .leading)
        }
    }
}

struct WideCard: View {
    var title: String
    var subtitle: String
    var art: String?
    var badge: String?
    /// 0…1, drawn as a thin bar at the bottom of the artwork (继续观看).
    var progress: Double? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ArtCard(width: 420, height: 236) {
                ZStack(alignment: .bottomLeading) {
                    Art(url: art, title: title, seed: title.hashValue)
                    LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.system(size: 27, weight: .bold)).lineLimit(1)
                        Text(subtitle).font(.system(size: 20)).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                    }
                    .padding(20)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 17, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(T.live))
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                }
            }
            // Drawn as an overlay on the artwork: inside the card the GeometryReader was
            // squeezed away and the bar never showed.
            .overlay(alignment: .bottomLeading) {
                if let progress, progress > 0.01 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.3))
                            Capsule().fill(Color.white)
                                .frame(width: geo.size.width * min(1, progress))
                        }
                    }
                    .frame(width: 420 - 28, height: 5)
                    .padding(.leading, 14)
                    .padding(.bottom, 12)
                }
            }
            Text(title).font(.system(size: 23, weight: .semibold)).lineLimit(1).frame(width: 420, alignment: .leading)
            Text(subtitle).font(.system(size: 20)).foregroundColor(T.faint).lineLimit(1).frame(width: 420, alignment: .leading)
        }
    }
}

struct ChannelCard: View {
    @EnvironmentObject private var store: Store
    var channel: Channel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ArtCard(width: 330, height: 186) {
                ZStack {
                    RadialGradient(colors: [Color(red: 0.227, green: 0.247, blue: 0.302),
                                            Color(red: 0.094, green: 0.106, blue: 0.137)],
                                   center: UnitPoint(x: 0.5, y: 0.3), startRadius: 10, endRadius: 220)
                    if let logo = channel.logo, !logo.isEmpty {
                        Art(url: logo, title: channel.name, seed: channel.name.hashValue)
                            .padding(.horizontal, 40)
                            .padding(.top, 26)
                            .padding(.bottom, 52)
                    } else {
                        Text(channel.name)
                            .font(.system(size: 26, weight: .bold))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(.horizontal, 26)
                            .padding(.bottom, 40)
                    }
                    VStack {
                        Spacer()
                        HStack {
                            Text(store.nowPlaying(channel).0?.title ?? " ")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(.white.opacity(0.82))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 22)
                    }
                    VStack {
                        Spacer()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.28))
                                Capsule().fill(Color.white)
                                    .frame(width: geo.size.width * (store.nowPlaying(channel).0?.progress ?? 0))
                            }
                        }
                        .frame(height: 5)
                        .padding(.horizontal, 40)
                        .padding(.bottom, 12)
                    }
                }
            }
            Text(channel.name)
                .font(.system(size: 23, weight: .semibold))
                .lineLimit(1)
                .frame(width: 330, alignment: .leading)
            Text(channel.group)
                .font(.system(size: 20))
                .foregroundColor(T.faint)
                .lineLimit(1)
                .frame(width: 330, alignment: .leading)
        }
    }
}
