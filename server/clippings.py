#!/usr/bin/env python3
"""Kindle 划线归档（步骤 543）。NAS 上普通用户运行（~/nas-admin/bin/kindle_clippings.py），Python 3.8，只用标准库。

Kindle 自带的"我的剪贴"是一个只会往后追加的纯文本：改一次划线就多一条重复的、笔记和划线分开放、不分章节、删不掉。
这里把它变成一个只增不减的档案，再从档案生成好看的东西：
  来源   ① Kindle 每次同步时传上来的 state/kindle/up/clippings.txt
         ② 最初手工拷来的 state/kindle/My Clippings.txt
         ③ ~/Books/划线/导入/ 里的任何 .txt（旧 Kindle 备份里的 My Clippings.txt 丢进去就会并进来）
  档案   state/kindle/clippings.json：每条划线一个指纹，见过就永远留着（Kindle 上清空、换机器都不丢）
  整理   · 同一处改过几次的划线只留最完整的那条；十分钟内对同一句反复重划的，只留最后一次（步骤 564）
         · 笔记挂到它所在的那条划线下面
         · 两头划歪的标点和引号照着书的原文修齐；差几个字没划到句子头尾的，照原文补全，多带的上一句 / 下一句的零头去掉
           （步骤 564，用户要求；只在书库里有这本书、而且差得不多时才动；档案里的原文不变）
         · 书在书库里的话，按书的原文找到每条划线在哪一章，按章节排
  产出   ~/Books/划线/<书名> - <作者>.md      每本书一份 Markdown
         ~/Books/划线/我的划线.html             一页看全部：可搜索、随机一句（同一份放在 http://NAS:8490/highlights.html）
         state/kindle/quotes.json               给锁屏"每日一句"用
         kindle-feed/clippings-clean.txt + .sig  整理过的"我的剪贴"，Kindle 同步时换回去（步骤 564）：和 Kindle 传上来的那份逐块对应，
                                                只是去掉了被合并的重复条目、把正文换成修好的；.sig 记着它是从哪一份整理来的
来源和书库都没变化时什么也不做，所以可以每分钟跑一次。  --force = 不管有没有变化都重新生成。"""
import difflib, fcntl, glob, hashlib, html, json, os, posixpath, re, sqlite3, sys, time, zipfile
import xml.etree.ElementTree as ET

H = "/volume1/homes/JamesNolan17"
STATE = H + "/nas-admin/state/kindle"
OUT = H + "/Books/划线"
IMPORT = OUT + "/导入"
STORE = STATE + "/clippings.json"
LIB = H + "/Books/书库"
FEED = H + "/nas-admin/kindle-feed"
HIDE = STATE + "/clippings-hide.json"      # 步骤 596：不想再看到的书（书名列表）。档案里照样留着，只是不出现在 Markdown、网页和锁屏句子里
VERSION = 5
RETRY_SECONDS = 600          # 这么短时间内对同一处反复重划，算"改了几次"，只留最后一次（步骤 564）
TAG = re.compile(r"<[^>]+>")
EN_MONTH = {m: i + 1 for i, m in enumerate("January February March April May June July August September October November December".split())}


# ---------- 解析 My Clippings.txt ----------
def parse_date(meta):
    m = re.search(r"(\d{4})年(\d{1,2})月(\d{1,2})日\S*\s*(上午|下午)?\s*(\d{1,2}):(\d{2}):(\d{2})", meta)
    if m:
        y, mo, d, ap, hh, mi, ss = m.groups(); hh = int(hh)
        if ap == "下午" and hh < 12: hh += 12
        if ap == "上午" and hh == 12: hh = 0
        return "%04d-%02d-%02d %02d:%s:%s" % (int(y), int(mo), int(d), hh, mi, ss)
    m = re.search(r"(\w+) (\d{1,2}), (\d{4}) (\d{1,2}):(\d{2}):(\d{2})\s*(AM|PM)?", meta)
    if m and m.group(1) in EN_MONTH:
        mon, d, y, hh, mi, ss, ap = m.groups(); hh = int(hh)
        if ap == "PM" and hh < 12: hh += 12
        if ap == "AM" and hh == 12: hh = 0
        return "%04d-%02d-%02d %02d:%s:%s" % (int(y), EN_MONTH[mon], int(d), hh, mi, ss)
    return ""


def parse(raw, src):
    out = []
    for blk in raw.split("=========="):
        ls = [x.strip("﻿\r\t ") for x in blk.split("\n")]
        while ls and not ls[0]: ls.pop(0)
        if len(ls) < 2 or not ls[1].startswith("-"):
            continue
        head, meta = ls[0], ls[1]
        m = re.match(r"^(.*)\s+\(([^()]*)\)$", head)
        title, author = (m.group(1).strip(), m.group(2).strip()) if m else (head, "")
        if re.search(r"标注|[Hh]ighlight", meta): kind = "highlight"
        elif re.search(r"笔记|[Nn]ote", meta): kind = "note"
        elif re.search(r"书签|[Bb]ookmark", meta): kind = "bookmark"
        else: kind = "other"
        lm = re.search(r"(?:位置|[Ll]ocation)\s*#?\s*(\d+)(?:\s*-\s*(\d+))?", meta)
        pm = re.search(r"第\s*(\d+)\s*页|[Pp]age\s+(\d+)", meta)
        ls_, le = (int(lm.group(1)), int(lm.group(2) or lm.group(1))) if lm else (0, 0)
        text = "\n".join(x for x in ls[2:] if x).strip()
        if kind in ("highlight", "note") and not text:
            continue
        it = {"title": title, "author": author, "kind": kind, "s": ls_, "e": le, "page": int(pm.group(1) or pm.group(2)) if pm else 0,
              "added": parse_date(meta), "text": text, "src": src}
        it["key"] = hashlib.sha1("\x1f".join([title, author, kind, str(ls_), str(le), text]).encode("utf-8")).hexdigest()[:20]
        out.append(it)
    return out


# ---------- 书库里的原文：用来找章节 ----------
def norm(s):
    return re.sub(r"\s+", "", html.unescape(s)).replace(" ", "")


