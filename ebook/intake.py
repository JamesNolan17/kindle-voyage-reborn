#!/usr/bin/env python3
"""用户在 Telegram 发来的书："整理好、选好封面、我放行"之前不送去 Kindle（步骤 582）。NAS 上普通用户运行，Python 3.8，只用标准库。
NAS 上的名字：~/nas-admin/bin/ebook_intake.py。

为什么要拦：用户的流程是"发书给 Claude → 自动去广告、修注释、建目录 → 选封面 → Claude 说好了 → 用户点同步"。
不拦的话，书一入库就会被送去 Kindle，之后每改一次（整理、换封面）Kindle 上的文件就被换一次，阅读位置会挪。

怎么拦（都是确定的规则）：
  · 投喂脚本每收一个 Telegram 收件夹里的文件，就在 intake.json 里记一笔（文件名、时间、当时书库里最大的书号）
  · 之后书库里新出现的、书号更大的书，认作这个文件变成的书：文件被书库收走 1 分钟后，书名出现在文件名里的认领；对不上名字的，
    候选连续 3 分钟没变、只有一本就认领，有几本就都拦着等人指定（claim）
  · 导出脚本对"被认领、还没放行"的书跳过不送；文件刚交给书库、还没认出是哪本时，所有新书号都先不送
  · 兜底：记下之后 12 小时没人放行就自动放行；交给书库 30 分钟还没出现新书（比如书库判定重复没收）就不再拦别的书
  只影响"还没送过 Kindle 的新书"；搜索机器人下载的书不经过这里，照旧自动整理后直接送。

用法：
  ebook_intake.py status [--json]        没放行的书：书号、书名、整理结果、还需要人看的地方
  ebook_intake.py wait 文件名的一部分 [秒]  等这个文件变成的书整理完（默认最多等 600 秒），输出同 status --json 的一条
  ebook_intake.py claim 文件名的一部分 书号  认不出是哪本时由人指定
  ebook_intake.py release 书号           放行：下一分钟导出脚本就把它送进 Kindle同步
  ebook_intake.py exported 书号 [秒]     等它出现在 Kindle同步 里，输出文件名和大小"""
import contextlib, fcntl, json, os, re, sqlite3, sys, time

H = "/volume1/homes/JamesNolan17"
LIB = H + "/Books/书库"
STATE = H + "/nas-admin/state/kindle/intake.json"
AUTOFIX = H + "/nas-admin/state/ebook-autofix.json"
EXPORTED = H + "/nas-admin/state/kindle/exported.json"
SYNC = H + "/Books/Kindle同步"
INGEST = H + "/Books/新书丢这里"
SETTLE = 60                   # 文件被书库收走后先等这么多秒，再按书名认领（让同一批的新书都露面）
GRACE = 180                   # 书名对不上文件名的书：候选名单连续这么多秒没变，才按"只有一本没主的新书"认领
HOLD_MAX = 12 * 3600          # 等放行最多 12 小时，过了自动放行（Claude 不在线时书不会一直卡着）
RESOLVE_MAX = 30 * 60         # 文件被书库收走 30 分钟还没认出是哪本：不再拦着别的新书
KEEP = 30 * 86400             # 记录保留 30 天
BUSY = ("converting",)        # 整理还没出结果的状态
FAILED = ("no-epub", "check-failed", "verify-failed", "replace-failed", "fix-failed")


@contextlib.contextmanager
def locked():
    """改 intake.json 的整个"读 → 改 → 写"过程要在这把锁里（投喂脚本和命令行会同时用它）。"""
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    fh = open(STATE + ".lock", "w")
    try:
        fcntl.flock(fh, fcntl.LOCK_EX); yield
    finally:
        try: fcntl.flock(fh, fcntl.LOCK_UN)
        finally: fh.close()


def load():
    try:
        d = json.load(open(STATE, encoding="utf-8"))
        if isinstance(d, dict) and isinstance(d.get("entries"), list): return d
    except Exception:
        pass
    return {"entries": []}


def save(d):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    tmp = "%s.%d.tmp" % (STATE, os.getpid())
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(d, fh, ensure_ascii=False, indent=1); fh.flush(); os.fsync(fh.fileno())
    os.replace(tmp, STATE)


