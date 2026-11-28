#!/usr/bin/env python3
"""书库封面工具（步骤 540）。NAS 上普通用户运行，Python 3.8，只用标准库。不靠 AI：固定的来源、固定的打分规则。

用法：
  covers.py find  "书名" ["作者"]         去几个固定来源找候选封面，按分数从高到低输出 JSON
  covers.py audit                          列出书库里每本书现在的封面情况（有没有、多大）
  covers.py apply 书号 图片网址或本地文件  把这张图设成这本书的封面（经书库网页的"编辑书籍"表单，书库会把封面写进书的文件里）
  covers.py auto                           给"没封面或封面宽度不到 500 像素"的书自动换上最佳候选；拿不准的记进待选清单，不乱换
  covers.py retitle 书号 "书名" "作者"     顺手改书名和作者（同一个表单）

来源（都是公开接口，按书名搜）：
  中文书：豆瓣图书的搜索建议接口（大图最大到 1080 宽）、微信读书的搜索接口（固定 428 宽）
  英文书：苹果图书的 iTunes Search API（大图到 1300 宽以上）、Open Library
打分：书名相似度 60 分 + 作者相似度 25 分 + 分辨率 15 分；宽高比不像书的扣分。
书库登录：账号密码读环境变量 CWA_USER / CWA_PASS；没设时用 Calibre-Web 的出厂值（admin / admin123）。
登录不上时 apply / auto / retitle 会失败并明说原因。"""
import difflib, html, http.cookiejar, io, json, os, re, sqlite3, struct, sys, time, urllib.parse, urllib.request, uuid

H = "/volume1/homes/JamesNolan17"
LIB = H + "/Books/书库"
STATE = H + "/nas-admin/state/ebook"
CWA = "http://127.0.0.1:8083"
UA = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"}


def get(url, hdr=None, timeout=20):
    h = dict(UA); h.update(hdr or {})
    return urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=timeout).read()


def img_size(b):
    """从图片开头读出宽高（JPEG / PNG / WebP），读不出返回 (0, 0)。"""
    try:
        if b[:8] == b"\x89PNG\r\n\x1a\n":
            return struct.unpack(">II", b[16:24])
        if b[:4] == b"RIFF" and b[8:12] == b"WEBP":
            if b[12:16] == b"VP8 ": return struct.unpack("<HH", b[26:30])[0] & 0x3FFF, struct.unpack("<HH", b[26:30])[1] & 0x3FFF
            if b[12:16] == b"VP8X": return 1 + int.from_bytes(b[24:27], "little"), 1 + int.from_bytes(b[27:30], "little")
        if b[:2] == b"\xff\xd8":
            i = 2
            while i < len(b) - 9:
                if b[i] != 0xFF: i += 1; continue
                m = b[i + 1]
                if m in (0xC0, 0xC1, 0xC2):
                    hh, ww = struct.unpack(">HH", b[i + 5:i + 9]); return ww, hh
                i += 2 + struct.unpack(">H", b[i + 2:i + 4])[0]
    except Exception:
        pass
    return 0, 0


def norm(s):
    s = html.unescape(s or "").lower()
    s = re.sub(r"[\[【(（〔][^\]】)）〕]{0,12}[\]】)）〕]", " ", s)       # [日]、（美）、(套装共3册) 之类
    s = re.split(r"[：:—–]| - ", s)[0]                                    # 副标题不参与比较
    return re.sub(r"[\s\W_]+", "", s)


def sim(a, b):
    a, b = norm(a), norm(b)
    if not a or not b: return 0.0
    if a == b: return 1.0
    r = difflib.SequenceMatcher(None, a, b).ratio()
    if a in b or b in a: r = max(r, 0.8)
    return r


def is_cjk(s):
    return bool(re.search(r"[぀-ヿ一-鿿]", s or ""))


def src_douban(title):
    out = []
    for x in json.loads(get("https://book.douban.com/j/subject_suggest?q=" + urllib.parse.quote(title), {"Referer": "https://book.douban.com/"})):
        if x.get("type") == "b" and x.get("pic"):
            out.append({"src": "豆瓣", "title": x.get("title", ""), "author": x.get("author_name", ""), "year": x.get("year", ""),
                        "url": x["pic"].replace("/s/public/", "/l/public/"), "referer": "https://book.douban.com/"})
    return out


def src_weread(title):
    out = []
    for b in json.loads(get("https://weread.qq.com/web/search/global?keyword=" + urllib.parse.quote(title))).get("books", [])[:8]:
        bi = b.get("bookInfo", {})
        if bi.get("cover"):
            out.append({"src": "微信读书", "title": bi.get("title", ""), "author": bi.get("author", ""), "url": bi["cover"].replace("/s_", "/t9_")})
    return out


def src_apple(title, author, country="us"):
    out = []
    u = "https://itunes.apple.com/search?" + urllib.parse.urlencode({"term": (title + " " + (author or "")).strip(), "media": "ebook", "country": country, "limit": 8})
    for r in json.loads(get(u)).get("results", []):
        if r.get("artworkUrl100"):
            out.append({"src": "苹果图书", "title": r.get("trackName", ""), "author": r.get("artistName", ""), "url": r["artworkUrl100"].replace("100x100bb", "2000x2000bb")})
    return out


