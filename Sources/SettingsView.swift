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

    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            VStack(alignment: .leading, spacing: 22) {
                Text("播放列表")
                    .font(.system(size: 40, weight: .bold))

                if store.sources.isEmpty {
                    Text("还没有播放列表")
                        .font(.system(size: 22))
                        .foregroundColor(T.faint)
                }

                ForEach(store.sources) { source in
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(source.name).font(.system(size: 24, weight: .semibold))
                            Text(source.kind == .m3u ? source.url : "Xtream · \(source.url)")
                                .font(.system(size: 18))
                                .foregroundColor(T.faint)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 20)
                        CapsuleButton(title: "删除", icon: "trash") {
                            store.remove(source)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 16)
                    .frame(width: 760)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.06)))
                }

                HStack(spacing: 18) {
                    CapsuleButton(title: store.phase == .loading ? "正在刷新" : "刷新全部", icon: "arrow.clockwise", current: true) {
                        Task { await store.refresh() }
                    }
                    if case .failed(let text) = store.phase {
                        Text(text).font(.system(size: 19)).foregroundColor(T.live)
                    }
                }
                .padding(.top, 8)

                Spacer()
            }
            .padding(.leading, 96)
            .padding(.top, 150)

            VStack(alignment: .leading, spacing: 18) {
                Text(adding ? "添加播放列表" : "新增")
                    .font(.system(size: 34, weight: .bold))

                if adding {
                    HStack(spacing: 14) {
                        CapsuleButton(title: "M3U", current: kind == .m3u) { kind = .m3u }
                        CapsuleButton(title: "Xtream", current: kind == .xtream) { kind = .xtream }
                    }

                    field("名称", text: $name, placeholder: "我的播放列表")
                    field(kind == .m3u ? "M3U 地址" : "服务器地址", text: $url,
                          placeholder: kind == .m3u ? "http://example.com/list.m3u" : "http://example.com:8080")
                    if kind == .xtream {
                        field("用户名", text: $user, placeholder: "username")
                        field("密码", text: $password, placeholder: "password")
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
                    CapsuleButton(title: "添加播放列表", icon: "plus", current: true) {
                        adding = true
                    }
                    Text("支持 M3U 链接，以及 Xtream Codes 账号（直播、电影、剧集、节目单）。")
                        .font(.system(size: 19))
                        .foregroundColor(T.faint)
                        .frame(width: 520, alignment: .leading)
                }

                Spacer()
            }
            .frame(width: 560, alignment: .leading)
            .padding(.top, 150)
            .padding(.trailing, 96)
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
        if kind == .xtream && (user.isEmpty || password.isEmpty) {
            message = "Xtream 要填用户名和密码"
            return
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
        return kind == .m3u ? "M3U 播放列表" : "Xtream 账号"
    }
}
