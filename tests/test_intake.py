#!/usr/bin/env python3
"""用户发来的书"放行前不送 Kindle"（步骤 582）的离线测试：python3 tests/test_intake.py
覆盖：intake.py 本身、feed_gen.py 的收书 / 导出接上它之后的行为、autofix.py 里"没有 EPUB 先请书库转"的每一步、建目录"只有 1 条当作没有"。"""
import importlib.util, json, os, sqlite3, sys, tempfile, time, zipfile
here = os.path.dirname(os.path.abspath(__file__))
def load(name, rel):
    spec = importlib.util.spec_from_file_location(name, os.path.join(here, rel)); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
it = load("ebook_intake", "../ebook/intake.py"); sys.modules["ebook_intake"] = it          # 投喂脚本在 NAS 上是按这个名字 import 的
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1

T = tempfile.mkdtemp()
LIB = T + "/Books/书库"; SYNC = T + "/Books/Kindle同步"; ST = T + "/nas-admin/state"
for d in (LIB, SYNC, ST + "/kindle", T + "/nas-admin/kindle-feed", T + "/Books/新书丢这里"): os.makedirs(d)
it.H = T; it.LIB = LIB; it.STATE = ST + "/kindle/intake.json"; it.AUTOFIX = ST + "/ebook-autofix.json"; it.EXPORTED = ST + "/kindle/exported.json"; it.SYNC = SYNC

db = sqlite3.connect(LIB + "/metadata.db")
db.executescript("create table books(id integer primary key, title text, path text, has_cover int default 0);"
                 "create table authors(id integer primary key, name text); create table books_authors_link(book int, author int);"
                 "create table data(id integer primary key, book int, format text, name text);")
def add_book(bid, title, author, fmts, size=20000):
    path = "%s/%s (%d)" % (author, title, bid); os.makedirs(os.path.join(LIB, path))
    db.execute("insert into books(id,title,path) values(?,?,?)", (bid, title, path))
    db.execute("insert into authors(id,name) values(?,?)", (bid, author)); db.execute("insert into books_authors_link values(?,?)", (bid, bid))
    for f in fmts:
        db.execute("insert into data(book,format,name) values(?,?,?)", (bid, f, title))
        open(os.path.join(LIB, path, "%s.%s" % (title, f.lower())), "wb").write(b"x" * size)
    db.commit(); return path
def set_fix(d): json.dump(d, open(it.AUTOFIX, "w", encoding="utf-8"), ensure_ascii=False)
old = time.time() - 3600
for bid, t in ((4, "百年孤独"), (5, "1Q84")):
    p = add_book(bid, t, "作者", ["AZW3", "EPUB"])
    for f in os.listdir(os.path.join(LIB, p)): os.utime(os.path.join(LIB, p, f), (old, old))
set_fix({"4": {"result": "clean"}, "5": {"result": "clean"}})

