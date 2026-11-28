#!/usr/bin/env python3
"""按篇名切章（步骤 581）的离线测试：python3 tests/test_chapters_from_titles.py"""
import importlib.util, os, re, tempfile, zipfile
import xml.dom.minidom
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("ct", os.path.join(here, "..", "ebook", "chapters_from_titles.py")); c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1
def raises(fn, part, what):
    global ok
    try: fn()
    except ValueError as e: assert part in str(e), "%s\n  报错是：%s" % (what, e); ok += 1; return
    raise AssertionError(what + "\n  应当报错但没有")

HEAD = '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>书</title></head><body>\n'
BODY = ('<p>《书》全集</p>\n<p>作者:某人</p>\n<p>序</p>\n<p>这是序的正文。</p>\n<p>祝</p>\n<p>第一篇</p>\n<p>一</p>\n<p>"明天下午。"</p>\n<p>第一篇里的话 &amp; 符号。</p>\n'
        '<p>第二篇</p>\n<p>一</p>\n<p>最后一句。</p>\n')
PAGE = HEAD + BODY + '</body></html>'
OPF = ('<?xml version="1.0" encoding="utf-8"?>\n<package version="2.0" xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid">\n<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>书</dc:title></metadata>\n<manifest>\n'
       '<item id="x_cover" media-type="application/xhtml+xml" href="Text/cover.xhtml" />\n<item id="x_book" media-type="application/xhtml+xml" href="Text/part0000.xhtml" />\n<item id="ncx" media-type="application/x-dtbncx+xml" href="toc.ncx" />\n</manifest>\n'
       '<spine toc="ncx">\n<itemref idref="x_cover" linear="no"/>\n<itemref idref="x_book"/>\n</spine>\n</package>')
NCX = '<?xml version="1.0" encoding="utf-8"?>\n<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head/><docTitle><text>书</text></docTitle>\n<navMap>\n<navPoint id="np_1" playOrder="1"><navLabel><text>书</text></navLabel><content src="Text/part0000.xhtml"/></navPoint>\n</navMap>\n</ncx>'
def make(path, page=PAGE):
    z = zipfile.ZipFile(path, "w"); z.writestr("mimetype", "application/epub+zip")
    z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>')
    z.writestr("OEBPS/content.opf", OPF); z.writestr("OEBPS/toc.ncx", NCX)
    z.writestr("OEBPS/Text/cover.xhtml", HEAD + '<p>封面</p></body></html>'); z.writestr("OEBPS/Text/part0000.xhtml", page); z.close()

T = tempfile.mkdtemp()
make(T + "/in.epub")
st = c.process(T + "/in.epub", ["序", "第一篇", "第二篇"], T + "/out.epub")
eq([t for t, _ in st["chapters"]], ["序", "第一篇", "第二篇"], "三章")
eq((st["front"], st["paragraphs"]), (2, 12), "书名和作者两段留在原文件；全书 12 段")
z = zipfile.ZipFile(T + "/out.epub"); names = z.namelist()
eq(z.testzip(), None, "压缩包完整"); eq(names[0], "mimetype", "mimetype 在最前")
eq([n for n in names if "part0000" in n], ["OEBPS/Text/part0000.xhtml", "OEBPS/Text/part0000_c01.xhtml", "OEBPS/Text/part0000_c02.xhtml", "OEBPS/Text/part0000_c03.xhtml"], "多出三个章节文件")
c2 = z.read("OEBPS/Text/part0000_c02.xhtml").decode()
eq(c2, HEAD + '<h2>第一篇</h2>\n<p>一</p>\n<p>"明天下午。"</p>\n<p>第一篇里的话 &amp; 符号。</p>\n</body></html>', "第二个文件：篇名成了 h2，小节号「一」和短对白仍是普通段落，原样保留")
eq(z.read("OEBPS/Text/part0000.xhtml").decode(), HEAD + '<p>《书》全集</p>\n<p>作者:某人</p>\n</body></html>', "原文件只剩开头两段")
opf = z.read("OEBPS/content.opf").decode(); xml.dom.minidom.parseString(opf.encode())
eq(re.findall(r'idref="([^"]+)"', opf), ["x_cover", "x_book", "x_book_c01", "x_book_c02", "x_book_c03"], "阅读顺序：新章节紧跟在原文件后面")
eq(re.findall(r'href="(Text/part[^"]+)"', opf), ["Text/part0000.xhtml", "Text/part0000_c01.xhtml", "Text/part0000_c02.xhtml", "Text/part0000_c03.xhtml"], "清单里登记了新文件")
ncx = z.read("OEBPS/toc.ncx").decode(); xml.dom.minidom.parseString(ncx.encode())
eq(re.findall(r"<text>([^<]+)</text></navLabel><content src=\"([^\"]+)\"", ncx), [("序", "Text/part0000_c01.xhtml"), ("第一篇", "Text/part0000_c02.xhtml"), ("第二篇", "Text/part0000_c03.xhtml")], "目录三条，各指各的文件")
allp = [p for n in names if "part0000" in n for p in c.paragraphs(z.read(n).decode())]
eq(allp, c.paragraphs(PAGE), "所有段落的文字连起来和原书一字不差")
for n in names:
    if n.endswith(".xhtml"): xml.dom.minidom.parseString(z.read(n))
