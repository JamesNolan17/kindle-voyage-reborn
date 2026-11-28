#!/usr/bin/env python3
"""给 Kindle 仪表盘准备数据（步骤 527）。NAS 上普通用户运行，Python 3.8，只用标准库。
输出 ~/nas-admin/kindle-feed/dash.txt：分成几段，每段以 "@@段名" 开头，Kindle 上的脚本按段用不同字号画出来。
另外生成 books.txt（~/Books/Kindle同步 里的文件清单：大小|文件名），给 Kindle 的同步脚本用。"""
import json, os, random, re, sqlite3, subprocess, sys, time, urllib.parse, urllib.request

H = "/volume1/homes/JamesNolan17"
FEED = H + "/nas-admin/kindle-feed"
CLIP = H + "/nas-admin/state/kindle/My Clippings.txt"
BOOKS = H + "/Books/Kindle同步"
WMO = {0: "晴", 1: "大致晴朗", 2: "多云", 3: "阴", 45: "雾", 48: "雾", 51: "小毛毛雨", 53: "毛毛雨", 55: "毛毛雨", 61: "小雨", 63: "中雨", 65: "大雨",
       80: "阵雨", 81: "阵雨", 82: "强阵雨", 95: "雷阵雨", 96: "雷阵雨", 99: "强雷阵雨"}
WEEK = "一二三四五六日"


def sh(cmd):
    try: return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=20).stdout.strip()
    except Exception: return ""


def weather():
    u = ("https://api.open-meteo.com/v1/forecast?latitude=1.35&longitude=103.82&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code"
         "&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code&timezone=Asia%2FSingapore&forecast_days=3")
    try:
        d = json.loads(urllib.request.urlopen(u, timeout=20).read())
        c, dy = d["current"], d["daily"]
        big = "%d°  %s" % (round(c["temperature_2m"]), WMO.get(c["weather_code"], "天气码 %s" % c["weather_code"]))
        lines = ["体感 %d°   湿度 %d%%" % (round(c["apparent_temperature"]), c["relative_humidity_2m"])]
        for i, name in enumerate(("今天", "明天", "后天")):
            lines.append("%s  %d–%d°  %s  降雨 %d%%" % (name, round(dy["temperature_2m_min"][i]), round(dy["temperature_2m_max"][i]),
                                                     WMO.get(dy["weather_code"][i], ""), dy["precipitation_probability_max"][i] or 0))
        return big, lines
    except Exception as e:
        return "天气暂时取不到", [str(e)[:40]]


def home():
    out = []
    df = sh("df -h /volume1 /volume2 /volume4 | tail -3")
    names = {"/volume1": "一号盘", "/volume2": "二号盘", "/volume4": "红盘"}
    use = []
    for l in df.splitlines():
        p = l.split()
        if len(p) >= 6: use.append("%s %s" % (names.get(p[5], p[5]), p[4]))
    if use: out.append("NAS  " + "   ".join(use))
    try:
        vs = sorted(x for x in os.listdir("/volume4/ActiveBackupforBusiness/ActiveBackupData/PC-MacBook Pro-Mac Backup for James Nolan") if x.startswith("ActiveBackup_"))
        m = re.match(r"ActiveBackup_(\d{4})-(\d\d)-(\d\d)_(\d\d)(\d\d)", vs[-1])
        out.append("Mac 上次备份  %s月%s日 %s:%s   共 %d 个版本" % (int(m.group(2)), int(m.group(3)), m.group(4), m.group(5), len(vs)))
    except Exception: pass
    try:
        c = sqlite3.connect("file:%s/Books/书库/metadata.db?mode=ro" % H, uri=True, timeout=5)
        n = c.execute("select count(*) from books").fetchone()[0]; c.close()
        out.append("书库  %d 本" % n + ("（往「新书丢这里」放书就会出现）" if n == 0 else ""))
    except Exception: pass
    try:
        led = json.load(open(H + "/nas-admin/state/ps5-ledger.json", encoding="utf-8"))["items"]
        out.append("PS5 相册  截图 %d 张   视频 %d 段" % (sum(1 for k in led if "|img|" in k), sum(1 for k in led if "|vid|" in k)))
    except Exception: pass
    return out