# ---- intake.py 本身
INGEST = T + "/Books/新书丢这里"; it.INGEST = INGEST
now = 1000000.0
def reset(): it.save({"entries": []})
eq(it.is_held(4, now=now), False, "没有任何记录：什么都不拦")
eq(it.record("《撒哈拉的故事》_qinkan.net.mobi", now=now), True, "记一笔")
d = it.load(); eq((d["entries"][0]["since_id"], d["entries"][0]["book"]), (5, None), "记下当时最大的书号 5，还不知道是哪本")
open(INGEST + "/《撒哈拉的故事》_qinkan.net.mobi", "w").write("x")
eq(it.record("《撒哈拉的故事》_qinkan.net.mobi", now=now + 60), True, "同一个文件一分钟后又来记（上一轮没交成）"); eq(len(it.load()["entries"]), 1, "不重复记")
eq(it.is_held(5, now=now + 10), False, "已有的书（书号不比 5 大）不拦")
eq(it.is_held(6, now=now + 10), True, "文件刚交给书库：之后出现的任何新书号先拦着")
add_book(6, "别的书", "某人", ["AZW3"]); add_book(7, "撒哈拉的故事", "三毛", ["AZW3"])
eq((it.is_held(7, now=now + 500), it.load()["entries"][0]["book"]), (True, None), "文件还躺在入库目录里（书库没处理完）：哪本都不认，新书都先拦着")
os.remove(INGEST + "/《撒哈拉的故事》_qinkan.net.mobi")
eq((it.is_held(7, now=now + 510), it.is_held(6, now=now + 510), it.load()["entries"][0]["book"]), (True, True, None), "文件刚被收走：先等 1 分钟让同一批新书都露面，这期间都拦着")
eq(it.is_held(7, now=now + 575), True, "满 1 分钟：书名出现在文件名里的那本被认领、拦住")
eq(it.load()["entries"][0]["book"], 7, "认领的是 7 而不是书号更小的 6（审查意见 2）")
eq(it.is_held(6, now=now + 575), False, "认领之后，同时出现的别的书不拦")
eq(it.is_held(7, now=now + it.HOLD_MAX + 1), False, "12 小时没人放行：自动放行")
set_fix({"4": {"result": "clean"}, "7": {"result": "converting", "since": now}})
s = it.status(now=now + 600)
eq((len(s), s[0]["book"], s[0]["title"], s[0]["ready"], s[0]["needs"]), (1, 7, "撒哈拉的故事", False, ["书库正在把它转成 EPUB"]), "状态：正在转 EPUB，还没好")
set_fix({"7": {"result": "clean", "toc": "正文里找不到足够的大标题（0 个），不动", "notes": {"linked": 0, "unmatched": 2, "ads": {"blocks": 0, "pages": [], "samples": []}}}})
s = it.status(now=now + 660)[0]
eq((s["ready"], len(s["needs"])), (True, 2), "整理完了；提示两件要看的事（没目录、有注释没配上）")
eq("篇名清单" in s["needs"][0] and "2 条注释" in s["needs"][1], True, "提示写明要做什么")
eq(it.needs({"result": "fixed", "did": "重建目录", "toc": "重建目录：14 条（顶层 14）", "notes": {"unmatched": 0}}, {"formats": ["AZW3", "EPUB"]}), [], "整理好的书：没有要看的")
eq(it.needs({"result": "clean", "toc": "已经有目录（2 条），不动"}, {"formats": ["AZW3", "EPUB"]}), ["目录只有 2 条"], "只有两条目录：提示")
eq(len(it.needs({"result": "clean", "toc": "重建目录：2 条（顶层 2）"}, {"formats": ["AZW3", "EPUB"]})), 1, "标题只有 2 个、目录其实没建：提示（审查意见）")
eq(it.needs({"result": "no-epub", "error": "发起转 EPUB 失败：登录书库失败"}, {"formats": ["PDF"]})[0].startswith("自动整理没做成：no-epub"), True, "整理失败：提示")
eq(it.needs(None, None), ["自动整理还没检查到它"], "还没检查")
eq(it.release(99, now=now + 670), False, "放行一本没被拦的书：说明它不在记录里")
eq(it.release(7, now=now + 670), True, "放行 7")
eq((it.is_held(7, now=now + 680), it.status(now=now + 680)), (False, []), "放行后不拦，也不再出现在待办里")

