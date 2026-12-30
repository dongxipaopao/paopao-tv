# Paopao TV (tvOS) — handoff

The Apple TV app that follows the Android TV build of apl-tv: live channels from a playlist, films and series from the same source,
Stremio addons, and the same sources apl-tv supports (M3U, Xtream, Jellyfin, Emby, Plex, Stalker, Stremio). Interface text is
Simplified Chinese.

The 指南 (TV guide) and 体育 (sports) pages were **removed at the user's request** in 0.1.23 — do not add them back. What replaced them:
预约 reminders are set from the live page's 接下来 row, 回看 lives on the live page, and search still returns 节目单 hits.

## Repos

- Source, CI and screenshots: `github.com/dongxipaopao/paopao-tv` (public). `shots/` holds the CI screenshots, `out/*.ipa.enc`
  the sealed build.
- Installable builds: `github.com/dongxipaopao/paopao-tv-ipa` (private). Every release carries the **plain** `.ipa`; the public
  repo only ever gets the sealed `.ipa.enc`. Old releases stay.

## Build flow (no git push credential — everything through the cloud browser)

1. Edit the working copy at `/workspace/paopao`.
2. Upload the changed files: `https://github.com/dongxipaopao/paopao-tv/upload/main/Sources` (and `/…/.github/workflows` for
   `tvos.yml`) — one `upload-file` per file against the "Choose your files" ref, then fill "Commit summary" and click
   "Commit changes".
3. Each push starts the `tvos` workflow. macOS runners are often starved: a queued job is cancelled after ~15 minutes with no
   runner. Re-dispatch from `https://github.com/dongxipaopao/paopao-tv/actions/workflows/tvos.yml` (Run workflow → Run workflow)
   and cancel the superseded queued run.
4. When green, the workflow commits `shots/*.png`, `shots/selftest.txt` and `out/PaopaoTV-tvOS-<ver>.ipa.enc` back to `main`.
   Read them from `https://raw.githubusercontent.com/dongxipaopao/paopao-tv/<sha>/<path>`.
5. Decrypt: `PAOPAO_KEY=$(cat /workspace/xitv-build/key.txt) python3 /workspace/paopao/seal.py dec IN OUT`, then check
   `CFBundleShortVersionString` from `Payload/*.app/Info.plist`.
6. Publish in the private repo: new tag → title → Chinese notes → attach the plain `.ipa` → Publish → expand "Assets" and read the
   asset name and `sha256:` back. The digest GitHub shows must equal the local `sha256sum`.

`VERSION` lives in `.github/workflows/tvos.yml` (line 9). Bump it in the same push as the code, otherwise the run builds the old
version number.

## Shipped

| version | content | size | sha256 |
| --- | --- | --- | --- |
| 0.1.0–0.1.6 | first installable builds: home, live, guide, films, series, sports, search, my list, settings, multiview, reminders, favourites, icon, Jellyfin auth | — | — |
| 0.1.7 | specific player error messages, guide channel column widened to 282pt/18pt. Its release notes carry a 更正 section: the 继续观看 progress bar never rendered in this version | 1,122,579 | 3110ca80f78fe0b9d3276c1923631d9e9a62f96d9a321ae7adfcb55b63d094c2 |
| 0.1.10 | 继续观看 progress bar drawn as an overlay, `PlayRecord.id` = url+title (titles sharing one stream stopped collapsing into one card), `remember()` keeps progress, seek ±10s with a hint, resume from the last position, guide 「只看有节目单的频道」 + dashed 「没有节目单信息」 rows + fallback when no EPG matches | 1,138,485 | ecba9827126bf0e495711f363a6305d245cbcc95bddc9bd76f564609fe372528 |
| 0.1.14 | in-player 「频道」 panel with 正在播 marker, remote up/down zapping, 播放设置 panel (speed 0.5–2× for VOD, aspect 适应/填充/拉伸), `CapsuleButton` labels no longer wrap | 1,167,003 | fb2ba5bc8cfa1a088caa8ce13f4076a2f1a5b9e1949d8406e201397b72960e28 |
| 0.1.16 | guide 「‹ 上一段」「下一段 ›」「回到现在」 (270-minute window shifts), now-line only drawn when it belongs on screen, a full day of demo EPG | 1,169,635 | 959fb93123343736ddced8bdec2f5f41aaa0622dd17a7feda90fbefdb86f7e61 |
| 0.1.17 | search also returns 节目单 hits (next 12h, 正在播 marker, plays that channel), 我的 page progress bars + 清除记录 | 1,188,645 | 29d05c61c6c37e587063563bdc3c997b60ecd03b97ec6d543b837f68a9b47043 |
| 0.1.18 | guide 分组 cycling filter, settings shows 「N 条节目单 · 上次更新 …」 | 1,189,743 | 64c2b5b152af8f841c786c8a68a0387f1732f32d16bcf01b10b603bf11a94cea |
| 0.1.20 | ended programmes in the guide played the provider's catch-up and carried a 回看 chip (that guide was removed in 0.1.23) | 1,192,349 | fa93d6ed7932e44d6c19f3276010ceaa0af321e3d3fbfa5589d862a167ba47d9 |
| 0.1.22 | 指南 and 体育 pages removed, 预约 moved to the live page's 接下来 row (built, not published — its 接下来 label was squeezed to zero width) | — | — |
| 0.1.23 | same as 0.1.22 plus the label fix: `Text` next to fixed-size `CapsuleButton`s needs `.fixedSize()` | 1,093,143 | 375309881f90088ae0047e402328bdff1b40dfb1285daa8a5a798c2d61977939 |
| 0.1.24 | empty state no longer covers 设置 (Dong: 点了都没反应), capsules and cards are real `Button`s for the remote's select press, Stalker portal client rewritten and exercised against a local stand-in portal | see the release | see the release |

