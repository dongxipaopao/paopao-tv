import Foundation
import AVFoundation

/// Source self-test. Launched with `-selftest YES`, the app exercises the real loaders against
/// public servers and writes the result to Documents/selftest.txt, which CI copies out of the
/// simulator container. Used to prove which source types actually work, not just compile.
enum SelfTest {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "selftest") }

    static var outURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("selftest.txt")
    }

    static func log(_ line: String) {
        let text = line + "\n"
        guard let data = text.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: outURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: outURL)
        }
    }

    static func run() async {
        try? FileManager.default.removeItem(at: outURL)
        log("Paopao TV selftest \(Date())")

        await m3u()
        await jellyfin()
        await stremio()
        await tracks()
        catchup()

        log("selftest done")
    }

    // MARK: M3U + XMLTV (iptv-org publishes both)

    private static func m3u() async {
        let url = "https://iptv-org.github.io/iptv/categories/news.m3u"
        guard let data = try? await Net.get(url, timeout: 60) else {
            log("M3U \(url): FAILED to download")
            return
        }
        let text = String(decoding: data, as: UTF8.self)
        let allLines = text.split(whereSeparator: { $0.isNewline }).map(String.init).filter { !$0.trimmed.isEmpty }
        let extinf = allLines.filter { $0.hasPrefix("#EXTINF:") }.count
        let urlLines = allLines.filter { !$0.hasPrefix("#") }.count
        log("M3U bytes: \(data.count), 0x0a=\(data.filter { $0 == 0x0a }.count), 0x0d=\(data.filter { $0 == 0x0d }.count)")
        log("M3U raw: \(allLines.count) lines, \(extinf) #EXTINF, \(urlLines) url lines, first: \(allLines.first.map { String($0.prefix(60)) } ?? "-")")
        let parsed = M3U.parse(text, sourceName: "iptv-org news")
        log("M3U \(url): \(data.count) bytes -> \(parsed.channels.count) channels, \(parsed.movies.count) movies, \(parsed.series.count) series")
        log("M3U sample: " + parsed.channels.prefix(3).map { "\($0.number). \($0.name) [\($0.group)]" }.joined(separator: " | "))

        guard let epg = Net.tvgURL(from: text) else {
            log("XMLTV: playlist has no x-tvg-url header")
            return
        }
        log("XMLTV url from playlist header: \(epg)")
        let guide = await Net.guide(epg)
        guard !guide.isEmpty else {
            log("XMLTV \(epg): FAILED or empty")
            return
        }
        log("XMLTV: \(guide.count) programmes parsed")
        let channelKeys = Set(parsed.channels.compactMap { $0.tvgID.map(Net.epgKey) })
        let guideKeys = Set(guide.map { Net.epgKey($0.channelID) })
        let matched = channelKeys.intersection(guideKeys).count
        log("XMLTV match: \(matched) of \(channelKeys.count) playlist channels have programmes")
        if let first = guide.first {
            log("XMLTV sample: \(first.channelID) | \(first.title) | \(first.start)")
        }
        let now = guide.filter { $0.now }.count
        log("XMLTV programmes covering now: \(now)")
    }

    // MARK: Jellyfin public demo server

    private static func jellyfin() async {
        let base = "https://demo.jellyfin.org/stable"
        let source = Source(name: "Jellyfin demo", kind: .jellyfin, url: base, username: "demo", password: "")
        guard let info = try? await Servers.json("\(base)/System/Info/Public") else {
            log("Jellyfin \(base): FAILED /System/Info/Public")
            return
        }
        log("Jellyfin \(base): \(Net.str(info["ServerName"])) v\(Net.str(info["Version"]))")

        // Goes through the same sign-in the app uses, so a pass here proves the real path.
        guard let token = await Servers.mediaServerToken(source) else {
            log("Jellyfin: authentication FAILED (demo user, empty password)")
            return
        }
        log("Jellyfin: authenticated, token \(token.prefix(8))…")

        var channels = 0, movies = 0, series = 0
        var sample = ""
        await Servers.loadJellyfin(source, token: token,
                                  onChannels: { list in
            channels = list.count
            sample = list.prefix(3).map { $0.name }.joined(separator: " | ")
        },
                                  onMovies: { movies = $0.count },
                                  onSeries: { series = $0.count })
        log("Jellyfin: \(channels) live channels, \(movies) movies, \(series) series")
        if !sample.isEmpty { log("Jellyfin sample: \(sample)") }
    }

    // MARK: Playlist catch-up

    private static func catchup() {
        let sample = """
        #EXTM3U
        #EXTINF:-1 tvg-id="demo.catch" tvg-name="回看测试" group-title="测试" catchup="append" catchup-days="7" catchup-source="https://example.invalid/ts?start={utc}&end={utcend}",回看测试
        http://example.invalid/live/demo.m3u8
        """
        let parsed = M3U.parse(sample, sourceName: "sample")
        guard let channel = parsed.channels.first else {
            log("Catchup: sample playlist did not parse")
            return
        }
        let start = 1_800_000_000, end = 1_800_003_600, now = 1_800_010_000
        let built = Catchup.url(template: channel.catchupSource, liveURL: channel.url,
                                mode: channel.catchupMode, start: start, end: end, now: now) ?? "-"
        log("Catchup: days=\(channel.catchup ?? 0) mode=\(channel.catchupMode ?? "-")")
        log("Catchup url: \(built)")
        let append = Catchup.url(template: nil, liveURL: channel.url, mode: "append",
                                 start: start, end: end, now: now) ?? "-"
        log("Catchup append url: \(append)")
    }

    // MARK: Subtitle and audio tracks

    private static func tracks() async {
        // Apple's public HLS sample carries closed captions, so it proves the player's
        // subtitle picker has something to list.
        let url = "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"
        guard let asset = URL(string: url).map({ AVURLAsset(url: $0) }) else { return }
        if let legible = try? await asset.loadMediaSelectionGroup(for: .legible) {
            let names = legible.options.map { $0.displayName }
            log("Tracks: \(legible.options.count) subtitle options — " + names.prefix(3).joined(separator: " | "))
        } else {
            log("Tracks: no legible group on \(url)")
        }
        if let audible = try? await asset.loadMediaSelectionGroup(for: .audible) {
            log("Tracks: \(audible.options.count) audio options")
        } else {
            log("Tracks: no audible group")
        }
    }

    // MARK: Stremio addon (Cinemeta, the official one)

    private static func stremio() async {
        let url = "https://v3-cinemeta.strem.io/manifest.json"
        let source = Source(name: "Cinemeta", kind: .stremio, url: url)
        guard let manifest = try? await Servers.json(url) else {
            log("Stremio \(url): FAILED manifest")
            return
        }
        let catalogs = (manifest["catalogs"] as? [[String: Any]])?.count ?? 0
        log("Stremio \(url): addon \(Net.str(manifest["name"])) v\(Net.str(manifest["version"])), \(catalogs) catalogs")

        var movies = 0, series = 0
        var sample = ""
        await Servers.loadStremio(source,
                                  onMovies: { list in
            movies = list.count
            sample = list.prefix(3).map { "\($0.name) (\($0.year.isEmpty ? "-" : $0.year))" }.joined(separator: " | ")
        },
                                  onSeries: { series = $0.count })
        log("Stremio: \(movies) movies, \(series) series")
        if !sample.isEmpty { log("Stremio sample: \(sample)") }
    }
}