# 书名里有别的书名：用户发《活着为了讲述》，同时机器人下了一本《活着》先入库（复审意见 C）
reset(); it.record("活着为了讲述.epub", now=now); p8 = add_book(8, "活着", "余华", ["AZW3"])
eq((it.is_held(8, now=now + 10), it.load()["entries"][0]["book"]), (True, None), "《活着》先出现：不马上认（虽然它的名字在文件名里）")
add_book(9, "活着为了讲述", "马尔克斯", ["AZW3"])
eq((it.is_held(9, now=now + 75), it.load()["entries"][0]["book"], it.is_held(8, now=now + 75)), (True, 9, False), "等一分钟后两本都在：认书名最长的那本，《活着》不拦")
# 书名和文件名对不上：候选名单 3 分钟不变、只有一本才认
reset(); it.record("download_12345.epub", now=now)
open(INGEST + "/download_12345.epub", "w").write("x"); add_book(10, "完全不相干的书名", "某人", ["AZW3"])
eq((it.is_held(10, now=now + 300), it.load()["entries"][0]["book"]), (True, None), "文件还在入库目录里：不认领，新书先拦着")
os.remove(INGEST + "/download_12345.epub")
eq((it.is_held(10, now=now + 310), it.is_held(10, now=now + 400), it.load()["entries"][0]["book"]), (True, True, None), "文件收走后候选才稳定了 90 秒：仍不认领，继续拦着")
eq((it.is_held(10, now=now + 500), it.load()["entries"][0]["book"]), (True, 10), "候选 3 分钟没变、只有一本没主的新书：认领")
# 先来一本不相干的、3 分钟内又来一本：名单变了要重新等，最后两本都拦着等人指定（复审意见 B：不依赖书库收文件和登记书的先后）
reset(); it.record("aaa.epub", now=now); add_book(11, "甲书", "某人", ["AZW3"])
eq((it.is_held(11, now=now + 100), it.is_held(11, now=now + 200)), (True, True), "只有甲书、稳定了 100 秒：还不认")
add_book(12, "乙书", "某人", ["AZW3"])
eq((it.is_held(11, now=now + 290), it.is_held(12, now=now + 290), it.load()["entries"][0]["book"]), (True, True, None), "又来了乙书：名单变了，重新计时，两本都拦着")
eq((it.is_held(11, now=now + 480), it.is_held(12, now=now + 480)), (True, True), "名单 3 分钟没变、有两本：两本都拦着")
e = it.load()["entries"][0]; eq((e["book"], e["cands"]), (None, [11, 12]), "记成候选，不乱认")
st = it.status(now=now + 490)[0]; eq(([c["book"] for c in st["candidates"]], "claim" in st["state"]), ([11, 12], True), "状态里列出候选，并说明用 claim 指定")
eq(it.release(11), "cand", "候选还没认定就放行：提示先 claim")
add_book(13, "两小时后机器人下的书", "某人", ["AZW3"])
eq((it.is_held(11, now=now + 7200), it.is_held(13, now=now + 7200), it.load()["entries"][0]["cands"]), (True, False, [11, 12]), "两小时后来的书：不进候选、不被拦（复审意见 A）；原来两本候选继续拦着")
eq(it.is_held(11, now=now + it.HOLD_MAX + 1), False, "候选最多拦 12 小时")
eq(it.claim("aaa", 12).startswith("好："), True, "人工指定是 12")
eq((it.is_held(12, now=now + 7300), it.is_held(11, now=now + 7300)), (True, False), "指定后：12 等放行，11 不再被拦")
eq("已经被另一条记录认领" in it.claim("aaa", 12), True, "同一本不能认领两次")
# 书库没收（重复 / 格式不认）：文件收走 30 分钟后放弃，之后来的书不会被它认走（审查意见 3）
reset(); it.record("重复的书.epub", now=now)
eq(it.is_held(14, now=now + 100), True, "头 30 分钟：新书号先拦着")
eq((it.is_held(14, now=now + 100 + it.RESOLVE_MAX + 1), it.load()["entries"][0].get("gave_up")), (False, True), "收走 30 分钟没有任何候选：放弃这条记录")
add_book(14, "更晚的书", "某人", ["AZW3"])
eq((it.is_held(14, now=now + 9000), it.load()["entries"][0]["book"]), (False, None), "之后出现的书不会被这条旧记录认走、不会被拦")
eq("已不再拦别的书" in it.status(now=now + 9000)[0]["state"], True, "状态里说明这条没对上")
# 记了一笔之后很久都没人来看（没有新书），5 小时后来了一本不相干的书：旧记录直接放弃，不去认它
reset(); it.record("没人管的.epub", now=now); add_book(15, "五小时后的书", "某人", ["AZW3"])
eq((it.is_held(15, now=now + 18000), it.is_held(15, now=now + 18300), it.load()["entries"][0].get("gave_up"), it.load()["entries"][0]["book"]), (False, False, True, None), "很久以后才第一次来看：当作文件早被收走，直接放弃，不认 5 小时后的书")
# 文件在入库目录里躺了 40 分钟（书库停了）：不放弃，书出现后照样拦、照样认（复审意见）
reset(); it.record("慢慢来.epub", now=now); open(INGEST + "/慢慢来.epub", "w").write("x")
eq((it.is_held(16, now=now + 2400), it.load()["entries"][0].get("gave_up")), (True, None), "文件 40 分钟还没被收走：不放弃，新书号照样拦着")
os.remove(INGEST + "/慢慢来.epub"); add_book(16, "慢慢来", "某人", ["AZW3"])
eq((it.is_held(16, now=now + 2500), it.is_held(16, now=now + 2570), it.load()["entries"][0]["book"]), (True, True, 16), "书库恢复后：照常认领、拦住")
# 交书失败时撤销记录
reset(); it.record("没交成.epub", now=now); eq((it.unrecord("没交成.epub"), it.load()["entries"]), (True, []), "撤销刚记的一笔")
eq(it.unrecord("没交成.epub"), False, "没有可撤的：返回 False")
# 已经送过 Kindle 的书不会被认领
reset(); json.dump({"某人/甲书 (11)/甲书.azw3": "甲书.azw3"}, open(it.EXPORTED, "w", encoding="utf-8"), ensure_ascii=False)
it.record("甲书.epub", now=now - 1); it.save({"entries": [dict(it.load()["entries"][0], since_id=8)]})
it.is_held(11, now=now + 10)
eq((it.is_held(11, now=now + 200), it.load()["entries"][0]["book"]), (False, None), "书名对得上但已经送过 Kindle 的 11：不认领、不拦")
os.remove(it.EXPORTED)
# 并发：两个进程同时改记录，谁的都不丢（审查意见 4）
reset()
import multiprocessing
def worker(k):
    for i in range(15): it.record("并发-%d-%d.epub" % (k, i), now=now + i, books=[{"id": 5, "title": "x", "path": "", "authors": "", "formats": []}])