def text_of(h):
    return html.unescape(re.sub(r"\s+", " ", TAG.sub(" ", h))).replace(" ", " ").strip()


LIB_TROUBLE = []                 # 这一轮里书库出过的问题（数据库读不了、某本书解析失败）；有问题时不生成放回 Kindle 的文件


def library_epub(title):
    """书库里书名对得上的那本的 EPUB 路径（书名相同，或一个是另一个的开头）。"""
    try:
        c = sqlite3.connect("file:%s/metadata.db?mode=ro" % LIB, uri=True, timeout=5)
        rows = c.execute("select b.title, b.path, d.name from books b join data d on d.book=b.id where d.format='EPUB'").fetchall()
        c.close()
    except Exception as e:
        LIB_TROUBLE.append("书库数据库读不了：%r" % e)
        return None
    t = norm(title).lower()
    best = None
    for bt, path, name in rows:
        b = norm(bt).lower()
        if b == t or (len(b) >= 2 and len(t) >= 2 and (b.startswith(t) or t.startswith(b))):
            p = "%s/%s/%s.epub" % (LIB, path, name)
            if os.path.exists(p) and (best is None or b == t): best = p
    return best


BLOCK = re.compile(r"</?(?:p|div|h[1-6]|li|br|blockquote|tr|td|th|section|article|hr|pre|dd|dt|figcaption|title|body)\b[^>]*>", re.I)


def body_and_bounds(markup):
    """一个网页文件的正文 →（去掉空白后的全文, 段落 / 标题的边界位置集合）。全文和以前 norm(去掉标签) 的结果一样，
    边界是补全句子时不能跨过去的地方（步骤 564：否则会把章节标题、下一行诗接到划线上）。"""
    body, bounds, n = [], set(), 0
    for piece in BLOCK.split(markup):
        t = norm(TAG.sub("", piece))
        if not t: continue
        bounds.add(n); body.append(t); n += len(t)
    bounds.add(n)
    return "".join(body), bounds


def chapters(epub):
    """[(章节名, 这一章去掉空白后的全文, 段落边界位置的集合)]，按阅读顺序。章节名优先用目录文件，没有就用正文里的大标题。"""
    z = zipfile.ZipFile(epub)
    cont = z.read("META-INF/container.xml").decode("utf-8", "replace")
    opf = re.search(r'full-path="([^"]+)"', cont).group(1)
    s = z.read(opf).decode("utf-8", "replace"); base = posixpath.dirname(opf)
    items = {}
    for m in re.finditer(r"<item\b[^>]*>", s):
        i, h = re.search(r'\bid="([^"]+)"', m.group(0)), re.search(r'\bhref="([^"]+)"', m.group(0))
        if i and h: items[i.group(1)] = posixpath.normpath(posixpath.join(base, h.group(1)))
    order = [items[i] for i in re.findall(r'<itemref\b[^>]*\bidref="([^"]+)"', s) if i in items]
    labels = {}
    ncx = next((p for p in items.values() if p.endswith(".ncx")), None)
    if ncx:
        try:
            root = ET.fromstring(z.read(ncx))
            nb = posixpath.dirname(ncx)

            def walk(node, parent):
                for np in node:
                    if not np.tag.endswith("navPoint"): continue
                    lab, src = "", ""
                    for ch in np:
                        if ch.tag.endswith("navLabel"): lab = " ".join("".join(ch.itertext()).split())
                        elif ch.tag.endswith("content"): src = ch.get("src", "")
                    f = posixpath.normpath(posixpath.join(nb, src.split("#")[0]))
                    full = (parent + " › " + lab) if parent else lab
                    labels.setdefault(f, full)
                    walk(np, lab if any(c.tag.endswith("navPoint") for c in np) else parent)
            nm = next((n for n in root if n.tag.endswith("navMap")), None)
            if nm is not None: walk(nm, "")
        except Exception:
            labels = {}
    out, cur = [], ""
    for p in order:
        try: doc = z.read(p).decode("utf-8", "replace")
        except KeyError: continue
        if p in labels: cur = labels[p]
        elif not labels:
            m = re.search(r"<h([123])\b[^>]*>(.*?)</h\1>", doc, re.S)
            if m and text_of(m.group(2)): cur = text_of(m.group(2))
        b = doc.find("<body")
        out.append((cur,) + body_and_bounds(doc[b if b >= 0 else 0:]))
    return out


def locate(chs, text):
    """这段划线在原文里所有出现的地方：[(第几个文件, 文件内位置)]。整句找不到就用开头或结尾的 24 个字找。"""
    t = norm(text)
    for probe in (t, t[:24], t[-24:]):
        if len(probe) < 6: continue
        hits = []
        for i, ch in enumerate(chs):
            body = ch[1]
            k = body.find(probe)
            while k >= 0 and len(hits) < 50:
                hits.append((i, k)); k = body.find(probe, k + 1)
        if hits: return hits
    return []


# ---------- 修边：划线两头多带 / 少带的标点和引号（步骤 550） ----------
PAIRS = {"“": "”", "‘": "’", "「": "」", "『": "』", "《": "》", "（": "）", "(": ")", "〈": "〉", "【": "】", "[": "]"}
CLOSERS = {v: k for k, v in PAIRS.items()}
TERMINAL = "。！？!?…"
SEPARATORS = "，、；：,;:"