def lib_books():
    """[{id, title, authors, path, formats}]，按书号从小到大；读不到书库返回 None。"""
    try:
        c = sqlite3.connect("file:%s/metadata.db?mode=ro" % LIB, uri=True, timeout=10)
        rows = c.execute("select b.id, b.title, b.path, (select group_concat(a.name, ' & ') from authors a join books_authors_link l on l.author=a.id where l.book=b.id),"
                         " (select group_concat(d.format, ',') from data d where d.book=b.id) from books b order by b.id").fetchall()
        c.close()
    except Exception:
        return None
    return [{"id": i, "title": t or "", "path": p or "", "authors": (a or "").replace("|", ","), "formats": sorted((f or "").split(",")) if f else []} for i, t, p, a, f in rows]


def exported_ids():
    """已经送过 Kindle 的书号（它们不会再被认领）。"""
    try: st = json.load(open(EXPORTED, encoding="utf-8"))
    except Exception: return set()
    out = set()
    for rel in st:
        m = re.search(r"\((\d+)\)$", os.path.dirname(rel))
        if m: out.add(int(m.group(1)))
    return out


def norm(s):
    return "".join(ch for ch in s.lower() if ch.isalnum())


def open_entry(e):
    """这条记录还在等认领吗（没认出书号，也没放弃）。"""
    return not e.get("book") and not e.get("gave_up")


def record(name, now=None, books=None):
    """投喂脚本收进一个 Telegram 文件时调用（在把文件交给书库之前）。books 只在测试里传。
    返回 False = 读不到书库、没记成（调用方这一轮先别把文件交出去）。"""
    now = time.time() if now is None else now
    books = lib_books() if books is None else books
    if books is None: return False
    with locked():
        d = load()
        d["entries"] = [e for e in d["entries"] if now - e.get("at", 0) < KEEP]
        # 同名文件刚记过、还没见它被书库收走（上一轮没交成，或书库还没处理）：就是同一次，不重复记
        if any(open_entry(e) and e["file"] == name and not e.get("gone_at") and now - e["at"] < RESOLVE_MAX for e in d["entries"]):
            return True
        d["entries"].append({"file": name, "at": now, "since_id": max([b["id"] for b in books] or [0]), "book": None, "released": None})
        save(d)
    return True


def unrecord(name):
    """刚记了一笔，但文件没能交给书库（拷贝或改名失败）：把那一笔撤掉，免得它去认领别的新书。"""
    with locked():
        d = load()
        for i in range(len(d["entries"]) - 1, -1, -1):
            e = d["entries"][i]
            if open_entry(e) and e["file"] == name and not e.get("cands"):
                del d["entries"][i]; save(d); return True
    return False


