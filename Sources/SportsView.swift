import SwiftUI

/// A match from ESPN's public scoreboard API, which needs no key.
struct Match: Identifiable, Hashable {
    var id: String
    var league: String
    var home: String
    var away: String
    var homeLogo: String?
    var awayLogo: String?
    var homeScore: String
    var awayScore: String
    var status: String
    var start: Date?
    var live: Bool
}

enum Sports {
    struct League: Identifiable, Hashable {
        var id: String
        var name: String
        var path: String
    }

    static let leagues: [League] = [
        League(id: "eng.1", name: "英超", path: "soccer/eng.1"),
        League(id: "esp.1", name: "西甲", path: "soccer/esp.1"),
        League(id: "ita.1", name: "意甲", path: "soccer/ita.1"),
        League(id: "ger.1", name: "德甲", path: "soccer/ger.1"),
        League(id: "fra.1", name: "法甲", path: "soccer/fra.1"),
        League(id: "uefa.champions", name: "欧冠", path: "soccer/uefa.champions"),
        League(id: "nba", name: "NBA", path: "basketball/nba"),
        League(id: "nfl", name: "NFL", path: "football/nfl"),
        League(id: "mlb", name: "MLB", path: "baseball/mlb"),
        League(id: "tennis", name: "网球", path: "tennis/atp")
    ]

    static func load(_ league: League) async -> [Match] {
        let url = "https://site.api.espn.com/apis/site/v2/sports/\(league.path)/scoreboard"
        guard let data = try? await Net.get(url, timeout: 20),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let events = obj["events"] as? [[String: Any]] else { return [] }

        let iso = ISO8601DateFormatter()
        var out: [Match] = []
        for event in events {
            guard let comps = event["competitions"] as? [[String: Any]],
                  let competition = comps.first,
                  let competitors = competition["competitors"] as? [[String: Any]],
                  competitors.count >= 2 else { continue }

            func side(_ homeAway: String) -> [String: Any]? {
                competitors.first { ($0["homeAway"] as? String) == homeAway }
            }
            guard let home = side("home"), let away = side("away") else { continue }
            func team(_ c: [String: Any], _ key: String) -> String {
                guard let t = c["team"] as? [String: Any] else { return "" }
                return Net.str(t[key])
            }
            let status = (competition["status"] as? [String: Any])?["type"] as? [String: Any]
            let detail = Net.str(status?["shortDetail"]).isEmpty ? Net.str(status?["detail"]) : Net.str(status?["shortDetail"])
            let state = Net.str(status?["state"])
            out.append(Match(id: Net.str(event["id"]),
                             league: league.name,
                             home: team(home, "displayName"),
                             away: team(away, "displayName"),
                             homeLogo: team(home, "logo"),
                             awayLogo: team(away, "logo"),
                             homeScore: Net.str(home["score"]),
                             awayScore: Net.str(away["score"]),
                             status: detail,
                             start: iso.date(from: Net.str(event["date"])),
                             live: state == "in"))
        }
        return out
    }
}

struct SportsView: View {
    @EnvironmentObject private var store: Store
    var play: (PlayTarget) -> Void

    @State private var league: Sports.League = Sports.leagues[0]
    @State private var matches: [Match] = []
    @State private var loading = false
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Sports.leagues) { l in
                        CapsuleButton(title: l.name, current: league.id == l.id) {
                            league = l
                            Task { await reload() }
                        }
                    }
                }
                .padding(.horizontal, 96)
                .padding(.vertical, 6)
            }

            if loading {
                HStack(spacing: 14) {
                    ProgressView()
                    Text("正在读取 \(league.name) 赛程").font(.system(size: 22)).foregroundColor(T.dim)
                }
                .padding(.leading, 96)
                .padding(.top, 40)
            } else if matches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("这段时间没有 \(league.name) 的比赛")
                        .font(.system(size: 24))
                        .foregroundColor(T.dim)
                    Text("赛程来自 ESPN 的公开数据，不需要账号。")
                        .font(.system(size: 19))
                        .foregroundColor(T.faint)
                }
                .padding(.leading, 96)
                .padding(.top, 40)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 560, maximum: 620), spacing: 26)],
                              alignment: .leading, spacing: 26) {
                        ForEach(matches) { match in
                            FocusableCard(action: {
 playMatch(match) 
}) { _ in
 MatchCard(match: match) 
}
                        }
                    }
                    .padding(.horizontal, 96)
                    .padding(.bottom, 90)
                }
            }

            if !note.isEmpty {
                Text(note).font(.system(size: 19)).foregroundColor(T.faint).padding(.leading, 96)
            }
        }
        .padding(.top, 150)
        .task { if matches.isEmpty { await reload() } }
    }

    private func reload() async {
        loading = true
        note = ""
        matches = await Sports.load(league)
        loading = false
    }

    /// Finds a channel in the playlist whose guide shows this match, and plays it.
    private func playMatch(_ match: Match) {
        let needles = [match.home, match.away].filter { !$0.isEmpty }.map { $0.lowercased() }
        for channel in store.catalog.channels {
            for program in store.programs(for: channel) where program.now {
                let title = program.title.lowercased()
                if needles.contains(where: { title.contains($0) }) {
                    play(PlayTarget(title: channel.name,
                                    subtitle: program.title,
                                    url: channel.url,
                                    poster: channel.logo,
                                    channelID: channel.id,
                                    live: true))
                    return
                }
            }
        }
        note = "你的播放列表里现在没有转播 \(match.home) vs \(match.away) 的频道"
    }
}

struct MatchCard: View {
    var match: Match
    @Environment(\.isFocused) private var envFocused
    @Environment(\.cardFocused) private var cardFocused
    private var focused: Bool { envFocused || cardFocused }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(match.league)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(focused ? T.focusFG.opacity(0.6) : T.faint)
                if match.live {
                    Text("进行中")
                        .font(.system(size: 15, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(T.live))
                        .foregroundColor(.white)
                }
                Spacer()
                Text(match.status)
                    .font(.system(size: 17))
                    .foregroundColor(focused ? T.focusFG.opacity(0.6) : T.faint)
            }

            HStack(spacing: 16) {
                teamColumn(match.home, logo: match.homeLogo, score: match.homeScore)
                Text("vs").font(.system(size: 18, weight: .medium))
                    .foregroundColor(focused ? T.focusFG.opacity(0.45) : T.faint)
                teamColumn(match.away, logo: match.awayLogo, score: match.awayScore)
            }
        }
        .padding(22)
        .frame(width: 580, height: 170, alignment: .leading)
        .foregroundColor(focused ? T.focusFG : Color.white.opacity(0.92))
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(focused ? T.focusBG : Color.white.opacity(0.06))
        )
        .scaleEffect(focused ? 1.03 : 1.0)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: focused)
    }

    private func teamColumn(_ name: String, logo: String?, score: String) -> some View {
        HStack(spacing: 12) {
            if let logo, let url = URL(string: logo) {
                AsyncImage(url: url) { img in
                    img.resizable().aspectRatio(contentMode: .fit)
                } placeholder: { Color.clear }
                .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 22, weight: .semibold)).lineLimit(1)
                if !score.isEmpty {
                    Text(score).font(.system(size: 24, weight: .bold)).monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
