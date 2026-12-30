import Foundation

// MARK: - Playlist source

enum SourceKind: String, Codable, CaseIterable, Identifiable {
    case m3u, xtream, jellyfin, emby, plex, stalker, stremio
    var id: String { rawValue }
    var label: String {
        switch self {
        case .m3u: return "M3U 播放列表"
        case .xtream: return "Xtream 账号"
        case .jellyfin: return "Jellyfin"
        case .emby: return "Emby"
        case .plex: return "Plex"
        case .stalker: return "Stalker 门户"
        case .stremio: return "Stremio 插件"
        }
    }
    /// Which fields the add form asks for.
    var usesUsername: Bool {
        switch self {
        case .xtream, .jellyfin, .emby: return true
        case .stalker: return true
        default: return false
        }
    }
    var usesPassword: Bool {
        switch self {
        case .xtream, .jellyfin, .emby: return true
        case .plex: return true
        default: return false
        }
    }
    var urlLabel: String {
        switch self {
        case .m3u: return "M3U 地址"
        case .xtream, .jellyfin, .emby, .plex: return "服务器地址"
        case .stalker: return "门户地址"
        case .stremio: return "插件地址"
        }
    }
}

struct Source: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var kind: SourceKind
    var url: String = ""
    var username: String = ""
    var password: String = ""
}

// MARK: - Catalogue

struct Channel: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var url: String
    var logo: String?
    var group: String
    var number: Int = 0
    var tvgID: String?
    var sourceName: String = ""
    /// Days of catch-up the provider offers for this channel (Xtream `tv_archive`), 0 when unknown.
    var catchup: Int? = nil
    /// M3U `catchup-source` template, with {utc}/{utcend}/{lutc}/{duration} placeholders.
    var catchupSource: String? = nil
    /// M3U `catchup` mode: append, shift or default.
    var catchupMode: String? = nil
}

enum MediaKind: String, Codable, Hashable { case movie, series }

struct MediaItem: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var poster: String?
    var group: String
    var kind: MediaKind
    var streamURL: String = ""
    var seriesID: String = ""
    var container: String = "mp4"
    var rating: String = ""
    var year: String = ""
    var plot: String = ""
    var sourceName: String = ""
}

struct Episode: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var season: Int
    var number: Int
    var url: String
    var poster: String?
}

struct Program: Identifiable, Codable, Hashable {
    var channelID: String
    var title: String
    var desc: String
    var start: Date
    var end: Date
    var id: String { channelID + "@" + String(Int(start.timeIntervalSince1970)) }
    var now: Bool { let t = Date(); return t >= start && t < end }
    var progress: Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1, max(0, Date().timeIntervalSince(start) / total))
    }
}

/// A programme the user asked to be reminded about. tvOS cannot record, so a
/// reminder that opens the channel when the programme starts is what the platform allows.
struct Reminder: Identifiable, Codable, Equatable {
    var id = UUID()
    var channelID: String
    var channelName: String
    var title: String
    var start: Date
    var fired = false
}

struct PlayRecord: Codable, Hashable, Identifiable {
    /// Providers often hand out one stream URL for several titles, so the title is part of the key.
    var id: String { "\(url)|\(title)" }
    var title: String
    var subtitle: String
    var url: String
    var poster: String?
    var channelID: String = ""
    var updated: Date = Date()
    /// Where playback stopped, 0…1, so 继续观看 can show how much is left.
    var progress: Double = 0
    /// The same stopping point in seconds, so the player can carry on from there.
    var position: Double = 0
    /// How long the title ran when it stopped, in seconds.
    var length: Double = 0
}

/// What a refresh produced.
struct Catalog: Codable {
    var channels: [Channel] = []
    var movies: [MediaItem] = []
    var series: [MediaItem] = []
    var programs: [String: [Program]] = [:]
    var updated: Date = .distantPast

    var isEmpty: Bool { channels.isEmpty && movies.isEmpty && series.isEmpty }

    func groups(_ items: [MediaItem]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for i in items where !i.group.isEmpty && !seen.contains(i.group) {
            seen.insert(i.group); out.append(i.group)
        }
        return out.sorted()
    }

    func channelGroups() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for c in channels where !c.group.isEmpty && !seen.contains(c.group) {
            seen.insert(c.group); out.append(c.group)
        }
        return out.sorted()
    }
}

// MARK: - Small helpers

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

func dayLabel(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "M月d日 EEEE"
    return f.string(from: date)
}

func hm(_ date: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}