def polish(text, body=None, k=None):
    """在 Kindle 上用手指很难正好划到句子边界：常常漏掉开头的引号、多带上一句的逗号、少一个句号。
    这里只动两头的标点和引号，**不增删任何字**；档案里存的原文不变，只是展示时用修过的。
    body / k：这段划线在书的原文（去掉空白后）里的位置，有的话可以照着原文补；没有就只做不需要原文的修剪。
      1. 开头多带的标点（，。；：！？和落单的右引号）去掉
      2. 结尾多带的逗号、顿号、分号、冒号去掉
      3. 引号、括号、书名号配对：多出来的右引号——原文里划线前一个字正好是对应的左引号就补上，否则它在最末尾时去掉；
         少了右引号——原文里紧跟着就是（或隔一个句号）就补上，否则它在最末尾（只剩一个左引号）时去掉
      4. 结尾没有句号 / 问号 / 感叹号，而原文里紧跟着就是，补上"""
    s = text.strip()
    if not s: return text
    before = after = ""
    if body is not None and k is not None:
        t = norm(s)
        if body.startswith(t, k): before, after = body[max(0, k - 1):k], body[k + len(t):k + len(t) + 2]
    apostrophe = bool(re.search(r"[A-Za-z]’[A-Za-z]", s))                   # 英文里 ’ 当撇号用（don’t），不当引号处理
    is_open = lambda c: c in PAIRS and not (apostrophe and c == "‘")
    is_close = lambda c: c in CLOSERS and not (apostrophe and c == "’")

    def pairs(x):                                                            # 返回（没配上的左引号位置，没配上的右引号位置）
        stack, lone = [], []
        for i, ch in enumerate(x):
            if is_open(ch): stack.append(i)
            elif is_close(ch):
                if stack and PAIRS[x[stack[-1]]] == ch: stack.pop()
                else: lone.append(i)
        return stack, lone

    while len(s) > 1 and (s[0] in "，。、；：！？,;:!?" or is_close(s[0])):       # 1 开头多带的
        s = s[1:].lstrip(); before = ""
    stack, lone = pairs(s)                                                   # 3a 多出来的右引号：左引号就在划线前一个字 → 补上
    if lone and before and before[-1] == CLOSERS[s[lone[0]]]:
        s = before[-1] + s
    stack, lone = pairs(s)
    grown = False
    if stack:                                                                # 3b 少了右引号：原文里紧跟着就是（或隔一个句号）→ 补上
        want = PAIRS[s[stack[-1]]]
        if after[:1] == want:
            s += want; after = after[1:]; grown = True
        elif len(after) >= 2 and after[0] in TERMINAL and after[1] == want and s[-1] not in TERMINAL and s[-1] not in SEPARATORS:
            s += after[:2]; after = ""; grown = True
    cut = False
    while not grown and len(s) > 1:                                          # 2 结尾多带的：逗号顿号分号冒号、落单的左引号、落单的右引号
        stack, lone = pairs(s)
        if s[-1] in SEPARATORS or (stack and stack[-1] == len(s) - 1) or (lone and lone[-1] == len(s) - 1):
            s = s[:-1].rstrip(); cut = True
        else:
            break
    if not cut and not grown and after[:1] and after[0] in TERMINAL and s[-1] not in TERMINAL and not is_close(s[-1]):   # 4 补句号
        s += after[0]
    return s


# ---------- 补全：差几个字没划到句子的头尾（步骤 564） ----------
BACK_MAX, FWD_MAX = 12, 24


def complete(text, body, k, bounds=()):
    """照着书的原文把划线补成完整的句子，**只补不删**。返回（新文字，新位置）。
    body：这一章去掉空白后的全文；k：这段划线在里面的位置；bounds：段落 / 标题的边界（补的时候不跨过去）。
      · 开头离句子的开头不超过 12 个字 → 把缺的补上（划线本身以左引号开头的，认为是故意从这里划的，不往前补）
      · 结尾离句号不超过 24 个字 → 补到句号，连同紧跟着的右引号；句号已经有了、只差右引号 → 只补右引号
      · 某一头带着别的句子的零头（4 个字以内就有句号）→ 那一头不补（不然会把旁边那句整句拉进来；零头也不删）
    差得更远的不动（那多半是故意只划半句）。有英文单词的不补（去掉空白的原文里单词是连在一起的）。"""
    t = norm(text)
    if not t or body is None or k is None or re.search(r"[A-Za-z]{2}", text): return text, k
    a = body.find(t, max(0, k - 3), k + len(t) + 6)
    if a < 0: return text, k
    e = a + len(t)

    def starts(i):                                    # 位置 i 是不是一句话的开头：段落开头、冒号之后，或者前面（跳过右引号）是句号 / 问号 / 感叹号
        if i <= 0 or i in bounds or body[i - 1] in "：:": return True          # 冒号后面（"他说：……"）也算开头，不把"他说："补进来
        q = i - 1
        while q >= 0 and body[q] in CLOSERS: q -= 1
        return q < 0 or body[q] in TERMINAL

    na, ne = a, e
    lead = any(body[i] in TERMINAL for i in range(a, min(a + 4, e - 1)))          # 开头 4 个字以内就有句号：开头带的是上一句的零头
    trail = any(body[i] in TERMINAL for i in range(max(e - 5, a), e - 1))        # 结尾 4 个字以内有句号、后面还跟着字：带的是下一句的零头
    if not starts(a) and t[0] not in PAIRS and not lead:
        for p in range(a - 1, max(a - BACK_MAX, 0) - 1, -1):
            if starts(p): na = p; break
    if e < len(body) and e not in bounds:
        q = e - 1
        while q > a and body[q] in CLOSERS: q -= 1
        if body[q] in TERMINAL:                       # 句子已经完整，只可能差紧跟着的右引号
            j = e
            while j < len(body) and j not in bounds and body[j] in CLOSERS and j - e < 3: j += 1
            ne = j
        elif not trail:
            j = e
            while j < len(body) and j - e < FWD_MAX:
                if j in bounds: ne = j; break         # 这一段到头了（比如没有标点的诗行）
                if body[j] in TERMINAL:
                    j += 1
                    while j < len(body) and j not in bounds and (body[j] in TERMINAL or body[j] in CLOSERS) and j - e < FWD_MAX + 3: j += 1
                    ne = j; break
                j += 1
    head, tail = body[na:a], body[e:ne]
    if re.search(r"[A-Za-z]", head + tail): return text, k
    return head + text.strip() + tail, na


# ---------- 整理 ----------
def stamp(added):
    try: return time.mktime(time.strptime(added, "%Y-%m-%d %H:%M:%S"))
    except Exception: return None


def qdate(added):
    """"2016-02-06 15:45:21" → "2016.2.6"（锁屏上写在出处后面）；没有时间的返回空串。"""
    m = re.match(r"(\d{4})-(\d{2})-(\d{2})", added or "")
    return "%d.%d.%d" % tuple(int(x) for x in m.groups()) if m else ""