**Current build: v0.1.23** — the version Dong has installed. It is the 0.1.22 change set (指南 / 体育 removed) plus a layout fix.

0.1.8, 0.1.9, 0.1.11, 0.1.12, 0.1.13, 0.1.15 and 0.1.22 built green and were deliberately **not** published: each was superseded
by a fix for a defect found in its own screenshots before delivery. That is why the private repo runs
0.1.7 → 0.1.10 → 0.1.14 → 0.1.16 → 0.1.17 → 0.1.18 → 0.1.20 → 0.1.23.

Guide-era features that no longer exist (kept here so nobody re-adds them): the 270-minute guide grid with 上一段 / 下一段 /
回到现在, the 分组 cycling filter, the 只看有节目单的频道 toggle with dashed 「没有节目单信息」 rows, and the 回看 chip inside guide
cells. 回看 now lives only on the live page.

## Verified by pixels (not just "it compiled")

`shots/` holds the evidence; the ones worth opening:

- `watching.png` — 继续观看 row at the top, four cards with four different progress fills.
- `playerchannel.png` — the in-player channel list with 正在播 on the playing channel, video actually playing behind it.
- `playersettings.png` — the speed chips (0.5× … 2×) and aspect chips on one line each, no overlap with the timeline.
- `searchdemo.png` — 节目单 (24) results with 正在播 / start time / channel name.
- `live.png` — the 回看 row and the 接下来 row with bell chips (预约), plus the 7-tab bar with no 指南 / 体育.
- `mylist.png` — 清除记录 button and progress bars on the 最近播放 cards.
- `selftest.txt` — M3U 1,072 channels from iptv-org, XMLTV 62,872 programmes, Jellyfin demo authenticated (11 films, 1 series),
  Stremio Cinemeta (148 films, 350 series), subtitle/audio groups, catch-up URL building.

## Demo launch flags (CI screenshots)

`-demo YES -screen <name>`, `-selftest YES`. Screens: `home`, `watching`, `player`, `playersettings`, `playerchannel`, `live`,
`movies`, `series`, `search`, `searchdemo`, `mylist`, `settings`, `multiview`, `reminder`, `posters`.

(The `guide`, `guidenoepg`, `guideoff`, `guideback` and `sports` screens went away with those pages in 0.1.23.)

## What tvOS cannot do (say it plainly, never fake it)

- Background recording: the app is suspended off the foreground and there is no recording API. 预约 reminders are the stand-in.
- System picture-in-picture: tvOS has no PiP API.
- Sideload-free install: an unsigned IPA still needs the user's own signing (Sideloadly / AltStore / their developer certificate).

## Compile-only (no free legitimate server to test against)

- Emby: the official demo certificate expired; no public server. Code path exists, never exercised against a live server.
- Plex: no public demo, and a token is needed. Code path exists, compile-verified only.
- Stalker: no public portal exists that is legitimate to test against, so the client is exercised against
  `tools/mock_stalker.py`, a stand-in that CI starts on 127.0.0.1:8090 and that answers the way a Ministra
  portal does (handshake → token, Bearer auth, genres, channels, paged lists, VOD, create_link). Still
  unverified against a real portal: portals that want `device_id`/`device_id2`, self-signed HTTPS, or a
  non-standard `stalker_portal` path. A real address plus the MAC is what would close that gap.
- Xtream: parsing and timeshift URL building are covered by the self-test; actual playback needs the user's own provider.

## Test sources used (free and legitimate)