def resolve(d, books, now=None, skip=None):
    """给还没认出书号的记录认领新书。返回有没有变化。skip = 不参与认领的书号（已经送过 Kindle 的）。
    规则（宁可多拦一会儿，不认错）。认领之前，所有比它新的、没主的书号都被拦着，所以等一等没有代价：
      0. 文件还躺在书库的入库目录里：什么都不认（书库还没处理它）。看到文件被收走的那一刻记下来（gone_at）。
      1. 书名：文件被收走满 1 分钟后，新书的书名出现在文件名里 → 认领（几本都符合取书名最长的）。所有记录先过这一步。
      2. 书名对不上的：文件被收走后，候选名单连续 3 分钟没有变化——只有一本就认领它；有几本就都先拦着（记在 cands 里），等人用 claim 指定。
         文件被收走满 30 分钟后候选名单不再增加（之后来的书和它无关）。
      3. 文件被收走满 30 分钟还没有任何候选：放弃这条记录，不再拦别的新书。文件一直躺在入库目录里（书库停了）时不放弃。"""
    now = time.time() if now is None else now
    skip = skip or set()
    claimed = set(e["book"] for e in d["entries"] if e.get("book"))
    before = json.dumps(d["entries"], sort_keys=True, ensure_ascii=False)
    todo = sorted((e for e in d["entries"] if open_entry(e)), key=lambda e: e["at"])
    cands = lambda e: [b for b in books if b["id"] > e["since_id"] and b["id"] not in claimed and b["id"] not in skip]
    take = lambda e, b: (e.update(book=b["id"], title=b["title"]), e.pop("cands", None), e.pop("seen", None), e.pop("seen_at", None), claimed.add(b["id"]))
    for e in todo:                                                             # 0. 文件还在入库目录里吗
        if os.path.exists(os.path.join(INGEST, e["file"])): e.pop("gone_at", None)
        elif not e.get("gone_at"): e["gone_at"] = now if now - e["at"] < RESOLVE_MAX else e["at"]      # 很久以后才第一次来看：当它早就被收走了
    for e in todo:                                                             # 1. 书名
        if not e.get("gone_at") or now - e["gone_at"] < SETTLE: continue
        fname = norm(e["file"])
        named = [b for b in cands(e) if len(norm(b["title"])) >= 2 and norm(b["title"]) in fname]
        if named: take(e, max(named, key=lambda b: (len(norm(b["title"])), -b["id"])))
    for e in todo:                                                             # 2. 书名对不上的
        if e.get("book") or not e.get("gone_at"): continue
        old_enough = now - e["gone_at"] >= RESOLVE_MAX
        if old_enough:                                                         # 文件收走已满 30 分钟：名单只减不增（之前没有候选的就是没有）
            ids = [i for i in (e.get("cands") or e.get("seen") or []) if i not in claimed and i not in skip and any(b["id"] == i for b in books)]
        else:
            ids = [b["id"] for b in cands(e)]
        if not ids:
            e.pop("cands", None); e.pop("seen", None); e.pop("seen_at", None)
            if old_enough: e["gave_up"] = True                                 # 3. 放弃
            continue
        if e.get("seen") != ids: e["seen"] = ids; e["seen_at"] = now
        if now - e["seen_at"] < GRACE and not e.get("cands"): continue         # 名单还在变：再等等（这期间它们都被下限拦着）
        if len(ids) == 1 and now - e["seen_at"] >= GRACE: take(e, next(b for b in books if b["id"] == ids[0]))
        else: e["cands"] = ids
    return json.dumps(d["entries"], sort_keys=True, ensure_ascii=False) != before


def held(d, now=None):
    """返回 (被拦的书号集合, 下限)。下限不是 None 时：书号大于它、又没被任何记录认领的新书也先拦着（文件刚交给书库，还不知道是哪本）。"""
    now = time.time() if now is None else now
    ids = set(e["book"] for e in d["entries"] if e.get("book") and not e.get("released") and now - e["at"] < HOLD_MAX)
    for e in d["entries"]:
        if open_entry(e) and now - e["at"] < HOLD_MAX: ids.update(e.get("cands") or [])       # 认不出是哪本的几个候选：都先拦着
    # 下限：文件还没被书库收走、或收走不到 30 分钟的记录（最多拦到记下后 12 小时）
    young = [e["since_id"] for e in d["entries"] if open_entry(e) and now - e["at"] < HOLD_MAX and (not e.get("gone_at") or now - e["gone_at"] < RESOLVE_MAX)]
    return ids, (min(young) if young else None)


def refresh(now=None, books=None):
    """读记录 → 认领 → 有变化就存。返回 (记录, 书库清单或 None)。读书库放在锁外面（书库忙的时候可能要等几秒）。"""
    if books is None:
        if not load()["entries"]: return {"entries": []}, None      # 没有任何记录：不用去读书库
        books = lib_books()
    with locked():
        d = load()
        if books is not None and d["entries"] and resolve(d, books, now, exported_ids()):
            try: save(d)
            except OSError: pass                        # 存不了盘（比如盘满）：这一次照内存里的结果判断，照样拦
    return d, books


def is_held(bid, now=None, books=None):
    """导出脚本用：这本书现在该不该先不送。出任何错都返回 False（不拦）。"""
    try:
        d, books = refresh(now, books)
        if not d["entries"]: return False
        ids, floor = held(d, now)
        if bid in ids: return True
        claimed = set(e["book"] for e in d["entries"] if e.get("book"))
        return floor is not None and bid > floor and bid not in claimed and bid not in exported_ids()
    except Exception:
        return False


