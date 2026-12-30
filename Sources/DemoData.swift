import Foundation

/// Sample catalogue for simulator screenshots and for trying the interface without a playlist.
/// It is only used when the app is launched with `-demo` (UserDefaults key "demo").
enum Demo {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "demo") }
    static var startScreen: String { UserDefaults.standard.string(forKey: "screen") ?? "home" }

    /// Stand-in Xtream source so the demo catalogue can show the catch-up row.
    static var source: Source {
        Source(name: "示例列表", kind: .xtream, url: "https://demo.invalid", username: "demo", password: "demo")
    }

    private static func art(_ seed: String, _ w: Int = 460, _ h: Int = 690) -> String {
        "https://picsum.photos/seed/\(seed)/\(w)/\(h)"
    }

    static func catalog() -> Catalog {
        var catalog = Catalog()
        let groups = ["新闻", "体育", "电影频道", "纪录", "儿童", "音乐"]
        var channels: [Channel] = []
        let names = ["中央一套", "中央五套 体育", "凤凰卫视", "东方卫视", "北京卫视", "湖南卫视",
                     "纪实频道", "国家地理", "探索频道", "卡通频道", "音乐现场", "电影精选",
                     "HBO 精选", "星空卫视", "环球新闻", "欧洲体育", "Discovery 科学", "少儿动画"]
        for (i, name) in names.enumerated() {
            channels.append(Channel(id: "demo-\(i)",
                                    name: name,
                                    url: i == 0
                                        ? "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"
                                        : "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
                                    logo: art("logo\(i)", 300, 170),
                                    group: groups[i % groups.count],
                                    number: i + 1,
                                    tvgID: "demo.\(i)",
                                    sourceName: "示例列表",
                                    catchup: 7))
        }
        catalog.channels = channels

        let movieNames = ["沙丘", "奥本海默", "银翼杀手 2049", "星际穿越", "盗梦空间", "降临",
                          "疯狂的麦克斯", "瞬息全宇宙", "哥斯拉", "蝙蝠侠", "记忆碎片", "敦刻尔克",
                          "火星救援", "月球", "她", "降临之城", "机械姬", "1917", "小丑", "爆裂鼓手",
                          "爱乐之城", "降临边缘", "星际迷航", "攻壳机动队"]
        catalog.movies = movieNames.enumerated().map { i, name in
            MediaItem(id: "demo-m-\(i)",
                      name: name,
                      poster: art("m\(i)"),
                      group: i % 3 == 0 ? "4K 电影" : "热门电影",
                      kind: .movie,
                      streamURL: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
                      rating: String(format: "%.1f", 6.4 + Double(i % 30) / 10),
                      year: "20\(18 + i % 8)",
                      plot: "\(name)：一部来自示例片库的电影，用来看界面和播放效果。接入你自己的播放列表后，这里显示的是真实内容。",
                      sourceName: "示例列表")
        }

        let seriesNames = ["黑镜", "王冠", "权力的游戏", "绝命毒师", "西部世界", "曼达洛人",
                           "怪奇物语", "切尔诺贝利", "真探", "硅谷", "使女的故事", "苍穹浩瀚"]
        catalog.series = seriesNames.enumerated().map { i, name in
            MediaItem(id: "demo-s-\(i)",
                      name: name,
                      poster: art("s\(i)"),
                      group: i % 2 == 0 ? "高分剧集" : "正在更新",
                      kind: .series,
                      seriesID: "demo",
                      rating: String(format: "%.1f", 7.5 + Double(i % 20) / 10),
                      plot: "\(name)：示例剧集，用来展示剧集页和选集面板。",
                      sourceName: "示例列表")
        }

        var programs: [String: [Program]] = [:]
        let titles = ["早间新闻", "午间报道", "体育世界", "纪录片：蓝色星球", "电影：星际穿越",
                      "晚间新闻", "脱口秀", "深夜影院"]
        let now = Date()
        // The last three stand in for playlist channels the EPG does not cover.
        for channel in channels where channel.number <= 15 {
            var list: [Program] = []
            // A whole day of listings, so 上一段/下一段 has something to show either way.
            var cursor = now.addingTimeInterval(-14 * 3600)
            var i = 0
            while cursor < now.addingTimeInterval(20 * 3600) {
                let title = titles[i % titles.count]
                let length = Double(45 + (i % 3) * 15) * 60
                list.append(Program(channelID: channel.id,
                                    title: title,
                                    desc: "\(channel.name) 的示例节目。",
                                    start: cursor,
                                    end: cursor.addingTimeInterval(length)))
                cursor = cursor.addingTimeInterval(length)
                i += 1
            }
            programs[channel.id] = list
        }
        catalog.programs = programs
        catalog.updated = now
        return catalog
    }

    static var reminders: [Reminder] {
        let channels = catalog().channels
        guard channels.count > 3 else { return [] }
        let now = Date()
        // `-screen reminder` starts one that has just begun, so the banner shows in a screenshot.
        let first = startScreen == "reminder" ? now.addingTimeInterval(-10) : now.addingTimeInterval(40 * 60)
        return [Reminder(channelID: channels[1].id, channelName: channels[1].name,
                         title: "体育世界", start: first),
                Reminder(channelID: channels[2].id, channelName: channels[2].name,
                         title: "晚间新闻", start: now.addingTimeInterval(3 * 3600))]
    }

    static var recent: [PlayRecord] {
        catalog().movies.prefix(4).enumerated().map { index, movie in
            PlayRecord(title: movie.name, subtitle: movie.group, url: movie.streamURL,
                       poster: movie.poster, progress: [0.62, 0.24, 0.8, 0.45][index % 4],
                       position: [3350, 1296, 4320, 2430][index % 4],
                       length: 5400)
        }
    }
}