- `https://iptv-org.github.io/iptv/categories/news.m3u` (1,072 channels, `x-tvg-url` → `epg.kanya.io` gzip XMLTV, 62,872 programmes).
- `https://demo.jellyfin.org/stable`, user `demo`, empty password.
- `https://v3-cinemeta.strem.io/manifest.json` (Stremio Cinemeta).
- `https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8` (Apple's HLS sample, plays in the simulator).

## Hard-won facts

- tvOS `@Environment(\.isFocused)` is false inside a `Button` label; the pale platter is the system focus effect. Every card uses
  `FocusableCard` (`.focusable()` + `@FocusState`, focus passed down via `@Environment(\.cardFocused)`), never a bare `Button`.
- tvOS icon: each `.imagestacklayer` needs a `Content.imageset` folder with real pixels (1x 400×240, 2x 800×480) plus
  `CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName`; a bare PNG in the layer folder makes actool fail and SpringBoard shows grey.
- Jellyfin/Emby auth: `Authorization: MediaBrowser Client="…", Device=…, DeviceId=…, Version=…` returns 200. `X-Emby-Authorization`
  → 400, `X-Emby-Token` → 401. Empty passwords must be allowed.
- Verify AVFoundation enum member names against the SDK: `AVError.unsupportedURL` does not exist and cost two failed builds.
- GitHub Actions logs are unreadable in the cloud browser; have CI commit its own logs and screenshots and read them as raw URLs.
- A green run is not proof: the workflow fails on "BUILD FAILED", and UI claims need the pixels inspected.
- M3U parsing must split on `.isNewline`; comparing to `\n` breaks on CRLF playlists.
- A SwiftUI `GeometryReader` inside a `ZStack` inside a fixed-size card gets squeezed away — draw bars as an `.overlay` on the card.
- Two `PlayRecord`s sharing a stream URL need distinct `Identifiable` ids, or `ForEach` renders only one card.
- `String(format: "%.2g", 1.25)` prints `1.2`; use `%g` for speed labels.
- Capsule chips need `.lineLimit(1).fixedSize()` or 「0.75×」 wraps onto two lines.
- A demo `-screen` that opens a tab needs a mapping in `RootView`'s `Tab` initializer; otherwise it silently lands on 首页.
- When a page is deleted, also drop its `-screen` entries from the workflow and exclude its files in `project.yml` (XcodeGen
  compiles everything under `Sources`), or the next build fails on the removed references.
- Changing a closure's signature (`onSelect: (Program) -> Void` → `(Program?) -> Void`) breaks every call site; grep for the call
  sites before pushing, not after the build fails.

## Stalker portal client (0.1.24)

What it does now, all in `Sources/Servers.swift` (`enum Stalker`):

- Address shapes: `host:port`, `host:port/c/`, `…/stalker_portal`, `…/c/server/load.php`. Every plausible
  `server/load.php` is tried in order, so a pasted portal address does not have to be exact.
- Handshake (`type=stb&action=handshake&token=&prehash=false`) → `js.token`; every later call carries
  `Authorization: Bearer <token>`, `Cookie: mac=…; stb_lang=en; timezone=…; token=…`, the MAG user agent and
  `X-User-Agent: Model: MAG250`. MAC input without colons is normalised. A refused MAC shows the portal's own
  message instead of an empty screen.
- `get_profile` is read but not required (some portals 404 it and still serve lists).
- Genres (`type=itv&action=get_genres`) accept both `{"js":[…]}` and `{"js":{"data":[…]}}`.
- Channels: `get_all_channels` first; when a portal returns an empty list, the paged `get_ordered_list` is read
  until `total_items` is covered (max 20 pages).
- VOD: `get_categories` for group names, then `get_ordered_list` paged (4 pages max), keeping each row's `cmd`.
- `cmd` parsing: `ffmpeg`, `ffrt`, `ffrt3`, `ffrt4`, `auto` prefixes are stripped; `localhost`/`127.0.0.1`
  placeholders are resolved through `type=vod|itv&action=create_link&cmd=…` at play time (`Store.playURL`), so
  VOD rows play without resolving every link up front. Placeholder channels are resolved at load, capped at 40.
- Relative `logo`/`screenshot` paths are made absolute against the portal host.

Verification: `tools/mock_stalker.py` + `SelfTest.stalker()` run in CI on every build. The selftest prints three
passes: a normal portal (6 channels, 30 VOD, one placeholder channel resolved via create_link), a portal that only
answers the paged list (MAC ending :CD), and a wrong MAC that must be refused. Read `shots/selftest.txt`.

What Dong still has to give me for a real-portal pass: the portal address (the one he pastes into 设置 → 门户地址)
and the MAC his provider assigned, plus whether the provider gave him a username/password instead. Without those I
cannot tell whether his portal wants `device_id`/`device_id2` or a self-signed certificate.

## Open / next

- Emby, Plex and Stalker stay compile-only until someone has a real server to point them at.
- Recordings, PiP and sideload-free install are out of reach on tvOS; do not fake them.
- Ideas not built yet: EPG refresh scheduling inside the app, multi-source EPG merging with conflict resolution, parental PIN for
  adult groups, trailer playback on the detail page.
- 0.1.24 fixes the real-device dead controls: the welcome screen used to cover every tab, so 添加播放列表
  and the 设置 tab changed state nothing rendered; and `.focusable()` + `.onTapGesture` does not reliably fire
  on the Siri Remote's select press, so capsules and cards are real `Button`s with `focusEffectDisabled()`.
  Needs Dong's confirmation on the device; the simulator cannot send a select press.
- Cleanup done (30 Dec, after 0.1.23 shipped): `Sources/GuideView.swift` (b9db952b) and `Sources/SportsView.swift` (79cfc4d5) are
  deleted and the `project.yml` excludes are gone (926e1b55). Build #107 on that tree is green (build, IPA, simulator shots all
  pass) and the fresh `shots/home.png` still shows the 7-tab bar: 首页 直播 电影 剧集 搜索 我的 设置. No new release was cut for this,
  0.1.23 stays the current build.