def needs(fix, book):
    """这本书还有什么要人看的（给 Claude 看的提示，中文短句列表）。fix = 自动整理的状态记录。"""
    out = []
    if fix is None: return ["自动整理还没检查到它"]
    r = fix.get("result")
    if r in BUSY: return ["书库正在把它转成 EPUB"]
    if r in FAILED: out.append("自动整理没做成：%s %s" % (r, fix.get("error") or ""))
    toc = fix.get("toc") or ""
    m = re.search(r"已经有目录（(\d+) 条）", toc)
    if m and int(m.group(1)) <= 2: out.append("目录只有 %s 条" % m.group(1))
    if toc.startswith("重建目录") and "重建目录" not in (fix.get("did") or ""): out.append("目录没有建成（正文里的标题不到 3 个）：%s" % toc)
    if toc.startswith("正文里找不到足够的大标题"): out.append("没有目录，正文里也没有标题标签：要看全文列篇名清单，用 ebook_chapters_from_titles.py")
    un = (fix.get("notes") or {}).get("unmatched", 0)
    if un: out.append("有 %d 条注释没配上弹出式脚注" % un)
    if book is not None and "AZW3" not in book["formats"]: out.append("书库里没有 AZW3（现有：%s），送不到 Kindle 的原生阅读器" % "/".join(book["formats"]))
    return out


def describe(e, books, fixes, now):
    b = next((x for x in (books or []) if x["id"] == e.get("book")), None)
    fix = fixes.get(str(e["book"])) if e.get("book") else None
    info = {"file": e["file"], "received": time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(e["at"])), "book": e.get("book"), "released": bool(e.get("released")),
            "auto_release_in_min": max(0, int((e["at"] + HOLD_MAX - now) / 60))}
    if not e.get("book"):
        if e.get("cands"):
            names = dict((x["id"], x["title"]) for x in (books or []))
            info["candidates"] = [{"book": i, "title": names.get(i, "?")} for i in e["cands"]]
            info["state"] = "认不出是哪本（书名和文件名对不上），这几本都先拦着：%s。看准了用 claim 指定" % "、".join("%d《%s》" % (i, names.get(i, "?")) for i in e["cands"])
        else:
            info["state"] = "书库里还没出现对应的新书" + ("（超过 30 分钟：可能被书库判定重复或格式不收，已不再拦别的书）" if e.get("gave_up") else "")
        return info
    if b is None:
        info["state"] = "书号 %s 已不在书库里" % e["book"]; return info
    info.update(title=b["title"], authors=b["authors"], formats=b["formats"])
    cover = os.path.join(LIB, b["path"], "cover.jpg")
    info["cover_bytes"] = os.path.getsize(cover) if os.path.exists(cover) else 0
    if fix:
        info["autofix"] = {"result": fix.get("result"), "did": fix.get("did"), "toc": fix.get("toc"), "ads": ((fix.get("notes") or {}).get("ads") or {}).get("blocks"),
                           "ad_samples": ((fix.get("notes") or {}).get("ads") or {}).get("samples"), "footnotes": (fix.get("notes") or {}).get("linked"), "original": fix.get("original")}
    info["ready"] = bool(fix) and fix.get("result") not in BUSY
    info["needs"] = needs(fix, b)
    return info


def fixes():
    try: return json.load(open(AUTOFIX, encoding="utf-8"))
    except Exception: return {}


def status(now=None):
    now = time.time() if now is None else now
    d, books = refresh(now)
    fx = fixes()
    return [describe(e, books, fx, now) for e in d["entries"] if not e.get("released") and now - e["at"] < HOLD_MAX]


def release(bid, now=None):
    """返回 True = 放行了；False = 它不在待放行记录里；None = 读不到书库，没法确认（没改任何东西）；
    "cand" = 它只是某条记录的候选之一，还没认定（先用 claim 指定）。"""
    now = time.time() if now is None else now
    books = lib_books()
    if books is None: return None
    with locked():
        d = load(); resolve(d, books, now, exported_ids())
        hit = [e for e in d["entries"] if e.get("book") == bid]
        for e in hit:
            if not e.get("released"): e["released"] = now
        save(d)
        if not hit and any(open_entry(e) and bid in (e.get("cands") or []) for e in d["entries"]): return "cand"
    return bool(hit)


