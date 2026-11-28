#!/usr/bin/env python3
"""把"整本书挤在一个（或几个）文件里、篇名只是普通段落"的 EPUB 按篇名切成章，并建目录（步骤 581，步骤 582 按审查意见重写）。只用标准库。

从 txt 转出来的电子书常是这样：一个正文文件、上千个 <p>，篇名和正文长得一样，目录是空的。
哪些段落是篇名没法可靠地猜（短句对白、"一 二 三"小节、信末的"祝 平安喜乐"都像标题），所以篇名由人（或 AI 看过全文后）列在一个文本文件里，一行一个，
这个工具只做确定的事：
  · 每个篇名必须在全书正文里恰好对上一个"整段文字等于它"的段落，而且顺序和清单一致；有一个对不上或对上多个就整本不动
  · 那个段落改成 <h2>，从它开始另起一个文件（Kindle 上就是另起一页）；一个文件里第一个篇名之前的内容留在原文件
  · 正文分在几个文件里也行（书库转出来的 EPUB 常按大小切成几段）；篇名包在 <div> 之类的外层里也行（切口处把外层关上、在新文件里重新打开）
  · 书里的链接跟着改：脚注、交叉引用指向的位置如果被切到了别的文件，链接改成指向新文件
  · 书的清单、阅读顺序、目录（toc.ncx，以及 EPUB3 的 nav 目录页）跟着改；目录一条对应一章
  · 写完自检，任何一条不过就不写文件：所有段落的文字按顺序连起来和原书一字不差；原来是合法 XML 的文件切完仍然合法；断掉的链接不比原书多

用法：
  chapters_from_titles.py in.epub out.epub 篇名.txt      （out 不能和 in 是同一个文件）
  chapters_from_titles.py --check in.epub 篇名.txt        只报告对得上几个，不写文件"""
import html, os, posixpath, re, sys, urllib.parse, zipfile
import xml.dom.minidom

TAG = re.compile(r"<[^>]+>")
PARA = re.compile(r"<p\b[^>]*>(.*?)</p>", re.S)
ANYTAG = re.compile(r"<!--.*?-->|<(/?)([A-Za-z][\w:.-]*)((?:\"[^\"]*\"|'[^']*'|[^>\"'])*)>", re.S)
VOID = {"br", "hr", "img", "input", "meta", "link", "area", "base", "col", "embed", "source", "track", "wbr"}
HREF = re.compile(r"""(\bhref\s*=\s*)(["'])(.*?)\2""", re.S)           # 双引号、单引号、等号两边带空格的写法都认
ID = re.compile(r"""(?<![\w:-])id\s*=\s*(["'])(.*?)\1""", re.S)
ENTITY = re.compile(r"&([A-Za-z][A-Za-z0-9]*);")


def text_of(h):
    return html.unescape(re.sub(r"\s+", " ", TAG.sub("", h))).strip()


def paragraphs(s):
    """正文里每个块（p / h1–h6）的文字，按顺序。自检用。"""
    return [t for t in (text_of(m.group(2)) for m in re.finditer(r"<(p|h[1-6])\b[^>]*>(.*?)</\1>", s, re.S)) if t]


def wellformed(s):
    """是不是合法 XML。&nbsp; 这类 HTML 实体在没有声明的文件里不算错（很多书这么写），先换成数字写法再查。"""
    s = ENTITY.sub(lambda m: m.group(0) if m.group(1) in ("amp", "lt", "gt", "quot", "apos") else "&#160;", s)
    try: xml.dom.minidom.parseString(s.encode("utf-8")); return True
    except Exception: return False


def locate(pages, titles):
    """pages = [(文件路径, 内容)]（按阅读顺序）。返回 {文件路径: [(篇名, 段落起点, 段落终点)]}；对不上就抛 ValueError，说清是哪一个。"""
    by_text = {}
    for i, (n, s) in enumerate(pages):
        for m in PARA.finditer(s):
            by_text.setdefault(text_of(m.group(1)), []).append((i, m.start(), m.end()))
    out, last = {}, (-1, -1)
    for t in titles:
        hits = by_text.get(t, [])
        if len(hits) != 1:
            raise ValueError("篇名「%s」在正文里对上了 %d 个段落（要恰好 1 个）" % (t, len(hits)))
        i, a, z = hits[0]
        if (i, a) <= last:
            raise ValueError("篇名「%s」出现的位置在上一个篇名之前，清单顺序和书不一致" % t)
        out.setdefault(pages[i][0], []).append((t, a, z)); last = (i, a)
    return out


