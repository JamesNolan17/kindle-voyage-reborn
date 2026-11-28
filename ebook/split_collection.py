#!/usr/bin/env python3
"""把一本"合集"EPUB 拆成一本本独立的 EPUB（步骤 593，起因：《三毛典藏全集（14本套装）》）。只用标准库。

⚠️ 原先只在《三毛典藏全集》上逐本核对过。独立审查（2026-11-27，待办 c44808）指出：换一本合集时有几处会"静默猜错"而不是报错。
现已按审查意见加固（封面页归属、同名覆盖、目录定位、失败时不留半成品等），原则是：分不清的时候报错停下并说明原因，不猜。
即便如此，换一本新合集拆完仍要逐本人工核对一遍（书名、封面、目录跳转、正文有没有串到别的书）。

适用的合集长这样（正规出版的套装电子书多是这样）：
  · 开头有一页"总目录"，每一行是一本书的书名，链接到那本书的第一页（通常是版权页）
  · 每本书是阅读顺序里连续的一段文件；第一页前面紧挨着一页只有一张图的"封面页"
  · 导航目录（toc.ncx）顶层一条对应一本书，下面是这本书的章节（可以有两层）
  · 每本书里有自己的一页目录，链接到各章

为什么不直接信导航目录里的地址：用 mobi 库解包 Kindle 格式时，导航目录的条目"文字和层级是对的、指向的位置是错的"
（11-27 实测：它说《我的宝贝》在第 244–321 个文件，那里其实是《滚滚红尘》），而正文里的链接（总目录页、各书目录页）是对的。
所以这里：书的边界取自"总目录页"，章节的位置取自各书自己的目录页，导航目录只用它的文字和层级。

每本拆出来的书：
  · 正文文件原样拷贝（一个字节不改；只有"某个章节在书内目录页里没有链接、要靠标题文字定位"时，给那个标题加一个 id）
  · 只带它用到的图片和样式
  · 自己的封面（合集里那本书的封面图）、书名、作者、出版社、出版日期、ISBN（取自它的版权页）、语言
  · 自己的导航目录：封面 / 版权信息 / 目录 + 各章，层级和合集里一样
自检（任何一条不过就不写文件）：每个文件恰好属于一本书或属于合集开头；清单里的文件都在；目录每一条指向的文件和位置都存在；
书内链接没有指到书外的（有就列出来，默认拒绝）；XML 合法。

用法：
  split_collection.py 合集.epub 输出目录            拆，并打印每本的概况
  split_collection.py --check 合集.epub             只分析，不写文件
  加 --guess-covers：导航目录没写「封面」、但前面有和别的封面样式相同的纯图片页时，允许按样式推断为封面（默认拒绝，因为可能是上一本末尾的插图）
  加 --allow-dangling：允许书内链接指到书外（默认拒绝）"""
import html, os, posixpath, re, shutil, sys, tempfile, uuid, zipfile
import xml.dom.minidom

TAG = re.compile(r"<[^>]+>")
LINK = re.compile(r'<a\b[^>]*\bhref="([^"]+)"[^>]*>(.*?)</a>', re.S)
HEAD = re.compile(r"<(h[1-6]|div|p)\b([^>]*)>((?:(?!<(?:div|p|h[1-6])\b).)*?)</\1>", re.S)      # 标题，或者整段文字就是标题的 div / p（不含里面再套块的）
FRONT = ("封面", "版权信息", "目录", "目录CONTENTS")


def norm(s):
    return re.sub(r"\s+", "", html.unescape(TAG.sub("", s)))


def nice(s):
    return re.sub(r"\s+", " ", html.unescape(TAG.sub("", s))).strip()


TOC_NAMES = ("目录", "目录CONTENTS", "目次", "CONTENTS")            # 书内目录页的标题（norm 之后、不分大小写比较）
IMG = re.compile(r"<(?:img|image)\b", re.I)                         # <img>（普通封面）或 <image>（SVG 封面）


def safe_name(s, limit=80):
    """文件名的一段：把斜杠、冒号等不能用的字符换成空格，去掉控制字符和开头的点，限制长度（limit 是 UTF-8 字节数，不会切在一个字中间）；空了就用"无题"。
    为什么：书名 / 作者里带 "/" 会让文件被写进不存在的子目录（或写到输出目录之外）；文件名超过 255 字节会写不出来（一个汉字 3 字节）。"""
    s = re.sub(r'[\\/:*?"<>|\x00-\x1f]+', " ", s); s = re.sub(r"\s+", " ", s).strip(" .")
    s = s.encode("utf-8")[:max(limit, 0)].decode("utf-8", "ignore")      # ignore：丢掉被切断的半个字
    return s.strip(" .") or "无题"