# ---------- 锁屏那句话的排版（步骤 565） ----------
# 以前把整句交给 Kindle 上的画图工具自己折行：它只认空格，句子里有英文单词时会在单词后面早早折行（"望着Tamaru / 那教室里的……"）；
# 放不下时直接从中间截断，留下半句话。现在在这里把行排好、把字号定好，Kindle 那边照着画，不再自己折。
# 尺寸量自真机截图：文字区宽 812 像素、高 478 像素；14 号字一个汉字 58 像素、行距 69 像素。
LOCK_SIZES = [(14, 13.8, 6), (12, 16.1, 7), (10, 19.3, 9)]       # （字号，一行能放几个汉字那么宽，最多几行）
NO_START = "，。！？；：、”’）》」』】〉…—·,.!?;:)]}%"            # 不能出现在行首的标点
NO_END = "“‘（《「『【〈([{"                                      # 不能留在行尾的标点
SENT = re.compile(r".+?(?:[。！？!?…]+[”’」』）》】]*|$)", re.S)


def lock_width(tok):
    w = 0.0
    for ch in tok:
        if ch == " ": w += 0.3
        elif ord(ch) >= 0x2E80 or ch in "“”‘’…—·": w += 1.0          # 汉字和全角标点
        elif ch.isupper() or ch in "mw@%&": w += 0.72
        else: w += 0.56
    return w


def lock_tokens(text):
    """拆成不能再拆的小段：一个汉字 / 一个标点各算一段，连着的英文字母数字算一段（单词不拆开）。"""
    text = " ".join(text.split())
    text = re.sub(r"(?<=[^\x00-\x7f]) | (?=[^\x00-\x7f])", "", text)      # 汉字和英文之间的空格去掉，只留英文单词之间的
    return re.findall(r"[A-Za-z0-9][A-Za-z0-9'’.\-]*[年月日岁]?|.", text)      # "1Q84年"这样的不在数字和"年"之间断开


def lock_wrap(toks, cap):
    lines, cur, w = [], [], 0.0
    for tk in toks:
        tw = lock_width(tk)
        if cur and w + tw > cap:
            carry = []
            if tk[0] in NO_START and len(cur) > 1: carry.insert(0, cur.pop())      # 标点不上行首：把前一个字带下来陪它
            while len(cur) > 1 and cur[-1] in NO_END: carry.insert(0, cur.pop())   # 左引号不留在行尾
            lines.append(cur); cur = carry; w = sum(lock_width(x) for x in cur)
        if tk == " " and not cur: continue                                          # 行首不要空格
        cur.append(tk); w += tw
    if cur: lines.append(cur)
    return ["".join(l).strip() for l in lines if "".join(l).strip()]


def lock_fit(text):
    """整段放得下的最大字号 →（字号, [行…]）；最小字号也放不下 → None。行数定了以后把每行收窄到差不多一样长（居中排更好看）。"""
    toks = lock_tokens(text)
    if not toks: return None
    for size, cap, most in LOCK_SIZES:
        lines = lock_wrap(toks, cap)
        if len(lines) > most: continue
        c = cap
        while len(lines) > 1 and c - 0.5 >= cap * 0.55:
            c -= 0.5; tighter = lock_wrap(toks, c)
            if len(tighter) != len(lines): break
            lines = tighter
        return size, lines
    return None


def lock_layout(text):
    """一句划线 →（字号, [行…]）。整段放不下时不从中间截：只留前面放得下的那几个整句，在句号处停；连第一句都放不下 → None（这条不上锁屏）。"""
    text = " ".join(text.split())
    got = lock_fit(text)
    if got: return got
    sents = [x for x in SENT.findall(text) if x.strip()]
    for n in range(len(sents) - 1, 0, -1):
        got = lock_fit("".join(sents[:n]))
        if got: return got
    return None


