#!/usr/bin/env python3
"""阅读进度同步小服务（步骤 554）。Python 3.8，只用标准库。说的是 KOReader 的进度同步协议（kosync），Readest、KOReader 都能连。

  kindle_kosync_server.py <数据目录> <监听地址> [端口=8491]

为什么自己起一个：书库（Calibre-Web-Automated）自带的 /kosync 只认它自己的登录方式（HTTP Basic，配它自己的 KOReader 插件），
标准客户端（请求头 x-auth-user / x-auth-key）连不上（2026-11-26 实测 401）。而且以后要把 Kindle 原生阅读器的位置换算后写进来，
自己的服务才好写。

接口（和官方 koreader-sync-server 一样）：
  POST /users/create            {username, password}          注册。password 是客户端算好的 md5，这里只存这个 md5，见不到明文
  GET  /users/auth              请求头 x-auth-user / x-auth-key
  PUT  /syncs/progress          {document, progress, percentage, device, device_id}
  GET  /syncs/progress/<document>
  GET  /healthcheck
注册规则：只允许有第一个账号——用注册接口注册，或者在还没有任何账号时直接登录（第一次登录的用户名和密码就成了账号）。
之后自动关门；要再开，放一个 allow-register 文件，或删掉 users.json 重来。
数据：<数据目录>/users.json、progress.json（每个用户、每本书一条最新进度）、requests.log（每个请求一行，含客户端发来的原始进度——
摸清各个客户端到底发什么格式用的，不含密码）。"""
import http.server, json, os, sys, threading, time

DATA, BIND = sys.argv[1], sys.argv[2]
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 8491
LOCK = threading.RLock()        # 可重入：写日志的 note() 会在已经拿着锁的请求里再拿一次
os.makedirs(DATA, exist_ok=True)


def load(name):
    try: return json.load(open(os.path.join(DATA, name), encoding="utf-8"))
    except Exception: return {}


def save(name, obj):
    p = os.path.join(DATA, name)
    with open(p + ".tmp", "w", encoding="utf-8") as fh: json.dump(obj, fh, ensure_ascii=False, indent=1)
    os.replace(p + ".tmp", p)


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)
        self.note(code, obj)

    def note(self, code, obj):
        line = {"t": time.strftime("%F %T"), "ip": self.client_address[0], "m": self.command, "path": self.path, "user": self.headers.get("x-auth-user", ""),
                "ua": self.headers.get("User-Agent", "")[:80], "in": getattr(self, "body_in", None), "code": code, "out": obj}
        with LOCK, open(os.path.join(DATA, "requests.log"), "a", encoding="utf-8") as fh:
            fh.write(json.dumps(line, ensure_ascii=False) + "\n")

    def body(self):
        try: n = int(self.headers.get("Content-Length", "0"))
        except ValueError: n = 0
        if n <= 0 or n > 65536: return {}
        try: d = json.loads(self.rfile.read(n).decode("utf-8", "replace"))
        except Exception: d = {}
        self.body_in = {k: (v if k != "password" else "（md5，不记）") for k, v in d.items()} if isinstance(d, dict) else None
        return d if isinstance(d, dict) else {}

    def user(self):
        u, k = self.headers.get("x-auth-user", ""), self.headers.get("x-auth-key", "")
        with LOCK:
            users = load("users.json")
            if not users and u and len(k) == 32 and not self.path.startswith("/users/create"):
                users[u] = k; save("users.json", users)          # 还没有任何账号时，第一个来登录的就算注册（有的客户端只有"登录"没有"注册"按钮）
                self.first = True
        return u if u and k and users.get(u) == k else None

    def do_GET(self):
        p = self.path.split("?")[0].rstrip("/")
        if p == "/healthcheck": return self.reply(200, {"state": "OK"})
        if p == "/users/auth":
            return self.reply(200, {"authorized": "OK"}) if self.user() else self.reply(401, {"code": 2001, "message": "Unauthorized"})
        if p.startswith("/syncs/progress/"):
            u = self.user()
            if not u: return self.reply(401, {"code": 2001, "message": "Unauthorized"})
            rec = load("progress.json").get(u, {}).get(p[len("/syncs/progress/"):])
            return self.reply(200, rec or {})
        self.reply(404, {"message": "not found"})

    def do_POST(self):
        p = self.path.split("?")[0].rstrip("/")
        d = self.body()
        if p == "/users/create":
            name, key = str(d.get("username", "")), str(d.get("password", ""))
            with LOCK:
                users = load("users.json")
                if not name or not key: return self.reply(403, {"code": 2003, "message": "Invalid request"})
                if name in users: return self.reply(402, {"code": 2002, "message": "Username is already registered."})
                if users and not os.path.exists(os.path.join(DATA, "allow-register")):
                    return self.reply(403, {"code": 2005, "message": "Registration is closed."})
                users[name] = key; save("users.json", users)
            return self.reply(201, {"username": name})
        self.reply(404, {"message": "not found"})

    def do_PUT(self):
        p = self.path.split("?")[0].rstrip("/")
        d = self.body()
        if p == "/syncs/progress":
            u = self.user()
            if not u: return self.reply(401, {"code": 2001, "message": "Unauthorized"})
            doc = str(d.get("document", ""))
            if not doc or "progress" not in d or "percentage" not in d or "device" not in d:
                return self.reply(403, {"code": 2003, "message": "Invalid request"})
            ts = int(time.time())
            with LOCK:
                allp = load("progress.json")
                allp.setdefault(u, {})[doc] = {"document": doc, "progress": d["progress"], "percentage": d["percentage"], "device": d["device"],
                                               "device_id": d.get("device_id", ""), "timestamp": ts}
                save("progress.json", allp)
            return self.reply(200, {"document": doc, "timestamp": ts})
        self.reply(404, {"message": "not found"})

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    http.server.ThreadingHTTPServer((BIND, PORT), Handler).serve_forever()