ok += 1
# 不该动的情况
raises(lambda: c.process(T + "/in.epub", ["序", "一", "第二篇"]), "对上了 2 个段落", "篇名在书里出现两次（小节号「一」）：整本不动")
raises(lambda: c.process(T + "/in.epub", ["序", "没有这篇"]), "对上了 0 个段落", "篇名在书里找不到：整本不动")
raises(lambda: c.process(T + "/in.epub", ["第二篇", "第一篇"]), "顺序和书不一致", "清单顺序反了：整本不动")
raises(lambda: c.process(T + "/in.epub", ["最后"]), "对上了 0 个段落", "只是某段的一部分（「最后一句。」里的「最后」）：不算")
eq(c.process(T + "/in.epub", ["序", "第一篇", "第二篇"])["paragraphs"], 12, "只检查不写文件也能跑")
eq(os.path.exists(T + "/none.epub"), False, "检查模式不产生文件")
# 再切一次已经切过的书：篇名现在是 h2 而不是 p，对不上，不会重复切
raises(lambda: c.process(T + "/out.epub", ["序", "第一篇", "第二篇"]), "对上了 0 个段落", "已经切过的书再跑：不动")
# 步骤 582：正文分在两个文件里（书库转出来的 EPUB 常按大小切开），第二个文件开头还接着上一篇的尾巴
P1 = HEAD + '<p>《书》全集</p>\n<p>序</p>\n<p>序的正文。</p>\n<p>甲篇</p>\n<p>甲篇上半。</p>\n</body></html>'
P2 = HEAD + '<p>甲篇下半（接上一个文件）。</p>\n<p>乙篇</p>\n<p>乙篇正文。</p>\n<p>丙篇</p>\n<p>丙篇正文。</p>\n</body></html>'
OPF2 = OPF.replace('<item id="x_book" media-type="application/xhtml+xml" href="Text/part0000.xhtml" />', '<item id="x_book" media-type="application/xhtml+xml" href="Text/part0000.xhtml" />\n<item href="Text/part0001.xhtml" id="x_book2" media-type="application/xhtml+xml" />').replace('<itemref idref="x_book"/>', '<itemref idref="x_book"/>\n<itemref idref="x_book2"/>')
z = zipfile.ZipFile(T + "/two.epub", "w"); z.writestr("mimetype", "application/epub+zip")
z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>')
z.writestr("OEBPS/content.opf", OPF2); z.writestr("OEBPS/toc.ncx", NCX); z.writestr("OEBPS/Text/cover.xhtml", HEAD + '<p>封面</p></body></html>')
z.writestr("OEBPS/Text/part0000.xhtml", P1); z.writestr("OEBPS/Text/part0001.xhtml", P2); z.close()
st2 = c.process(T + "/two.epub", ["序", "甲篇", "乙篇", "丙篇"], T + "/two-out.epub")
eq(([t for t, _ in st2["chapters"]], len(st2["pages"])), (["序", "甲篇", "乙篇", "丙篇"], 2), "两个文件里一共四章")
z = zipfile.ZipFile(T + "/two-out.epub"); opf = z.read("OEBPS/content.opf").decode(); xml.dom.minidom.parseString(opf.encode())
eq(re.findall(r'idref="([^"]+)"', opf), ["x_cover", "x_book", "x_book_c01", "x_book_c02", "x_book2", "x_book2_c01", "x_book2_c02"], "阅读顺序：每个文件切出来的章紧跟在它后面")
eq(z.read("OEBPS/Text/part0001.xhtml").decode(), HEAD + '<p>甲篇下半（接上一个文件）。</p>\n</body></html>', "第二个文件开头那段（上一篇的尾巴）留在原处，顺序上仍然接在甲篇后面")
ncx = z.read("OEBPS/toc.ncx").decode(); xml.dom.minidom.parseString(ncx.encode())
eq(re.findall(r'<content src="([^"]+)"', ncx), ["Text/part0000_c01.xhtml", "Text/part0000_c02.xhtml", "Text/part0001_c01.xhtml", "Text/part0001_c02.xhtml"], "目录四条指向四个新文件")
ids = dict((h, i) for i, h in re.findall(r'<item\b[^>]*?\bid="([^"]+)"[^>]*?\bhref="([^"]+)"', opf) + [(i, h) for h, i in re.findall(r'<item\b[^>]*?\bhref="([^"]+)"[^>]*?\bid="([^"]+)"', opf)])
order = [next(h for h, i in ids.items() if i == r) for r in re.findall(r'idref="([^"]+)"', opf)]
eq([p_ for h in order if "part" in h for p_ in c.paragraphs(z.read("OEBPS/" + h).decode())], c.paragraphs(P1) + c.paragraphs(P2), "按阅读顺序把文字连起来，和原书一字不差")
raises(lambda: c.process(T + "/two.epub", ["乙篇", "甲篇"]), "顺序和书不一致", "跨文件的顺序也要对")
raises(lambda: c.process(T + "/two.epub", []), "清单是空的", "空清单：不动")
# ---- 步骤 582 审查意见：链接、外层标签、EPUB3 目录页、清单的另一种写法、不许覆盖输入
def build(path, files, opf, ncx=NCX):
    z = zipfile.ZipFile(path, "w"); z.writestr("mimetype", "application/epub+zip")
    z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>')
    z.writestr("OEBPS/content.opf", opf); z.writestr("OEBPS/toc.ncx", ncx)
    for n, d in files: z.writestr("OEBPS/" + n, d)
    z.close()
