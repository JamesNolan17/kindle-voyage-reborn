#!/usr/bin/env python3
"""把"夹在正文里的注释块"改成 Kindle 原生的弹出式脚注（步骤 542）。只用标准库，处理 EPUB 里的每个 xhtml 文件。

适用的写法（很多中文电子书都是这样）：
  正文里的标记：  <sup …>①</sup>          （sup 里只有一个带圈数字，外面可以套任意层 span / small / font）
  注释本身：      紧跟在某一段后面的 <li>① 注释文字</li> 或 <p>① 注释文字</p>（整段以带圈数字开头）
改完之后：
  标记变成链接    <a id="fnref-文件-序号" href="#fn-文件-序号" epub:type="noteref"><sup>①</sup></a>
  注释移到这个文件的末尾，放进 <aside epub:type="footnote" id="fn-文件-序号">，开头的 ① 是指回正文的链接
  （正文 ↔ 注释互相链接，是 Kindle 判断"这是脚注、点一下弹出来"的依据）
没有标记的注释（步骤 568，《百年孤独》里"① 罗勒，……"那条：原书正文里漏印了 ①）：这个文件确实在用这种脚注写法（已经有配上的）时，
  按注释开头的词（"罗勒"）到紧挨着它的前一段里找最后一次出现的地方，在那里补一个 ① 标记，再照常改成弹出式。词找不到的不动。
配对规则：一组连着的注释和它前面那一段里的标记，个数相同就按顺序一一对应（编号印错也不怕）；个数不同时，每条注释找它前面、离它最近、数字相同、还没配过的标记。配不上的注释原样留在原处，不动。

用法：
  footnotes.py in.epub out.epub        处理整本，打印统计
  footnotes.py --check in.epub         只统计，不写文件"""
import os, re, sys, zipfile

CIRC = "①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳㉑㉒㉓㉔㉕㉖㉗㉘㉙㉚"
TAG = re.compile(r"<[^>]+>")
SUP = re.compile(r"<sup\b[^>]*>(.*?)</sup>", re.S)
ITEM = re.compile(r"<(li|p)\b([^>]*)>(.*?)</\1>", re.S)
EMPTY_LIST = re.compile(r"(?:<br\b[^>]*/?>\s*)?(?:<div\b[^>]*>(?:\s|&nbsp;| )*</div>\s*)?<(ul|ol)\b[^>]*>\s*</\1>")


def text_of(h):
    return re.sub(r"\s+", " ", TAG.sub("", h)).replace(" ", " ").strip()


HEAD = re.compile(r"^[“\"《「『（(]?([^\s，,：:；;。.（()）、—–\-“”《》「」『』]{2,12})")


def note_items(s, end):
    """正文区（脚注区之前）里还夹着的注释：整段以带圈数字开头的 <li> / <p>。"""
    out = []
    for m in ITEM.finditer(s, 0, end):
        t = text_of(m.group(3))
        if len(t) > 2 and t[0] in CIRC and "<sup" not in m.group(3) and len(t) < 1500 and 'class="fn"' not in m.group(2): out.append(m)
    return out


def adopt(s, tag):
    """给没有标记的注释补标记并改成弹出式（见文件开头的说明）。只在这个文件已经有弹出式脚注时调用。返回 (新内容, 补了几条, 还剩几条没动)。"""
    fz = s.find('<div class="footnotes">')
    items = note_items(s, fz if fz >= 0 else len(s))
    if not items: return s, 0, 0
    k = max([int(x) for x in re.findall(r'id="fn-%s-(\d+)"' % re.escape(tag), s)] or [0])
    edits, asides = [], []
    for m in items:
        t = text_of(m.group(3)); num = t[0]
        hm = HEAD.match(t[1:].lstrip(" \u3000●•·"))
        pe = s.rfind("</p>", 0, m.start()); ps = s.rfind("<p", 0, pe) if pe >= 0 else -1
        if not hm or ps < 0 or text_of(s[pe + 4:m.start()]) != "": continue      # 注释和它前面那一段之间不能隔着别的文字
        head, para, at = hm.group(1), s[ps:pe], -1
        for tm in re.finditer(r">([^<]*)", para):                               # 只在文字里找，不碰标签
            i = tm.group(1).rfind(head)
            if i >= 0: at = ps + tm.start(1) + i + len(head)
        if at < 0: continue
        k += 1; rid, fid = "fnref-%s-%d" % (tag, k), "fn-%s-%d" % (tag, k)
        body = re.sub(r"^((?:\s*<[^>]+>)*)\s*[%s][\s\u3000]*" % CIRC, r"\1", m.group(3), count=1)
        edits.append((at, at, '<a class="fnref" id="%s" href="#%s" epub:type="noteref"><sup>%s</sup></a>' % (rid, fid, num)))
        edits.append((m.start(), m.end(), ""))
        asides.append('<aside epub:type="footnote" id="%s"><p class="fn"><a href="#%s">%s</a> %s</p></aside>' % (fid, rid, num, body.strip()))
    if not asides: return s, 0, len(items)
    for a, b, rep_ in sorted(edits, key=lambda e: (-e[0], -e[1])):
        s = s[:a] + rep_ + s[b:]
    s = EMPTY_LIST.sub("", s)
    fz = s.find('<div class="footnotes">')
    if fz >= 0:
        j = s.find("</div>", fz); s = s[:j] + "\n".join(asides) + "\n" + s[j:]
    else:
        block = '\n<div class="footnotes"><hr/>\n' + "\n".join(asides) + "\n</div>\n"; i = s.rfind("</body>")
        s = (s[:i] + block + s[i:]) if i >= 0 else s + block
    if "xmlns:epub" not in s[:2000]:
        s = re.sub(r"<html\b", '<html xmlns:epub="http://www.idpf.org/2007/ops"', s, count=1)
    return s, len(asides), len(items) - len(asides)