def claim(pattern, bid, now=None):
    """人工指定：文件名里带 pattern 的那条还没认出书号的记录，就是书号 bid。返回说明文字。"""
    books = lib_books()
    if books is None: return "读不到书库，没改"
    b = next((x for x in books if x["id"] == bid), None)
    if b is None: return "书库里没有书号 %d" % bid
    with locked():
        d = load()
        if any(e.get("book") == bid for e in d["entries"]): return "书号 %d 已经被另一条记录认领了" % bid
        hits = [e for e in d["entries"] if not e.get("book") and pattern in e["file"]]
        if not hits: return "没有文件名里带「%s」、又还没认出书号的记录" % pattern
        e = hits[-1]; e["book"] = bid; e["title"] = b["title"]
        for k in ("cands", "gave_up", "seen", "seen_at"): e.pop(k, None)
        save(d)
    return "好：%s → 书号 %d《%s》" % (e["file"], bid, b["title"])


def exported_file(bid):
    """这本书在 Kindle同步 里的文件（名字, 大小）；还没送就返回 None。"""
    try: st = json.load(open(EXPORTED, encoding="utf-8"))
    except Exception: return None
    for rel, name in st.items():
        if re.search(r"\((%d)\)$" % bid, os.path.dirname(rel)):
            p = os.path.join(SYNC, name)
            src = os.path.join(LIB, rel)
            if os.path.exists(p) and os.path.exists(src) and os.path.samefile(p, src): return name, os.path.getsize(p)
    return None


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["status"]:
        st = status()
        if "--json" in a: print(json.dumps(st, ensure_ascii=False, indent=1))
        elif not st: print("没有等放行的书")
        else:
            for s in st:
                print("· %s  ←  %s（%s 收到，%d 分钟后自动放行）" % ("书号 %s《%s》%s" % (s["book"], s.get("title", "?"), s.get("authors", "")) if s.get("book") else "（还没认出书号）", s["file"], s["received"], s["auto_release_in_min"]))
                if s.get("state"): print("    %s" % s["state"])
                if s.get("autofix"): print("    整理：%s%s；目录：%s" % (s["autofix"]["result"], "（%s）" % s["autofix"]["did"] if s["autofix"].get("did") else "", s["autofix"].get("toc")))
                for n in s.get("needs", []): print("    要看：%s" % n)
    elif a[:1] == ["wait"] and len(a) >= 2:
        limit = int(a[2]) if len(a) > 2 else 600; t0 = time.time(); last = None
        while True:
            hits = [s for s in status() if a[1] in s["file"]]
            last = hits[-1] if hits else None
            if last and last.get("ready"): print(json.dumps(last, ensure_ascii=False, indent=1)); sys.exit(0)
            if last and last.get("candidates"): print(json.dumps(last, ensure_ascii=False, indent=1)); sys.exit(3)      # 认不出是哪本：等人 claim，不用再等
            if time.time() - t0 > limit: print(json.dumps(last or {"state": "没有文件名里带「%s」的待放行记录" % a[1]}, ensure_ascii=False, indent=1)); sys.exit(1)
            time.sleep(5)
    elif a[:1] == ["release"] and len(a) == 2:
        ok = release(int(a[1]))
        print("读不到书库，没法确认，什么都没改；稍后再试" if ok is None else "书号 %s 还只是候选之一、没认定是哪个文件的书：先用 claim 指定，再放行" % a[1] if ok == "cand"
              else "已放行书号 %s，一分钟内送进 Kindle同步" % a[1] if ok else "书号 %s 不在待放行记录里（它本来就没被拦）" % a[1])
    elif a[:1] == ["claim"] and len(a) == 3:
        print(claim(a[1], int(a[2])))
    elif a[:1] == ["exported"] and len(a) >= 2:
        limit = int(a[2]) if len(a) > 2 else 240; t0 = time.time()
        while True:
            r = exported_file(int(a[1]))
            if r: print("已在 Kindle同步：%s（%d 字节）" % r); sys.exit(0)
            if time.time() - t0 > limit: print("等了 %d 秒，书号 %s 还没出现在 Kindle同步" % (limit, a[1])); sys.exit(1)
            time.sleep(5)
    else:
        print(__doc__); sys.exit(2)
