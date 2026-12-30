import Foundation

/// Servers other than M3U/Xtream: Jellyfin, Emby, Plex, Stalker (MAG) portals and Stremio addons.
/// Everything here is plain HTTP(S) JSON, so it works the same on an Apple TV.
enum Servers {

    // MARK: - HTTP with headers

    static func request(_ urlString: String,
                        method: String = "GET",
                        headers: [String: String] = [:],
                        body: Data? = nil,
                        timeout: TimeInterval = 25) async throws -> Data {
        guard let url = URL(string: Net.normalize(urlString)) else { throw LoadError.badURL }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("PaopaoTV/1.0", forHTTPHeaderField: "User-Agent")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw LoadError.http(http.statusCode)
        }
        return data
    }

    static func json(_ urlString: String, headers: [String: String] = [:]) async throws -> [String: Any] {
        let data = try await request(urlString, headers: headers)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static func apiKeyInURL(_ raw: String) -> String? {
        guard let comps = URLComponents(string: Net.normalize(raw)),
              let items = comps.queryItems else { return nil }
        for item in items where ["api_key", "apikey", "apiKey", "X-Emby-Token"].contains(item.name) {
            if let v = item.value, !v.isEmpty { return v }
        }
        return nil
    }

    static func base(_ raw: String) -> String {
        var b = Net.normalize(raw)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    /// MediaBrowser auth header. Jellyfin 10.9+ answers 400 to `X-Emby-Authorization` and 401 to
    /// `X-Emby-Token`, so signing in and every library call carry this header instead.
    static func mediaHeader(token: String? = nil) -> String {
        var h = "MediaBrowser Client=\"PaopaoTV\", Device=\"Apple TV\", DeviceId=\"paopao-tv\", Version=\"1.0.0\""
        if let token, !token.isEmpty { h += ", Token=\"\(token)\"" }
        return h
    }

    static func mediaHeaders(_ token: String) -> [String: String] {
        ["Authorization": mediaHeader(token: token),
         "X-Emby-Token": token,
         "X-MediaBrowser-Token": token]
    }

    // MARK: - Jellyfin / Emby

    /// Signs in and returns the access token (or the API key when the password field holds one).
    /// Jellyfin's public demo user has an empty password, so a username alone is enough to try.
    static func mediaServerToken(_ source: Source) async -> String? {
        // A key pasted into the address (?api_key=… / ?apiKey=…) is used directly.
        if let key = apiKeyInURL(source.url) { return key }
        if source.kind == .jellyfin || source.kind == .emby {
            let b = base(source.url)
            // A key pasted into the password field is used as-is; otherwise sign in as a user.
            if source.username.isEmpty { return source.password.isEmpty ? nil : source.password }
            let body: [String: Any] = ["Username": source.username, "Pw": source.password]
            guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
            if let d = try? await request("\(b)/Users/AuthenticateByName", method: "POST",
                                          headers: ["Content-Type": "application/json",
                                                    "Authorization": mediaHeader()],
                                          body: data),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let token = obj["AccessToken"] as? String {
                return token
            }
            return source.password.isEmpty ? nil : source.password
        }
        return source.password.isEmpty ? nil : source.password
    }

    static func loadJellyfin(_ source: Source, token: String,
                             onChannels: @escaping ([Channel]) -> Void,
                             onMovies: @escaping ([MediaItem]) -> Void,
                             onSeries: @escaping ([MediaItem]) -> Void) async {
        let b = base(source.url)
        let headers = mediaHeaders(token)

        // Live TV tuners, when the server has any.
        if let d = try? await request("\(b)/LiveTv/Channels", headers: headers),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let items = obj["Items"] as? [[String: Any]], !items.isEmpty {
            onChannels(items.map { item in
                let id = Net.str(item["Id"])
                return Channel(id: "jf-\(id)",
                               name: Net.str(item["Name"]),
                               url: "\(b)/LiveTv/LiveStreamFiles/\(Net.str(item["Id"]))/stream.ts?api_key=\(token)",
                               logo: logoURL(b, Net.str(item["Id"]), token),
                               group: "直播",
                               tvgID: Net.str(item["Id"]),
                               sourceName: source.name)
            })
        }

        let fields = "Fields=Overview,CommunityRating,ProductionYear,Genres"
        if let d = try? await request("\(b)/Items?IncludeItemTypes=Movie&Recursive=true&SortBy=SortName&Limit=2000&\(fields)", headers: headers),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let items = obj["Items"] as? [[String: Any]] {
            onMovies(items.map { item in
                let id = Net.str(item["Id"])
                return MediaItem(id: "jf-\(id)",
                                 name: Net.str(item["Name"]),
                                 poster: logoURL(b, id, token),
                                 group: genre(item),
                                 kind: .movie,
                                 streamURL: "\(b)/Videos/\(id)/stream?static=true&api_key=\(token)",
                                 rating: rating(item),
                                 year: Net.str(item["ProductionYear"]),
                                 plot: Net.str(item["Overview"]),
                                 sourceName: source.name)
            })
        }

        if let d = try? await request("\(b)/Items?IncludeItemTypes=Series&Recursive=true&SortBy=SortName&Limit=2000&\(fields)", headers: headers),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let items = obj["Items"] as? [[String: Any]] {
            onSeries(items.map { item in
                let id = Net.str(item["Id"])
                return MediaItem(id: "jf-\(id)",
                                 name: Net.str(item["Name"]),
                                 poster: logoURL(b, id, token),
                                 group: genre(item),
                                 kind: .series,
                                 seriesID: id,
                                 rating: rating(item),
                                 year: Net.str(item["ProductionYear"]),
                                 plot: Net.str(item["Overview"]),
                                 sourceName: source.name)
            })
        }
    }

    static func jellyfinEpisodes(_ source: Source, token: String, seriesID: String) async -> [Episode] {
        let b = base(source.url)
        let headers = mediaHeaders(token)
        guard let d = try? await request("\(b)/Shows/\(seriesID)/Episodes?Fields=Overview", headers: headers),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let items = obj["Items"] as? [[String: Any]] else { return [] }
        return items.enumerated().map { index, item in
            let id = Net.str(item["Id"])
            return Episode(id: id,
                           title: Net.str(item["Name"]),
                           season: Int(Net.str(item["ParentIndex"])) ?? 1,
                           number: Int(Net.str(item["IndexNumber"])) ?? index + 1,
                           url: "\(b)/Videos/\(id)/stream?static=true&api_key=\(token)",
                           poster: logoURL(b, id, token))
        }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
    }

    private static func logoURL(_ base: String, _ id: String, _ token: String) -> String? {
        "\(base)/Items/\(id)/Images/Primary?maxHeight=690&quality=90&api_key=\(token)"
    }

    private static func genre(_ item: [String: Any]) -> String {
        (item["Genres"] as? [String])?.first ?? "全部"
    }

    private static func rating(_ item: [String: Any]) -> String {
        if let r = item["CommunityRating"] as? Double { return String(format: "%.1f", r) }
        if let r = item["CommunityRating"] as? NSNumber { return String(format: "%.1f", r.doubleValue) }
        return ""
    }

    // MARK: - Plex

    static func loadPlex(_ source: Source, token: String,
                         onChannels: @escaping ([Channel]) -> Void,
                         onMovies: @escaping ([MediaItem]) -> Void,
                         onSeries: @escaping ([MediaItem]) -> Void) async {
        let b = base(source.url)
        let headers = ["X-Plex-Token": token, "Accept": "application/json"]
        guard let d = try? await request("\(b)/library/sections", headers: headers),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let container = obj["MediaContainer"] as? [String: Any],
              let sections = container["Directory"] as? [[String: Any]] else { return }

        for section in sections {
            let key = Net.str(section["key"])
            let type = Net.str(section["type"])
            guard !key.isEmpty else { continue }
            guard let itemsData = try? await request("\(b)/library/sections/\(key)/all", headers: headers),
                  let itemsObj = try? JSONSerialization.jsonObject(with: itemsData) as? [String: Any],
                  let itemsContainer = itemsObj["MediaContainer"] as? [String: Any],
                  let items = itemsContainer["Metadata"] as? [[String: Any]] else { continue }

            if type == "movie" {
                onMovies(items.compactMap { item in
                    guard let url = plexFileURL(b, item, token) else { return nil }
                    let id = Net.str(item["ratingKey"])
                    return MediaItem(id: "px-\(id)",
                                     name: Net.str(item["title"]),
                                     poster: plexArt(b, item, token),
                                     group: Net.str(section["title"]),
                                     kind: .movie,
                                     streamURL: url,
                                     rating: Net.str(item["rating"]),
                                     year: Net.str(item["year"]),
                                     plot: Net.str(item["summary"]),
                                     sourceName: source.name)
                })
            } else if type == "show" {
                onSeries(items.map { item in
                    let id = Net.str(item["ratingKey"])
                    return MediaItem(id: "px-\(id)",
                                     name: Net.str(item["title"]),
                                     poster: plexArt(b, item, token),
                                     group: Net.str(section["title"]),
                                     kind: .series,
                                     seriesID: id,
                                     rating: Net.str(item["rating"]),
                                     year: Net.str(item["year"]),
                                     plot: Net.str(item["summary"]),
                                     sourceName: source.name)
                })
            }
        }
    }

    static func plexEpisodes(_ source: Source, token: String, seriesID: String) async -> [Episode] {
        let b = base(source.url)
        let headers = ["X-Plex-Token": token, "Accept": "application/json"]
        guard let d = try? await request("\(b)/library/metadata/\(seriesID)/allLeaves", headers: headers),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let container = obj["MediaContainer"] as? [String: Any],
              let items = container["Metadata"] as? [[String: Any]] else { return [] }
        return items.enumerated().compactMap { index, item in
            guard let url = plexFileURL(b, item, token) else { return nil }
            return Episode(id: Net.str(item["ratingKey"]),
                           title: Net.str(item["title"]),
                           season: Int(Net.str(item["parentIndex"])) ?? 1,
                           number: Int(Net.str(item["index"])) ?? index + 1,
                           url: url,
                           poster: plexArt(b, item, token))
        }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
    }

    private static func plexFileURL(_ base: String, _ item: [String: Any], _ token: String) -> String? {
        if let media = (item["Media"] as? [[String: Any]])?.first,
           let part = (media["Part"] as? [[String: Any]])?.first,
           let key = part["key"] as? String {
            return "\(base)\(key)?X-Plex-Token=\(token)"
        }
        return nil
    }

    private static func plexArt(_ base: String, _ item: [String: Any], _ token: String) -> String? {
        if let thumb = item["thumb"] as? String {
            return "\(base)\(thumb)?X-Plex-Token=\(token)"
        }
        return nil
    }

    // MARK: - Stalker (MAG) portal

    /// The portal protocol lives in Stalker.swift; this keeps one entry point for the store.
    /// Returns a note for the UI when the portal refused us or returned nothing to show.
    static func loadStalker(_ source: Source,
                            onChannels: @escaping ([Channel]) -> Void,
                            onMovies: @escaping ([MediaItem]) -> Void) async -> String {
        await Stalker.load(source, onChannels: onChannels, onMovies: onMovies)
    }

    // MARK: - Stremio addons

    static func loadStremio(_ source: Source,
                            onMovies: @escaping ([MediaItem]) -> Void,
                            onSeries: @escaping ([MediaItem]) -> Void) async {
        var addon = base(source.url)
        if addon.lowercased().hasSuffix("/manifest.json") {
            addon = String(addon.dropLast("/manifest.json".count))
        }
        guard let manifest = try? await json("\(addon)/manifest.json"),
              let catalogs = manifest["catalogs"] as? [[String: Any]] else { return }

        var movies: [MediaItem] = []
        var series: [MediaItem] = []
        for catalog in catalogs.prefix(12) {
            let type = Net.str(catalog["type"])
            guard type == "movie" || type == "series" else { continue }
            let id = Net.str(catalog["id"])
            let extra = (catalog["extra"] as? [[String: Any]])?.first { Net.str($0["name"]) == "search" }
            _ = extra
            guard let d = try? await request("\(addon)/catalog/\(type)/\(id).json"),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let metas = obj["metas"] as? [[String: Any]] else { continue }
            for meta in metas {
                let metaID = Net.str(meta["id"])
                guard !metaID.isEmpty else { continue }
                let item = MediaItem(id: "sr-\(type)-\(metaID)",
                                     name: Net.str(meta["name"]),
                                     poster: Net.str(meta["poster"]).isEmpty ? nil : Net.str(meta["poster"]),
                                     group: Net.str(catalog["name"]).isEmpty ? "Stremio" : Net.str(catalog["name"]),
                                     kind: type == "series" ? .series : .movie,
                                     seriesID: metaID,
                                     rating: Net.str(meta["imdbRating"]),
                                     plot: Net.str(meta["description"]),
                                     sourceName: source.name)
                if type == "series" { series.append(item) } else { movies.append(item) }
            }
        }
        if !movies.isEmpty { onMovies(movies) }
        if !series.isEmpty { onSeries(series) }
    }

    /// A Stremio item's playable stream, resolved on demand.
    static func stremioStream(_ source: Source, type: String, id: String) async -> String? {
        var addon = base(source.url)
        if addon.lowercased().hasSuffix("/manifest.json") {
            addon = String(addon.dropLast("/manifest.json".count))
        }
        guard let d = try? await request("\(addon)/stream/\(type)/\(id).json"),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let streams = obj["streams"] as? [[String: Any]] else { return nil }
        for s in streams {
            if let url = s["url"] as? String, !url.isEmpty { return url }
            if let info = s["infoHash"] as? String { _ = info; continue }
        }
        return nil
    }
}

/// Stalker (MAG / Ministra) portal client.
///
/// A portal answers `server/load.php?type=…&action=…` with JSON wrapped in `{"js": …}`.
/// The flow that real portals require, and that this file implements:
///   1. `type=stb&action=handshake` → `{"js":{"token":"…"}}`, every later call carries it
///      as `Authorization: Bearer` plus the `mac`/`token` cookies and a MAG user agent.
///   2. `action=get_profile` (some portals 404 here but still serve lists, so it is not fatal).
///   3. `type=itv&action=get_genres` for group names, then `get_all_channels`; portals that
///      answer that with an empty list only serve `get_ordered_list`, paged.
///   4. `type=vod&action=get_categories` / `get_ordered_list` (paged) for films.
///   5. A channel or film `cmd` is `ffmpeg http://…`; when it points at `localhost` it is a
///      placeholder and only `action=create_link&cmd=…` returns the playable URL.
enum Stalker {

    struct Portal {
        let load: String
        let referer: String
    }

    struct Session {
        let portal: Portal
        let token: String
        let mac: String
        let profileName: String

        var headers: [String: String] {
            ["Cookie": "mac=\(mac); stb_lang=en; timezone=Europe/London; token=\(token)",
             "Authorization": "Bearer \(token)",
             "Referer": portal.referer,
             "User-Agent": Stalker.userAgent,
             "X-User-Agent": "Model: MAG250; Link: WiFi"]
        }
    }

    static let userAgent = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) "
        + "MAG200 stbapp ver: 2 rev: 250 Safari/533.3"

    // MARK: - Addresses

    /// People paste the portal in every shape: `host:port`, `host:port/c/`, `…/stalker_portal`,
    /// or the whole `…/c/server/load.php`. Every plausible `load.php` is tried in order.
    static func portalCandidates(_ raw: String) -> [Portal] {
        var s = Net.normalize(raw)
        guard !s.isEmpty else { return [] }
        if let r = s.range(of: "/server/load.php") {
            let load = String(s[..<r.upperBound])
            var root = String(s[..<r.lowerBound])
            if root.hasSuffix("/c") { root.removeLast(2) }
            return [Portal(load: load, referer: root + "/c/")]
        }
        while s.hasSuffix("/") { s.removeLast() }
        var out: [Portal] = []
        if s.hasSuffix("/c") {
            out.append(Portal(load: s + "/server/load.php", referer: s + "/"))
        } else {
            out.append(Portal(load: s + "/c/server/load.php", referer: s + "/c/"))
            out.append(Portal(load: s + "/stalker_portal/c/server/load.php", referer: s + "/stalker_portal/c/"))
            out.append(Portal(load: s + "/server/load.php", referer: s + "/c/"))
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.load).inserted }
    }

    /// MAG MACs are upper-case with colons; people paste them without.
    static func macAddress(_ raw: String) -> String {
        let hex = raw.uppercased().filter { $0.isHexDigit }
        if hex.count == 12 {
            var parts: [String] = []
            var i = hex.startIndex
            while i < hex.endIndex {
                let j = hex.index(i, offsetBy: 2)
                parts.append(String(hex[i..<j]))
                i = j
            }
            return parts.joined(separator: ":")
        }
        let trimmed = raw.trimmed
        return trimmed.isEmpty ? "00:1A:79:00:00:00" : trimmed.uppercased()
    }

    // MARK: - Calls

    private static func call(_ session: Session, _ params: String) async -> [String: Any] {
        var p = params
        if !p.contains("JsHttpRequest=") { p += "&JsHttpRequest=1-xml" }
        let url = session.portal.load + "?" + p
        guard let data = try? await Servers.request(url, headers: session.headers) else { return [:] }
        return decode(data)
    }

    /// Portals answer `{"js":…}`; a few prepend junk or HTML on failure.
    static func decode(_ data: Data) -> [String: Any] {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { return obj }
        guard let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"), start < end,
              let obj = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any]
        else { return [:] }
        return obj
    }

    /// `{"js":[…]}` and `{"js":{"data":[…]}}` both occur.
    static func rows(_ response: [String: Any]) -> [[String: Any]] {
        if let list = response["js"] as? [[String: Any]] { return list }
        if let obj = response["js"] as? [String: Any], let list = obj["data"] as? [[String: Any]] { return list }
        if let list = response["data"] as? [[String: Any]] { return list }
        return []
    }

    static func statusError(_ response: [String: Any]) -> String? {
        guard let js = response["js"] as? [String: Any] else { return nil }
        let status = Net.str(js["status"]).uppercased()
        if status == "ERROR" || status == "DENIED" {
            let msg = Net.str(js["msg"])
            return msg.isEmpty ? "门户返回错误" : msg
        }
        return nil
    }

    // MARK: - Sign-in

    /// Handshake on the first address that answers with a token. Returns the session and, when
    /// sign-in failed, the reason a person can act on.
    static func open(_ source: Source) async -> (Session?, String) {
        let mac = macAddress(source.username)
        var lastError = "门户地址无效"
        for portal in portalCandidates(source.url) {
            let handshake = await handshakeCall(portal, mac: mac)
            if let err = statusError(handshake) { lastError = "\(portal.load)：\(err)"; continue }
            var token = ""
            if let js = handshake["js"] as? [String: Any] { token = Net.str(js["token"]) }
            if token.isEmpty { token = Net.str(handshake["token"]) }
            if token.isEmpty {
                lastError = "\(portal.load)：握手没有返回 token"
                continue
            }
            var session = Session(portal: portal, token: token, mac: mac, profileName: "")
            let profile = await call(session, "type=stb&action=get_profile&hd=1")
            if let err = statusError(profile) { lastError = "\(portal.load)：\(err)"; continue }
            if let js = profile["js"] as? [String: Any] {
                session = Session(portal: portal, token: token, mac: mac, profileName: Net.str(js["name"]))
            }
            return (session, "")
        }
        return (nil, lastError)
    }

    private static func handshakeCall(_ portal: Portal, mac: String) async -> [String: Any] {
        let url = portal.load + "?type=stb&action=handshake&token=&prehash=false&JsHttpRequest=1-xml"
        let headers = ["Cookie": "mac=\(mac); stb_lang=en; timezone=Europe/London",
                       "Referer": portal.referer,
                       "User-Agent": userAgent,
                       "X-User-Agent": "Model: MAG250; Link: WiFi"]
        guard let data = try? await Servers.request(url, headers: headers) else { return [:] }
        return decode(data)
    }

    // MARK: - Catalogues

    static func genreNames(_ session: Session) async -> [String: String] {
        let response = await call(session, "type=itv&action=get_genres")
        var out: [String: String] = [:]
        for g in rows(response) { out[Net.str(g["id"])] = Net.str(g["title"]) }
        return out
    }

    static func vodCategories(_ session: Session) async -> [String: String] {
        let response = await call(session, "type=vod&action=get_categories")
        var out: [String: String] = [:]
        for c in rows(response) { out[Net.str(c["id"])] = Net.str(c["title"]) }
        return out
    }

    /// `get_all_channels` is the fast path; portals that refuse it only answer the paged
    /// `get_ordered_list`, which is read until `total_items` is covered.
    static func channelRows(_ session: Session) async -> (rows: [[String: Any]], paged: Bool) {
        let all = await call(session, "type=itv&action=get_all_channels")
        let direct = rows(all)
        if !direct.isEmpty { return (direct, false) }
        var out: [[String: Any]] = []
        var page = 1
        while page <= 20 {
            let response = await call(session, "type=itv&action=get_ordered_list&genre=*&force_ch_link_check=&fav=0&sortby=number&hd=0&p=\(page)")
            let part = rows(response)
            if part.isEmpty { break }
            out += part
            let js = response["js"] as? [String: Any] ?? [:]
            let total = Int(Net.str(js["total_items"])) ?? out.count
            if out.count >= total { break }
            page += 1
        }
        return (out, true)
    }

    static func vodRows(_ session: Session, maxPages: Int = 4) async -> [[String: Any]] {
        var out: [[String: Any]] = []
        var page = 1
        while page <= maxPages {
            let response = await call(session, "type=vod&action=get_ordered_list&category=*&sortby=added&p=\(page)")
            let part = rows(response)
            if part.isEmpty { break }
            out += part
            let js = response["js"] as? [String: Any] ?? [:]
            let total = Int(Net.str(js["total_items"])) ?? out.count
            if out.count >= total { break }
            page += 1
        }
        return out
    }

    // MARK: - cmd → URL

    /// A `cmd` is `ffmpeg http://…`, `ffrt http://…`, `auto http://…`, or a bare URL.
    static func urlFromCmd(_ cmd: String) -> String {
        let s = cmd.trimmed
        guard !s.isEmpty else { return "" }
        var candidate = s
        if let space = s.firstIndex(of: " ") {
            let head = String(s[..<space]).lowercased()
            if !head.contains("://") {
                candidate = String(s[s.index(after: space)...]).trimmed
            }
        }
        let lower = candidate.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return candidate }
        return ""
    }

    /// `ffmpeg http://localhost/ch/12_` is a placeholder: the real URL only comes from create_link.
    static func needsLink(_ url: String) -> Bool {
        guard !url.isEmpty else { return true }
        guard let host = URL(string: url)?.host?.lowercased() else { return true }
        return host == "localhost" || host == "127.0.0.1" || host == "0.0.0.0" || host == "::1"
    }

    static func link(_ session: Session, cmd: String, type: String) async -> String {
        let encoded = cmd.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let params = "type=\(type)&action=create_link&cmd=\(encoded)&series=&forced_storage=0"
            + "&disable_ad=0&download=0&force_ch_link_check=0"
        let response = await call(session, params)
        if let text = response["js"] as? String { return urlFromCmd(text) }
        if let js = response["js"] as? [String: Any] { return urlFromCmd(Net.str(js["cmd"])) }
        return ""
    }

    /// Resolves a stored `cmd` into a playable URL, signing in again if the token has expired.
    static func playURL(_ source: Source, cmd: String) async -> String {
        let direct = urlFromCmd(cmd)
        if !needsLink(direct) { return direct }
        guard !cmd.trimmed.isEmpty else { return "" }
        let (maybe, _) = await open(source)
        guard let session = maybe else { return "" }
        return await link(session, cmd: cmd, type: "vod")
    }

    // MARK: - Load into the app's catalogue

    /// Returns a note for the UI when something a person can fix went wrong, "" when fine.
    static func load(_ source: Source,
                     onChannels: @escaping ([Channel]) -> Void,
                     onMovies: @escaping ([MediaItem]) -> Void) async -> String {
        let (maybe, error) = await open(source)
        guard let session = maybe else { return error }

        let genres = await genreNames(session)
        let (channelList, _) = await channelRows(session)
        var channels: [Channel] = []
        var pending: [(index: Int, cmd: String)] = []
        for row in channelList {
            let name = Net.str(row["name"]).isEmpty ? Net.str(row["title"]) : Net.str(row["name"])
            guard !name.isEmpty else { continue }
            let cmd = Net.str(row["cmd"])
            var url = urlFromCmd(cmd)
            if needsLink(url) { url = "" }
            let logo = absolute(Net.str(row["logo"]), session.portal)
            let genreID = Net.str(row["tv_genre_id"])
            let channel = Channel(id: "st-\(Net.str(row["id"]))",
                                  name: name,
                                  url: url,
                                  logo: logo.isEmpty ? nil : logo,
                                  group: genres[genreID] ?? "直播",
                                  number: Int(Net.str(row["number"])) ?? 0,
                                  tvgID: Net.str(row["xmltv_id"]).isEmpty ? nil : Net.str(row["xmltv_id"]),
                                  sourceName: source.name)
            channels.append(channel)
            if url.isEmpty && !cmd.isEmpty { pending.append((channels.count - 1, cmd)) }
        }
        // Placeholder channels need one create_link each; a portal rarely has many, so cap it.
        for item in pending.prefix(40) {
            let resolved = await link(session, cmd: item.cmd, type: "itv")
            if !resolved.isEmpty { channels[item.index].url = resolved }
        }
        if !channels.isEmpty { onChannels(channels) }

        let categories = await vodCategories(session)
        let vod = await vodRows(session)
        var movies: [MediaItem] = []
        for row in vod {
            let name = Net.str(row["name"])
            guard !name.isEmpty else { continue }
            let cmd = Net.str(row["cmd"])
            // The cmd is kept as-is; the player resolves the placeholder through create_link.
            let playable = cmd.isEmpty ? "" : cmd
            guard !playable.isEmpty else { continue }
            let poster = absolute(Net.str(row["screenshot"]), session.portal)
            movies.append(MediaItem(id: "stv-\(Net.str(row["id"]))",
                                    name: name,
                                    poster: poster.isEmpty ? nil : poster,
                                    group: categories[Net.str(row["category_id"])] ?? "点播",
                                    kind: .movie,
                                    streamURL: playable,
                                    rating: Net.str(row["rating_imdb"]),
                                    year: Net.str(row["year"]),
                                    plot: Net.str(row["description"]),
                                    sourceName: source.name))
        }
        if !movies.isEmpty { onMovies(movies) }

        if channels.isEmpty && movies.isEmpty {
            return "门户连上了（\(session.profileName.isEmpty ? "已认证" : session.profileName)），但没有返回频道或点播"
        }
        return ""
    }

    private static func absolute(_ path: String, _ portal: Portal) -> String {
        let p = path.trimmed
        guard !p.isEmpty else { return "" }
        if p.lowercased().hasPrefix("http://") || p.lowercased().hasPrefix("https://") { return p }
        guard let base = URL(string: portal.load), let host = base.host else { return "" }
        let scheme = base.scheme ?? "http"
        let port = base.port.map { ":\($0)" } ?? ""
        return p.hasPrefix("/") ? "\(scheme)://\(host)\(port)\(p)" : "\(scheme)://\(host)\(port)/\(p)"
    }
}
