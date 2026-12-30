import Foundation
import SwiftUI

enum LoadPhase: Equatable {
    case idle, loading, ready, failed(String)
}

@MainActor
final class Store: ObservableObject {
    @Published var sources: [Source] = []
    @Published var catalog = Catalog()
    @Published var phase: LoadPhase = .idle
    @Published var progress: String = ""
    @Published var recent: [PlayRecord] = []
    @Published var favorites: Set<String> = []
    @Published var channelFavorites: Set<String> = []
    @Published var reminders: [Reminder] = []

    private let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let d = base.appendingPathComponent("PaopaoTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() {
        load()
        if Demo.isOn {
            catalog = Demo.catalog()
            recent = Demo.recent
            reminders = Demo.reminders
            sources = [Demo.source]
            phase = .ready
        }
    }

    // MARK: Persistence

    private func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    private func load() {
        let dec = JSONDecoder()
        if let d = try? Data(contentsOf: url("sources.json")), let s = try? dec.decode([Source].self, from: d) {
            sources = s
        }
        if let d = try? Data(contentsOf: url("catalog.json")), let c = try? dec.decode(Catalog.self, from: d) {
            catalog = c
        }
        if let d = try? Data(contentsOf: url("recent.json")), let r = try? dec.decode([PlayRecord].self, from: d) {
            recent = r
        }
        if let d = try? Data(contentsOf: url("favorites.json")), let f = try? dec.decode([String].self, from: d) {
            favorites = Set(f)
        }
        if let d = try? Data(contentsOf: url("channelFavorites.json")), let f = try? dec.decode([String].self, from: d) {
            channelFavorites = Set(f)
        }
        if let d = try? Data(contentsOf: url("reminders.json")), let r = try? dec.decode([Reminder].self, from: d) {
            reminders = r
        }
        if !catalog.isEmpty { phase = .ready }
    }

    private func save() {
        let enc = JSONEncoder()
        if let d = try? enc.encode(sources) { try? d.write(to: url("sources.json")) }
        if let d = try? enc.encode(catalog) { try? d.write(to: url("catalog.json")) }
        if let d = try? enc.encode(recent) { try? d.write(to: url("recent.json")) }
        if let d = try? enc.encode(Array(favorites)) { try? d.write(to: url("favorites.json")) }
        if let d = try? enc.encode(Array(channelFavorites)) { try? d.write(to: url("channelFavorites.json")) }
        if let d = try? enc.encode(reminders) { try? d.write(to: url("reminders.json")) }
    }

    // MARK: Sources

    func add(_ source: Source) {
        sources.append(source)
        save()
        Task { await refresh() }
    }

    func remove(_ source: Source) {
        sources.removeAll { $0.id == source.id }
        catalog.channels.removeAll { $0.sourceName == source.name }
        catalog.movies.removeAll { $0.sourceName == source.name }
        catalog.series.removeAll { $0.sourceName == source.name }
        save()
    }

    // MARK: Refresh

    func refresh() async {
        if Demo.isOn {
            catalog = Demo.catalog()
            recent = Demo.recent
            reminders = Demo.reminders
            phase = .ready
            return
        }
        guard !sources.isEmpty else { phase = .ready; return }
        phase = .loading
        var next = Catalog()

        for source in sources {
            progress = "正在读取 \(source.name)"
            let (part, note) = await loadSource(source)
            next.channels += part.channels
            next.movies += part.movies
            next.series += part.series
            next.programs.merge(part.programs) { a, b in a + b }
            if let note { progress = "\(source.name)：\(note)" }
        }

        next.updated = Date()
        // Keep the previous catalogue when a refresh comes back empty: a failed fetch must not wipe the app.
        if next.isEmpty && !catalog.isEmpty {
            phase = .failed("这次刷新没有取到内容，先保留上一次的列表")
            progress = ""
            return
        }
        catalog = next
        progress = ""
        phase = .ready
        save()
    }