ps = [multiprocessing.Process(target=worker, args=(k,)) for k in range(4)]
[p_.start() for p_ in ps]; [p_.join() for p_ in ps]
eq(len(it.load()["entries"]), 60, "4 个进程各记 15 笔：60 笔都在")
eq([f for f in os.listdir(os.path.dirname(it.STATE)) if f.endswith(".tmp")], [], "没留下临时文件")
# 读不到书库
reset(); real_lib = it.LIB; it.LIB = T + "/没有这个目录"
eq((it.record("x.epub", now=now), it.load()["entries"]), (False, []), "读不到书库：不记，返回 False（调用方这一轮先不交书）")
it.LIB = real_lib; it.record("x.epub", now=now); it.LIB = T + "/没有这个目录"
eq(it.is_held(50, now=now + 5), True, "已有记录、书库一时读不到：新书号照样先拦着")
eq(it.release(50), None, "读不到书库时放行：说明没法确认，不乱改")
it.LIB = real_lib
open(it.STATE, "w").write("{坏的"); eq((it.load(), it.is_held(8)), ({"entries": []}, False), "记录文件坏了：当作没有记录，不拦")
reset()

# ---- feed_gen.py：收书时记一笔，导出时先拦着
g = load("feed_gen", "../server/feed_gen.py")
g.H = T; g.FEED = T + "/nas-admin/kindle-feed"; g.BOOKS = SYNC
inbox = T + "/nas-admin/agent/work/inbox"; os.makedirs(inbox)
def send(name, age=120):
    f = inbox + "/20261127-015819-7306-" + name; open(f, "wb").write(b"m" * 9000); os.utime(f, (time.time() - age, time.time() - age))
# 读不到书库时：不记、也不把文件交出去，下一轮再试（审查意见 5）
send("《新书》_site.mobi"); it.LIB = T + "/没有这个目录"
eq((g.import_books(), os.path.exists(INGEST + "/《新书》_site.mobi"), it.load()["entries"]), (0, False, []), "读不到书库：这一轮不收、不交给书库")
it.LIB = real_lib
# 记录一定发生在交给书库之前：把"记一笔"换成会检查入库目录的替身
seen = []
real_record = it.record
def spy(name, *a, **k): seen.append(os.path.exists(INGEST + "/" + name)); return real_record(name, *a, **k)
it.record = spy
eq(g.import_books(), 1, "收进一个 Telegram 文件"); it.record = real_record
eq(seen, [False], "记一笔的那一刻，文件还没出现在书库的入库目录里（先记后交）")
e = it.load()["entries"]; eq((len(e), e[0]["file"], e[0]["since_id"]), (1, "《新书》_site.mobi", 16), "待放行记录里有一笔，记着当时最大的书号")
eq(os.path.exists(INGEST + "/《新书》_site.mobi"), True, "文件交给了书库的入库目录")
eq((g.import_books(), len(it.load()["entries"])), (0, 1), "再跑一轮：不重复收、不重复记")
os.remove(INGEST + "/《新书》_site.mobi")                      # 书库把文件收走了
old_books = dict((str(i), {"result": "clean"}) for i in range(4, 17))
it.SETTLE = 0                                                    # 这一段用真实时钟跑导出脚本，不等"文件收走后先等 1 分钟"
for dp, dn, fn in os.walk(LIB):
    for f in fn: os.utime(os.path.join(dp, f), (old, old))