def open_tags(content, pos):
    """content（<body> 里面的内容）在 pos 这个位置还没关上的外层标签，从外到内 [(标签名, 开标签原文)]。"""
    stack = []
    for m in ANYTAG.finditer(content, 0, pos):
        name = m.group(2)
        if name is None: continue                                    # 注释
        if m.group(1):                                               # 关标签：弹到同名的那一层
            for k in range(len(stack) - 1, -1, -1):
                if stack[k][0] == name: del stack[k:]; break
        elif not m.group(3).rstrip().endswith("/") and name.lower() not in VOID:
            stack.append((name, m.group(0)))
    return stack


def split(s, marks):
    """把一个正文文件切开：返回 (留在原文件的内容, [(篇名, 新文件内容), …])。切口落在外层标签里面时，把外层在上一个文件里关上、在下一个文件里重新打开（去掉 id，免得重复）。"""
    b = re.search(r"<body\b[^>]*>", s); e = s.rfind("</body>")
    if not b or e < 0: raise ValueError("正文文件没有 <body>，不敢切")
    head, tail, c0 = s[:b.end()], s[e:], b.end()
    content = s[c0:e]
    stacks = [open_tags(content, a - c0) for _, a, _ in marks]
    closers = lambda st: "".join("</%s>" % n for n, _ in reversed(st))
    reopen = lambda st: "".join(re.sub(r"""\s+id\s*=\s*(["']).*?\1""", "", t, flags=re.S) for _, t in st)
    front = head + s[c0:marks[0][1]].rstrip() + closers(stacks[0]) + "\n" + tail
    chaps = []
    for i, (t, a, z) in enumerate(marks):
        last = i + 1 == len(marks)
        body = s[z:e] if last else s[z:marks[i + 1][1]].rstrip() + closers(stacks[i + 1])
        pid = ID.search(PARA.match(s, a).group(0).split(">", 1)[0] if PARA.match(s, a) else "")     # 篇名那一段自己带的 id（别处可能有链接指向它）留在新标题上
        chaps.append((t, head + "\n" + reopen(stacks[i]) + "<h2%s>%s</h2>" % (' id="%s"' % html.escape(html.unescape(pid.group(2)), quote=True) if pid else "", html.escape(t, quote=False)) + body.rstrip() + "\n" + tail))
    return front, chaps


def ids_in(s):
    return set(html.unescape(m.group(2)) for m in ID.finditer(s))


def relink(text, ref, orig, moved):
    """把 text（最终放在 ref 这个路径；它的内容原来属于 orig 这个文件）里指向"被切开的文件"的链接改到新位置。
    moved = {被切开的文件: {id: 这个 id 现在所在的文件}}。别的链接一个字不动。"""
    def fix(m):
        v = html.unescape(m.group(3))
        if re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", v) or v == "#" or "?" in v: return m.group(0)   # http: / mailto: 之类、空锚点、带查询串的：不动
        path, sep, frag = v.partition("#")
        target = orig if path == "" else posixpath.normpath(posixpath.join(posixpath.dirname(orig), urllib.parse.unquote(path)))
        if target not in moved: return m.group(0)
        now_in = moved[target].get(urllib.parse.unquote(frag), target) if frag else target
        if now_in == target and ref == orig: return m.group(0)                              # 还在原处，引用它的文件也没挪：不用改
        if now_in == ref: new = "#" + frag if frag else urllib.parse.quote(posixpath.basename(ref), safe="/")
        else: new = urllib.parse.quote(posixpath.relpath(now_in, posixpath.dirname(ref) or "."), safe="/") + (sep + frag if frag else "")
        return m.group(1) + m.group(2) + html.escape(new, quote=True) + m.group(2)
    return HREF.sub(fix, text)


def dangling(docs):
    """docs = {路径: 内容}。数一数"指向书里某个文件的某个 id、但那里没有这个 id"的链接。"""
    ids = dict((n, ids_in(s)) for n, s in docs.items())
    bad = []
    for n, s in docs.items():
        for m in HREF.finditer(s):
            v = html.unescape(m.group(3))
            if "#" not in v or v.endswith("#") or "?" in v or re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", v): continue
            path, _, frag = v.partition("#")
            target = n if path == "" else posixpath.normpath(posixpath.join(posixpath.dirname(n), urllib.parse.unquote(path)))
            if target in ids and urllib.parse.unquote(frag) not in ids[target]: bad.append((n, v))
    return bad