class Collection:
    def __init__(self, path):
        self.z = zipfile.ZipFile(path); self.names = set(self.z.namelist())
        cont = self.z.read("META-INF/container.xml").decode("utf-8", "replace")
        self.opf_path = re.search(r'full-path="([^"]+)"', cont).group(1); self.base = posixpath.dirname(self.opf_path)
        self.opf = self.z.read(self.opf_path).decode("utf-8")
        self.items = {}                                              # id → (href, media-type)
        for m in re.finditer(r"<item\b[^>]*?/?>", self.opf):
            i = re.search(r'\bid="([^"]+)"', m.group(0)); h = re.search(r'\bhref="([^"]+)"', m.group(0)); t = re.search(r'\bmedia-type="([^"]+)"', m.group(0))
            if i and h: self.items[i.group(1)] = (html.unescape(h.group(1)), t.group(1) if t else "")
        self.spine = [self.full(self.items[x][0]) for x in re.findall(r'<itemref\b[^>]*\bidref="([^"]+)"', self.opf) if x in self.items]
        self.idx = dict((n, i) for i, n in enumerate(self.spine))
        self.docs = [self.z.read(n).decode("utf-8") for n in self.spine]
        self.media = dict((self.full(h), t) for h, t in self.items.values())
        ncx_name = next((self.full(h) for h, t in self.items.values() if t == "application/x-dtbncx+xml"), None)
        if not ncx_name: raise ValueError("这本书没有导航目录（toc.ncx）")
        ncx = self.z.read(ncx_name).decode("utf-8"); ncx = ncx[ncx.index("<navMap"):]
        self.nav = []; depth = 0                                      # [(层级, 文字)]
        for m in re.finditer(r"<navPoint\b[^>]*>|</navPoint>|<text>([^<]*)</text>", ncx):
            t = m.group(0)
            if t.startswith("<navPoint"): depth += 1; self.nav.append([depth, None])
            elif t == "</navPoint>": depth -= 1
            elif self.nav and self.nav[-1][1] is None: self.nav[-1][1] = nice(m.group(1))
        # 空标签会让"按文字匹配"变成"匹配任何空段落"，是静默猜错的来源，所以直接拒绝
        for k, (d, t) in enumerate(self.nav):
            if not t or not norm(t): raise ValueError("导航目录里第 %d 条（层级 %d）的文字是空的，没法按文字定位，请先修好导航目录" % (k + 1, d))

    def full(self, href):
        return posixpath.normpath(posixpath.join(self.base, href)) if self.base else posixpath.normpath(href)

    def resolve(self, doc_name, href):
        """正文里的一个链接 → (文件, 片段)；外部链接返回 (None, None)。"""
        if re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", href): return None, None
        path, _, frag = href.partition("#")
        return (doc_name if path == "" else posixpath.normpath(posixpath.join(posixpath.dirname(doc_name), path))), frag

    def links(self, i):
        return [(norm(m.group(2)), m.group(1)) for m in LINK.finditer(self.docs[i])]

    def text_len(self, i):
        d = self.docs[i]; b = d.find("<body")
        return len(norm(d[b:] if b >= 0 else d))


def body_of(doc):
    b = doc.find("<body"); return doc[b:] if b >= 0 else doc


def is_image_page(c, i):
    """只有图片、没有文字的页（封面页的样子）：有 <img> 或 SVG 的 <image>（一张或多张都算），正文不到 20 个字。"""
    return bool(IMG.search(c.docs[i])) and c.text_len(i) < 20


def is_toc_page(c, i):
    """这一页的第一个有文字的标题 / 段落是「目录」之类。"""
    for m in HEAD.finditer(body_of(c.docs[i])):
        t = norm(m.group(3))
        if t: return t.upper() in [x.upper() for x in TOC_NAMES]
    return False


def page_shape(doc):
    """页面的"模板"：去掉文件地址和 id 之后的正文标记。同一套书里的封面页模板相同，上一本末尾的插图页多半不同。"""
    return re.sub(r"\s+", " ", re.sub(r'\b(src|href|xlink:href|id)="[^"]*"', "", body_of(doc)))


def at_file_top(doc, frag):
    """锚点 frag 是否在文件开头（它前面没有文字、没有图）。找不到这个锚点也算"不在"。"""
    m = re.search(r'\bid="%s"' % re.escape(frag), doc) or re.search(r'\bname="%s"' % re.escape(frag), doc)
    if not m: return False
    before = body_of(doc[:m.start()]); lt = before.rfind("<")           # 去掉锚点所在标签本身
    before = before[:lt] if lt >= 0 else before
    return not norm(before) and not IMG.search(before)


