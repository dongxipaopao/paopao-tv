import SwiftUI

struct DetailView: View {
    @EnvironmentObject private var store: Store
    var item: MediaItem
    var close: () -> Void
    var play: (PlayTarget) -> Void

    @State private var episodes: [Episode] = []
    @State private var loadingEpisodes = false
    @State private var season: Int = 1

    private var seasons: [Int] {
        Array(Set(episodes.map { $0.season })).sorted()
    }
    private var seasonEpisodes: [Episode] {
        episodes.filter { $0.season == season }.sorted { $0.number < $1.number }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let poster = item.poster, let url = URL(string: poster) {
                AsyncImage(url: url) { img in
                    img.resizable().aspectRatio(contentMode: .fill)
                } placeholder: { Color.clear }
                .ignoresSafeArea()
                .blur(radius: 40)
                .overlay(Color.black.opacity(0.62))
                .opacity(0.85)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 24, weight: .bold))
                            .frame(width: 60, height: 60)
                            .glass(30)
                    }
                    .buttonStyle(.plain).focusEffectDisabled()
                }
                .padding(.trailing, 60)
                .padding(.top, 50)

                HStack(alignment: .top, spacing: 46) {
                    ArtCard(width: 300, height: 450) {
                        Art(url: item.poster, title: item.name, seed: item.name.hashValue)
                    }

                    VStack(alignment: .leading, spacing: 20) {
                        Text(item.kind == .series ? "剧集" : "电影")
                            .font(.system(size: 22, weight: .bold))
                            .tracking(2)
                            .foregroundColor(.white.opacity(0.7))
                        Text(item.name)
                            .font(.system(size: 62, weight: .bold))
                            .lineLimit(2)
                        HStack(spacing: 14) {
                            if !item.rating.isEmpty, item.rating != "0" {
                                Text(item.rating)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(T.imdb))
                            }
                            if !item.group.isEmpty { Text(item.group) }
                            if !item.sourceName.isEmpty { Text(item.sourceName) }
                        }
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))

                        Text(item.plot.isEmpty ? "来自 \(item.sourceName) 的播放列表。" : item.plot)
                            .font(.system(size: 24))
                            .lineSpacing(5)
                            .foregroundColor(.white.opacity(0.8))
                            .frame(width: 900, alignment: .leading)
                            .lineLimit(5)

                        HStack(spacing: 20) {
                            if item.kind == .movie {
                                CapsuleButton(title: "播放", icon: "play.fill", primary: true) {
                                    startPlayback()
                                }
                            }
                            CapsuleButton(title: store.isFavorite(item.id) ? "已收藏" : "收藏",
                                          icon: store.isFavorite(item.id) ? "heart.fill" : "heart") {
                                store.toggleFavorite(item.id)
                            }
                        }
                        .padding(.top, 6)
                    }
                    Spacer()
                }
                .padding(.horizontal, 96)
                .padding(.top, 20)

                if item.kind == .series {
                    episodesSection
                }
                Spacer()
            }
        }
        .task {
            if item.kind == .series && episodes.isEmpty { await loadEpisodes() }
        }
        .onExitCommand { close() }
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Text("选集").font(.system(size: 30, weight: .bold))
                if seasons.count > 1 {
                    ForEach(seasons, id: \.self) { s in
                        CapsuleButton(title: "第 \(s) 季", current: season == s) { season = s }
                    }
                }
                if loadingEpisodes { ProgressView() }
                Spacer()
            }
            .padding(.leading, 96)

            if seasonEpisodes.isEmpty {
                Text(loadingEpisodes ? "正在读取剧集" : "这个条目没有可播放的分集")
                    .font(.system(size: 20))
                    .foregroundColor(T.faint)
                    .padding(.leading, 96)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 18) {
                        ForEach(seasonEpisodes) { ep in
                            Button {
                                play(PlayTarget(title: item.name,
                                                subtitle: "第 \(ep.season) 季 第 \(ep.number) 集  \(ep.title)",
                                                url: ep.url,
                                                poster: item.poster))
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("\(ep.number)")
                                        .font(.system(size: 26, weight: .bold))
                                        .frame(width: 132, height: 84)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1)))
                                    Text(ep.title)
                                        .font(.system(size: 17))
                                        .lineLimit(1)
                                        .frame(width: 132, alignment: .leading)
                                }
                                .padding(10)
                            }
                            .buttonStyle(.plain).focusEffectDisabled()
                        }
                    }
                    .padding(.horizontal, 96)
                    .padding(.vertical, 10)
                }
                .frame(height: 150)
            }
        }
        .padding(.top, 34)
    }

    private func loadEpisodes() async {
        loadingEpisodes = true
        let list = await store.episodes(for: item)
        episodes = list
        season = list.first?.season ?? 1
        loadingEpisodes = false
    }

    /// Movies and Stremio items may need their stream resolved before playing.
    private func startPlayback() {
        Task {
            let url = await store.playURL(for: item)
            guard !url.isEmpty else { return }
            play(PlayTarget(title: item.name, subtitle: item.group, url: url, poster: item.poster))
        }
    }
}
