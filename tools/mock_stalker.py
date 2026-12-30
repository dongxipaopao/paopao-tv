#!/usr/bin/env python3
"""A small stand-in for a Stalker / Ministra (MAG) portal.

It exists so the app's Stalker client is exercised over real HTTP in CI instead of
only being compiled. It answers the same requests a real portal does, in the same
wrapped shape:

    server/load.php?type=stb&action=handshake        -> {"js":{"token":"…"}}
    …&action=get_profile                            -> {"js":{…}}
    type=itv&action=get_genres                      -> {"js":[{"id","title"}…]}
    type=itv&action=get_all_channels                -> {"js":{"data":[…]}}   (or empty)
    type=itv&action=get_ordered_list&p=N            -> {"js":{"data":[…],"total_items":N}}
    type=vod&action=get_categories                  -> {"js":[…]}
    type=vod&action=get_ordered_list&p=N            -> {"js":{"data":[…],"total_items":N}}
    any&action=create_link&cmd=…                    -> {"js":{"cmd":"ffmpeg http://…"}}

Deliberate details that mirror real portals:
  * handshake needs the `mac` cookie; an unknown MAC gets {"js":{"status":"ERROR"}}
  * every later call needs `Authorization: Bearer <token>`
  * one channel's `cmd` points at `localhost`, so only create_link yields a URL
  * VOD rows carry placeholder cmds and are paginated
  * the MAC ending :CD gets a portal that refuses get_all_channels, so the client's
    paged get_ordered_list fallback is the only way to get channels

Usage: python3 tools/mock_stalker.py --port 8090
"""
import argparse
import json
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = 8090
# mac -> portal behaviour
MACS = {"00:1A:79:AA:BB:CC": "normal", "00:1A:79:AA:BB:CD": "ordered"}
TOKENS = {}

GENRES = [{"id": "1", "title": "新闻"}, {"id": "2", "title": "体育"}, {"id": "3", "title": "电影"}]
VOD_CATEGORIES = [{"id": "1", "title": "电影"}, {"id": "2", "title": "剧集"}]


def channel_rows():
    rows = []
    for i in range(1, 7):
        cmd = "ffmpeg http://127.0.0.1:%d/live/ch%d.m3u8" % (PORT, i)
        if i == 2:
            cmd = "ffrt http://127.0.0.1:%d/live/ch%d.m3u8" % (PORT, i)
        if i == 6:
            cmd = "ffmpeg http://localhost/ch/106_"          # placeholder: needs create_link
        rows.append({
            "id": str(100 + i),
            "name": "测试频道 %d" % i,
            "number": str(i),
            "tv_genre_id": str((i % 3) + 1),
            "logo": "/logo/ch%d.png" % i,
            "xmltv_id": "mock.ch%d" % i,
            "cmd": cmd,
            "tv_archive": 1,
            "tv_archive_duration": 7,
        })
    return rows


def vod_rows():
    rows = []
    for i in range(1, 31):
        rows.append({
            "id": str(500 + i),
            "name": "测试影片 %d" % i,
            "category_id": "1" if i % 2 else "2",
            "screenshot": "/poster/v%d.jpg" % i,
            "rating_imdb": "%.1f" % (5.0 + (i % 45) / 10.0),
            "year": str(1990 + i % 34),
            "description": "第 %d 部测试影片，用来验证点播列表和 create_link。" % i,
            "cmd": "ffmpeg http://localhost/ch/vod%d_" % i,   # placeholder
        })
    return rows


def paginate(rows, page, size):
    start = (page - 1) * size
    return rows[start:start + size]


def cookie_mac(header):
    mac = ""
    for part in (header or "").split(";"):
        part = part.strip()
        if part.lower().startswith("mac="):
            mac = part[4:].strip().upper()
    return mac


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        print("mock-stalker %s %s" % (self.command, self.path), flush=True)

    def send_json(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path.rstrip("/") == "/live/ch106.m3u8":
            body = b"#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXT-X-ENDLIST\n"
            self.send_response(200)
            self.send_header("Content-Type", "application/vnd.apple.mpegurl")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if parsed.path.rstrip("/") != "/c/server/load.php":
            # Real portals 404 anything outside the portal path.
            self.send_json({"error": "not found"}, 404)
            return

        q = {k: v[0] for k, v in parse_qs(parsed.query).items()}
        action = q.get("action", "")
        kind = q.get("type", "")
        print("mock-stalker call type=%s action=%s p=%s" % (kind, action, q.get("p", "-")), flush=True)

        if action == "handshake":
            mac = cookie_mac(self.headers.get("Cookie"))
            if mac not in MACS:
                self.send_json({"js": {"status": "ERROR", "msg": "Authorization failed."}})
                return
            token = uuid.uuid4().hex
            TOKENS[token] = MACS[mac]
            self.send_json({"js": {"token": token, "random": uuid.uuid4().hex[:8], "not_valid": 0}})
            return

        auth = self.headers.get("Authorization", "")
        token = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
        if token not in TOKENS:
            self.send_json({"js": {"status": "ERROR", "msg": "Unauthorized"}})
            return
        mode = TOKENS[token]

        if action == "get_profile":
            self.send_json({"js": {"id": "1", "name": "Mock Ministra", "status": 1,
                                   "mac": cookie_mac(self.headers.get("Cookie")), "phone": ""}})
            return
        if kind == "itv" and action == "get_genres":
            self.send_json({"js": GENRES})
            return
        if kind == "itv" and action == "get_all_channels":
            if mode == "ordered":
                self.send_json({"js": {"data": [], "total_items": 0}})
            else:
                rows = channel_rows()
                self.send_json({"js": {"data": rows, "total_items": len(rows)}})
            return
        if kind == "itv" and action == "get_ordered_list":
            rows = channel_rows()
            page = int(q.get("p", "1") or 1)
            self.send_json({"js": {"data": paginate(rows, page, 4), "total_items": len(rows),
                                   "max_page_items": 4, "cur_page": page}})
            return
        if kind == "vod" and action == "get_categories":
            self.send_json({"js": VOD_CATEGORIES})
            return
        if kind == "vod" and action == "get_ordered_list":
            rows = vod_rows()
            page = int(q.get("p", "1") or 1)
            self.send_json({"js": {"data": paginate(rows, page, 12), "total_items": len(rows),
                                   "max_page_items": 12, "cur_page": page}})
            return
        if action == "create_link":
            cmd = q.get("cmd", "")
            if "/ch/106_" in cmd:
                self.send_json({"js": {"cmd": "ffmpeg http://127.0.0.1:%d/live/ch106.m3u8" % PORT,
                                       "id": "106"}})
                return
            if "/ch/vod" in cmd:
                self.send_json({"js": {"cmd": "ffmpeg http://127.0.0.1:%d/vod/mock.mp4" % PORT,
                                       "id": cmd.rsplit("/", 1)[-1].rstrip("_")}})
                return
            if cmd.startswith("ffmpeg http"):
                self.send_json({"js": {"cmd": cmd}})
                return
            self.send_json({"js": {"status": "ERROR", "msg": "bad cmd"}})
            return
        self.send_json({"js": {"status": "ERROR", "msg": "unknown action %s" % action}})


def main():
    global PORT
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8090)
    args = ap.parse_args()
    PORT = args.port
    print("mock stalker portal on http://127.0.0.1:%d/c/  macs=%s" % (PORT, ", ".join(MACS)), flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