def src_openlibrary(title, author):
    out = []
    u = "https://openlibrary.org/search.json?limit=6&fields=title,author_name,cover_i&q=" + urllib.parse.quote((title + " " + (author or "")).strip())
    for d in json.loads(get(u)).get("docs", []):
        if d.get("cover_i"):
            out.append({"src": "Open Library", "title": d.get("title", ""), "author": ", ".join(d.get("author_name", [])[:2]), "url": "https://covers.openlibrary.org/b/id/%s-L.jpg" % d["cover_i"]})
    return out


def find(title, author="", fetch=True):
    title_q = re.split(r"[：:—–]| - |[,，]\s*by ", title)[0].strip()
    cands, errs = [], []
    plan = [("豆瓣", lambda: src_douban(title_q)), ("微信读书", lambda: src_weread(title_q)),
            ("苹果图书", lambda: src_apple(title_q, "", "us")), ("苹果图书(台)", lambda: src_apple(title_q, "", "tw"))] if is_cjk(title) else \
           [("苹果图书", lambda: src_apple(title_q, author)), ("Open Library", lambda: src_openlibrary(title_q, author))]
    for name, fn in plan:
        try: cands += fn()
        except Exception as e: errs.append("%s: %r" % (name, str(e)[:80]))
    seen, out = set(), []
    for c in cands:
        if c["url"] in seen: continue
        seen.add(c["url"])
        c["title_sim"] = round(sim(title_q, c["title"]), 2)
        c["author_sim"] = round(max([sim(a, c["author"]) for a in re.split(r"[,，&;；]| and ", author) if a.strip()] or [0.0]), 2) if author else 0.0
        if c["title_sim"] < 0.6: continue
        out.append(c)
    out.sort(key=lambda c: -(c["title_sim"] * 60 + c["author_sim"] * 25))
    out = out[:8]
    if fetch:
        for c in out:
            try:
                b = get(c["url"], {"Referer": c["referer"]} if c.get("referer") else None)
                c["w"], c["h"] = img_size(b); c["kb"] = len(b) // 1024
            except Exception as e:
                c["w"] = c["h"] = 0; c["err"] = str(e)[:60]
    for c in out:
        w, hh = c.get("w", 0), c.get("h", 0)
        ratio = (hh / w) if w else 0
        c["score"] = round(c["title_sim"] * 60 + c["author_sim"] * 25 + min(w, 1200) / 1200 * 15 - (0 if 1.25 <= ratio <= 1.75 else 20), 1)
    out = [c for c in out if c.get("w", 1) >= 200 or not fetch]
    out.sort(key=lambda c: -c["score"])
    return out, errs


def books():
    c = sqlite3.connect("file:%s/metadata.db?mode=ro" % LIB, uri=True, timeout=10)
    rows = c.execute("select b.id, b.title, b.has_cover, b.path, (select group_concat(a.name, ' & ') from authors a join books_authors_link l on l.author=a.id where l.book=b.id) from books b order by b.id").fetchall()
    c.close()
    out = []
    for bid, title, has, path, authors in rows:
        w = hh = 0
        p = os.path.join(LIB, path, "cover.jpg")
        if has and os.path.exists(p):
            with open(p, "rb") as fh: w, hh = img_size(fh.read(200000))
        out.append({"id": bid, "title": title, "authors": (authors or "").replace("|", ","), "has_cover": bool(has), "w": w, "h": hh})
    return out