def convert_xhtml(s, tag):
    """返回 (新内容, 配上的条数, 没配上的注释条数)。tag 用来让 id 在整本书里不重复。"""
    if 'epub:type="footnote"' in s or 'epub:type="noteref"' in s:
        return adopt(s, tag)                       # 这个文件已经转过：不重复处理（步骤 553），只看有没有漏下的、没有标记的注释（步骤 568）
    markers = []                                   # (start, end, 数字, 原文)
    for m in SUP.finditer(s):
        t = text_of(m.group(1))
        if len(t) == 1 and t in CIRC:
            markers.append([m.start(), m.end(), t, m.group(0), False])
    notes = []                                     # (start, end, 数字, 去掉开头数字后的内部 HTML)
    for m in ITEM.finditer(s):
        inner = m.group(3)
        t = text_of(inner)
        if len(t) > 2 and t[0] in CIRC and "<sup" not in inner and len(t) < 1500:
            body = re.sub(r"^((?:\s*<[^>]+>)*)\s*[%s][\s ]*" % CIRC, r"\1", inner, count=1)
            notes.append([m.start(), m.end(), t[0], body])
    if not markers or not notes:
        return s, 0, len(notes)
    # 先按"块"配：一组连在一起的注释（中间只隔着标签和空白），和上一组注释之后出现的标记，个数相同就按先后顺序一一对应。
    # 这样书里把编号印错了（比如 ①②②③ 其实是 ①②③④）也能配对。个数不同的再退回"数字相同、离得最近"。
    pairs, unmatched = [], 0
    blocks, cur = [], []
    for nt in notes:
        if cur and text_of(s[cur[-1][1]:nt[0]]) == "": cur.append(nt)
        else:
            if cur: blocks.append(cur)
            cur = [nt]
    if cur: blocks.append(cur)
    prev_end = 0
    for blk in blocks:
        span = [mk for mk in markers if not mk[4] and prev_end <= mk[0] and mk[1] <= blk[0][0]]
        if len(span) == len(blk):
            for mk, nt in zip(span, blk):
                mk[4] = True; pairs.append((mk, tuple(nt)))
        else:
            for ns, ne, num, body in blk:
                cand = [mk for mk in markers if not mk[4] and mk[2] == num and mk[1] <= ns]
                if not cand:
                    unmatched += 1; continue
                mk = cand[-1]; mk[4] = True
                pairs.append((mk, (ns, ne, num, body)))
        prev_end = blk[-1][1]
    if not pairs:
        return s, 0, unmatched
    edits, asides = [], []
    for k, (mk, (ns, ne, num, body)) in enumerate(sorted(pairs, key=lambda p: p[0][0]), 1):
        rid, fid = "fnref-%s-%d" % (tag, k), "fn-%s-%d" % (tag, k)
        edits.append((mk[0], mk[1], '<a class="fnref" id="%s" href="#%s" epub:type="noteref">%s</a>' % (rid, fid, mk[3])))
        edits.append((ns, ne, ""))
        asides.append('<aside epub:type="footnote" id="%s"><p class="fn"><a href="#%s">%s</a> %s</p></aside>' % (fid, rid, num, body.strip()))
    for a, b, rep in sorted(edits, key=lambda e: -e[0]):
        s = s[:a] + rep + s[b:]
    s = EMPTY_LIST.sub("", s)                      # 注释搬走后剩下的空列表和它前面的空行
    block = '\n<div class="footnotes"><hr/>\n' + "\n".join(asides) + "\n</div>\n"
    i = s.rfind("</body>")
    s = (s[:i] + block + s[i:]) if i >= 0 else s + block
    if "xmlns:epub" not in s[:2000]:
        s = re.sub(r"<html\b", '<html xmlns:epub="http://www.idpf.org/2007/ops"', s, count=1)
    s, more, left = adopt(s, tag)                  # 剩下那些没有标记的注释：按开头的词补标记（步骤 568）
    return s, len(pairs) + more, left


def process(src, dst=None):
    zin = zipfile.ZipFile(src)
    stats = {"files": 0, "linked": 0, "unmatched_notes": 0, "existing": 0, "per_file": []}     # existing：处理前就已经是弹出式的条数
    out = zipfile.ZipFile(dst, "w") if dst else None
    names = zin.namelist()
    if out and "mimetype" in names:
        out.writestr(zipfile.ZipInfo("mimetype"), zin.read("mimetype"), compress_type=zipfile.ZIP_STORED)
    for n in names:
        if n == "mimetype": continue
        data = zin.read(n)
        if n.lower().endswith((".xhtml", ".html", ".htm")):
            s = data.decode("utf-8", "replace"); stats["existing"] += s.count('epub:type="noteref"')
            tag = re.sub(r"\W+", "", os.path.splitext(os.path.basename(n))[0])[-12:] or "f"
            s2, linked, un = convert_xhtml(s, tag)
            if linked or un:
                stats["files"] += 1; stats["linked"] += linked; stats["unmatched_notes"] += un
                stats["per_file"].append((os.path.basename(n), linked, un))
            data = s2.encode("utf-8")
        if out: out.writestr(n, data, compress_type=zipfile.ZIP_DEFLATED)
    if out: out.close()
    return stats


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 2 and a[0] == "--check":
        st = process(a[1])
    elif len(a) == 2:
        st = process(a[0], a[1])
    else:
        print(__doc__); sys.exit(2)
    print("改了 %d 个文件：配上并改成弹出式的 %d 条，没配上、原样保留的 %d 条" % (st["files"], st["linked"], st["unmatched_notes"]))
    for f, l, u in st["per_file"]:
        print("   %s  配上 %d  没配上 %d" % (f, l, u))