# 搜索机器人下的书（不是用户发的）正在转 EPUB：没人拦它，但"正在转"不算检查过，不能送（审查意见 11）
add_book(17, "机器人下的书", "某人", ["AZW3"]); it.save({"entries": []})
set_fix(dict(old_books, **{"17": {"result": "converting", "since": time.time()}})); g.export_books()
eq("机器人下的书.azw3" in os.listdir(SYNC), False, "没被拦的书正在转 EPUB：不送")
eq(len(os.listdir(SYNC)) >= 5, True, "别的检查过的老书照常送")
set_fix(dict(old_books, **{"17": {"result": "clean"}})); g.export_books()
eq("机器人下的书.azw3" in os.listdir(SYNC), True, "转完、检查过：送（它不需要放行）")
# 记了一笔但文件没能交给书库（改名失败）：那一笔要撤掉
send("交不出去.epub"); real_replace = os.replace
def bad_replace(a_, b_):
    if b_.startswith(INGEST): raise OSError("disk full")
    return real_replace(a_, b_)
os.replace = bad_replace
try: n_bad = g.import_books()
finally: os.replace = real_replace
eq((n_bad, [e_["file"] for e_ in it.load()["entries"]]), (0, []), "文件没交成：不算收了，刚记的那一笔也撤掉了")
eq(g.import_books(), 1, "下一轮正常了：收进去"); os.remove(INGEST + "/交不出去.epub"); it.save({"entries": []})
# 用户发的书
it.record("《新书》_site.mobi"); p18 = add_book(18, "新书", "某人", ["AZW3"])
set_fix(dict(old_books, **{"17": {"result": "clean"}, "18": {"result": "fixed"}})); g.export_books()
eq("新书.azw3" in os.listdir(SYNC), False, "用户发的书整理好了但还没放行：不送")
eq(it.exported_file(18), None, "查它送没送：没有")
eq(it.release(18), True, "放行"); g.export_books()
eq("新书.azw3" in os.listdir(SYNC), True, "放行后下一轮就送过去")
eq(it.exported_file(18), ("新书.azw3", 20000), "查得到已送的文件")
# 已经送过的书再被拦也不会撤回
it.save({"entries": [{"file": "x", "at": time.time(), "since_id": 0, "book": 4, "released": None}]}); g.export_books()
eq("百年孤独.azw3" in os.listdir(SYNC), True, "已经在 Kindle同步 里的书不受影响")
it.save({"entries": []})
# 模块装不上时：照常收、照常送，不拦
add_book(19, "又一本", "某人", ["AZW3"]); set_fix(dict(old_books, **{"19": {"result": "clean"}})); it.record("又一本.epub"); send("第二个文件.epub")
real = sys.modules.pop("ebook_intake"); sys.modules["ebook_intake"] = None
try: n_in = g.import_books(); g.export_books()
finally: sys.modules["ebook_intake"] = real
eq("又一本.azw3" in os.listdir(SYNC), True, "待放行模块加载失败：照常送，不卡书")
eq((n_in, os.path.exists(INGEST + "/第二个文件.epub")), (1, True), "待放行模块加载失败：照常收书")
it.save({"entries": []})

# ---- autofix.py：没有 EPUB 的书先请书库转
sys.modules["ebook_toc_from_headings"] = toc = load("ebook_toc_from_headings", "../ebook/toc_from_headings.py")
sys.modules["ebook_footnotes"] = load("ebook_footnotes", "../ebook/footnotes.py"); sys.modules["ebook_declutter"] = load("ebook_declutter", "../ebook/declutter.py")
af = load("ebook_autofix", "../ebook/autofix.py")
calls = []
def fake_ok(bid, src): calls.append((bid, src)); return ""
def fake_bad(bid, src): calls.append((bid, src)); return "登录书库失败"
new, msg = af.no_epub_step(7, "书", {"AZW3": "书"}, None, now, fake_ok)
eq((new["result"], new["since"], new["from"], calls, "已请书库从 AZW3 转一份" in msg), ("converting", now, "AZW3", [(7, "AZW3")], True), "新书只有 AZW3：发起转换，状态 converting")
eq(af.no_epub_step(7, "书", {"AZW3": "书"}, new, now + 60, fake_ok), (None, None), "一分钟后还没出来：继续等，不重复发起")
eq(len(calls), 1, "没有重复发起")
new2, msg2 = af.no_epub_step(7, "书", {"AZW3": "书"}, new, now + af.CONVERT_WAIT + 1, fake_ok)
eq((new2["result"], "超时" in msg2, len(calls)), ("no-epub", True, 1), "15 分钟没转出来：记成 no-epub（放行），不再发起")
new3, msg3 = af.no_epub_step(8, "书", {"MOBI": "书"}, None, now, fake_bad)
eq((new3["result"], "登录书库失败" in new3["error"], calls[-1]), ("no-epub", True, (8, "MOBI")), "发起失败：记 no-epub 并写明原因")
new4, msg4 = af.no_epub_step(9, "书", {"PDF": "书"}, None, now, fake_ok)
eq((new4["result"], len(calls)), ("no-epub", 2), "只有 PDF：不发起转换")
eq(af.no_epub_step(7, "书", {"AZW3": "书", "MOBI": "书"}, None, now, fake_ok)[0]["from"], "AZW3", "AZW3 和 MOBI 都有：用 AZW3")

