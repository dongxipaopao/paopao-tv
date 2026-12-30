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

    static func loadStalker(_ source: Source,
                            onChannels: @escaping ([Channel]) -> Void,
                            onMovies: @escaping ([MediaItem]) -> Void) async {
        let b = base(source.url)
        let mac = source.username.trimmed.isEmpty ? "00:1A:79:00:00:00" : source.username.trimmed
        let cookie = "mac=\(mac); stb_lang=en; timezone=Europe/London"
        let headers = ["Cookie": cookie, "Referer": "\(b)/c/", "User-Agent": "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3"]

        func call(_ params: String) async -> [String: Any] {
            let url = "\(b)/server/load.php?\(params)"
            guard let d = try? await request(url, headers: headers),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
            return obj
        }

        // Handshake, then the token is kept in the cookie jar of the portal response.
        let handshake = await call("type=stb&action=handshake&token=&JsHttpRequest=1-xml")
        var token = ""
        if let js = handshake["js"] as? [String: Any] { token = Net.str(js["token"]) }
        if token.isEmpty { token = Net.str(handshake["token"]) }

        let authed = ["Cookie": cookie, "Authorization": "Bearer \(token)", "Referer": "\(b)/c/",
                      "User-Agent": headers["User-Agent"] ?? ""]

        func callAuthed(_ params: String) async -> [String: Any] {
            let url = "\(b)/server/load.php?\(params)&JsHttpRequest=1-xml"
            guard let d = try? await request(url, headers: authed),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
            return obj
        }

        _ = await callAuthed("type=stb&action=get_profile&hd=1")
        let genres = await callAuthed("type=itv&action=get_genres")
        var genreNames: [String: String] = [:]
        if let js = genres["js"] as? [[String: Any]] {
            for g in js { genreNames[Net.str(g["id"])] = Net.str(g["title"]) }
        }
        let channelsResponse = await callAuthed("type=itv&action=get_all_channels")
        if let js = channelsResponse["js"] as? [String: Any], let data = js["data"] as? [[String: Any]] {
            onChannels(data.map { c in
                let cmd = Net.str(c["cmd"])
                let streamURL = cmd.replacingOccurrences(of: "ffmpeg ", with: "")
                    .replacingOccurrences(of: "ffrt ", with: "")
                    .replacingOccurrences(of: "auto ", with: "")
                    .trimmed
                return Channel(id: "st-\(Net.str(c["id"]))",
                               name: Net.str(c["name"]),
                               url: streamURL,
                               logo: Net.str(c["logo"]).isEmpty ? nil : Net.str(c["logo"]),
                               group: genreNames[Net.str(c["tv_genre_id"])] ?? "直播",
                               number: Int(Net.str(c["number"])) ?? 0,
                               sourceName: source.name)
            })
        }

        let vod = await callAuthed("type=vod&action=get_ordered_list&p=1")
        if let js = vod["js"] as? [String: Any], let data = js["data"] as? [[String: Any]] {
            onMovies(data.compactMap { v in
                let id = Net.str(v["id"])
                let cmd = Net.str(v["cmd"])
                let streamURL = cmd.replacingOccurrences(of: "ffmpeg ", with: "")
                    .replacingOccurrences(of: "auto ", with: "").trimmed
                guard !streamURL.isEmpty else { return nil }
                return MediaItem(id: "stv-\(id)",
                                 name: Net.str(v["name"]),
                                 poster: Net.str(v["screenshot"]).isEmpty ? nil : Net.str(v["screenshot"]),
                                 group: "点播",
                                 kind: .movie,
                                 streamURL: streamURL,
                                 rating: Net.str(v["rating_imdb"]),
                                 plot: Net.str(v["description"]),
                                 sourceName: source.name)
            })
        }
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