    /// Loads a single source. Also used by the settings screen to test one source on its own.
    /// The note explains what happened, in Chinese, when something went wrong.
    func loadSource(_ source: Source) async -> (catalog: Catalog, note: String?) {
        var part = Catalog()
        var note: String?

        switch source.kind {
        case .m3u:
            do {
                let data = try await Net.get(source.url, timeout: 40)
                let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                let parsed = M3U.parse(text, sourceName: source.name)
                part.channels += parsed.channels
                part.movies += parsed.movies
                part.series += parsed.series
                if let epg = Net.tvgURL(from: text) {
                    let guide = await Net.guide(epg)
                    if !guide.isEmpty {
                        var byChannel: [String: [Program]] = [:]
                        for p in guide { byChannel[Net.epgKey(p.channelID), default: []].append(p) }
                        part.programs.merge(byChannel) { a, b in a + b }
                    }
                }
            } catch {
                note = "读取失败：\(error.localizedDescription)"
            }
        case .xtream:
            await Xtream.load(source,
                              onChannels: { part.channels += $0 },
                              onMovies: { part.movies += $0 },
                              onSeries: { part.series += $0 })
            let guide = await Xtream.guide(source)
            if !guide.isEmpty {
                var byChannel: [String: [Program]] = [:]
                for p in guide { byChannel[p.channelID, default: []].append(p) }
                part.programs.merge(byChannel) { a, b in a + b }
            }
            if part.channels.isEmpty && part.movies.isEmpty {
                note = "没有取到频道，检查账号、密码和地址"
            }
        case .jellyfin, .emby:
            guard let token = await Servers.mediaServerToken(source) else {
                return (part, "登录失败：需要密码或 API 密钥（公开演示服务器常会拒绝）")
            }
            await Servers.loadJellyfin(source, token: token,
                                       onChannels: { part.channels += $0 },
                                       onMovies: { part.movies += $0 },
                                       onSeries: { part.series += $0 })
        case .plex:
            guard let token = await Servers.mediaServerToken(source) else {
                return (part, "需要 X-Plex-Token")
            }
            await Servers.loadPlex(source, token: token,
                                   onChannels: { part.channels += $0 },
                                   onMovies: { part.movies += $0 },
                                   onSeries: { part.series += $0 })
        case .stalker:
            let stalkerNote = await Servers.loadStalker(source,
                                                        onChannels: { part.channels += $0 },
                                                        onMovies: { part.movies += $0 })
            if !stalkerNote.isEmpty { note = stalkerNote }
        case .stremio:
            await Servers.loadStremio(source,
                                      onMovies: { part.movies += $0 },
                                      onSeries: { part.series += $0 })
        }
        return (part, note)
    }

    // MARK: Lookups

    var channelGroups: [String] { catalog.channelGroups() }

    func channels(in group: String?) -> [Channel] {
        guard let group else { return catalog.channels }
        return catalog.channels.filter { $0.group == group }
    }

    func programs(for channel: Channel) -> [Program] {
        if let id = channel.tvgID, !id.isEmpty {
            if let list = catalog.programs[id], !list.isEmpty { return list }
            if let list = catalog.programs[Net.epgKey(id)], !list.isEmpty { return list }
        }
        return catalog.programs[channel.id] ?? []
    }

    /// Catch-up URL for a programme that already aired: Xtream timeshift, an M3U
    /// `catchup-source` template, or `catchup="append"` on the live URL.
    func catchupTarget(_ channel: Channel, _ program: Program) -> PlayTarget? {
        guard let days = channel.catchup, days > 0, program.start < Date() else { return nil }
        let start = Int(program.start.timeIntervalSince1970)
        let end = Int(program.end.timeIntervalSince1970)
        let now = Int(Date().timeIntervalSince1970)
        var url: String?

        if let source = sources.first(where: { $0.kind == .xtream && $0.name == channel.sourceName }) {
            let streamID = channel.id.hasPrefix("xt-") ? String(channel.id.dropFirst(3)) : channel.id
            let base = Xtream.base(source)
            let minutes = max(1, Int(Date().timeIntervalSince(program.start) / 60))
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd:HH-mm"
            let u = source.username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? source.username
            let p = source.password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? source.password
            url = "\(base)/timeshift/\(u)/\(p)/\(minutes)/\(f.string(from: program.start))/\(streamID).m3u8"
        } else {
            url = Catchup.url(template: channel.catchupSource, liveURL: channel.url,
                              mode: channel.catchupMode, start: start, end: end, now: now)
        }

        guard let url else { return nil }
        return PlayTarget(title: program.title, subtitle: "\(channel.name) · 回看", url: url,
                          poster: channel.logo, channelID: channel.id, live: false)
    }

    func nowPlaying(_ channel: Channel) -> (Program?, Program?) {
        let list = programs(for: channel)
        let now = list.first { $0.now }
        let nextIndex = list.firstIndex { $0.start > Date() }
        let next = nextIndex.map { list[$0] }
        return (now, next)
    }

    func source(named name: String) -> Source? { sources.first { $0.name == name } }

    // MARK: Episodes and playable URLs

    /// Episodes for a series item, whatever kind of server it came from.
    func episodes(for item: MediaItem) async -> [Episode] {
        guard let source = source(named: item.sourceName) else { return [] }
        switch source.kind {
        case .xtream:
            return await Xtream.episodes(source, seriesID: item.seriesID)
        case .jellyfin, .emby:
            guard let token = await Servers.mediaServerToken(source) else { return [] }
            return await Servers.jellyfinEpisodes(source, token: token, seriesID: item.seriesID)
        case .plex:
            guard let token = await Servers.mediaServerToken(source) else { return [] }
            return await Servers.plexEpisodes(source, token: token, seriesID: item.seriesID)
        default:
            return []
        }
    }

