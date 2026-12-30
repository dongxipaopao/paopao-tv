import Foundation
import Compression

// MARK: - URL helpers

enum LoadError: LocalizedError {
    case badURL, http(Int), empty
    var errorDescription: String? {
        switch self {
        case .badURL: return "地址无效"
        case .http(let code): return "服务器返回 \(code)"
        case .empty: return "播放列表是空的"
        }
    }
}

enum Net {
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmed
        guard !s.isEmpty else { return s }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "http://" + s
        }
        return s
    }

    static func get(_ urlString: String, timeout: TimeInterval = 25) async throws -> Data {
        guard let url = URL(string: normalize(urlString)) else { throw LoadError.badURL }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("VLC/3.0.20 LibVLC/3.0.20", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw LoadError.http(http.statusCode)
        }
        return data
    }

    static func str(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return ""
    }

    // MARK: - EPG published by the playlist itself

    /// Playlists often carry `x-tvg-url="…"` (or `url-tvg`) in the #EXTM3U header.
    static func tvgURL(from text: String) -> String? {
        guard let line = text.split(separator: "\n").first(where: { $0.contains("x-tvg-url") || $0.contains("url-tvg") }) else { return nil }
        for key in ["x-tvg-url=\"", "url-tvg=\""] {
            guard let r = line.range(of: key) else { continue }
            let rest = line[r.upperBound...]
            guard let end = rest.firstIndex(of: "\"") else { continue }
            let first = rest[..<end].split(separator: ",").first.map(String.init) ?? ""
            let trimmed = first.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    static func guide(_ urlString: String) async -> [Program] {
        guard let data = try? await get(urlString, timeout: 60) else { return [] }
        return XMLTV.parse(XMLTV.gunzip(data))
    }

    /// XMLTV channel ids carry a quality suffix in iptv-org lists ("bbc1.uk@SD"); the guide does not.
    static func epgKey(_ id: String) -> String {
        var s = id.trimmingCharacters(in: .whitespaces).lowercased()
        if let at = s.firstIndex(of: "@") { s = String(s[..<at]) }
        return s
    }
}

// MARK: - M3U

/// Builds a catch-up URL from the attributes a playlist declares.
enum Catchup {
    static func url(template: String?, liveURL: String, mode: String?, start: Int, end: Int, now: Int) -> String? {
        if let template, !template.isEmpty {
            return template
                .replacingOccurrences(of: "{utc}", with: "\(start)")
                .replacingOccurrences(of: "{utcend}", with: "\(end)")
                .replacingOccurrences(of: "{lutc}", with: "\(now)")
                .replacingOccurrences(of: "{start}", with: "\(start)")
                .replacingOccurrences(of: "{end}", with: "\(end)")
                .replacingOccurrences(of: "{duration}", with: "\(max(1, (end - start) / 60))")
                .replacingOccurrences(of: "{timestamp}", with: "\(start)")
        }
        // catchup="append": the provider takes ?utc=&lutc= on the live URL itself.
        if (mode ?? "").lowercased() == "append" {
            let separator = liveURL.contains("?") ? "&" : "?"
            return liveURL + separator + "utc=\(start)&lutc=\(now)"
        }
        return nil
    }
}

enum M3U {
    /// Parses an #EXTM3U playlist. Entries that declare a movie/series type become VOD items.
    static func parse(_ text: String, sourceName: String) -> (channels: [Channel], movies: [MediaItem], series: [MediaItem]) {
        var channels: [Channel] = []
        var movies: [MediaItem] = []
        var series: [MediaItem] = []
        var pending: [String: String] = [:]
        var pendingName = ""
        var pendingGroup = ""
        var index = 0

        let lines = text.split(whereSeparator: { $0.isNewline })
        for rawLine in lines {
            let line = String(rawLine).trimmed
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTINF:") {
                let body = String(line.dropFirst(8))
                if let comma = body.range(of: ",", options: .backwards) {
                    let attrs = String(body[body.startIndex..<comma.lowerBound])
                    let name = String(body[comma.upperBound...]).trimmed
                    pending = attributes(attrs)
                    pendingName = name.isEmpty ? (pending["tvg-name"] ?? "") : name
                    pendingGroup = pending["group-title"] ?? ""
                } else {
                    pending = attributes(body)
                    pendingName = pending["tvg-name"] ?? ""
                    pendingGroup = pending["group-title"] ?? ""
                }
            } else if line.hasPrefix("#EXTGRP:") {
                pendingGroup = String(line.dropFirst(8)).trimmed
            } else if line.hasPrefix("#") {
                continue
            } else {
                index += 1
                let url = line
                let name = pendingName.isEmpty ? "频道 \(index)" : pendingName
                let logo = pending["tvg-logo"]
                let type = (pending["type"] ?? pending["tvg-type"] ?? "").lowercased()
                let isSeries = type.contains("series") || type.contains("show")
                let isMovie = type.contains("movie") || type.contains("vod") || type.contains("film")
                if isSeries || isMovie {
                    let item = MediaItem(id: "m3u-\(sourceName)-\(index)",
                                         name: name,
                                         poster: logo,
                                         group: pendingGroup.isEmpty ? "全部" : pendingGroup,
                                         kind: isSeries ? .series : .movie,
                                         streamURL: url,
                                         rating: pending["rating"] ?? "",
                                         sourceName: sourceName)
                    if isSeries { series.append(item) } else { movies.append(item) }
                } else {
                    channels.append(Channel(id: pending["tvg-id"].flatMap { $0.isEmpty ? nil : $0 } ?? "m3u-\(sourceName)-\(index)",
                                            name: name,
                                            url: url,
                                            logo: logo,
                                            group: pendingGroup.isEmpty ? "未分组" : pendingGroup,
                                            number: index,
                                            tvgID: pending["tvg-id"],
                                            sourceName: sourceName,
                                            catchup: Int(pending["catchup-days"] ?? ""),
                                            catchupSource: pending["catchup-source"].flatMap { $0.isEmpty ? nil : $0 },
                                            catchupMode: pending["catchup"]))
                }
                pending = [:]
                pendingName = ""
                pendingGroup = ""
            }
        }
        return (channels, movies, series)
    }

    private static func attributes(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        let pattern = "([A-Za-z0-9_-]+)=\"([^\"]*)\""
        if let re = try? NSRegularExpression(pattern: pattern) {
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 3 {
                let key = ns.substring(with: m.range(at: 1)).lowercased()
                out[key] = ns.substring(with: m.range(at: 2))
            }
        }
        return out
    }
}