def cover_evidence(doc):
    """页面上有 class / id 含 cover 的：算"有证据是封面"，不是猜。"""
    return bool(re.search(r'\b(?:class|id)="[^"]*cover', body_of(doc), re.I))


def plan(c, allow_cover_guess=False):
    """定出每本书：书名、文件范围、封面、书内目录页、章节目录。返回 (书的列表, 合集开头不属于任何一本的文件序号)。"""
    tops = [t for d, t in c.nav if d == 1]
    if len(tops) < 2: raise ValueError("导航目录顶层只有 %d 条，不像合集" % len(tops))
    want = [norm(t) for t in tops]
    master = None
    for i in range(min(8, len(c.spine))):
        texts = [t for t, h in c.links(i)]
        if [t for t in texts if t in want] == want: master = i; break
    if master is None: raise ValueError("开头几页里没找到和导航目录顶层一一对应的「总目录」页")
    starts = []
    for t, h in c.links(master):
        if t in want:
            f, frag = c.resolve(c.spine[master], h)
            if f not in c.idx: raise ValueError("总目录里《%s》指向的文件不在书里：%s" % (t, h))
            if frag and not at_file_top(c.docs[c.idx[f]], frag):
                # 为什么：整个文件会被划给这一本；起点若在文件中间，前面那部分其实属于上一本，会串书
                raise ValueError("总目录里《%s》的起点（%s）不在文件开头（或锚点不存在），这个工具只能按整个文件切，请人工处理" % (t, h))
            starts.append(c.idx[f])
    if starts != sorted(set(starts)) or starts[0] <= master: raise ValueError("总目录里各书的起点不是依次往后的：%r" % starts)
    subs_all = []                                                     # 每本书在导航目录里的子条目：[(层级从 1 起, 文字)]
    for d, t in c.nav:
        if d == 1: subs_all.append([])
        elif not subs_all: raise ValueError("导航目录一开始就是第 %d 层，不是顶层" % d)
        else: subs_all[-1].append((d - 1, t))
    # 封面页的判定（M1）。为什么不再只看"紧挨着的一页是不是纯图片"：上一本最后一页的插图、下一本的封面长得一样，单看页面分不清。
    # 做法：
    #  ① 总目录指向的起点页本身就是纯图片页：那就是这本书的封面页（版权页是它后面那页）；此时导航目录必须写了「封面」，否则报错。
    #     不去看起点前一页——它属于上一本。
    #  ② 起点页不是图片页：导航目录里有「封面」的书，它前面紧挨着的必须是纯图片页（并且不能连着两页），否则报错。
    #  ③ 导航目录没写「封面」、但前面紧挨着纯图片页：页面上有 class / id 含 cover 的就当封面（有证据）；
    #     否则默认报错，不猜。只有明确允许（allow_cover_guess=True / 命令行 --guess-covers）才按"和已确认的封面页样式一样"推断，
    #     并标记 cover_guess、打印 ⚠。原因：普通插图页去掉图片地址后，样式和封面页一模一样，样式推断会把上一本末尾的插图偷走。
    info_c = []
    for k, s in enumerate(starts):
        lo = master if k == 0 else starts[k - 1]                      # 封面页必须在上一本的起点之后（k=0 时在总目录页之后）
        has_entry = any(norm(t) == "封面" for d, t in subs_all[k])
        nxt = starts[k + 1] if k + 1 < len(starts) else len(c.spine)
        if is_image_page(c, s):
            if not has_entry: raise ValueError("《%s》的起点页本身是纯图片页，但导航目录没有「封面」，分不清它是封面还是正文插图，请人工判断" % tops[k])
            if s + 1 >= nxt or is_image_page(c, s + 1): raise ValueError("《%s》的起点页是纯图片页（封面），但它后面没有版权页（下一页不存在或又是纯图片页），分不清" % tops[k])
            info_c.append((has_entry, "at_start")); continue
        img = [i for i in (s - 1, s - 2) if i > lo and is_image_page(c, i)]
        if has_entry:
            if s - 1 not in img: raise ValueError("《%s》的导航目录有「封面」，但它第一页前面紧挨着的一页不是纯图片页，找不到封面页" % tops[k])
            if s - 2 in img: raise ValueError("《%s》第一页前面连着两页纯图片页，分不清哪一页（或哪几页）是封面、哪些属于上一本" % tops[k])
        info_c.append((has_entry, "before" if s - 1 in img else None))
    good = set(page_shape(c.docs[s if m == "at_start" else s - 1]) for (h, m), s in zip(info_c, starts) if h)
    firsts, covers, guessed, copys, refused = [], [], [], [], []
    for k, s in enumerate(starts):
        has_entry, mode = info_c[k]; guess = False; cp = s
        if mode == "at_start": cov = s; cp = s + 1
        elif has_entry: cov = s - 1
        elif mode == "before":
            if cover_evidence(c.docs[s - 1]): cov = s - 1
            elif page_shape(c.docs[s - 1]) not in good:
                raise ValueError("《%s》的导航目录没有「封面」，但它第一页前面有纯图片页（第 %d 页），而且和别的书确认过的封面页样式不同，分不清那是它的封面还是上一本的插图页，请人工判断" % (tops[k], s - 1))
            elif allow_cover_guess: cov = s - 1; guess = True
            else: refused.append(tops[k]); cov = None
        else: cov = None
        covers.append(cov); firsts.append(cov if cov is not None else s); guessed.append(guess); copys.append(cp)
    if refused:
        raise ValueError("这几本书的导航目录没有「封面」，但它们第一页前面有和别的封面页样式相同的纯图片页：%s。分不清那是它们的封面还是上一本末尾的插图页，默认不猜；"
                         "确认它们确实是封面后，再加 --guess-covers（allow_cover_guess=True）重跑" % "、".join("《%s》" % t for t in refused))
    books = []
    for k, title in enumerate(tops):
        first = firsts[k]; end = firsts[k + 1] if k + 1 < len(tops) else len(c.spine)
        subs = subs_all[k]
        # "start" 是这本书的版权页（封面页在它前面时，起点页是封面、版权页是后一页）
        b = {"title": title, "first": first, "start": copys[k], "end": end, "cover": covers[k], "cover_guess": guessed[k], "subs": subs}
        # 书内目录页：开头几页里，第一个标题就是「目录」的那一页（不再靠"链接最多"猜：前言、注释页链接也可能很多）
        cands = [i for i in range(copys[k], min(copys[k] + 5, end)) if is_toc_page(c, i)]
        if len(cands) > 1: raise ValueError("《%s》开头几页里有 %d 页都像目录页，分不清" % (title, len(cands)))
        if not cands and any(norm(t) in ("目录", "目录CONTENTS") for d, t in subs): raise ValueError("《%s》的导航目录有「目录」，但开头几页里找不到标题为「目录」的页" % title)
        b["tocpage"] = cands[0] if cands else None
        books.append(b)
    return books, list(range(0, firsts[0]))