# main()：新书只有 AZW3 → 发起转换（马上存盘）→ 等 → EPUB 出现 → 照常检查；有要改的先把原来的 AZW3 归档再换（审查意见 6、10、11）
af.LIB = LIB; af.STATE = ST + "/ebook-autofix.json"; af.ARCH = T + "/archive/ebook-originals"; af.BIN = T + "/bin"; os.makedirs(af.BIN)
open(af.BIN + "/ebook_replace_content.py", "w").write("import sys\nopen(%r, 'a').write(' '.join(sys.argv[1:]) + '\\n')\n" % (T + "/replace.log"))
for dp, dn, fn in os.walk(LIB):
    for f in fn: os.utime(os.path.join(dp, f), (old, old))
set_fix(dict((str(i), {"result": "clean"}) for i in range(4, 20)))
p20 = add_book(20, "只有AZW3的书", "某人", ["AZW3"]); os.utime(os.path.join(LIB, p20, "只有AZW3的书.azw3"), (old, old))
conv = []
real_to_epub = af.to_epub
def fake_convert(bid, src): conv.append((bid, src)); return ""
af.no_epub_step.__defaults__ = (fake_convert,)
def run_main(*argv):
    sys.argv = ["ebook_autofix.py"] + list(argv); af.main(); return json.load(open(af.STATE, encoding="utf-8"))
st = run_main()
eq((conv, st["20"]["result"], st["20"]["from"]), ([(20, "AZW3")], "converting", "AZW3"), "第一轮：发起转换，状态 converting 已存盘")
st = run_main(); eq((len(conv), st["20"]["result"]), (1, "converting"), "第二轮 EPUB 还没出来：继续等，不重复发起")
run_main("--dry"); eq(len(conv), 1, "--dry：不发起")
def make_epub(path, ad):
    z = zipfile.ZipFile(path, "w"); z.writestr("mimetype", "application/epub+zip")
    z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="content.opf"/></rootfiles></container>')
    z.writestr("content.opf", '<package><manifest>' + "".join('<item id="c%d" href="c%d.xhtml" media-type="application/xhtml+xml"/>' % (i, i) for i in range(3)) + '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest><spine toc="ncx">' + "".join('<itemref idref="c%d"/>' % i for i in range(3)) + '</spine></package>')
    z.writestr("toc.ncx", '<ncx><head><meta content="1" name="dtb:depth"/></head><navMap>' + "".join('<navPoint id="n%d" playOrder="%d"><navLabel><text>章%d</text></navLabel><content src="c%d.xhtml"/></navPoint>' % (i, i, i, i) for i in range(3)) + '</navMap></ncx>')
    for i in range(3): z.writestr("c%d.xhtml" % i, "<html><body><h1>第 %d 章</h1><p>正文。</p>%s</body></html>" % (i + 1, "<p>更多精彩，更多好书，尽在奇书网—http://Www.qinkan.net</p>" if ad and i == 2 else ""))
    z.close()