// MARK: - Xtream Codes

enum Xtream {
    static func base(_ source: Source) -> String {
        var b = Net.normalize(source.url)
        while b.hasSuffix("/") { b.removeLast() }
        if b.lowercased().hasSuffix("/player_api.php") { b = String(b.dropLast("/player_api.php".count)) }
        return b
    }

    static func api(_ source: Source, _ query: String) -> String {
        let u = source.username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? source.username
        let p = source.password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? source.password
        return "\(base(source))/player_api.php?username=\(u)&password=\(p)\(query)"
    }

    static func json(_ source: Source, _ query: String) async throws -> Any {
        let data = try await Net.get(api(source, query))
        return (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    static func load(_ source: Source,
                     onChannels: @escaping ([Channel]) -> Void,
                     onMovies: @escaping ([MediaItem]) -> Void,
                     onSeries: @escaping ([MediaItem]) -> Void) async {
        let b = base(source)
        let user = source.username
        let pass = source.password

        if let cats = try? await json(source, "&action=get_live_categories") as? [[String: Any]] {
            var names: [String: String] = [:]
            for c in cats { names[Net.str(c["category_id"])] = Net.str(c["category_name"]) }
            if let streams = try? await json(source, "&action=get_live_streams") as? [[String: Any]] {
                var list: [Channel] = []
                for (i, s) in streams.enumerated() {
                    let sid = Net.str(s["stream_id"])
                    if sid.isEmpty { continue }
                    let group = names[Net.str(s["category_id"])] ?? "未分组"
                    list.append(Channel(id: "xt-\(sid)",
                                        name: Net.str(s["name"]),
                                        url: "\(b)/live/\(user)/\(pass)/\(sid).m3u8",
                                        logo: Net.str(s["stream_icon"]),
                                        group: group.isEmpty ? "未分组" : group,
                                        number: Int(Net.str(s["num"])) ?? i,
                                        tvgID: Net.str(s["epg_channel_id"]),
                                        sourceName: source.name,
                                        catchup: Int(Net.str(s["tv_archive"])) == 1 ? max(1, Int(Net.str(s["tv_archive_duration"])) ?? 1) : nil))
                }
                onChannels(list)
            }
        }

        if let cats = try? await json(source, "&action=get_vod_categories") as? [[String: Any]] {
            var names: [String: String] = [:]
            for c in cats { names[Net.str(c["category_id"])] = Net.str(c["category_name"]) }
            if let streams = try? await json(source, "&action=get_vod_streams") as? [[String: Any]] {
                var list: [MediaItem] = []
                for s in streams {
                    let sid = Net.str(s["stream_id"])
                    if sid.isEmpty { continue }
                    let ext = Net.str(s["container_extension"]).isEmpty ? "mp4" : Net.str(s["container_extension"])
                    list.append(MediaItem(id: "xtm-\(sid)",
                                          name: Net.str(s["name"]),
                                          poster: Net.str(s["stream_icon"]),
                                          group: names[Net.str(s["category_id"])] ?? "全部",
                                          kind: .movie,
                                          streamURL: "\(b)/movie/\(user)/\(pass)/\(sid).\(ext)",
                                          container: ext,
                                          rating: Net.str(s["rating"]),
                                          sourceName: source.name))
                }
                onMovies(list)
            }
        }

        if let cats = try? await json(source, "&action=get_series_categories") as? [[String: Any]] {
            var names: [String: String] = [:]
            for c in cats { names[Net.str(c["category_id"])] = Net.str(c["category_name"]) }
            if let streams = try? await json(source, "&action=get_series") as? [[String: Any]] {
                var list: [MediaItem] = []
                for s in streams {
                    let sid = Net.str(s["series_id"])
                    if sid.isEmpty { continue }
                    list.append(MediaItem(id: "xts-\(sid)",
                                          name: Net.str(s["name"]),
                                          poster: Net.str(s["cover"]),
                                          group: names[Net.str(s["category_id"])] ?? "全部",
                                          kind: .series,
                                          seriesID: sid,
                                          rating: Net.str(s["rating"]),
                                          plot: Net.str(s["plot"]),
                                          sourceName: source.name))
                }
                onSeries(list)
            }
        }
    }

    /// Episodes of a series, ordered by season then number.
    static func episodes(_ source: Source, seriesID: String) async -> [Episode] {
        guard let obj = try? await json(source, "&action=get_series_info&series_id=\(seriesID)"),
              let dict = obj as? [String: Any],
              let eps = dict["episodes"] as? [String: Any] else { return [] }
        let b = base(source)
        let user = source.username
        let pass = source.password
        var out: [Episode] = []
        for (seasonKey, value) in eps {
            guard let arr = value as? [[String: Any]] else { continue }
            for e in arr {
                let eid = Net.str(e["id"])
                if eid.isEmpty { continue }
                let ext = Net.str(e["container_extension"]).isEmpty ? "mp4" : Net.str(e["container_extension"])
                let num = Int(Net.str(e["episode_num"])) ?? 0
                let title = Net.str(e["title"]).isEmpty ? "第 \(num) 集" : Net.str(e["title"])
                out.append(Episode(id: eid,
                                   title: title,
                                   season: Int(Net.str(e["season"])) ?? Int(seasonKey) ?? 1,
                                   number: num,
                                   url: "\(b)/series/\(user)/\(pass)/\(eid).\(ext)",
                                   poster: nil))
            }
        }
        return out.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
    }


    /// XMLTV guide, when the provider publishes one.
    static func guide(_ source: Source) async -> [Program] {
        let b = base(source)
        let u = source.username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? source.username
        let p = source.password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? source.password
        guard let data = try? await Net.get("\(b)/xmltv.php?username=\(u)&password=\(p)", timeout: 40) else { return [] }
        return XMLTV.parse(data)
    }
}

// MARK: - XMLTV

enum XMLTV {
    /// EPG feeds are usually served gzipped; URLSession only unwraps gzip when the server sets
    /// Content-Encoding, so a .gz file arrives raw.
    static func gunzip(_ data: Data) -> Data {
        guard data.count > 18, data[0] == 0x1f, data[1] == 0x8b else { return data }
        var offset = 10
        let flags = data[3]
        if flags & 0x04 != 0 {
            guard data.count > offset + 2 else { return Data() }
            let xlen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if flags & 0x08 != 0 { while offset < data.count && data[offset] != 0 { offset += 1 }; offset += 1 }
        if flags & 0x10 != 0 { while offset < data.count && data[offset] != 0 { offset += 1 }; offset += 1 }
        if flags & 0x02 != 0 { offset += 2 }
        guard offset < data.count - 8 else { return Data() }
        let payload = data.subdata(in: offset..<(data.count - 8))
        var out = Data(count: 96 * 1024 * 1024)
        let written = out.withUnsafeMutableBytes { dst -> Int in
            payload.withUnsafeBytes { src -> Int in
                guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                      let s2 = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(d, dst.count, s2, payload.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return Data() }
        out.removeSubrange(written..<out.count)
        return out
    }

    static func parse(_ data: Data) -> [Program] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.programmes
    }

    final class Delegate: NSObject, XMLParserDelegate {
        var programmes: [Program] = []
        private var channel = ""
        private var start = ""
        private var stop = ""
        private var title = ""
        private var desc = ""
        private var element = ""

        private lazy var formatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMddHHmmss Z"
            return f
        }()

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            element = name
            if name == "programme" {
                channel = attributes["channel"] ?? ""
                start = attributes["start"] ?? ""
                stop = attributes["stop"] ?? ""
                title = ""
                desc = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if element == "title" { title += string }
            if element == "desc" { desc += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "programme" {
                if let s = date(start), let e = date(stop), e > s {
                    programmes.append(Program(channelID: channel,
                                              title: title.trimmed.isEmpty ? "节目" : title.trimmed,
                                              desc: desc.trimmed,
                                              start: s, end: e))
                }
                title = ""
                desc = ""
            }
            element = ""
        }

        private func date(_ s: String) -> Date? {
            guard !s.isEmpty else { return nil }
            var v = s
            if !v.contains(" ") { v += " +0000" }
            return formatter.date(from: v)
        }
    }
}