def same_spot(na, nb):
    """两段划线是不是同一处的不同划法：最长的公共片段占了较短那段的六成以上。"""
    if not na or not nb: return False
    m = difflib.SequenceMatcher(None, na, nb, autojunk=False).find_longest_match(0, len(na), 0, len(nb))
    return m.size >= max(6, 0.6 * min(len(na), len(nb)))


def tidy(items, span=None):
    """一本书的条目 → 整理后的条目列表（划线带 notes 字段：挂上去的笔记）。
    span(条目) →（第几个文件, 起, 止）：这条划线在书的原文里的确切位置，不确定时返回 None（可以不给）。
    分两步（步骤 564）：先处理"几分钟内对同一处反复重划"，每一串只留最后一次；再在剩下的里面去掉一模一样的和被更长的包住的。
    必须分两步：否则 甲被乙顶掉、乙被丙顶掉、丙又被（已经出局的）甲包住，结果三条全没了。"""
    hs = sorted([dict(x) for x in items if x["kind"] == "highlight"], key=lambda x: (x["s"], x["added"]))
    when = lambda x: x.get("last") or x["added"]                               # 最后一次划它的时间

    def near(a, b):                                                           # 是不是同一处：位置号有重叠；只有页码的（PDF）要同一页
        if a["s"] and b["s"] and a["s"] <= b["e"] and b["s"] <= a["e"]: return True
        if not a["s"] and not b["s"] and a.get("page") and a.get("page") == b.get("page"): return True
        if span:                                                              # 步骤 572：书换过版本后位置号整体挪了，同一句话前后两次划线的位置号对不上——
            pa, pb = span(a), span(b)                                         # 两条在书的原文里位置都确定、而且重叠，也算同一处
            if pa and pb and pa[0] == pb[0] and pa[1] < pb[2] and pb[1] < pa[2]: return True
        return False

    def retry(a, b):                                                          # 是不是对同一处的重划
        ta, tb = stamp(when(a)), stamp(when(b))
        if ta is None or tb is None or abs(ta - tb) > RETRY_SECONDS: return False
        na, nb = norm(a["text"]), norm(b["text"])
        if na == nb or not same_spot(na, nb): return False
        pa, pb = (span(a), span(b)) if span else (None, None)
        if pa and pb: return pa[0] == pb[0] and pa[1] < pb[2] and pb[1] < pa[2]   # 两条在原文里的位置都确定：要真的有重叠（相邻的两句相似的话不算）
        return True

    later = lambda a, b: (when(b), b["key"]) > (when(a), a["key"])            # b 比 a 晚
    alive = [a for a in hs if not any(b is not a and near(a, b) and later(a, b) and retry(a, b) for b in hs)]
    keep = []
    for a in alive:
        na, drop = norm(a["text"]), False
        for b in alive:
            if a is b or not near(a, b): continue
            nb = norm(b["text"])
            if na == nb:
                if later(a, b): drop = True                                   # 一模一样：留较新的
            elif na in nb: drop = True                                        # 被另一条更长的完整包住
        if not drop: keep.append(a)
    for h in keep: h["notes"] = []
    loose = []
    for n in sorted([x for x in items if x["kind"] == "note"], key=lambda x: (x["s"], x["added"])):
        if any(n["text"] == o["text"] and n["s"] == o["s"] for h in keep for o in h["notes"]): continue
        cands = [h for h in keep if h["s"] <= n["s"] <= h["e"]]
        if cands:
            min(cands, key=lambda h: (abs(h["e"] - n["s"]), h["e"] - h["s"]))["notes"].append(n)
        else:
            d = dict(n); d["notes"] = []; d["lonely"] = True; loose.append(d)
    return sorted(keep + loose, key=lambda x: (x["s"], x["added"]))


def alias_of(alias, it):
    """这一块是不是我们整理后放回 Kindle 的那条：是 → 档案里原始条目的指纹；不是 → None。
    光指纹对上不算，时间也要对上（放回去的块，位置时间那一行是原样的）。否则用户以后在同一处、正好划出和修好的文字一模一样的一句，
    会被当成"放回去的那条"而不收进档案（第二轮审查找到的）。"""
    a = alias.get(it["key"])
    return a["key"] if isinstance(a, dict) and a.get("added") == it["added"] else None


def absorb(store, parsed):
    """把解析出来的条目收进档案，返回新收了几条。同一处、一字不差地又划了一遍的，档案里只有一条，但记下最后一次的时间（last）。"""
    added = 0
    for it in parsed:
        if alias_of(store["alias"], it): continue                          # 这是我们整理后放回 Kindle 的那条，不是新划线（步骤 564）
        old = store["items"].get(it["key"])
        if old is None:
            it["first_seen"] = time.strftime("%F %T"); store["items"][it["key"]] = it; added += 1
        elif it["added"] > (old.get("last") or old["added"]):
            old["last"] = it["added"]
    return added