def links(doc): return re.findall(r'href="([^"]*)"', doc)
# 弹出式脚注（footnotes.py 的写法：正文里的标记链接到本文件末尾的 <aside>，aside 里有回去的链接），外加别的文件指进来的链接
FN = (HEAD + '<p>序</p>\n<p>序里有个注<a epub:type="noteref" id="fr-1" href="#fn-1">①</a>。</p>\n<p id="a2">甲篇</p>\n<p>甲篇有个注<a epub:type="noteref" id="fr-2" href="#fn-2">②</a>，见<a href="#top">开头</a>。</p>\n'
      '<p>乙篇</p>\n<p id="here">乙篇正文，回看<a href="part0000.xhtml#fr-1">序的注</a>。</p>\n'
      '<aside epub:type="footnote" id="fn-1"><p><a href="#fr-1">①</a> 注一</p></aside>\n<aside epub:type="footnote" id="fn-2"><p><a href="#fr-2">②</a> 注二</p></aside>\n</body></html>').replace("<html xmlns=", '<html xmlns:epub="http://www.idpf.org/2007/ops" xmlns=').replace("<body>", '<body><p id="top">《书》</p>', 1)
OTHER = HEAD + '<p>附录：见<a href="part0000.xhtml#here">乙篇那一段</a>、<a href="part0000.xhtml#top">书名</a>、<a href="part0000.xhtml">正文开头</a>、<a href="http://example.com/#x">外站</a>、<a href="part0000.xhtml#nope">本来就断的</a>。</p></body></html>'
OPF3 = OPF.replace('<item id="ncx"', '<item id="x_other" media-type="application/xhtml+xml" href="Text/other.xhtml" />\n<item id="ncx"').replace('<itemref idref="x_book"/>', '<itemref idref="x_book"/>\n<itemref idref="x_other"/>').replace("</package>", '<guide><reference type="text" title="开始" href="Text/part0000.xhtml#a2"/></guide>\n</package>')
build(T + "/fn.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", FN), ("Text/other.xhtml", OTHER)], OPF3)
st3 = c.process(T + "/fn.epub", ["序", "甲篇", "乙篇"], T + "/fn-out.epub")
z = zipfile.ZipFile(T + "/fn-out.epub"); rd = lambda n: z.read("OEBPS/Text/" + n).decode()
eq((st3["dangling_before"], st3["dangling_after"]), (1, 1), "书里原来就断的 1 条链接还是 1 条，没有新增断链")
eq(links(rd("part0000_c01.xhtml")), ["part0000_c03.xhtml#fn-1"], "序里的脚注标记：注释被切到了最后一章，链接跟着指过去")
eq(links(rd("part0000_c02.xhtml")), ["part0000_c03.xhtml#fn-2", "part0000.xhtml#top"], "甲篇：脚注指向最后一章；指向开头的链接改成指回原文件")
eq(links(rd("part0000_c03.xhtml")), ["part0000_c01.xhtml#fr-1", "part0000_c01.xhtml#fr-1", "part0000_c02.xhtml#fr-2"], "乙篇和注释里的回链：指向标记现在所在的章")
eq(links(rd("other.xhtml")), ["part0000_c03.xhtml#here", "part0000.xhtml#top", "part0000.xhtml", "http://example.com/#x", "part0000.xhtml#nope"], "别的文件指进来的链接：挪走的改、没挪的不动、外站和本来就断的不动")
eq(st3["relinked"], ["OEBPS/Text/other.xhtml"], "报告里说明改了哪个别的文件")
eq(z.read("OEBPS/Text/cover.xhtml"), zipfile.ZipFile(T + "/fn.epub").read("OEBPS/Text/cover.xhtml"), "没涉及的文件一个字节不动")
eq('href="Text/part0000_c02.xhtml#a2"' in z.read("OEBPS/content.opf").decode(), True, "清单里 guide 的入口也跟着改")
for n in z.namelist():
    if n.endswith((".xhtml", ".opf", ".ncx")): xml.dom.minidom.parseString(z.read(n))
