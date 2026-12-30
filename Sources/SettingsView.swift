import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store

    @State private var kind: SourceKind = .m3u
    @State private var name = ""
    @State private var url = ""
    @State private var user = ""
    @State private var password = ""
    @State private var adding = false
    @State private var message = ""
    @State private var testing: UUID?
    @State private var results: [UUID: String] = [:]

    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            sourcesColumn
            formColumn
        }
    }

    // MARK: Saved sources

    private var sourcesColumn: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("播放列表")
                .font(.system(size: 40, weight: .bold))

            if store.sources.isEmpty {
                Text("还没有播放列表")
                    .font(.system(size: 22))
                    .foregroundColor(T.faint)
            }

            ForEach(store.sources) { source in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 10) {
                                Text(source.name).font(.system(size: 24, weight: .semibold))
                                Text(source.kind.label)
                                    .font(.system(size: 16, weight: .medium))
                                    .padding(.horizontal, 9).padding(.vertical, 3)
                                    .background(Capsule().fill(Color.white.opacity(0.14)))
                            }
                            Text(source.kind == .m3u || source.kind == .stremio ? source.url : "\(source.url)")
                                .font(.system(size: 18))
                                .foregroundColor(T.faint)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 20)
                        CapsuleButton(title: testing == source.id ? "正在测试" : "测试",
                                      icon: "antenna.radiowaves.left.and.right") {
                            testing = source.id
                            results[source.id] = "正在连接…"
                            Task {
                                let (part, note) = await store.loadSource(source)
                                results[source.id] = note ?? "\(part.channels.count) 个频道 · \(part.movies.count) 部电影 · \(part.series.count) 部剧集 · \(part.programs.values.reduce(0) { $0 + $1.count }) 条节目"
                                testing = nil
                            }
                        }
                        CapsuleButton(title: "删除", icon: "trash") { store.remove(source) }
                    }
                    if let result = results[source.id] {
                        Text(result)
                            .font(.system(size: 18))
                            .foregroundColor(result.hasPrefix("正在") ? T.dim : (result.contains("失败") || result.contains("需要") || result.contains("没有") ? T.live : Color.green.opacity(0.9)))
                            .lineLimit(2)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .frame(width: 760, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.06)))
            }

            HStack(spacing: 18) {
                CapsuleButton(title: store.phase == .loading ? "正在刷新" : "刷新全部",
                              icon: "arrow.clockwise", current: true) {
                    Task { await store.refresh() }
                }
                if case .failed(let text) = store.phase {
                    Text(text).font(.system(size: 19)).foregroundColor(T.live)
                }
            }
            .padding(.top, 8)

            Text("\(store.catalog.channels.count) 个频道 · \(store.catalog.movies.count) 部电影 · \(store.catalog.series.count) 部剧集")
                .font(.system(size: 19))
                .foregroundColor(T.faint)
            Text("\(programCount) 条节目单 · 上次更新 \(updatedLabel)")
                .font(.system(size: 19))
                .foregroundColor(T.faint)

            Spacer()
        }
        .padding(.leading, 96)
        .padding(.top, 150)
    }

    private var programCount: Int {
        store.catalog.programs.values.reduce(0) { $0 + $1.count }
    }

    private var updatedLabel: String {
        let date = store.catalog.updated
        guard date.timeIntervalSince1970 > 0 else { return "还没有更新过" }
        let c = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
        return String(format: "%d月%d日 %02d:%02d", c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: Add form

    private var formColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(adding ? "添加播放列表" : "新增")
                .font(.system(size: 34, weight: .bold))

            if adding {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(SourceKind.allCases) { k in
                            CapsuleButton(title: k.label, current: kind == k) { kind = k; message = "" }
                        }
                    }
                    .padding(.vertical, 6)
                }

                field(kind.urlLabel, text: $url, placeholder: placeholder)
                if kind.usesUsername {
                    field(usernameLabel, text: $user, placeholder: usernamePlaceholder)
                }
                if kind.usesPassword {
                    field(passwordLabel, text: $password, placeholder: passwordPlaceholder)
                }

                if !message.isEmpty {
                    Text(message).font(.system(size: 19)).foregroundColor(T.live)
                }

                HStack(spacing: 16) {
                    CapsuleButton(title: "添加并刷新", icon: "plus", current: true) { commit() }
                    CapsuleButton(title: "取消") { adding = false; message = "" }
                }
                .padding(.top, 6)
            } else {
                CapsuleButton(title: "添加播放列表", icon: "plus", current: true) { adding = true }
                Text("支持 M3U、Xtream、Jellyfin、Emby、Plex、Stalker 门户和 Stremio 插件。\nApple TV 上用遥控器输入地址不方便，建议先把地址发到手机上再粘贴。")
                    .font(.system(size: 19))
                    .foregroundColor(T.faint)
                    .lineSpacing(5)
                    .frame(width: 520, alignment: .leading)
            }

            Spacer()
        }
        .frame(width: 560, alignment: .leading)
        .padding(.top, 150)
        .padding(.trailing, 96)
    }

    private var placeholder: String {
        switch kind {
        case .m3u: return "http://example.com/list.m3u"
        case .xtream, .jellyfin, .emby, .plex: return "http://example.com:8096"
        case .stalker: return "http://portal.example.com/c/"
        case .stremio: return "https://example.com/addon/manifest.json"
        }
    }
    private var usernameLabel: String {
        switch kind {
        case .stalker: return "MAC 地址"
        default: return "用户名"
        }
    }
    private var usernamePlaceholder: String {
        kind == .stalker ? "00:1A:79:xx:xx:xx" : "username"
    }
    private var passwordLabel: String {
        switch kind {
        case .plex: return "X-Plex-Token"
        case .jellyfin, .emby: return "密码或 API 密钥"
        default: return "密码"
        }
    }
    private var passwordPlaceholder: String {
        switch kind {
        case .plex: return "token"
        case .jellyfin, .emby: return "password 或 API key"
        default: return "password"
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 18, weight: .medium)).foregroundColor(T.dim)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .padding(.horizontal, 18)
                .frame(height: 58)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.1)))
        }
        .frame(width: 520, alignment: .leading)
    }

    private func commit() {
        let trimmedURL = Net.normalize(url)
        guard !trimmedURL.isEmpty else { message = "先填地址"; return }
        switch kind {
        case .xtream:
            if user.isEmpty || password.isEmpty { message = "Xtream 要填用户名和密码"; return }
        case .jellyfin, .emby:
            if password.isEmpty { message = "填密码或 API 密钥"; return }
        case .plex:
            if password.isEmpty { message = "填 X-Plex-Token"; return }
        default:
            break
        }
        let source = Source(name: name.trimmed.isEmpty ? defaultName() : name.trimmed,
                            kind: kind,
                            url: trimmedURL,
                            username: user.trimmed,
                            password: password)
        store.add(source)
        adding = false
        message = ""
        name = ""; url = ""; user = ""; password = ""
    }

    private func defaultName() -> String {
        if let host = URL(string: Net.normalize(url))?.host { return host }
        return kind.label
    }
}