def build():
    store = {"version": VERSION, "items": {}, "files": [], "sig": "", "alias": {}, "shown": {}, "moved": {}}
    if os.path.exists(STORE):
        try: store.update(json.load(open(STORE, encoding="utf-8")))
        except Exception as e:                                             # 档案在但读不了：停下，不能当成"空档案"接着干（那样放回 Kindle 的条目会被当成新划线）
            print(time.strftime("%F %T"), "档案 %s 读不了，这一轮不做：%r" % (STORE, e)); return None
    moved = store.get("moved") or {}
    del LIB_TROUBLE[:]
    srcs = [p for p in [STATE + "/up/clippings.txt", STATE + "/My Clippings.txt"] + sorted(glob.glob(IMPORT + "/*.txt")) if os.path.isfile(p)]
    sig = json.dumps([VERSION] + [[p, os.path.getsize(p), int(os.path.getmtime(p))] for p in srcs]
                     + [int(os.path.getmtime(LIB + "/metadata.db")) if os.path.exists(LIB + "/metadata.db") else 0]
                     + [int(os.path.getmtime(HIDE)) if os.path.exists(HIDE) else 0], ensure_ascii=False)
    if sig == store.get("sig") and "--force" not in sys.argv:
        return None
    added = 0
    for p in srcs:
        raw = open(p, encoding="utf-8-sig", errors="replace").read()
        added += absorb(store, parse(raw, os.path.basename(p)))
    books = {}
    for it in store["items"].values():
        books.setdefault((it["title"], it["author"]), []).append(it)
    view, quotes, fixed = [], [], 0
    decision = {}                                                          # 档案里每一条 → 放回 Kindle 时的正文；None = 被合并掉了，不放回
    unsure = set()                                                         # 书在书库里但这一轮读不了的：这些条目不做决定
    try: hidden = set(json.load(open(HIDE, encoding="utf-8"))) if os.path.exists(HIDE) else set()
    except Exception as e: print("隐藏名单 %s 读不了，当作没有：%r" % (HIDE, e)); hidden = set()
    for (title, author), items in books.items():
        if title in hidden: continue                                       # 不做任何决定：Kindle 剪贴文件里它的块原样不动
        chs = None
        ep = library_epub(title)
        if ep:
            try: chs = chapters(ep)
            except Exception as e:
                print("读不了书库里的 %s：%r" % (title, e)); unsure.update(it["key"] for it in items)   # 这本书的条目放回 Kindle 时原样不动
        # 步骤 593：书换了版本、划线已经迁到新版的——从这里起按新版的位置号和文字算（套在副本上，档案里的原始记录不变）。
        # 必须在整理（tidy）之前套：不然旧版的位置号会和新版的位置号互相比（审查发现：迁移后在新版重划同一句会出现两条）。
        def effective(it):
            mv = moved.get(it["key"])
            if not mv or it["kind"] != "highlight": return it
            if mv.get("gone"): return dict(it, gone=mv["gone"])                # 新版里没有这一段：留在档案里，单独归一组
            return dict(it, s=mv["s"], e=mv["e"], text=mv["text"], orig={"s": it["s"], "e": it["e"], "text": it["text"]})
        every = items                                                      # 这本书在档案里的全部条目（下面给每一条定"放回 Kindle 时怎么办"要用）
        if any(it["key"] in moved for it in items):
            # 先在旧版自己的位置号和文字里整理一遍：重划之前的那几次草稿在这里并掉（它们的文字是旧版的，换到新版以后就比不出来了）；
            # 剩下的再套上对照表，和新版里新划的一起再整理一遍
            keep0 = set(x["key"] for x in tidy(items))
            items = [effective(it) for it in items if it["kind"] != "highlight" or it["key"] in keep0]
        found = {it["key"]: locate(chs, it["text"]) for it in items if it["kind"] == "highlight"} if chs else {}

        def span(it):                                                      # 在原文里只出现一次、而且整句对得上的，才算位置确定
            h, t = found.get(it["key"]) or [], norm(it["text"])
            return (h[0][0], h[0][1], h[0][1] + len(t)) if len(h) == 1 and chs[h[0][0]][1].startswith(t, h[0][1]) else None
        ents = tidy(items, span if chs else None)
        for it in every: decision[it["key"]] = it["text"] if it["kind"] not in ("highlight", "note") else None
        if not ents: continue
        for x in ents:
            x["chap"], x["pos"] = ("", (10 ** 9, x["s"])) if not x.get("gone") else (x["gone"], (-1, x["s"]))
        if chs:
            # 同一句话在书里出现不止一次时（比如三册开头都印着同一段题词），按 Kindle 的位置号判断是哪一处：
            # 先用只出现一次的划线算出"原文第几个字 ÷ 位置号"的比例，再给有歧义的挑最接近的那处
            starts, tot = [], 0
            for ch in chs: starts.append(tot); tot += len(ch[1])
            ratios = sorted((starts[h[0][0]] + h[0][1]) / x["s"] for x in ents for h in [found.get(x["key"]) or []] if len(h) == 1 and x["s"] > 0)
            ratio = ratios[len(ratios) // 2] if ratios else None
            for x in ents:
                h = found.get(x["key"]) or []
                if not h or x.get("gone"): continue
                hit = h[0] if (len(h) == 1 or ratio is None or not x["s"]) else min(h, key=lambda p: abs(starts[p[0]] + p[1] - x["s"] * ratio))
                x["chap"], x["pos"] = chs[hit[0]][0], hit
                full, at = complete(x["text"], chs[hit[0]][1], hit[1], chs[hit[0]][2]) if len(h) == 1 else (x["text"], hit[1])   # 出现不止一次的：不补全，只修标点
                x["show"] = polish(full, chs[hit[0]][1], at)
                store["shown"][x["key"]] = x["show"]                       # 记下来：以后这本书不在书库里了，也不把修好的改回去
        if chs:                                                            # 没找到位置的（多半是孤立的笔记）：跟着位置号相邻的那条走
            located = [x for x in ents if 0 <= x["pos"][0] < 10 ** 9]              # 不含"新版没有"的那组（它的 pos 是 -1）
            for x in ents:
                if x["pos"][0] == 10 ** 9 and located:
                    nb = min(located, key=lambda y: abs(y["s"] - x["s"]))
                    x["chap"], x["pos"] = nb["chap"], (nb["pos"][0], nb["pos"][1] + 1)
            ents.sort(key=lambda x: (x["pos"], x["s"]))
        groups = []
        for x in ents:
            if not groups or groups[-1][0] != x["chap"]: groups.append((x["chap"], []))
            groups[-1][1].append(x)
        dates = sorted(x["added"][:10] for x in ents if x["added"])
        view.append({"title": title, "author": author, "groups": groups, "n": sum(1 for x in ents if not x.get("lonely")),
                     "notes": sum(len(x["notes"]) for x in ents) + sum(1 for x in ents if x.get("lonely")),
                     "from": dates[0] if dates else "", "to": dates[-1] if dates else "", "matched": bool(chs)})
        for x in ents:                                                   # 没在书库原文里找到的划线：只做不需要原文的修剪
            if not x.get("lonely") and "show" not in x: x["show"] = store["shown"].get(x["key"]) or polish(x["text"])
        fixed += sum(1 for x in ents if x.get("show", x["text"]) != x["text"].strip())
        for x in ents:
            decision[x["key"]] = x["text"] if x.get("lonely") else x.get("show", x["text"])
            for n in x["notes"]: decision[n["key"]] = n["text"]
        quotes += [[x["show"], title, qdate(x["added"])] for x in ents if not x.get("lonely")]   # 步骤 597：第三项是划线那天的日期，锁屏写在出处后面
    view.sort(key=lambda b: b["to"], reverse=True)

    os.makedirs(OUT, exist_ok=True); os.makedirs(IMPORT, exist_ok=True)
    made = []
    for b in view:
        name = re.sub(r'[\\/:*?"<>|\n]+', " ", "%s - %s" % (b["title"], b["author"]) if b["author"] else b["title"]).strip()[:120] + ".md"
        open(os.path.join(OUT, name), "w", encoding="utf-8").write(markdown(b)); made.append(name)
    page = webpage(view)
    open(os.path.join(OUT, "我的划线.html"), "w", encoding="utf-8").write(page); made.append("我的划线.html")
    if os.path.isdir(FEED):
        open(os.path.join(FEED, "highlights.html"), "w", encoding="utf-8").write(page)
    for old in store.get("files", []):                                     # 以前生成、现在不再有的（书名变了）：只删自己生成过的
        if old not in made and "/" not in old and os.path.isfile(os.path.join(OUT, old)): os.remove(os.path.join(OUT, old))
    json.dump(quotes, open(STATE + "/quotes.json.tmp", "w", encoding="utf-8"), ensure_ascii=False)
    os.replace(STATE + "/quotes.json.tmp", STATE + "/quotes.json")
    for k in unsure: decision.pop(k, None)
    cleaned = clean_file(store, decision, moved) if not LIB_TROUBLE else None     # 书库数据库这一轮读不了：不生成（不然会把以前照原文修好的改回去）
    store["files"], store["sig"], store["version"] = made, ("" if LIB_TROUBLE else sig), VERSION      # 没生成的话不记"已处理"，下一轮重试
    with open(STORE + ".tmp", "w", encoding="utf-8") as fh:
        json.dump(store, fh, ensure_ascii=False, indent=0); fh.flush(); os.fsync(fh.fileno())
    os.replace(STORE + ".tmp", STORE)
    if cleaned: publish(cleaned)                                           # 先存档案（里面有别名），再把文件交出去
    return {"新收进档案": added, "档案总条数": len(store["items"]), "书": len(view), "整理后的划线": sum(b["n"] for b in view),
            "笔记": sum(b["notes"] for b in view), "修过边的": fixed, "对上章节的书": sum(1 for b in view if b["matched"]),
            "放回 Kindle 的剪贴": cleaned["说明"] if cleaned else ("书库有问题，这一轮不生成：" + "；".join(LIB_TROUBLE) if LIB_TROUBLE else "没有生成")}


# ---------- 整理过的"我的剪贴"，放回 Kindle（步骤 564） ----------
SEP = "=========="


def sig_of(data):
    return "%d-%s" % (len(data), hashlib.md5(data).hexdigest()[:16])


LOC = re.compile(r"((?:位置|[Ll]ocation)\s*#?\s*)\d+(?:\s*-\s*\d+)?")


def clean_text(raw, decision, alias, known, moved=None):
    """raw：Kindle 传上来的"我的剪贴"全文。逐块处理：被合并掉的条目去掉，划线的正文换成修好的，其余原样（标题行、位置时间行一个字不动）。
    moved（步骤 593）：书换了版本、已经迁到新版的划线——位置时间那一行里的位置号也换成新版的（时间不动）。
    alias：换过正文的块的指纹 → {"key": 档案里原始条目的指纹, "added": 那一块的时间}（下次 Kindle 把这份传回来时靠它认出"这不是新划线"）。
    返回（新全文，去掉了几块，改了几块）。认不出来的块、档案里没有的块一律原样保留。"""
    parts = raw.split(SEP)
    out, dropped, changed = [], 0, 0
    parsed = [parse(blk, "kindle") for blk in parts[:-1]]
    keys = [(alias_of(alias, its[0]) or its[0]["key"]) if len(its) == 1 else None for its in parsed]
    for n, blk in enumerate(parts[:-1]):
        its, key = parsed[n], keys[n]
        if key is None or key not in decision: out.append(blk); continue
        it = its[0]
        want = decision[key]
        if want is None: dropped += 1; continue
        if it["kind"] in ("highlight", "note") and key in keys[n + 1:]: dropped += 1; continue   # 一字不差的重复：只留最后那一块
        want = want.strip()
        mv = (moved or {}).get(key)
        mv = mv if mv and not mv.get("gone") and it["kind"] == "highlight" else None
        loc = (mv["s"], mv["e"]) if mv else (it["s"], it["e"])
        if it["kind"] != "highlight" or not want or (want == it["text"] and loc == (it["s"], it["e"])): out.append(blk); continue
        nl = "\r\n" if "\r\n" in blk else "\n"
        want = nl.join(x.strip() for x in want.splitlines() if x.strip())
        lines = blk.split(nl)
        m = next((i for i, x in enumerate(lines) if i >= 1 and x.strip("\ufeff\r\t ").startswith("-")), None)
        if m is None: out.append(blk); continue
        if loc != (it["s"], it["e"]):
            lines[m] = LOC.sub(lambda g: g.group(1) + ("%d-%d" % loc if loc[1] != loc[0] else "%d" % loc[0]), lines[m], count=1)
        new = nl.join(lines[:m + 1]) + nl + nl + want + nl
        chk = parse(new, "kindle")
        if len(chk) != 1 or chk[0]["text"] != want.replace("\r\n", "\n") or (chk[0]["s"], chk[0]["e"], chk[0]["added"]) != (loc[0], loc[1], it["added"]):
            out.append(blk); continue                                      # 换完再解析对不上：不换
        if chk[0]["key"] != key: alias[chk[0]["key"]] = {"key": key, "added": it["added"]}   # 一律登记，哪怕新指纹正好等于档案里另一条（被合并掉的那条）的指纹
        out.append(new); changed += 1
    if out: out[0] = out[0].lstrip("\r\n")
    return "".join(b + SEP for b in out) + (parts[-1] if out else ""), dropped, changed


def clean_file(store, decision, moved=None):
    """算出整理后的文件（不落盘）。返回 {"data", "sig", "说明"} 或 None。"""
    src = STATE + "/up/clippings.txt"
    if not os.path.isfile(src) or not os.path.isdir(FEED): return None
    rawb = open(src, "rb").read()
    try: raw = rawb.decode("utf-8")
    except UnicodeDecodeError: return None
    if SEP not in raw: return None
    text, dropped, changed = clean_text(raw, decision, store["alias"], store["items"], moved)
    data = text.encode("utf-8")
    if SEP.encode() not in data: return None
    return {"data": data, "sig": ("%s|%s\n" % (sig_of(rawb), sig_of(data))).encode(), "说明": "去掉 %d 条重复、改了 %d 条正文" % (dropped, changed)}


def publish(cleaned):
    """先撤掉旧的 sig（Kindle 没有 sig 就不换），再放正文，最后放新 sig：任何时候 Kindle 拿到的 sig 和正文都是配套的。"""
    try: os.remove(os.path.join(FEED, "clippings-clean.sig"))
    except OSError: pass
    for name, content in (("clippings-clean.txt", cleaned["data"]), ("clippings-clean.sig", cleaned["sig"])):
        tmp = os.path.join(FEED, "." + name + ".tmp")
        with open(tmp, "wb") as fh: fh.write(content)
        os.replace(tmp, os.path.join(FEED, name))


# ---------- 书换了版本：登记迁到新版的划线（步骤 593） ----------
def register_moves(store, report, title):
    """report = remap_sidecar.py 写的 report.json（Kindle 上这本书的每条划线：旧位置、旧文字、新位置、新文字）。
    在档案里找到对应的原始条目（同一本书、同一个起始位置号、文字一样），记进 store["moved"]：
      迁过去的 → {"s", "e", "text", "how", "from"}；新版没有的 → {"gone": 一句说明}。原始条目本身一个字不改。
    返回（登记了几条, 对不上的说明列表）。有对不上的时什么都不登记。"""
    cands = [it for it in store["items"].values() if it["title"] == title and it["kind"] == "highlight"]
    todo, bad = {}, []
    for a in report.get("annotations", []):
        if a.get("kind") != "highlight": continue
        t = norm(a.get("old_text", ""))
        hit = [it for it in cands if norm(it["text"]) == t and it["s"] == a["old_loc"][0]] or [it for it in cands if norm(it["text"]) == t]
        if not t or len(set(it["key"] for it in hit)) != 1:
            bad.append("位置 #%d 的划线在档案里找到 %d 条对应的：%s" % (a["old_loc"][0], len(hit), a.get("old_text", "")[:30])); continue
        if a.get("how") == "gone" or "new_loc" not in a:
            todo[hit[0]["key"]] = {"gone": "旧版里的划线（新版没有这一段）", "from": {"s": hit[0]["s"], "e": hit[0]["e"]}, "at": time.strftime("%F %T")}
        else:
            todo[hit[0]["key"]] = {"s": a["new_loc"][0], "e": a["new_loc"][1], "text": a["new_text"], "how": a["how"],
                                   "from": {"s": hit[0]["s"], "e": hit[0]["e"]}, "at": time.strftime("%F %T")}
    if bad: return 0, bad
    store.setdefault("moved", {}).update(todo); store["sig"] = ""           # 清掉"已处理"：下一轮重新生成
    return len(todo), []


# ---------- 产出 ----------
def markdown(b):
    o = ["# %s" % b["title"], ""]
    info = [b["author"]] if b["author"] else []
    info.append("%d 条划线" % b["n"])
    if b["notes"]: info.append("%d 条笔记" % b["notes"])
    if b["from"]: info.append(b["from"] if b["from"] == b["to"] else "%s 至 %s" % (b["from"], b["to"]))
    o += [" · ".join(info), ""]
    for chap, ents in b["groups"]:
        if chap: o += ["## %s" % chap, ""]
        for x in ents:
            if x.get("lonely"):
                o += ["✏️ %s" % x["text"].replace("\n", "  \n"), ""]
            else:
                o += ["> " + x.get("show", x["text"]).replace("\n", "\n> "), ""]
                for n in x["notes"]: o += ["✏️ %s" % n["text"].replace("\n", "  \n"), ""]
            meta = ["位置 %d" % x["s"]] if x["s"] else []
            if x["page"]: meta.insert(0, "第 %d 页" % x["page"])
            if x["added"]: meta.append(x["added"][:16])
            if x.get("orig"): meta.append("旧版位置 %d" % x["orig"]["s"])
            o += ["<sub>%s</sub>" % " · ".join(meta), ""]
    return "\n".join(o)


PAGE = r"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>我的划线</title><style>
:root{--bg:#f5efe3;--fg:#2c2620;--mu:#8c8170;--card:#fffdf7;--ac:#a0562a;--line:#e5dac6}
@media(prefers-color-scheme:dark){:root{--bg:#181613;--fg:#e9e1d3;--mu:#8f8676;--card:#22201b;--ac:#dda468;--line:#35302a}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:17px/1.8 "Songti SC","Noto Serif CJK SC","Source Han Serif SC",Georgia,serif}
main{max-width:720px;margin:0 auto;padding:20px 18px 80px}
h1{font-size:26px;margin:10px 0 0;letter-spacing:.04em}.sub{color:var(--mu);font-size:13px;font-family:system-ui,sans-serif}
#hero{margin:22px 0;padding:26px 22px;background:var(--card);border:1px solid var(--line);border-radius:14px;cursor:pointer}
#hero p{margin:0;font-size:20px;line-height:1.9}#hero .by{margin-top:14px;color:var(--mu);font-size:14px;text-align:right}
#hero .tip{font:12px system-ui,sans-serif;color:var(--mu);margin-top:8px;text-align:right;opacity:.7}
input{width:100%;padding:11px 14px;font:16px system-ui,sans-serif;border:1px solid var(--line);border-radius:10px;background:var(--card);color:var(--fg);outline:none}
details{margin-top:22px;border-top:1px solid var(--line);padding-top:14px}
summary{cursor:pointer;list-style:none;display:flex;align-items:baseline;gap:10px;flex-wrap:wrap}summary::-webkit-details-marker{display:none}
summary b{font-size:21px}summary span{color:var(--mu);font:13px system-ui,sans-serif}
h3{font:600 14px system-ui,sans-serif;color:var(--ac);margin:26px 0 6px;letter-spacing:.03em}
.q{margin:14px 0;padding:2px 0 2px 14px;border-left:3px solid var(--ac)}
.q p{margin:0;white-space:pre-wrap}.q .n{margin-top:6px;font-size:15px;color:var(--ac)}.q .n:before{content:"✏️ "}
.q .m{font:12px system-ui,sans-serif;color:var(--mu);margin-top:4px}
.q.lone{border-left-style:dashed}mark{background:#f3d27a;color:#222;border-radius:3px}
#none{display:none;color:var(--mu);margin-top:30px;text-align:center}
</style></head><body><main>
<h1>我的划线</h1><div class="sub" id="tot"></div>
<div id="hero"><p id="hq"></p><div class="by" id="hb"></div><div class="tip">点一下换一句</div></div>
<input id="s" type="search" placeholder="搜索划线、笔记、书名、章节…" autocomplete="off">
<div id="list"></div><div id="none">没有匹配的划线</div>
</main><script>
const D=__DATA__;
const E=s=>String(s).replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));
const all=[];D.books.forEach(b=>b.g.forEach(g=>g.i.forEach(x=>{if(!x.o)all.push([x.x,b.t,g.c])})));
document.getElementById("tot").textContent=D.books.length+" 本书 · "+all.length+" 条划线 · 更新于 "+D.at;
function hero(){if(!all.length)return;const r=all[Math.floor(Math.random()*all.length)];
 document.getElementById("hq").textContent=r[0];document.getElementById("hb").textContent="——《"+r[1]+"》"+(r[2]?" · "+r[2]:"")}
document.getElementById("hero").onclick=hero;hero();
function hl(s,k){s=E(s);if(!k)return s;const i=s.toLowerCase().indexOf(k.toLowerCase());return i<0?s:s.slice(0,i)+"<mark>"+s.slice(i,i+k.length)+"</mark>"+s.slice(i+k.length)}
function render(k){let h="",n=0;const kl=k.toLowerCase();
 D.books.forEach(b=>{let bh="",bn=0;const bm=k&&(b.t+b.a).toLowerCase().includes(kl);
  b.g.forEach(g=>{let gh="";const gm=bm||(k&&g.c.toLowerCase().includes(kl));
   g.i.forEach(x=>{const txt=x.x+"\n"+x.n.join("\n");if(k&&!gm&&!txt.toLowerCase().includes(kl))return;bn++;
    gh+='<div class="q'+(x.o?" lone":"")+'">'+(x.o?'<p class="n">'+hl(x.x,k)+"</p>":"<p>"+hl(x.x,k)+"</p>")+x.n.map(t=>'<p class="n">'+hl(t,k)+"</p>").join("")+'<div class="m">'+E(x.m)+"</div></div>"});
   if(gh)bh+=(g.c?"<h3>"+hl(g.c,k)+"</h3>":"")+gh});
  if(bh){n+=bn;h+="<details"+((k||D.books.length==1)?" open":"")+"><summary><b>"+hl(b.t,k)+"</b><span>"+E(b.a)+(b.a?" · ":"")+bn+" 条"+(b.d?" · "+E(b.d):"")+"</span></summary>"+bh+"</details>"}});
 document.getElementById("list").innerHTML=h;document.getElementById("none").style.display=n?"none":"block"}
document.getElementById("s").oninput=e=>render(e.target.value.trim());render("");
</script></body></html>
"""


def webpage(view):
    books = []
    for b in view:
        gs = []
        for chap, ents in b["groups"]:
            its = []
            for x in ents:
                meta = ["位置 %d" % x["s"]] if x["s"] else []
                if x["page"]: meta.insert(0, "第 %d 页" % x["page"])
                if x["added"]: meta.append(x["added"][:16])
                if x.get("orig"): meta.append("旧版位置 %d" % x["orig"]["s"])
                its.append({"x": x.get("show", x["text"]), "n": [n["text"] for n in x["notes"]], "m": " · ".join(meta), "o": 1 if x.get("lonely") else 0})
            gs.append({"c": chap, "i": its})
        books.append({"t": b["title"], "a": b["author"], "d": b["from"] if b["from"] == b["to"] else "%s 至 %s" % (b["from"], b["to"]), "g": gs})
    data = json.dumps({"at": time.strftime("%F %H:%M"), "books": books}, ensure_ascii=False).replace("</", "<\\/")
    return PAGE.replace("__DATA__", data)


if __name__ == "__main__":
    os.makedirs(STATE, exist_ok=True)
    lock = open(STATE + "/clippings.lock", "w")                             # 每分钟的循环和"刚收到上传"的触发可能同时跑：排队，最多等两分钟
    for _ in range(120):
        try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); break
        except OSError: time.sleep(1)
    else:
        print(time.strftime("%F %T"), "另一个归档进程两分钟还没跑完，这次不跑"); sys.exit(5 if "--move" in sys.argv else 0)   # 带 --move 时不能装作成功
    if "--move" in sys.argv:                                                # --move report.json 书名：登记迁移，然后照常重新生成
        i = sys.argv.index("--move"); rp, title = sys.argv[i + 1], sys.argv[i + 2]
        st = json.load(open(STORE, encoding="utf-8"))
        n, bad = register_moves(st, json.load(open(rp, encoding="utf-8")), title)
        if bad: print("没有登记：\n  " + "\n  ".join(bad)); sys.exit(4)
        with open(STORE + ".tmp", "w", encoding="utf-8") as fh:
            json.dump(st, fh, ensure_ascii=False, indent=0); fh.flush(); os.fsync(fh.fileno())
        os.replace(STORE + ".tmp", STORE)
        print(time.strftime("%F %T"), "登记了 %d 条迁到新版的划线（%s）" % (n, title))
        del sys.argv[i:i + 3]; sys.argv.append("--force")
    r = build()
    if r: print(time.strftime("%F %T"), "划线归档：" + "，".join("%s %s" % kv for kv in r.items()))