def book_toc(c, b, edits):
    """这本书的导航目录：[(层级, 文字, 文件, 片段)]。edits[文件名] = 改过的内容（只在要给标题加 id 时）。返回 (目录, 没定位到的条目)。"""
    inline = []
    if b["tocpage"] is not None:
        for t, h in c.links(b["tocpage"]):
            f, frag = c.resolve(c.spine[b["tocpage"]], h)
            if f in c.idx and b["first"] <= c.idx[f] < b["end"]: inline.append((t, f, frag))
    out, missing, ptr, last_file = [], [], 0, b["start"]
    for n_sub, (lvl, label) in enumerate(b["subs"]):
        key = norm(label)
        if key == "封面" and b["cover"] is not None: out.append((lvl, label, c.spine[b["cover"]], "")); continue
        if key == "版权信息": out.append((lvl, label, c.spine[b["start"]], "")); continue
        if key in ("目录", "目录CONTENTS") and b["tocpage"] is not None: out.append((lvl, label, c.spine[b["tocpage"]], "")); continue
        j = next((k for k in range(ptr, len(inline)) if inline[k][0] == key), None)
        if j is not None:
            # 为什么：往后找到一条同名的，中间被跳过的条目如果是后面的导航条目还要用的，说明顺序对不上
            # （比如两处同名的标题、或导航目录与目录页的顺序不一致），继续下去会把后面的条目指到错的位置。
            later = set(norm(t) for _, t in b["subs"][n_sub + 1:])
            skipped = [inline[k][0] for k in range(ptr, j) if inline[k][0] in later]
            if skipped: raise ValueError("《%s》的目录对不上：导航目录的「%s」在书内目录页里要越过「%s」才找到，而后者后面还要用到，分不清顺序" % (b["title"], label, skipped[0]))
            out.append((lvl, label, inline[j][1], inline[j][2])); ptr = j + 1; last_file = c.idx[inline[j][1]]; continue
        # 书内目录页里没有这一条：在上一条所在的文件往后，按标题文字找
        hit = find_title(c, b, edits, key, last_file) or find_title(c, b, edits, key, last_file, prefix_ok=True)
        if hit: out.append((lvl, label, hit[0], hit[1])); last_file = c.idx[hit[0]]
        else: missing.append(label)
    return out, missing