def process(src, titles, dst=None):
    if not titles: raise ValueError("篇名清单是空的")
    if dst and os.path.exists(dst) and os.path.samefile(src, dst): raise ValueError("输出文件不能和输入是同一个文件")
    zin = zipfile.ZipFile(src); names = zin.namelist()
    cont = zin.read("META-INF/container.xml").decode("utf-8", "replace")
    opf = re.search(r'full-path="([^"]+)"', cont).group(1); base = posixpath.dirname(opf)
    o = zin.read(opf).decode("utf-8")
    ncx_name = next((n for n in names if n.lower().endswith(".ncx")), None)
    if not ncx_name: raise ValueError("这本书没有 toc.ncx，不处理")
    nbase = posixpath.dirname(ncx_name)
    resolve = lambda href: posixpath.normpath(posixpath.join(base, urllib.parse.unquote(href))) if base else posixpath.normpath(urllib.parse.unquote(href))
    # 按阅读顺序列出正文文件，并记住每个文件在清单 / 阅读顺序里的那一行（自闭合和 <item …></item> 两种写法都认）
    item_of, nav_page = {}, None
    for m in re.finditer(r"<item\b[^>]*?(?:/>|>\s*</item>)", o, re.S):
        iid = re.search(r'\bid="([^"]+)"', m.group(0)); href = re.search(r'\bhref="([^"]+)"', m.group(0))
        if not (iid and href): continue
        item_of[iid.group(1)] = (m.group(0), html.unescape(href.group(1)))
        if re.search(r'\bproperties="[^"]*\bnav\b', m.group(0)): nav_page = resolve(html.unescape(href.group(1)))
    pages, where = [], {}
    for m in re.finditer(r'<itemref\b[^>]*\bidref="([^"]+)"[^>]*?(?:/>|>\s*</itemref>)', o, re.S):
        if m.group(1) not in item_of: continue
        tag, href = item_of[m.group(1)]
        n = resolve(href)
        if n in names and n.lower().endswith((".xhtml", ".html", ".htm")) and n not in where:
            where[n] = (m.group(1), tag, href, m.group(0)); pages.append(n)
    if not pages: raise ValueError("在书的清单里没读出正文文件（清单的写法不认识），不处理")
    docs = {}
    for n in names:
        if not n.lower().endswith((".xhtml", ".html", ".htm")): continue
        try: docs[n] = zin.read(n).decode("utf-8")                         # 严格按 UTF-8 读：读不通就整本不动（硬读会把字变成乱码再写回去）
        except UnicodeDecodeError: raise ValueError("%s 不是 UTF-8 编码，这个工具不处理（先把书转成 UTF-8）" % n)
    pages = [(n, docs[n]) for n in pages]
    marks = locate(pages, titles)
    # 1) 切
    pieces, moved, new_names, points, o2, num = {}, {}, set(), [], o, 0        # pieces[原文件] = [(路径, 内容, 篇名或 None)]
    for n, s in pages:
        if n not in marks: continue
        iid, tag, href, ref = where[n]
        front, chaps = split(s, marks[n])
        stem, ext = posixpath.splitext(n); hstem, hext = posixpath.splitext(href)
        made, items, refs = [(n, front, None)], "", ""
        for i, (t, body) in enumerate(chaps, 1):
            fn = "%s_c%02d%s" % (stem, i, ext)
            if fn in names or fn in new_names: raise ValueError("文件名 %s 已经存在" % fn)
            new_names.add(fn)
            nid = "%s_c%02d" % (iid, i)
            while nid in item_of: nid += "x"
            item_of[nid] = None
            made.append((fn, body, t))
            items += '\n<item id="%s" media-type="application/xhtml+xml" href="%s_c%02d%s" />' % (nid, html.escape(hstem, quote=True), i, hext)
            refs += '\n<itemref idref="%s"/>' % nid
        if o2.count(tag) != 1 or o2.count(ref) != 1: raise ValueError("书的清单里 %s 那一行不唯一，不敢改" % href)
        o2 = o2.replace(tag, tag + items, 1).replace(ref, ref + refs, 1)
        before = paragraphs(s); after = [x for _, b, _ in made for x in paragraphs(b)]
        if before != after: raise ValueError("%s 切完以后文字和原书不一样（原 %d 段，现 %d 段），不写文件" % (n, len(before), len(after)))
        if wellformed(s):
            for fn, b, _ in made:
                if not wellformed(b): raise ValueError("%s 切出来的 %s 不是合法 XML（这本书的排版结构这个工具处理不了），不写文件" % (n, posixpath.basename(fn)))
        pieces[n] = made
        moved[n] = dict((i_, fn) for fn, b, _ in made for i_ in ids_in(b))
    # 2) 链接跟着改
    out_docs = {}
    for n, s in docs.items():
        if n in pieces:
            for fn, b, _ in pieces[n]: out_docs[fn] = relink(b, fn, n, moved)
        else:
            out_docs[n] = relink(s, n, n, moved)
    o2 = relink(o2, opf, opf, moved)
    was, now_bad = dangling(docs), dangling(out_docs)
    if len(now_bad) > len(was): raise ValueError("切完以后断掉的链接变多了（原 %d 条，现 %d 条，例如 %s → %s），不写文件" % (len(was), len(now_bad), now_bad[0][0], now_bad[0][1]))
    # 3) 目录：toc.ncx，以及 EPUB3 的 nav 目录页
    chapters, nav_li = [], []
    for n, _ in pages:
        for fn, b, t in pieces.get(n, []):
            if t is None: continue
            num += 1; chapters.append((t, len(paragraphs(b)) - 1))
            src_rel = urllib.parse.quote(posixpath.relpath(fn, nbase or "."), safe="/")
            points.append('<navPoint id="np%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="%s"/></navPoint>' % (num, num, html.escape(t, quote=False), html.escape(src_rel, quote=True)))
            if nav_page: nav_li.append('<li><a href="%s">%s</a></li>' % (html.escape(urllib.parse.quote(posixpath.relpath(fn, posixpath.dirname(nav_page) or "."), safe="/"), quote=True), html.escape(t, quote=False)))
    ncx = zin.read(ncx_name).decode("utf-8")
    ncx2, k = re.subn(r"<navMap>.*?</navMap>", lambda _: "<navMap>\n" + "\n".join(points) + "\n</navMap>", ncx, count=1, flags=re.S)
    if k != 1: raise ValueError("toc.ncx 里没有 navMap")
    if nav_page:
        if nav_page not in out_docs: raise ValueError("清单里登记了 nav 目录页 %s，但书里没有这个文件" % nav_page)
        nd = out_docs[nav_page]
        m = re.search(r'<nav\b[^>]*epub:type="toc"[^>]*>', nd)
        end = nd.find("</nav>", m.end()) if m else -1                           # nav 不会套 nav：目录这一段到它后面第一个 </nav> 为止
        a_ol = nd.find("<ol", m.end(), end) if end > 0 else -1; z_ol = nd.rfind("</ol>", m.end(), end) if end > 0 else -1
        if a_ol < 0 or z_ol < a_ol: raise ValueError("nav 目录页里没找到目录列表（<nav epub:type=\"toc\"> 里的 <ol>），不敢只改一半目录")
        out_docs[nav_page] = nd[:a_ol] + "<ol>\n" + "\n".join(nav_li) + "\n</ol>" + nd[z_ol + 5:]
    relinked = sorted(n for n in docs if n not in pieces and out_docs[n] != docs[n])
    if dst:
        tmp = dst + ".tmp"
        out = zipfile.ZipFile(tmp, "w")
        out.writestr(zipfile.ZipInfo("mimetype"), zin.read("mimetype"), compress_type=zipfile.ZIP_STORED)
        for n in names:
            if n == "mimetype": continue
            if n in pieces or n in relinked: d = out_docs[n].encode("utf-8")
            elif n == opf: d = o2.encode("utf-8")
            elif n == ncx_name: d = ncx2.encode("utf-8")
            else: d = zin.read(n)                                                    # 没改的文件原样拷，一个字节不动
            out.writestr(n, d, compress_type=zipfile.ZIP_DEFLATED)
            for fn, _, t in pieces.get(n, []):
                if t is not None: out.writestr(fn, out_docs[fn].encode("utf-8"), compress_type=zipfile.ZIP_DEFLATED)
        out.close()
        os.replace(tmp, dst)
    return {"pages": [n for n, _ in pages if n in pieces], "chapters": chapters, "front": sum(len(paragraphs(pieces[n][0][1])) for n in pieces),
            "paragraphs": sum(len(paragraphs(s)) for n, s in pages if n in marks), "relinked": relinked,
            "dangling_before": len(was), "dangling_after": len(now_bad), "nav": bool(nav_page)}


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == "--check": src, dst, tf = a[1], None, a[2]
    elif len(a) == 3: src, dst, tf = a
    else: print(__doc__); sys.exit(2)
    titles = [l.strip() for l in open(tf, encoding="utf-8") if l.strip()]
    try: st = process(src, titles, dst)
    except ValueError as err: print("没有处理：%s" % err); sys.exit(1)
    print("切成 %d 章（涉及 %d 个文件，原来 %d 段，其中 %d 段留在原文件；书里断掉的链接：原 %d 条，现 %d 条%s）%s" % (
        len(st["chapters"]), len(st["pages"]), st["paragraphs"], st["front"], st["dangling_before"], st["dangling_after"], "；同时改了 nav 目录页" if st["nav"] else "", "" if dst else "；只是检查，没写文件"))
    for t, n in st["chapters"]: print("   %s（%d 段）" % (t, n))