def qdate(item):
    """quotes.json 里一项的第三个元素：划线日期（如 2016.2.6）。老格式只有两个元素，或者日期长得不对：返回空串。"""
    d = item[2] if len(item) > 2 and isinstance(item[2], str) else ""
    return d if re.match(r"^\d{4}\.\d{1,2}\.\d{1,2}$", d) else ""


def quote():
    """锁屏上的那一句：从划线档案里随机挑（步骤 543 起用 kindle_clippings.py 整理好的 quotes.json：去掉了重复的，也包含以后并进来的旧划线）。
    2026-11-26 用户要求：不过滤任何内容，划的什么就显示什么。"""
    try:
        items = [(lock_layout(it[0]), it[1], qdate(it)) for it in json.load(open(H + "/nas-admin/state/kindle/quotes.json", encoding="utf-8")) if len(it[0]) >= 8]
        items = [(l, b, d) for l, b, d in items if l]
        random.seed(int(time.time() // 3600))          # 每小时换一条
        (size, lines), b, d = random.choice(items)
        return lines, "——《%s》" % b.strip("《》") + ("  " + d if d else ""), size      # 步骤 597：出处后面带划线日期
    except Exception:
        return ["读书是在别人思想的帮助下，", "建立起自己的思想。"], "—— 鲁巴金（你的 Kindle 里还没有标注，先借一句）", 14


def intake():
    """用户发来的书的"待放行"记录（步骤 582）。模块装在同一个目录：NAS 上叫 ebook_intake.py。"""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path: sys.path.insert(0, here)
    import ebook_intake
    return ebook_intake


def import_books():
    """把"送上门"的电子书收进书库的入库目录（步骤 535）。两个来源，都是只拷不动原件：
      1. 你在 Telegram 里发给 Claude 的文件（收件夹 ~/nas-admin/agent/work/inbox）：epub / mobi / azw3 / azw / fb2 / pdf
      2. 搜索机器人的下载目录 /volume4/ai-downloads（下载完成的）：epub / mobi / azw3 / azw / fb2（pdf 不自动收，那里的 pdf 不一定是书）
    收过的记在 imported.txt（路径|大小），不会重复收。
    步骤 582：第 1 种来源的书另外在 intake.json 记一笔，导出时先拦着，等 Claude 放行（见 ebook_intake.py）。"""
    import shutil
    ingest = H + "/Books/新书丢这里"; stage = H + "/Books/.staging"; state = H + "/nas-admin/state/kindle/imported.txt"
    done = set(open(state, encoding="utf-8").read().splitlines()) if os.path.exists(state) else set()
    os.makedirs(stage, exist_ok=True)
    found = []
    inbox = H + "/nas-admin/agent/work/inbox"
    if os.path.isdir(inbox):
        for f in os.listdir(inbox):
            if f.lower().endswith((".epub", ".mobi", ".azw3", ".azw", ".fb2", ".pdf")):
                found.append((os.path.join(inbox, f), re.sub(r"^\d{8}-\d{6}-(\d+-)?", "", f), True))
    dl = "/volume4/ai-downloads"
    if os.path.isdir(dl):
        for dp, dn, fn in os.walk(dl):
            dn[:] = [d for d in dn if d not in (".incomplete", "@eaDir", "#recycle")]
            for f in fn:
                if f.lower().endswith((".epub", ".mobi", ".azw3", ".azw", ".fb2")):
                    found.append((os.path.join(dp, f), f, False))
    new = []
    for src, name, from_user in found:
        try:
            st = os.stat(src)
            key = "%s|%d" % (src, st.st_size)
            if key in done or time.time() - st.st_mtime < 45 or st.st_size < 4096: continue     # 刚写完的再等一轮；小得不像书的不收
            if from_user:                                                      # 步骤 582：用户发来的书先记一笔（在交给书库之前），整理好、选好封面、Claude 放行之后才送 Kindle
                try: noted = intake().record(name)
                except Exception: noted = True                                 # 待放行模块没装或出错：照常收书，只是不拦
                if noted is False: continue                                    # 这会儿读不到书库、没记成：这一轮先不交给书库，下一分钟再试
            tmp = os.path.join(stage, name)
            shutil.copyfile(src, tmp)
            os.replace(tmp, os.path.join(ingest, name))                        # 同一个盘上改名：入库程序看到的是一个完整文件
            new.append(key)
        except OSError:
            if from_user:                                                      # 记了一笔但文件没交成：把那一笔撤掉，下一轮重来
                try: intake().unrecord(name)
                except Exception: pass
    if new:
        with open(state, "a", encoding="utf-8") as fh: fh.write("\n".join(new) + "\n")
    return len(new)


def export_books():
    """书库里每本书的 AZW3（没有就 MOBI / PDF）硬链接进 Kindle同步 文件夹，Kindle 会自己来拉。
    - 新书：送过去，并记在 exported.json（书库里的相对路径 → 送出去的文件名）。
    - 书库重写了文件（换封面、改书名作者）：把 Kindle同步 里那份换成新的，Kindle 发现大小变了会重新拉。
    - 书库里那个文件没了（改名后文件名变了，或这本书被删了）：把 Kindle同步 里旧的那份删掉，并写进 removed.txt 让 Kindle 也删掉旧文件。
      保险：书库看起来不正常（找不到 metadata.db）或一次要删超过 3 本时，什么都不删。
    - 你自己放进 Kindle同步 的文件、你从 Kindle同步 里手动删掉的文件：都不碰。"""
    lib = H + "/Books/书库"; sdir = H + "/nas-admin/state/kindle"; state_f = sdir + "/exported.json"
    if os.path.exists(state_f):
        state = json.load(open(state_f, encoding="utf-8"))
    else:                                                    # 从旧的 exported.txt（只有路径）迁移
        old = sdir + "/exported.txt"
        state = {r: os.path.basename(r) for r in open(old, encoding="utf-8").read().splitlines()} if os.path.exists(old) else {}
    changed = False
    current = {}
    try: skip = set(str(x) for x in json.load(open(sdir + "/no-export.json", encoding="utf-8")))     # 步骤 563：这些书号留在书库里，但不送去 Kindle
    except Exception: skip = set()
    for dp, dn, fn in os.walk(lib):
        if "/." in dp or not fn: continue
        m_id = re.search(r"\((\d+)\)$", dp)
        if m_id and m_id.group(1) in skip: continue
        byext = {os.path.splitext(f)[1].lower(): f for f in fn}
        pick = byext.get(".azw3") or byext.get(".mobi") or byext.get(".pdf")
        if pick: current[os.path.relpath(os.path.join(dp, pick), lib)] = pick
    # 步骤 599：export-frozen.json（文件名列表）里的书，书库重写了文件、甚至那个文件暂时没了（正在换正文、重新转格式），
    # 都先不动 Kindle同步 里那份、也不写进 removed.txt——读过的书换正文时，Kindle 上要书和划线记录一起换（换书脚本做），
    # 不能让同步先把书换掉或删掉。换完把名字从名单里去掉。
    try: frozen = set(json.load(open(sdir + "/export-frozen.json", encoding="utf-8")))
    except Exception: frozen = set()
    # 1) 书库里已经没有的：撤回
    gone = [r for r in state if r not in current and state[r] not in frozen]
    if gone and os.path.exists(lib + "/metadata.db") and len(gone) <= 3:
        with open(FEED + "/removed.txt", "a", encoding="utf-8") as fh:
            for r in gone:
                name = state.pop(r); changed = True
                if name in current.values(): continue        # 同名的新文件马上会补上，不用让 Kindle 删
                try: os.remove(os.path.join(BOOKS, name))
                except OSError: pass
                fh.write(name + "\n")
    # 2) 新的和变了的
    # 步骤 553：新书先等"自动整理"（ebook_autofix.py：补目录、改脚注）检查过再送，免得 Kindle 先拉一版没整理的、几分钟后又被换掉、阅读位置丢了。
    # 整理程序没装、或这本书等了 20 分钟还没被检查（整理程序坏了）时照常送，不会一直卡着。
    try: fixed = json.load(open(H + "/nas-admin/state/ebook-autofix.json", encoding="utf-8"))
    except Exception: fixed = None
    def ready(rel, src):
        if fixed is None: return True
        m = re.search(r"\((\d+)\)$", os.path.dirname(rel))
        if not m: return True
        if m.group(1) in fixed and fixed[m.group(1)].get("result") != "converting": return True       # 步骤 582：正在转 EPUB 的还不算检查过
        return time.time() - os.path.getmtime(src) > 1200
    def waiting(rel):
        # 步骤 582：用户在 Telegram 发来的书，Claude 放行之前不送（12 小时没人放行会自动放行；模块没装或出错就不拦）
        m = re.search(r"\((\d+)\)$", os.path.dirname(rel))
        try: return bool(m) and intake().is_held(int(m.group(1)))
        except Exception: return False
    for rel, pick in current.items():
        src = os.path.join(lib, rel); dst = os.path.join(BOOKS, pick)
        if rel not in state and (not ready(rel, src) or waiting(rel)): continue
        try:
            if rel in state:
                if pick in frozen: continue                              # 步骤 599：这本书 Kindle 上那份由换书脚本连同划线一起换，这里先不刷新
                if os.path.exists(dst) and not os.path.samefile(src, dst):
                    os.remove(dst); os.link(src, dst)
                continue
            if os.path.exists(dst) and not os.path.samefile(src, dst): os.remove(dst)
            if not os.path.exists(dst): os.link(src, dst)
            state[rel] = pick; changed = True
        except OSError:
            pass
    if changed:
        json.dump(state, open(state_f + ".tmp", "w", encoding="utf-8"), ensure_ascii=False, indent=1); os.replace(state_f + ".tmp", state_f)


TW, TH = 330, 504          # Kindle 书库格子里的缩略图规格：宽高比和系统自带书的缩略图（303x463）一样


def write_covers():
    """给 Kindle 准备每本书的缩略图（步骤 541）。原因：自己放进去的"电子书"类型的书，Kindle 不会用书里自带的封面，
    书库里只显示一个占位卡片；要把缩略图直接写到它的缩略图文件夹里才显示（Calibre 连 Kindle 时也是这么干的）。
    用 NAS 自带的 ImageMagick 把书库里的 cover.jpg 做成灰度 JPEG（书库网页给的缩小图是 WebP，Kindle 不认——第一版就栽在这）。
    放到 kindle-feed/covers/<文件名>.jpg；书库封面更新后重新生成。
    步骤 544（用户要求"封面都一样大"）：每张都做成正好 330x504。各书封面的宽高比不一样，Kindle 是按比例缩进格子的，
    所以以前大小不一。宽高比和目标差得不多（12% 以内）的直接拉到这个尺寸，看不出变形、也不裁掉任何内容；
    差得多的先按比例铺满再居中裁掉多出来的边。另外写一份 covers.txt（图的指纹|文件名），Kindle 看到指纹变了就重新取。"""
    import hashlib
    sdir = H + "/nas-admin/state/kindle"; state_f = sdir + "/exported.json"
    if not os.path.exists(state_f): return
    state = json.load(open(state_f, encoding="utf-8"))
    cdir = FEED + "/covers"; os.makedirs(cdir, exist_ok=True)
    # 步骤 614（用户要求"封面在黑白小图上要好看、一眼认出是哪本"）：样式写在 state/kindle/cover-style 里：
    #   b（默认）= 增强 + 整张封面缩小、下方白底书名条；a = 只增强；plain = 以前的直接转灰度。增强在 cover_enh.py 里，出任何错都退回 plain。
    try: style = open(sdir + "/cover-style").read().strip()
    except OSError: style = "b"
    if style not in ("a", "b", "plain"): style = "b"
    enh = None
    if style != "plain":
        try:
            sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            try: import kindle_cover_enh as enh          # NAS 上装的名字
            except ImportError: import cover_enh as enh  # 仓库里的名字
        except Exception: enh = None
    titles = {}
    if enh:
        try:
            c = sqlite3.connect("file:%s/Books/书库/metadata.db?mode=ro" % H, uri=True, timeout=5)
            for bid, title in c.execute("select id, title from books"): titles[bid] = [title, ""]
            for bid, name in c.execute("select l.book, a.name from books_authors_link l join authors a on a.id=l.author order by l.id"):
                if bid in titles: titles[bid][1] = (titles[bid][1] + "、" if titles[bid][1] else "") + name.replace("|", ",")
            c.close()
        except Exception: titles = {}
    spec = "%dx%d-v8-%s" % (TW, TH, style if enh else "plain")
    try: redo = open(cdir + "/.spec").read().strip() != spec          # 规格变了：全部重做一遍
    except OSError: redo = True
    lines = []
    for rel, name in state.items():
        src = os.path.join(H + "/Books/书库", os.path.dirname(rel), "cover.jpg")
        if not os.path.exists(src): continue
        dst = os.path.join(cdir, name + ".jpg")
        ok = False
        if not redo and os.path.exists(dst) and os.path.getmtime(dst) >= os.path.getmtime(src):
            with open(dst, "rb") as fh: ok = fh.read(3) == b"\xff\xd8\xff"          # 旧版留下的 WebP 要重做
        if not ok and enh:
            try:
                bid = int(os.path.dirname(rel).rsplit("(", 1)[1].rstrip(")"))
                t = titles.get(bid)
                if t:
                    enh.make(src, dst + ".tmp.jpg", t[0], t[1], style)
                    if os.path.exists(dst + ".tmp.jpg") and os.path.getsize(dst + ".tmp.jpg") > 2000: os.replace(dst + ".tmp.jpg", dst); ok = True
            except Exception as e:
                sys.stderr.write("封面增强没成（%s），退回直接转灰度：%s\n" % (name, e))
        if not ok:
            try:
                w, h = [int(x) for x in subprocess.run(["identify", "-format", "%w %h", src + "[0]"], capture_output=True, text=True, timeout=30).stdout.split()[:2]]
                near = abs((w / h) / (TW / TH) - 1) <= 0.12
            except Exception:
                near = False
            fit = ["-resize", "%dx%d!" % (TW, TH)] if near else ["-resize", "%dx%d^" % (TW, TH), "-gravity", "center", "-extent", "%dx%d" % (TW, TH)]
            subprocess.run(["convert", src + "[0]"] + fit + ["-colorspace", "Gray", "-quality", "85", "-interlace", "JPEG", dst + ".tmp.jpg"], timeout=60)
            if os.path.exists(dst + ".tmp.jpg") and os.path.getsize(dst + ".tmp.jpg") > 2000: os.replace(dst + ".tmp.jpg", dst)
        if os.path.exists(dst):
            lines.append("%s|%s" % (hashlib.md5(open(dst, "rb").read()).hexdigest()[:16], urllib.parse.quote(name)))
    with open(FEED + "/covers.txt.tmp", "w", encoding="utf-8") as fh: fh.write("\n".join(lines) + "\n")
    os.replace(FEED + "/covers.txt.tmp", FEED + "/covers.txt")
    open(cdir + "/.spec", "w").write(spec)


def wrap(s, n):
    out, cur, w = [], "", 0
    for ch in s:
        cw = 2 if ord(ch) > 0x2E7F else 1
        if w + cw > n: out.append(cur); cur, w = "", 0
        cur += ch; w += cw
    if cur: out.append(cur)
    return out


def main():
    os.makedirs(FEED, exist_ok=True); os.makedirs(BOOKS, exist_ok=True)
    for fn_ in (import_books, export_books, write_covers, hold_file, quotes_file):
        try: fn_()
        except Exception: pass
    quick = len(sys.argv) > 1 and sys.argv[1] == "quick"       # quick：只收书、送书、更新清单，不重新取天气等
    if not quick:
        write_dash()
    write_books_list()


def quotes_file():
    """quotes.txt（步骤 547）：整理好的全部划线，Kindle 同步时带走，锁屏在本机每小时换一句。不过滤内容（用户要求）。
    步骤 565 起每行是"排好行的句子<Tab>书名<Tab>字号"，句子里的换行写成 \\n 两个字符（Kindle 上用 printf %b 还原）。
    太长的只留前面放得下的整句；连第一句都放不下的不收。"""
    try: items = json.load(open(H + "/nas-admin/state/kindle/quotes.json", encoding="utf-8"))
    except Exception: return
    lines = []
    for it in items:
        t, b = it[0], it[1]
        got = lock_layout(t) if len(t) >= 8 else None
        if not got: continue
        lines.append("%s\t%s\t%d\t%s" % ("\\n".join(l.replace("\\", "\\\\").replace("\t", " ") for l in got[1]), " ".join(b.split()).strip("《》"), got[0], qdate(it)))   # 步骤 597：第四栏是划线日期
    if lines:
        with open(FEED + "/quotes.txt.tmp", "w", encoding="utf-8") as fh: fh.write("\n".join(lines) + "\n")
        os.replace(FEED + "/quotes.txt.tmp", FEED + "/quotes.txt")


def hold_file():
    """hold.txt（步骤 545）：NAS 上的 Claude 有活要连进 Kindle 时把它写成 1（~/nas-admin/bin/kindle-hold on），
    Kindle 同步时看到就让 Wi-Fi 保持在线、不按"5 分钟没流量就关"处理；写回 0 就撤销。
    这里只保证文件一直存在（不存在的话 Kindle 会以为连不上家里，白白去启动 Tailscale），
    并且 1 超过 6 小时自动改回 0——免得忘了关，把 Kindle 的电耗光。"""
    p = FEED + "/hold.txt"
    try: on = open(p).read(1) == "1"
    except OSError: on = None
    if on is None or (on and time.time() - os.path.getmtime(p) > 6 * 3600):
        open(p, "w").write("0\n")


def write_dash():
    lt = time.localtime()
    big, wl = weather()
    q, src, qsize = quote()
    hello = "夜深了，早点睡" if lt.tm_hour < 5 else "早上好" if lt.tm_hour < 11 else "中午好" if lt.tm_hour < 14 else "下午好" if lt.tm_hour < 18 else "晚上好"
    parts = [("date", ["%d月%d日  星期%s" % (lt.tm_mon, lt.tm_mday, WEEK[lt.tm_wday])]), ("hello", [hello]),
             ("wxbig", ["新加坡  " + big]), ("wx", wl), ("home", home()),
             ("quote", q), ("qsize", [str(qsize)]), ("src", [src]),      # 步骤 565：行在这边排好，字号也定好
             ("foot", ["数据 %s 更新" % time.strftime("%H:%M", lt)])]
    tmp = FEED + "/dash.txt.tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        for name, lines in parts:
            fh.write("@@%s\n%s\n" % (name, "\n".join(lines)))
    os.replace(tmp, FEED + "/dash.txt")


def write_books_list():
    with open(FEED + "/books.txt.tmp", "w", encoding="utf-8") as fh:
        for f in sorted(os.listdir(BOOKS)):
            p = os.path.join(BOOKS, f)
            if os.path.isfile(p) and f.lower().endswith((".azw3", ".mobi", ".azw", ".pdf", ".txt", ".kfx")) and not f.startswith("."):
                fh.write("%d|%s|%s\n" % (os.path.getsize(p), urllib.parse.quote(f), f))      # 大小|网址用的编码名|原名
    os.replace(FEED + "/books.txt.tmp", FEED + "/books.txt")


if __name__ == "__main__":
    main()