def find_title(c, b, edits, key, start_i, prefix_ok=False):
    """在这本书第 start_i 个文件往后，找"整段文字等于 key"的标题 / 段落。返回 (文件, id)；没有 id 就给它加一个（记进 edits）。找不到返回 None。
    prefix_ok：只找"标题只是 key 的开头"的（比如链接文字是"清泉之旅　三毛"、标题是"清泉之旅"），至少 3 个字。
    为避免把正文里碰巧同文字的段落当成标题：
      · 书内目录页自己不参与查找（它里面一定有同样的文字，会"找到自己"）；
      · 有 h1–h6 标题符合就取第一个（别的文件里还有同文字的普通段落则报错）；
      · 只有普通 div / p 符合时，必须全书（这个范围里）只有一处，多于一处就报错（分不清是哪个）。"""
    if not key: raise ValueError("要定位的标题文字是空的")
    hs, others = [], []
    for i in range(start_i, b["end"]):
        if i == b.get("tocpage"): continue
        name = c.spine[i]; doc = edits.get(name, c.docs[i])
        for m in HEAD.finditer(doc):
            t = norm(m.group(3))
            if not t: continue
            if (t == key) if not prefix_ok else (t != key and len(t) >= 3 and key.startswith(t)):
                (hs if re.match(r"h[1-6]$", m.group(1)) else others).append((name, doc, m))
    if hs:
        # 为什么：h 标题和普通 div/p 同时符合，说明"这个文字"在书里既当过标题又当过别的段落（比如前一章里的交叉引用），
        # 取哪个都可能错。只有普通段落和 h 标题在同一个文件里时，才认 h 标题（同一页里的标题自然是它）。
        far = [x for x in others if x[0] != hs[0][0]]
        if far: raise ValueError("《%s》里「%s」既有 h 标题（%s）、又有别的文件里的普通段落（%s）都符合，分不清是哪一处" % (b["title"], key[:20], posixpath.basename(hs[0][0]), posixpath.basename(far[0][0])))
        pick = hs[0]
    elif len(others) == 1: pick = others[0]
    elif not others: return None
    else: raise ValueError("《%s》里「%s」有 %d 处都像标题（只是普通段落，没有 h 标题，例如 %s），分不清是哪一处" % (b["title"], key[:20], len(others), posixpath.basename(others[0][0])))
    name, doc, m = pick
    idm = re.search(r'\bid="([^"]+)"', m.group(2))
    if idm: return name, idm.group(1)
    n = 1
    while 'id="sc-%d"' % n in doc: n += 1
    edits[name] = doc[:m.start()] + '<%s id="sc-%d"%s>' % (m.group(1), n, m.group(2)) + doc[m.start() + len(m.group(1)) + 2 + len(m.group(2)):]
    return name, "sc-%d" % n


def repair_links(c, b, edits):
    """解包时没解出来的链接（href 是一串 X）：按链接文字去书里找对应的标题，把链接补上。返回 [(所在文件, 文字, 新地址 或 None)]。"""
    done = []
    for i in range(b["first"], b["end"]):
        name = c.spine[i]
        while True:
            doc = edits.get(name, c.docs[i])
            m = re.search(r'(<a\b[^>]*\bhref=")(X{8,})("[^>]*>)(.*?)</a>', doc, re.S)
            if not m: break
            key = norm(m.group(4))
            hit = (find_title(c, b, edits, key, i + 1) or find_title(c, b, edits, key, i + 1, prefix_ok=True)) if key else None   # 链接文字为空（比如只是个图）没法按文字找
            doc = edits.get(name, c.docs[i]); m = re.search(r'(<a\b[^>]*\bhref=")(X{8,})("[^>]*>)(.*?)</a>', doc, re.S)
            if hit:
                href = posixpath.relpath(hit[0], posixpath.dirname(name)) + "#" + hit[1]
                edits[name] = doc[:m.start(2)] + html.escape(href, quote=True) + doc[m.end(2):]
            else:
                edits[name] = doc[:m.start(2)] + "#" + doc[m.end(2):]                 # 实在找不到：改成不跳转的空链接（文字保留），并报出来
            done.append((posixpath.basename(name), nice(m.group(4)), (posixpath.basename(hit[0]) + "#" + hit[1]) if hit else None))
    return done