    /// A playable URL, resolving Stremio items and Stalker placeholders on demand.
    func playURL(for item: MediaItem) async -> String {
        if let source = source(named: item.sourceName), source.kind == .stalker {
            // A Stalker row keeps its `cmd`; the portal only hands out the real URL through create_link.
            return await Stalker.playURL(source, cmd: item.streamURL)
        }
        if !item.streamURL.isEmpty { return item.streamURL }
        guard let source = source(named: item.sourceName), source.kind == .stremio else { return "" }
        let type = item.kind == .series ? "series" : "movie"
        return await Servers.stremioStream(source, type: type, id: item.seriesID) ?? ""
    }

    /// Case-insensitive search across channels, movies and series.
    func search(_ query: String) -> (channels: [Channel], movies: [MediaItem], series: [MediaItem]) {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return ([], [], []) }
        return (catalog.channels.filter { $0.name.lowercased().contains(q) },
                catalog.movies.filter { $0.name.lowercased().contains(q) },
                catalog.series.filter { $0.name.lowercased().contains(q) })
    }

    /// Programmes on now or later whose title matches, so a search also answers 现在在播什么.
    func searchPrograms(_ query: String, limit: Int = 24) -> [(channel: Channel, program: Program)] {
        let q = query.trimmed.lowercased()
        guard q.count >= 1 else { return [] }
        let now = Date()
        let horizon = now.addingTimeInterval(12 * 3600)
        var hits: [(channel: Channel, program: Program)] = []
        for channel in catalog.channels {
            let list = programs(for: channel)
            if list.isEmpty { continue }
            for program in list where program.end > now && program.start < horizon {
                if program.title.lowercased().contains(q) {
                    hits.append((channel, program))
                    if hits.count >= limit { break }
                }
            }
            if hits.count >= limit { break }
        }
        return hits.sorted { $0.program.start < $1.program.start }
    }

    func clearRecent() {
        recent = []
        save()
    }

    func favoriteItems() -> [MediaItem] {
        (catalog.movies + catalog.series).filter { favorites.contains($0.id) }
    }

    // MARK: Playing history and favorites

    func remember(_ record: PlayRecord) {
        var record = record
        // Opening a title again must not wipe where it was left.
        if let old = recent.first(where: { $0.id == record.id }) {
            record.progress = old.progress
            record.position = old.position
            record.length = old.length
        }
        recent.removeAll { $0.id == record.id }
        recent.insert(record, at: 0)
        if recent.count > 24 { recent = Array(recent.prefix(24)) }
        save()
    }

    /// Remembers where the player stopped, so 继续观看 can show a progress bar.
    func saveProgress(id: String, position: Double, length: Double) {
        guard length > 1, let index = recent.firstIndex(where: { $0.id == id }) else { return }
        recent[index].progress = min(1, max(0, position / length))
        recent[index].position = position
        recent[index].length = length
        save()
    }

    /// Where to carry on from: only worth offering when the title was left part-way in.
    func resumePosition(for id: String) -> Double? {
        guard let record = recent.first(where: { $0.id == id }) else { return nil }
        guard record.position > 20 else { return nil }
        if record.length > 60, record.position > record.length - 45 { return nil }
        return record.position
    }

    func isFavorite(_ id: String) -> Bool { favorites.contains(id) }

    func isChannelFavorite(_ id: String) -> Bool { channelFavorites.contains(id) }

    func toggleChannelFavorite(_ id: String) {
        if channelFavorites.contains(id) { channelFavorites.remove(id) } else { channelFavorites.insert(id) }
        save()
    }

    var favoriteChannels: [Channel] {
        catalog.channels.filter { channelFavorites.contains($0.id) }
    }

    // MARK: Reminders

    func channel(_ id: String) -> Channel? { catalog.channels.first { $0.id == id } }

    func reminder(_ channel: Channel, _ program: Program) -> Reminder? {
        reminders.first { $0.channelID == channel.id && $0.start == program.start }
    }

    func toggleReminder(_ channel: Channel, _ program: Program) {
        if let existing = reminder(channel, program) {
            reminders.removeAll { $0.id == existing.id }
        } else {
            reminders.append(Reminder(channelID: channel.id, channelName: channel.name,
                                      title: program.title, start: program.start))
        }
        reminders.sort { $0.start < $1.start }
        save()
    }

    func removeReminder(_ id: UUID) {
        reminders.removeAll { $0.id == id }
        save()
    }

    /// The reminder whose programme has just started and has not been shown yet.
    func dueReminder(_ now: Date) -> Reminder? {
        reminders.first { !$0.fired && $0.start <= now && now.timeIntervalSince($0.start) < 90 }
    }

    func markFired(_ id: UUID) {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else { return }
        reminders[index].fired = true
        save()
    }

    func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        save()
    }
}
