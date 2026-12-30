import SwiftUI

struct BrowseView: View {
    @EnvironmentObject private var store: Store
    var kind: MediaKind
    var open: (MediaItem) -> Void

    @State private var group: String = "全部"
    @State private var sorted = false
    @State private var favouritesOnly = false
    @Namespace private var gridScope

    private var items: [MediaItem] {
        kind == .movie ? store.catalog.movies : store.catalog.series
    }
    private var groups: [String] {
        ["全部"] + store.catalog.groups(items)
    }
    private var shown: [MediaItem] {
        var list = items
        if favouritesOnly { list = list.filter { store.isFavorite($0.id) } }
        if group != "全部" { list = list.filter { $0.group == group } }
        if sorted {
            list = list.sorted { (Double($0.rating) ?? 0) > (Double($1.rating) ?? 0) }
        }
        return list
    }

    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 240), spacing: 36)]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    CapsuleButton(title: "最新", icon: "sparkles", current: !sorted) { sorted = false }
                    CapsuleButton(title: "评分最高", icon: "star.fill", current: sorted) {
                        sorted.toggle()
                    }
                    CapsuleButton(title: "我的收藏", icon: "heart.fill", current: favouritesOnly) {
                        favouritesOnly.toggle()
                    }
                    ForEach(groups, id: \.self) { name in
                        CapsuleButton(title: name, current: group == name) { group = name }
                    }
                }
                .padding(.horizontal, 96)
                .padding(.vertical, 8)
            }

            if shown.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: kind == .movie ? "film" : "rectangle.stack")
                        .font(.system(size: 46))
                        .foregroundColor(T.faint)
                    Text(kind == .movie ? "这个播放列表没有电影" : "这个播放列表没有剧集")
                        .font(.system(size: 24))
                        .foregroundColor(T.dim)
                    Text("Xtream 账号会带上电影和剧集；M3U 里带 type=\"movie\" 的条目也会出现在这里。")
                        .font(.system(size: 19))
                        .foregroundColor(T.faint)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 160)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 44) {
                        ForEach(shown) { item in
                            FocusableCard(action: {
 open(item) 
}) { _ in
                                PosterCard(item: item)
                            }
                            .prefersDefaultFocus(item.id == shown.first?.id, in: gridScope)
                        }
                    }
                    .padding(.horizontal, 96)
                    .padding(.top, 10)
                    .padding(.bottom, 90)
                }
                .focusScope(gridScope)
            }
        }
        .padding(.top, 150)
    }
}