def meta_from_copyright(c, b):
    """从版权页取 书名 / 作者 / 出版社 / 出版日期 / ISBN。取不到的留空。"""
    d = c.docs[b["start"]]; body = d[d.find("<body"):]
    lines = [nice(x) for x in re.split(r"</p>|</div>|</h[1-6]>|<br\s*/?>", body)]
    def get(k):
        # 标签里可能夹空格 / 全角空格（"书　名：""出版 日期："），所以先去掉空白再比；值取第一个冒号之后的部分
        for l in lines:
            if re.search(r"[：:]", l):
                left, right = re.split(r"[：:]", l, 1)
                if norm(left).upper() == k.upper(): return right.strip()
        return ""
    return {"title": get("书名"), "author": get("作者"), "publisher": get("出版社"), "date": get("出版日期"), "isbn": get("ISBN")}


def build(c, b, out_path=None, allow_dangling=False):
    """生成一本书。返回概况；自检不过抛 ValueError。"""
    files = c.spine[b["first"]:b["end"]]; inside = set(files); edits = {}
    repaired = repair_links(c, b, edits)
    toc, missing = book_toc(c, b, edits)
    if missing: raise ValueError("《%s》有 %d 条目录定位不到：%s" % (b["title"], len(missing), "、".join(missing[:6])))
    res, dangling = set(), []
    for name in files:
        doc = edits.get(name, c.docs[c.idx[name]]); base = posixpath.dirname(name)
        for m in re.finditer(r'\b(?:src|href)="([^"]+)"', doc):
            v = html.unescape(m.group(1))
            if re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", v) or v.startswith("#"): continue
            p = posixpath.normpath(posixpath.join(base, v.split("#")[0]))
            if p.lower().endswith((".xhtml", ".html", ".htm")):
                if p not in inside: dangling.append((posixpath.basename(name), v))
            elif p in c.names: res.add(p)
            else: dangling.append((posixpath.basename(name), v))
    for p in list(res):                                               # 样式里引用的字体 / 图片
        if p.lower().endswith(".css"):
            css = c.z.read(p).decode("utf-8", "replace")
            for u in re.findall(r"url\(\s*['\"]?([^'\")]+)", css):
                q = posixpath.normpath(posixpath.join(posixpath.dirname(p), u))
                if q in c.names: res.add(q)
    if dangling and not allow_dangling:
        raise ValueError("《%s》里有 %d 个链接 / 资源指到书外或不存在，例如 %s → %s" % (b["title"], len(dangling), dangling[0][0], dangling[0][1]))
    ids = {}
    for name in files:
        ids[name] = set(re.findall(r'\bid="([^"]+)"', edits.get(name, c.docs[c.idx[name]])))
    for lvl, label, f, frag in toc:
        if f not in inside or (frag and frag not in ids[f]): raise ValueError("《%s》目录里「%s」指向的位置不存在：%s#%s" % (b["title"], label, f, frag))
    meta = meta_from_copyright(c, b)
    title = meta["title"] or b["title"]
    cover_img = None
    if b["cover"] is not None:
        m = re.search(r'<img\b[^>]*\bsrc="([^"]+)"', c.docs[b["cover"]]) or re.search(r'<image\b[^>]*\bhref="([^"]+)"', c.docs[b["cover"]])
        if m: cover_img = posixpath.normpath(posixpath.join(posixpath.dirname(c.spine[b["cover"]]), html.unescape(m.group(1))))
    rel = lambda p: posixpath.relpath(p, c.base) if c.base else p
    esc = lambda s: html.escape(s, quote=True)
    man, sp = [], []
    for k, name in enumerate(files):
        man.append('<item id="t%04d" href="%s" media-type="application/xhtml+xml"/>' % (k, esc(rel(name)))); sp.append('<itemref idref="t%04d"/>' % k)
    for k, p in enumerate(sorted(res)):
        mt = c.media.get(p) or ("text/css" if p.endswith(".css") else "image/jpeg" if p.lower().endswith((".jpg", ".jpeg")) else "image/png" if p.lower().endswith(".png") else "application/octet-stream")
        man.append('<item id="%s" href="%s" media-type="%s"/>' % ("cover-image" if p == cover_img else "r%04d" % k, esc(rel(p)), mt))
    man.append('<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>')
    uid = meta["isbn"] or str(uuid.uuid5(uuid.NAMESPACE_URL, "split:" + title))
    md = ['<dc:title>%s</dc:title>' % esc(title), '<dc:creator opf:role="aut">%s</dc:creator>' % esc(meta["author"] or "")] if meta["author"] else ['<dc:title>%s</dc:title>' % esc(title)]
    md += ['<dc:language>zh</dc:language>', '<dc:identifier id="uid"%s>%s</dc:identifier>' % (' opf:scheme="ISBN"' if meta["isbn"] else "", esc(uid))]
    if meta["publisher"]: md.append('<dc:publisher>%s</dc:publisher>' % esc(meta["publisher"]))
    if re.match(r"^\d{4}-\d{2}-\d{2}$", meta["date"]): md.append('<dc:date opf:event="publication">%s</dc:date>' % meta["date"])
    if cover_img: md.append('<meta name="cover" content="cover-image"/>')
    guide = '<guide><reference type="cover" title="封面" href="%s"/></guide>' % esc(rel(c.spine[b["cover"]])) if b["cover"] is not None else ""
    opf = ('<?xml version="1.0" encoding="utf-8"?>\n<package version="2.0" xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid">\n'
           '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">\n%s\n</metadata>\n<manifest>\n%s\n</manifest>\n<spine toc="ncx">\n%s\n</spine>\n%s\n</package>\n'
           % ("\n".join(md), "\n".join(man), "\n".join(sp), guide))
    pts, n, open_lvl = [], 0, 0
    for lvl, label, f, frag in toc:
        n += 1
        while open_lvl >= lvl: pts.append("</navPoint>"); open_lvl -= 1
        src = rel(f) + ("#" + frag if frag else "")
        pts.append('<navPoint id="np%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="%s"/>' % (n, n, html.escape(label, quote=False), esc(src))); open_lvl = lvl
    while open_lvl >= 1: pts.append("</navPoint>"); open_lvl -= 1
    depth = max([l for l, _, _, _ in toc] or [1])
    ncx = ('<?xml version="1.0" encoding="utf-8"?>\n<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="zh">\n<head><meta name="dtb:uid" content="%s"/><meta name="dtb:depth" content="%d"/>'
           '<meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>\n<docTitle><text>%s</text></docTitle>\n<navMap>\n%s\n</navMap>\n</ncx>\n'
           % (esc(uid), depth, html.escape(title, quote=False), "\n".join(pts)))
    for what, text in (("清单", opf), ("导航目录", ncx)):
        try: xml.dom.minidom.parseString(text.encode("utf-8"))
        except Exception as e: raise ValueError("《%s》生成的%s不是合法 XML：%r" % (title, what, e))
    for name, doc in edits.items():
        try: xml.dom.minidom.parseString(c.docs[c.idx[name]].encode("utf-8"))
        except Exception: continue
        try: xml.dom.minidom.parseString(doc.encode("utf-8"))
        except Exception as e: raise ValueError("《%s》给标题加 id 后 %s 不再是合法 XML：%r" % (title, name, e))
    info = {"title": title, "nav_title": b["title"], "author": meta["author"], "publisher": meta["publisher"], "date": meta["date"], "isbn": meta["isbn"], "files": len(files), "first": b["first"], "last": b["end"] - 1,
            "chars": sum(c.text_len(c.idx[n_]) for n_ in files), "images": sum(1 for p in res if not p.endswith(".css")), "toc": len(toc), "toc_top": sum(1 for t in toc if t[0] == 1),
            "cover": posixpath.basename(cover_img) if cover_img else None, "cover_guess": b["cover_guess"], "edited": sorted(posixpath.basename(x) for x in edits), "dangling": dangling, "repaired": repaired}
    if out_path:
        tmp = out_path + ".tmp"; z = zipfile.ZipFile(tmp, "w")
        z.writestr(zipfile.ZipInfo("mimetype"), "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        z.writestr("META-INF/container.xml", '<?xml version="1.0"?>\n<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="%s" media-type="application/oebps-package+xml"/></rootfiles></container>\n' % c.opf_path, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr(c.opf_path, opf, compress_type=zipfile.ZIP_DEFLATED)
        z.writestr(posixpath.join(c.base, "toc.ncx") if c.base else "toc.ncx", ncx, compress_type=zipfile.ZIP_DEFLATED)
        for name in files: z.writestr(name, edits[name].encode("utf-8") if name in edits else c.z.read(name), compress_type=zipfile.ZIP_DEFLATED)
        for p in sorted(res): z.writestr(p, c.z.read(p), compress_type=zipfile.ZIP_STORED if p.lower().endswith((".jpg", ".jpeg", ".png", ".gif")) else zipfile.ZIP_DEFLATED)
        z.close(); os.replace(tmp, out_path)
        info["path"] = out_path
    return info


def out_name(b, meta):
    """书名 - 作者.epub；书名和作者合计不超过约 200 字节（作者最多 60 字节），加上 " - " 和 ".epub" 仍在文件系统的 255 字节之内。"""
    au = safe_name(meta["author"] or "佚名", 60)
    return "%s - %s.epub" % (safe_name(meta["title"] or b["title"], 200 - len(au.encode("utf-8"))), au)


def split(src, outdir=None, allow_dangling=False, allow_cover_guess=False):
    c = Collection(src); books, front = plan(c, allow_cover_guess)
    covered = list(front)
    for b in books: covered += list(range(b["first"], b["end"]))
    if covered != list(range(len(c.spine))): raise ValueError("文件没有被恰好分完（有遗漏或重叠）")
    names = [out_name(b, meta_from_copyright(c, b)) for b in books]
    # 同名（书名、作者都一样；不分大小写，因为 NAS / U 盘上的文件系统可能不分）会互相覆盖，先查，不写任何东西。
    # --check（不写文件）时也查，这样"只分析"的结论和真拆一致。
    seen = {}
    for k, n in enumerate(names):
        if n.lower() in seen: raise ValueError("第 %d 本《%s》和第 %d 本《%s》生成的文件名一样（%s），会互相覆盖；请人工区分后再拆" % (seen[n.lower()] + 1, books[seen[n.lower()]]["title"], k + 1, books[k]["title"], n))
        seen[n.lower()] = k
    created = False
    if outdir:
        have = set(x.lower() for x in os.listdir(outdir)) if os.path.isdir(outdir) else set()       # 已有的文件也不分大小写比
        exist = [n for n in names if n.lower() in have]
        if exist: raise ValueError("输出目录里已经有同名文件，不覆盖：%s" % "、".join(exist[:3]))
        created = not os.path.isdir(outdir); os.makedirs(outdir, exist_ok=True)
    infos = []
    if not outdir:
        infos = [build(c, b, None, allow_dangling) for b in books]
    else:
        # 为什么先写临时目录：第 5 本失败时，前 4 本不能已经躺在输出目录里（看着像"拆好了"）。全部生成成功才挪过去。
        tmp = tempfile.mkdtemp(prefix=".split-tmp-", dir=outdir)         # 和目标同一个目录：挪动是原子的、不会跨盘拷贝
        moved = []; done = False
        try:
            for b, n in zip(books, names): infos.append(build(c, b, os.path.join(tmp, n), allow_dangling))
            for n, i in zip(names, infos):
                os.replace(os.path.join(tmp, n), os.path.join(outdir, n)); moved.append(n); i["path"] = os.path.join(outdir, n)
            done = True
        except BaseException:
            for n in moved:                                               # 挪到一半出错：把已经挪过去的撤回，不留半套
                try: os.remove(os.path.join(outdir, n))
                except OSError: pass
            raise
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
            if created and not done:                                      # 输出目录是这次新建的：失败就连空目录一起删掉（里面有别的东西则不动）
                try: os.rmdir(outdir)
                except OSError: pass
    return infos, [posixpath.basename(c.spine[i]) for i in front]


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x not in ("--allow-dangling", "--guess-covers")]
    if len(a) == 2 and a[0] == "--check": src, out = a[1], None
    elif len(a) == 2: src, out = a
    else: print(__doc__); sys.exit(2)
    try: infos, front = split(src, out, "--allow-dangling" in sys.argv, "--guess-covers" in sys.argv)
    except ValueError as e: print("没有处理：%s" % e); sys.exit(1)
    print("合集开头不属于任何一本的页：%s" % "、".join(front))
    for k, i in enumerate(infos, 1):
        print("%2d 《%s》 %s | %s %s ISBN %s | 文件 %d 个（第 %d–%d）约 %d 字 | 图 %d | 目录 %d 条（顶层 %d）| 封面 %s%s%s%s" % (
            k, i["title"], i["author"], i["publisher"], i["date"], i["isbn"], i["files"], i["first"], i["last"], i["chars"], i["images"], i["toc"], i["toc_top"], i["cover"],
            " | 改过的文件：%s" % ",".join(i["edited"]) if i["edited"] else "", " | 指到书外的链接 %d 个" % len(i["dangling"]) if i["dangling"] else "",
            " | ⚠ 封面是靠页面样式推断的（导航目录没写封面），请核对" if i["cover_guess"] else ""))
        for f, t, to in i["repaired"]: print("      补了一个坏链接：%s 里的「%s」→ %s" % (f, t, to or "没找到对应的标题，改成不跳转"))
    print("共 %d 本%s" % (len(infos), "，已写到 %s" % out if out else "（只是分析，没写文件）"))