ok += 1
ids_all = {}
for n in z.namelist():
    if n.endswith(".xhtml"):
        for i_ in re.findall(r'\bid="([^"]+)"', z.read(n).decode()): ids_all.setdefault(i_, []).append(n)
eq([k for k, v in ids_all.items() if len(v) > 1], [], "没有哪个 id 出现在两个文件里")
# 篇名包在外层 <div> 里
WRAP = HEAD + '<div class="calibre1" id="w">\n<p>《书》</p>\n<p>甲篇</p>\n<p>甲正文</p>\n<div class="inner"><p>乙篇</p>\n<p>乙正文</p></div>\n<p>丙篇</p>\n<p>丙正文</p>\n</div>\n</body></html>'
build(T + "/wrap.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", WRAP)], OPF)
c.process(T + "/wrap.epub", ["甲篇", "乙篇", "丙篇"], T + "/wrap-out.epub")
z = zipfile.ZipFile(T + "/wrap-out.epub")
for n in z.namelist():
    if n.endswith(".xhtml"): xml.dom.minidom.parseString(z.read(n))
ok += 1
eq(z.read("OEBPS/Text/part0000.xhtml").decode(), HEAD + '<div class="calibre1" id="w">\n<p>《书》</p></div>\n</body></html>', "原文件：外层在切口处关上")
eq(z.read("OEBPS/Text/part0000_c02.xhtml").decode(), HEAD + '<div class="calibre1"><div class="inner"><h2>乙篇</h2>\n<p>乙正文</p></div></div>\n</body></html>', "中间一章：两层外层重新打开（不带 id）再关上")
eq(z.read("OEBPS/Text/part0000_c03.xhtml").decode(), HEAD + '<div class="calibre1"><h2>丙篇</h2>\n<p>丙正文</p>\n</div>\n</body></html>', "最后一章：重新打开外层，沿用原来的结尾")
# EPUB3：nav 目录页跟着改；找不到目录列表就不动
NAV = HEAD.replace("<html xmlns=", '<html xmlns:epub="http://www.idpf.org/2007/ops" xmlns=') + '<nav epub:type="toc" id="toc"><h1>目录</h1><ol><li><a href="Text/part0000.xhtml">书</a><ol><li><a href="Text/part0000.xhtml">旧</a></li></ol></li></ol></nav><nav epub:type="landmarks"><ol><li><a href="Text/cover.xhtml">封面</a></li></ol></nav></body></html>'
OPFN = OPF.replace('<item id="ncx"', '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>\n<item id="ncx"')
build(T + "/nav.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", PAGE), ("nav.xhtml", NAV)], OPFN)
st4 = c.process(T + "/nav.epub", ["序", "第一篇", "第二篇"], T + "/nav-out.epub")
nav = zipfile.ZipFile(T + "/nav-out.epub").read("OEBPS/nav.xhtml").decode(); xml.dom.minidom.parseString(nav.encode())
eq((st4["nav"], re.findall(r'<li><a href="([^"]+)">([^<]+)</a></li>', nav)), (True, [("Text/part0000_c01.xhtml", "序"), ("Text/part0000_c02.xhtml", "第一篇"), ("Text/part0000_c03.xhtml", "第二篇"), ("Text/cover.xhtml", "封面")]), "nav 目录页的目录换成三章；landmarks 那段不动")
build(T + "/nav-bad.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", PAGE), ("nav.xhtml", HEAD + "<p>没有目录列表</p></body></html>")], OPFN)
raises(lambda: c.process(T + "/nav-bad.epub", ["序", "第一篇", "第二篇"], T + "/nav-bad-out.epub"), "nav 目录页里没找到目录列表", "nav 页认不出来：整本不动")
eq(os.path.exists(T + "/nav-bad-out.epub") or os.path.exists(T + "/nav-bad-out.epub.tmp"), False, "不动的时候不留下输出文件")
# 清单用 <item …></item> 的写法、文件名带中文（清单里写成百分号编码）
OPFX = OPF.replace('<item id="x_book" media-type="application/xhtml+xml" href="Text/part0000.xhtml" />', '<item id="x_book" media-type="application/xhtml+xml" href="Text/%E6%AD%A3%E6%96%87.xhtml"></item>').replace('<itemref idref="x_book"/>', '<itemref idref="x_book"></itemref>')
build(T + "/enc.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/正文.xhtml", PAGE)], OPFX)
c.process(T + "/enc.epub", ["序", "第一篇", "第二篇"], T + "/enc-out.epub")
z = zipfile.ZipFile(T + "/enc-out.epub"); opf = z.read("OEBPS/content.opf").decode(); xml.dom.minidom.parseString(opf.encode())
eq("OEBPS/Text/正文_c02.xhtml" in z.namelist(), True, "新文件按真实文件名生成")
eq(re.findall(r'href="(Text/%E6%AD%A3%E6%96%87[^"]*)"', opf), ["Text/%E6%AD%A3%E6%96%87.xhtml", "Text/%E6%AD%A3%E6%96%87_c01.xhtml", "Text/%E6%AD%A3%E6%96%87_c02.xhtml", "Text/%E6%AD%A3%E6%96%87_c03.xhtml"], "清单里的写法保持百分号编码")
eq(re.findall(r'idref="([^"]+)"', opf), ["x_cover", "x_book", "x_book_c01", "x_book_c02", "x_book_c03"], "<item></item> 写法的清单：新条目插在整条后面，不嵌进去")
eq(re.findall(r'<content src="([^"]+)"', z.read("OEBPS/toc.ncx").decode())[0], "Text/%E6%AD%A3%E6%96%87_c01.xhtml", "目录里的地址同样是百分号编码")
# 清单里已经有同名的 id
OPFD = OPF.replace('<item id="x_cover"', '<item id="x_book_c01" media-type="text/css" href="a.css" />\n<item id="x_cover"')
build(T + "/dup.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", PAGE)], OPFD)
c.process(T + "/dup.epub", ["序", "第一篇", "第二篇"], T + "/dup-out.epub")
ids_ = re.findall(r'<item\b[^>]*?\bid="([^"]+)"', zipfile.ZipFile(T + "/dup-out.epub").read("OEBPS/content.opf").decode())
eq(len(ids_), len(set(ids_)), "新条目的 id 不和已有的重复")
# 输出不能覆盖输入
before = open(T + "/in.epub", "rb").read()
raises(lambda: c.process(T + "/in.epub", ["序", "第一篇", "第二篇"], T + "/in.epub"), "不能和输入是同一个文件", "输出路径和输入相同：拒绝")
eq(open(T + "/in.epub", "rb").read(), before, "输入文件完好")
# ---- 复审意见 E、F：编码、引号写法、空锚点；自检真的会拦
Q = (HEAD + "<p id='top'>《书》</p>\n<p id = 't1'>甲篇</p>\n<p>见<a href='#t2'>乙篇</a>、<a href = \"#top\">开头</a>、<a href=\"#\">空锚点</a>、<a href=\"part0000.xhtml?x=1#t2\">带查询串</a>。</p>\n<p id='t2'>乙篇</p>\n<p>回<a href='part0000.xhtml#t1'>甲篇</a>。</p>\n</body></html>")
build(T + "/q.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", Q)], OPF)
stq = c.process(T + "/q.epub", ["甲篇", "乙篇"], T + "/q-out.epub"); z = zipfile.ZipFile(T + "/q-out.epub"); rd = lambda n: z.read("OEBPS/Text/" + n).decode()
eq(re.findall(r"href\s*=\s*([\"'][^\"']*[\"'])", rd("part0000_c01.xhtml")), ["'part0000_c02.xhtml#t2'", '"part0000.xhtml#top"', '"#"', '"part0000.xhtml?x=1#t2"'], "单引号、等号带空格的链接都跟着改（引号样式保持）；空锚点和带查询串的不动")
eq(re.findall(r"href\s*=\s*([\"'][^\"']*[\"'])", rd("part0000_c02.xhtml")), ["'part0000_c01.xhtml#t1'"], "指回上一章的单引号链接也改对")
eq(('<h2 id="t1">甲篇</h2>' in rd("part0000_c01.xhtml"), '<h2 id="t2">乙篇</h2>' in rd("part0000_c02.xhtml")), (True, True), "篇名段落用单引号 / 带空格写的 id 也留在新标题上")
eq((stq["dangling_before"], stq["dangling_after"]), (0, 0), "空锚点不算断链；切完没有断链")
GBK = (HEAD.replace("<title>书</title>", "<title>附录</title>") + '<p>附录：见<a href="part0000.xhtml#here">那一段</a>，这里是中文。</p></body></html>').encode("gbk")
z = zipfile.ZipFile(T + "/gbk.epub", "w"); z.writestr("mimetype", "application/epub+zip")
z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>')
z.writestr("OEBPS/content.opf", OPF.replace('<item id="ncx"', '<item id="x_other" media-type="application/xhtml+xml" href="Text/other.xhtml" />\n<item id="ncx"')); z.writestr("OEBPS/toc.ncx", NCX)
z.writestr("OEBPS/Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"); z.writestr("OEBPS/Text/part0000.xhtml", PAGE); z.writestr("OEBPS/Text/other.xhtml", GBK); z.close()
raises(lambda: c.process(T + "/gbk.epub", ["序", "第一篇", "第二篇"], T + "/gbk-out.epub"), "不是 UTF-8 编码", "书里有一页不是 UTF-8：整本不动（不会把字改成乱码写回去）")
eq(os.path.exists(T + "/gbk-out.epub"), False, "没有产生输出文件")
NB = HEAD + '<div class="w">\n<p>开头&nbsp;有空格实体</p>\n<p>甲篇</p>\n<p>甲&nbsp;正文</p>\n<p>乙篇</p>\n<p>乙正文</p>\n</div>\n</body></html>'
build(T + "/nbsp.epub", [("Text/cover.xhtml", HEAD + "<p>封面</p></body></html>"), ("Text/part0000.xhtml", NB)], OPF)
c.process(T + "/nbsp.epub", ["甲篇", "乙篇"], T + "/nbsp-out.epub")
eq(all(c.wellformed(zipfile.ZipFile(T + "/nbsp-out.epub").read(n).decode()) for n in zipfile.ZipFile(T + "/nbsp-out.epub").namelist() if "part0000" in n), True, "带 &nbsp; 的书（严格说不是合法 XML）：照样切，切出来的每个文件标签都配得上")
# 自检真的会拦：把"切"换成故意出错的版本
real_split = c.split
c.split = lambda s_, marks_: (lambda f_, ch_: (f_, [(t_, b_.replace("序的正文", "被改了的正文")) for t_, b_ in ch_]))(*real_split(s_, marks_))
raises(lambda: c.process(T + "/in.epub", ["序", "第一篇", "第二篇"], T + "/x1.epub"), "文字和原书不一样", "切的过程改动了文字：自检拦下")
c.split = lambda s_, marks_: (lambda f_, ch_: (f_, [(t_, b_.replace("</body>", "<div></body>")) for t_, b_ in ch_]))(*real_split(s_, marks_))
raises(lambda: c.process(T + "/in.epub", ["序", "第一篇", "第二篇"], T + "/x2.epub"), "不是合法 XML", "切出来的文件标签配不上：自检拦下")
c.split = real_split
real_relink = c.relink; c.relink = lambda text, ref, orig, moved: text
raises(lambda: c.process(T + "/fn.epub", ["序", "甲篇", "乙篇"], T + "/x3.epub"), "断掉的链接变多了", "链接没跟着改：自检拦下")
c.relink = real_relink
eq([f for f in os.listdir(T) if f.startswith("x") and ("epub" in f)], [], "被拦下的都没有留下输出文件或临时文件")
print("全部通过：%d 项" % ok)
