#!/usr/bin/env python3
"""给"没有目录"的 EPUB 补一份目录（步骤 543）。只用标准库。

有些书（比如从旧 Kindle 文件拆出来的）目录文件 toc.ncx 是空的，Kindle 的"前往"菜单里就没有章节。
这个工具按正文里的大标题（h1，没有 h1 就用 h2）重建目录：
  · 每个带大标题的文件算一章，标题里的换行并成一个空格
  · 合集（一个文件里装了几本书）：标题是"版权信息"且页面里写着"书名：XXX"的，当作一本书的开头，
    目录里显示成 XXX，后面的章节都缩进挂在它下面
已经有目录（navMap 里有 2 条以上）的书不动，除非加 --force；只有 1 条的当作没有目录。

用法：
  toc_from_headings.py in.epub out.epub [--force]
  toc_from_headings.py --check in.epub"""
import html, os, posixpath, re, sys, zipfile

TAG = re.compile(r"<[^>]+>")


def text_of(h):
    return html.unescape(re.sub(r"\s+", " ", TAG.sub(" ", h))).replace(" ", " ").strip()


def spine_files(z):
    """按阅读顺序返回正文文件在压缩包里的路径，以及 opf、ncx 的路径。"""
    cont = z.read("META-INF/container.xml").decode("utf-8", "replace")
    opf = re.search(r'full-path="([^"]+)"', cont).group(1)
    s = z.read(opf).decode("utf-8", "replace")
    base = posixpath.dirname(opf)
    items = {}
    for m in re.finditer(r"<item\b[^>]*>", s):
        tag = m.group(0)
        i, h = re.search(r'\bid="([^"]+)"', tag), re.search(r'\bhref="([^"]+)"', tag)
        if i and h:
            items[i.group(1)] = (posixpath.normpath(posixpath.join(base, h.group(1))), tag)
    order = [items[i][0] for i in re.findall(r'<itemref\b[^>]*\bidref="([^"]+)"', s) if i in items]
    ncx = next((p for p, tag in items.values() if "dtbncx" in tag or p.endswith(".ncx")), None)
    return order, opf, ncx


def headings(z, order):
    """[(文件路径, 标题, 层级)]，层级 0 = 顶层，1 = 挂在上一本书下面。"""
    docs = []
    for p in order:
        try:
            docs.append((p, z.read(p).decode("utf-8", "replace")))
        except KeyError:
            continue
    level_tag = "h1" if any(re.search(r"<h1\b", s) for _, s in docs) else "h2"
    out, in_set = [], False
    for p, s in docs:
        m = re.search(r"<%s\b[^>]*>(.*?)</%s>" % (level_tag, level_tag), s, re.S)
        if not m:
            continue
        t = text_of(m.group(1))
        if not t:
            continue
        if t in ("版权信息", "版权页"):
            b = re.search(r"书名[：:]\s*([^<\n]+)", s)
            if b:
                out.append((p, text_of(b.group(1)), 0)); in_set = True
                continue
        out.append((p, t, 1 if in_set else 0))
    return out


def build_ncx(old, heads, ncx_path):
    base = posixpath.dirname(ncx_path)
    pts, n, open_parent = [], 0, False
    for p, t, lvl in heads:
        n += 1
        src = html.escape(posixpath.relpath(p, base) if base else p, quote=True)
        pt = '<navPoint id="np%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="%s"/>' % (n, n, html.escape(t), src)
        if lvl == 0:
            if open_parent: pts.append("</navPoint>")
            has_child = any(l == 1 for _, _, l in heads)
            if has_child:
                pts.append(pt); open_parent = True
            else:
                pts.append(pt + "</navPoint>")
        else:
            pts.append("  " + pt + "</navPoint>")
    if open_parent: pts.append("</navPoint>")
    body = "<navMap>\n" + "\n".join(pts) + "\n</navMap>"
    new = re.sub(r"<navMap>.*?</navMap>", lambda _: body, old, count=1, flags=re.S)
    depth = 2 if any(l == 1 for _, _, l in heads) else 1
    return re.sub(r'(<meta content=")\d+(" name="dtb:depth")', r"\g<1>%d\g<2>" % depth, new)


def process(src, dst=None, force=False):
    z = zipfile.ZipFile(src)
    order, opf, ncx = spine_files(z)
    if not ncx:
        return "这本书没有 toc.ncx，不处理", []
    old = z.read(ncx).decode("utf-8", "replace")
    have = len(re.findall(r"<navPoint\b", old))
    if have > 1 and not force:                          # 步骤 582：只有 1 条（通常就是书名）的目录等于没有，照样按标题重建
        return "已经有目录（%d 条），不动" % have, []
    heads = headings(z, order)
    if len(heads) < 2:
        return "正文里找不到足够的大标题（%d 个），不动" % len(heads), heads
    if dst:
        out = zipfile.ZipFile(dst, "w")
        out.writestr(zipfile.ZipInfo("mimetype"), z.read("mimetype"), compress_type=zipfile.ZIP_STORED)
        for n in z.namelist():
            if n == "mimetype": continue
            d = z.read(n)
            if n == ncx: d = build_ncx(old, heads, ncx).encode("utf-8")
            out.writestr(n, d, compress_type=zipfile.ZIP_DEFLATED)
        out.close()
    return "重建目录：%d 条（顶层 %d）" % (len(heads), sum(1 for h in heads if h[2] == 0)), heads


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x != "--force"]
    force = "--force" in sys.argv
    if len(a) == 2 and a[0] == "--check":
        msg, heads = process(a[1], None, force)
    elif len(a) == 2:
        msg, heads = process(a[0], a[1], force)
    else:
        print(__doc__); sys.exit(2)
    print(msg)
    for p, t, l in heads:
        print("   %s%s  ←  %s" % ("    " * l, t, os.path.basename(p)))