class Web:
    """书库网页会话（calibre-web 的表单）。"""
    def __init__(self):
        self.op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
        h = self.op.open(CWA + "/login", timeout=30).read().decode()
        tok = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', h).group(1)
        r = self.op.open(urllib.request.Request(CWA + "/login", data=urllib.parse.urlencode({"csrf_token": tok, "username": os.environ.get("CWA_USER", "admin"), "password": os.environ.get("CWA_PASS", "admin123"), "next": "/"}).encode()), timeout=30).read().decode("utf-8", "replace")
        if "logout" not in r.lower():
            raise SystemExit("登录书库失败：出厂默认密码已经不能用了（用户改过密码）。封面工具的 apply / auto / retitle 需要另想登录办法。")

    def edit(self, bid, changes=None, cover_bytes=None, cover_name="cover.jpg"):
        h = self.op.open(CWA + "/admin/book/%d" % bid, timeout=30).read().decode("utf-8", "replace")
        m = re.search(r'<form[^>]*id="book_edit_frm"[^>]*>(.*?)</form>', h, re.S)
        if not m: raise SystemExit("没找到编辑表单（书号 %d 不存在？）" % bid)
        form = m.group(1)
        fields = []
        for t in re.finditer(r"<input[^>]*>", form):
            tag = t.group(0)
            name = re.search(r'name="([^"]+)"', tag); typ = (re.search(r'type="([^"]+)"', tag) or [None, "text"])[1].lower()
            if not name or "'+" in name.group(1) or typ in ("file", "button", "submit", "checkbox"): continue
            val = re.search(r'value="([^"]*)"', tag)
            fields.append([name.group(1), html.unescape(val.group(1)) if val else ""])
        for t in re.finditer(r'<textarea[^>]*name="([^"]+)"[^>]*>(.*?)</textarea>', form, re.S):
            fields.append([t.group(1), html.unescape(t.group(2))])
        for f in fields:
            if changes and f[0] in changes: f[1] = changes[f[0]]
        bnd = "----cover" + uuid.uuid4().hex
        body = io.BytesIO()
        for k, v in fields:
            body.write(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n" % (bnd, k)).encode() + v.encode("utf-8") + b"\r\n")
        if cover_bytes is not None:
            body.write(("--%s\r\nContent-Disposition: form-data; name=\"btn-upload-cover\"; filename=\"%s\"\r\nContent-Type: image/jpeg\r\n\r\n" % (bnd, cover_name)).encode() + cover_bytes + b"\r\n")
        body.write(("--%s--\r\n" % bnd).encode())
        req = urllib.request.Request(CWA + "/admin/book/%d" % bid, data=body.getvalue(), headers={"Content-Type": "multipart/form-data; boundary=" + bnd})
        r = self.op.open(req, timeout=120)
        txt = r.read().decode("utf-8", "replace")
        alerts = [re.sub(r"<[^>]+>", "", a).strip() for a in re.findall(r'<div[^>]*class="[^"]*alert[^"]*"[^>]*>(.*?)</div>', txt, re.S)]
        return r.status, [a for a in alerts if a][:3]


def load_image(src):
    if os.path.exists(src):
        with open(src, "rb") as fh: return fh.read()
    ref = {"Referer": "https://book.douban.com/"} if "doubanio" in src else None
    return get(src, ref, timeout=40)


def log(msg):
    os.makedirs(STATE, exist_ok=True)
    with open(STATE + "/covers.log", "a", encoding="utf-8") as fh: fh.write("%s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg))


def apply(bid, src, web=None):
    b = load_image(src)
    w, hh = img_size(b)
    if w < 200: raise SystemExit("这张图太小或不是图片（%dx%d）" % (w, hh))
    ext = "png" if b[:4] == b"\x89PNG" else "webp" if b[8:12] == b"WEBP" else "jpg"
    st, alerts = (web or Web()).edit(bid, cover_bytes=b, cover_name="cover." + ext)
    log("书 %d 换封面 %dx%d 来自 %s → HTTP %s %s" % (bid, w, hh, src[:120], st, alerts))
    return {"ok": st == 200, "w": w, "h": hh, "alerts": alerts}


def auto():
    done_f = STATE + "/covers-checked.json"
    os.makedirs(STATE, exist_ok=True)
    checked = json.load(open(done_f, encoding="utf-8")) if os.path.exists(done_f) else {}
    res = {"changed": [], "need_choice": [], "ok": 0}
    web = None
    for b in books():
        key = str(b["id"])
        if b["has_cover"] and b["w"] >= 500: res["ok"] += 1; continue
        if checked.get(key, {}).get("title") == b["title"]: continue          # 这本已经找过一次了，不反复找
        cands, errs = find(b["title"], b["authors"])
        best = cands[0] if cands else None
        if best and best["title_sim"] >= 0.85 and (best["author_sim"] >= 0.5 or not b["authors"]) and best["w"] >= 400 and best["w"] > b["w"]:
            web = web or Web()
            r = apply(b["id"], best["url"], web)
            res["changed"].append({"id": b["id"], "title": b["title"], "from": best["src"], "w": best["w"], "ok": r["ok"]})
            checked[key] = {"title": b["title"], "result": "换成了%s的 %dx%d" % (best["src"], best["w"], best["h"])}
        else:
            res["need_choice"].append({"id": b["id"], "title": b["title"], "now": "%dx%d" % (b["w"], b["h"]), "candidates": len(cands)})
            checked[key] = {"title": b["title"], "result": "拿不准，等人挑（候选 %d 个）" % len(cands)}
    json.dump(checked, open(done_f, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    if res["changed"] or res["need_choice"]: log("auto: %s" % json.dumps(res, ensure_ascii=False))
    return res


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a: print(__doc__); sys.exit(2)
    if a[0] == "find":
        c, e = find(a[1], a[2] if len(a) > 2 else "")
        print(json.dumps({"candidates": c, "errors": e}, ensure_ascii=False, indent=1))
    elif a[0] == "audit":
        print(json.dumps(books(), ensure_ascii=False, indent=1))
    elif a[0] == "apply":
        print(json.dumps(apply(int(a[1]), a[2]), ensure_ascii=False))
    elif a[0] == "retitle":
        st, al = Web().edit(int(a[1]), changes={"title": a[2], "authors": a[3]})
        log("书 %s 改名为《%s》/ %s → HTTP %s %s" % (a[1], a[2], a[3], st, al)); print(json.dumps({"ok": st == 200, "alerts": al}, ensure_ascii=False))
    elif a[0] == "auto":
        print(json.dumps(auto(), ensure_ascii=False))
    else:
        print(__doc__); sys.exit(2)