make_epub(os.path.join(LIB, p20, "只有AZW3的书.epub"), ad=True); os.utime(os.path.join(LIB, p20, "只有AZW3的书.epub"), (old, old))
db.execute("insert into data(book,format,name) values(20,'EPUB','只有AZW3的书')"); db.commit()
st = run_main()
eq((st["20"]["result"], "去掉广告" in st["20"]["did"], len(conv)), ("fixed", True, 1), "EPUB 出现后：照常检查，发现广告并整理（没有再发起转换）")
arch = sorted(os.listdir(af.ARCH))
eq((len(arch), sum(f.endswith(".epub") for f in arch), sum(f.endswith("-原件.azw3") for f in arch)), (2, 1, 1), "归档了两份：书库转出的 EPUB，和原来那份 AZW3")
eq(open(os.path.join(af.ARCH, [f for f in arch if f.endswith("-原件.azw3")][0]), "rb").read(), b"x" * 20000, "归档的 AZW3 就是原来那份")
eq(open(T + "/replace.log").read().split()[0], "20", "换内容的脚本被调用了一次（书号 20）")
# 一本本来就有 EPUB 的书被整理：不会多归档 AZW3
p21 = add_book(21, "本来就有EPUB", "某人", ["AZW3"]); make_epub(os.path.join(LIB, p21, "本来就有EPUB.epub"), ad=True)
db.execute("insert into data(book,format,name) values(21,'EPUB','本来就有EPUB')"); db.commit()
for f in os.listdir(os.path.join(LIB, p21)): os.utime(os.path.join(LIB, p21, f), (old, old))
st = run_main(); eq((st["21"]["result"], len(os.listdir(af.ARCH))), ("fixed", 3), "本来就有 EPUB 的书：只归档 EPUB 一份")
# 书的文件夹在检查时不见了：不崩，后面的书照常处理
import shutil as _sh
p22 = add_book(22, "文件夹没了", "某人", ["AZW3"]); _sh.rmtree(os.path.join(LIB, p22))
p23 = add_book(23, "排在后面的书", "某人", ["AZW3"]); os.utime(os.path.join(LIB, p23, "排在后面的书.azw3"), (old, old))
st = run_main(); eq((st["23"]["result"], conv[-1]), ("converting", (23, "AZW3")), "前一本的文件夹不见了：不崩，后一本照常发起转换")
# 复审意见 D：转换超时后 EPUB 才出现 / 先查出"不用整理"后来被重查——两条路上原来的 AZW3 也都要归档
def add_epub(bid, path, title, ad):
    make_epub(os.path.join(LIB, path, title + ".epub"), ad=ad); os.utime(os.path.join(LIB, path, title + ".epub"), (old, old))
    if not db.execute("select 1 from data where book=? and format='EPUB'", (bid,)).fetchone(): db.execute("insert into data(book,format,name) values(?,'EPUB',?)", (bid, title)); db.commit()
orig_n = lambda bid: len([f for f in os.listdir(af.ARCH) if f.startswith("%d-" % bid) and "-原件." in f])
p24 = add_book(24, "超时的书", "某人", ["AZW3"]); os.utime(os.path.join(LIB, p24, "超时的书.azw3"), (old, old))
st = run_main(); st["24"]["since"] = time.time() - af.CONVERT_WAIT - 5; json.dump(st, open(af.STATE, "w", encoding="utf-8"), ensure_ascii=False)
st = run_main(); eq((st["24"]["result"], st["24"].get("from")), ("no-epub", "AZW3"), "转换超时：记成 no-epub，但还记得原来是 AZW3")
add_epub(24, p24, "超时的书", ad=True); st = run_main()
eq((st["24"]["result"], orig_n(24)), ("fixed", 1), "超时之后 EPUB 才出现并被整理：原来的 AZW3 照样归档")
p25 = add_book(25, "先干净后重查", "某人", ["AZW3"]); os.utime(os.path.join(LIB, p25, "先干净后重查.azw3"), (old, old))
run_main(); add_epub(25, p25, "先干净后重查", ad=False); st = run_main()
eq((st["25"]["result"], st["25"].get("from"), orig_n(25)), ("clean", "AZW3", 0), "转出来的 EPUB 不用整理：没换内容所以不归档，但继续记着原来是 AZW3")
add_epub(25, p25, "先干净后重查", ad=True); st = run_main("--recheck", "25")
eq((st["25"]["result"], orig_n(25), "from" in st["25"]), ("fixed", 1, False), "后来重查时整理了：这时把原来的 AZW3 归档，标记随之清掉")
st = run_main("--recheck", "25"); eq(orig_n(25), 1, "再重查：不会重复归档")
# 审查意见 10：发起转换后马上存盘——后面的书让主流程崩了也不丢
p26 = add_book(26, "先发起的", "某人", ["AZW3"]); p27 = add_book(27, "让流程崩掉的", "某人", ["AZW3"])
for p_, t_ in ((p26, "先发起的"), (p27, "让流程崩掉的")): os.utime(os.path.join(LIB, p_, t_ + ".azw3"), (old, old))
def crashing(bid, src):
    if bid == 27: raise RuntimeError("模拟崩溃")
    conv.append((bid, src)); return ""
af.no_epub_step.__defaults__ = (crashing,)
try: run_main(); crashed = False
except RuntimeError: crashed = True
eq((crashed, json.load(open(af.STATE, encoding="utf-8")).get("26", {}).get("result")), (True, "converting"), "主流程在后一本书上崩了：前一本\"已发起转换\"已经在盘上")
af.no_epub_step.__defaults__ = (fake_convert,); n_before = len(conv); st = run_main()
eq((len([c_ for c_ in conv[n_before:] if c_[0] == 26]), st["27"]["result"]), (0, "converting"), "再跑：前一本不重复发起，后一本照常")
# --dry 对一本全新的、只有 AZW3 的书：只说会怎么做，不发起、不记状态
p28 = add_book(28, "只看不动", "某人", ["AZW3"]); os.utime(os.path.join(LIB, p28, "只看不动.azw3"), (old, old)); n_before = len(conv)
st = run_main("--dry"); eq((len(conv), "28" in st), (n_before, False), "--dry：不发起转换，也不记状态")
# 检查文件时间的那一刻文件被书库挪走（getmtime 报错）：不崩
real_getmtime = os.path.getmtime
def flaky(path_):
    if "只看不动" in path_: raise FileNotFoundError(path_)
    return real_getmtime(path_)
os.path.getmtime = flaky
try: st = run_main(); survived = True
except OSError: survived = False
finally: os.path.getmtime = real_getmtime
eq((survived, "28" in st), (True, False), "查文件时间时文件不见了：不崩，这本下一轮再看")
af.no_epub_step.__defaults__ = (real_to_epub,)
# to_epub：向书库网页发的请求是对的（书库换成替身）
class FakeResp:
    def __init__(self, body, status=200): self.body, self.status = body, status
    def read(self): return self.body
class FakeOpener:
    def __init__(self): self.calls = []
    def open(self, req, timeout=0):
        if isinstance(req, str): self.calls.append(("GET", req, None)); return FakeResp(b'<input name="csrf_token" value="TOK123">')
        self.calls.append(("POST", req.full_url, req.data.decode())); return FakeResp(b"", 200)
class FakeWeb:
    def __init__(self): self.op = opener
fake_ec = type(sys)("ebook_covers"); fake_ec.CWA = "http://cwa"; fake_ec.Web = FakeWeb; opener = FakeOpener(); sys.modules["ebook_covers"] = fake_ec
eq(af.to_epub(7, "AZW3"), "", "发起成功返回空串")
eq(opener.calls, [("GET", "http://cwa/admin/book/7", None), ("POST", "http://cwa/admin/book/convert/7", "csrf_token=TOK123&book_format_from=AZW3&book_format_to=EPUB")], "先取表单令牌，再向转换接口提交 AZW3 → EPUB")
def boom(): raise SystemExit("登录书库失败：出厂默认密码已经不能用了")
fake_ec.Web = boom
eq("登录书库失败" in af.to_epub(7, "AZW3"), True, "登录不上：返回原因，不抛出去")
del sys.modules["ebook_covers"]

# ---- 建目录：只有 1 条的目录当作没有
def epub(path, navpoints, heads):
    z = zipfile.ZipFile(path, "w"); z.writestr("mimetype", "application/epub+zip")
    z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="content.opf"/></rootfiles></container>')
    items = "".join('<item id="c%d" href="c%d.xhtml" media-type="application/xhtml+xml"/>' % (i, i) for i in range(heads))
    z.writestr("content.opf", '<package><manifest>%s<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest><spine toc="ncx">%s</spine></package>' % (items, "".join('<itemref idref="c%d"/>' % i for i in range(heads))))
    z.writestr("toc.ncx", '<ncx><head><meta content="1" name="dtb:depth"/></head><navMap>%s</navMap></ncx>' % "".join('<navPoint id="n%d" playOrder="%d"><navLabel><text>旧%d</text></navLabel><content src="c0.xhtml"/></navPoint>' % (i, i, i) for i in range(navpoints)))
    for i in range(heads): z.writestr("c%d.xhtml" % i, "<html><body><h1>第 %d 章</h1><p>正文</p></body></html>" % (i + 1))
    z.close()
epub(T + "/one.epub", 1, 4); epub(T + "/two.epub", 2, 4); epub(T + "/none.epub", 0, 4)
eq(toc.process(T + "/one.epub")[0], "重建目录：4 条（顶层 4）", "目录只有 1 条 + 正文有 4 个标题：重建")
eq(toc.process(T + "/two.epub")[0], "已经有目录（2 条），不动", "目录有 2 条：不动")
eq(toc.process(T + "/none.epub")[0], "重建目录：4 条（顶层 4）", "没有目录：重建（原来的行为）")
print("全部通过：%d 项" % ok)
