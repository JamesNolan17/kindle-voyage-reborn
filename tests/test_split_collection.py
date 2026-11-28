#!/usr/bin/env python3
"""合集拆分（步骤 593）的离线测试：python3 tests/test_split_collection.py
造一本小合集：总目录页 + 三本书（两本有封面页、一本没有），导航目录的文字和层级是对的、地址故意全写错（模拟解包工具的毛病）。"""
import importlib.util, os, re, tempfile, zipfile
import xml.dom.minidom
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("sc", os.environ.get("SC_PATH") or os.path.join(here, "..", "ebook", "split_collection.py")); sc = importlib.util.module_from_spec(spec); spec.loader.exec_module(sc)   # 环境变量 SC_PATH：拿别的版本（比如加固前的）跑同一套测试，看测试能不能抓到问题
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1
def raises(fn, part, what):
    global ok
    try: fn()
    except ValueError as e: assert part in str(e), "%s\n  报错是：%s" % (what, e); ok += 1; return
    raise AssertionError(what + "\n  应当报错但没有")

H = '<html xmlns="http://www.w3.org/1999/xhtml"><head><title></title><link href="../Styles/s.css" rel="stylesheet" type="text/css"/></head><body>'
E = '</body></html>'
def page(body): return H + body + E
def copyright(title, author, isbn): return page('<h1>版权信息</h1><p>书名：%s</p><p>作者：%s</p><p>出版社：某某出版社</p><p>出版日期：2017-03-01</p><p>ISBN：%s</p>' % (title, author, isbn))
FILES = {
    "p00": page('<h1>总目录</h1><p><a href="p02.xhtml">甲书</a></p><p><a href="p07.xhtml">乙书</a></p><p><a href="p10.xhtml">丙书</a></p>'),
    # 甲书：封面 p01、版权 p02、目录 p03、两章 + 一封只在导航目录里有的信（标题是 div）、一个解包时坏掉的链接
    "p01": page('<div><img alt="" src="../Images/a.jpg"/></div>'),
    "p02": copyright("甲书", "三毛", "978-7-0000-0001-1"),
    "p03": page('<h1>目录</h1><div><a href="p04.xhtml#c1">第一章</a></div><div><a href="XXXXXXXXXXXXXXXXXXXX">第二章</a></div><div><a href="p06.xhtml#l1">书信</a></div>'),
    "p04": page('<h2 id="c1">第一章</h2><p>甲一正文，见<a href="p05.xhtml">下一章</a>。</p><p><img alt="" src="../Images/in.png"/></p>'),
    "p05": page('<h2>第二章</h2><p>甲二正文。</p>'),
    "p06": page('<h2 id="l1">书信</h2><div class="d" id="d1">一九七四年一月</div><p>信一。</p><div class="d">一九七四年二月</div><p>信二。</p>'),
    # 乙书：没有封面页，版权 p07、目录 p08、一章
    "p07": copyright("乙书", "某人", ""),
    "p08": page('<h1>目录</h1><div><a href="p09.xhtml#x">唯一一章</a></div><div><a href="p07.xhtml">版权信息</a></div><div><a href="p08.xhtml">目录</a></div>'),
    "p09": page('<h2 id="x">唯一一章</h2><p>乙正文。</p>'),
    # 丙书：封面 pc、版权 p10、目录 p11、一章
    "pc": page('<p><img alt="" src="../Images/c.jpg"/></p>'),
    "p10": copyright("丙 书", "三毛", "9787000000035"),
    "p11": page('<h1>目录</h1><div><a href="p12.xhtml#y">丙的一章</a></div><div><a href="p12.xhtml#y">丙的一章</a></div><div><a href="p12.xhtml#y">丙的一章</a></div>'),
    "p12": page('<h2 id="y">丙的一章</h2><p>丙正文。</p>'),
}
ORDER = ["p00", "p01", "p02", "p03", "p04", "p05", "p06", "p07", "p08", "p09", "pc", "p10", "p11", "p12"]
def np(i, label, src, kids=""): return '<navPoint id="n%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="%s"/>%s</navPoint>' % (i, i, label, src, kids)
WRONG = "Text/p00.xhtml#nowhere"          # 导航目录里的地址全是错的：工具不应当用它
NCX = ('<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head/><docTitle><text>合集</text></docTitle><navMap>'
       + np(1, "甲书", WRONG, np(2, "封面", WRONG) + np(3, "版权信息", WRONG) + np(4, "目录", WRONG) + np(5, "第一章", WRONG) + np(6, "第二章", WRONG) + np(7, "书信", WRONG, np(8, "一九七四年一月", WRONG) + np(9, "一九七四年二月", WRONG)))
       + np(10, "乙书", WRONG, np(11, "版权信息", WRONG) + np(12, "目录", WRONG) + np(13, "唯一一章", WRONG))
       + np(14, "丙书", WRONG, np(15, "封面", WRONG) + np(16, "版权信息", WRONG) + np(17, "目录", WRONG) + np(18, "丙的一章", WRONG))
       + '</navMap></ncx>')
def make(path, files=FILES, order=ORDER, ncx=NCX, manifest_order=None):
    z = zipfile.ZipFile(path, "w"); z.writestr("mimetype", "application/epub+zip")
    z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>')
    items = "".join('<item id="i%s" href="Text/%s.xhtml" media-type="application/xhtml+xml"/>' % (n, n) for n in (manifest_order or order))
    items += '<item id="css" href="Styles/s.css" media-type="text/css"/><item id="a" href="Images/a.jpg" media-type="image/jpeg"/><item id="c" href="Images/c.jpg" media-type="image/jpeg"/><item id="in" href="Images/in.png" media-type="image/png"/><item id="un" href="Images/unused.jpg" media-type="image/jpeg"/><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>'
    z.writestr("OEBPS/content.opf", '<?xml version="1.0"?><package version="2.0" xmlns="http://www.idpf.org/2007/opf"><metadata/><manifest>%s</manifest><spine toc="ncx">%s</spine></package>' % (items, "".join('<itemref idref="i%s"/>' % n for n in order)))
    z.writestr("OEBPS/toc.ncx", ncx)
    for n in order: z.writestr("OEBPS/Text/%s.xhtml" % n, files[n])
    z.writestr("OEBPS/Styles/s.css", "p{margin:0}"); z.writestr("OEBPS/Images/a.jpg", b"AAA"); z.writestr("OEBPS/Images/c.jpg", b"CCC"); z.writestr("OEBPS/Images/in.png", b"PNG"); z.writestr("OEBPS/Images/unused.jpg", b"UUU")
    z.close()

T = tempfile.mkdtemp(); make(T + "/col.epub")
infos, front = sc.split(T + "/col.epub", T + "/out")
eq(front, ["p00.xhtml"], "总目录页不属于任何一本")
eq([(i["title"], i["author"], i["isbn"], i["files"], i["cover"]) for i in infos],
   [("甲书", "三毛", "978-7-0000-0001-1", 6, "a.jpg"), ("乙书", "某人", "", 3, None), ("丙 书", "三毛", "9787000000035", 4, "c.jpg")], "三本书：书名 / 作者 / ISBN 取自各自的版权页；甲、丙有封面，乙没有")
eq(sorted(os.listdir(T + "/out")), ["丙 书 - 三毛.epub", "乙书 - 某人.epub", "甲书 - 三毛.epub"], "文件名是 书名 - 作者")
a = zipfile.ZipFile(T + "/out/甲书 - 三毛.epub"); names = a.namelist()
eq((a.testzip(), names[0]), (None, "mimetype"), "压缩包完整，mimetype 在最前")
eq(sorted(n for n in names if n.startswith("OEBPS/Text/")), ["OEBPS/Text/p%02d.xhtml" % i for i in range(1, 7)], "甲书带的是第 1–6 页（封面页起，到乙书的版权页之前）")
eq(sorted(n for n in names if "/Images/" in n or "/Styles/" in n), ["OEBPS/Images/a.jpg", "OEBPS/Images/in.png", "OEBPS/Styles/s.css"], "只带它用到的图片和样式（别的书的封面、没人用的图不带）")
opf = a.read("OEBPS/content.opf").decode(); xml.dom.minidom.parseString(opf.encode())
eq((re.search(r"<dc:title>(.*?)</dc:title>", opf).group(1), re.search(r"<dc:language>(.*?)</dc:language>", opf).group(1), "<dc:publisher>某某出版社</dc:publisher>" in opf, 'opf:scheme="ISBN"' in opf), ("甲书", "zh", True, True), "清单里的书名、语言、出版社、ISBN")
eq((re.search(r'<meta name="cover" content="([^"]+)"', opf).group(1), re.search(r'<item id="cover-image" href="([^"]+)"', opf).group(1), 'type="cover"' in opf), ("cover-image", "Images/a.jpg", True), "封面登记")
ncx = a.read("OEBPS/toc.ncx").decode(); xml.dom.minidom.parseString(ncx.encode())
eq(re.findall(r'<text>([^<]+)</text></navLabel><content src="([^"]+)"', ncx),
   [("封面", "Text/p01.xhtml"), ("版权信息", "Text/p02.xhtml"), ("目录", "Text/p03.xhtml"), ("第一章", "Text/p04.xhtml#c1"), ("第二章", "Text/p05.xhtml#sc-1"), ("书信", "Text/p06.xhtml#l1"),
    ("一九七四年一月", "Text/p06.xhtml#d1"), ("一九七四年二月", "Text/p06.xhtml#sc-1")], "导航目录：地址取自书内目录页；目录页里没有或链接坏了的，按标题文字定位（没有 id 的加一个）；导航里原来的错地址一个都没用")
flat = re.sub(r">\s+<", "><", ncx)
eq(flat.count("</navPoint>") == 8 and '书信</text></navLabel><content src="Text/p06.xhtml#l1"/><navPoint' in flat and '一九七四年二月</text></navLabel><content src="Text/p06.xhtml#sc-1"/></navPoint></navPoint></navMap>' in flat, True, "两封信挂在「书信」下面（层级和合集里一样）")
eq(a.read("OEBPS/Text/p04.xhtml").decode(), FILES["p04"], "没动过的正文文件一个字不差")
eq('<a href="p05.xhtml#sc-1">第二章</a>' in a.read("OEBPS/Text/p03.xhtml").decode(), True, "解包时坏掉的链接（一串 X）按文字补上了")
eq(infos[0]["repaired"], [("p03.xhtml", "第二章", "p05.xhtml#sc-1")], "并且报告出来")
eq('<h2 id="sc-1">第二章</h2>' in a.read("OEBPS/Text/p05.xhtml").decode() and '<div class="d" id="sc-1">一九七四年二月</div>' in a.read("OEBPS/Text/p06.xhtml").decode().replace('id="sc-1" class="d"', 'class="d" id="sc-1"'), True, "被指到的标题加了 id，别的不变")
b = zipfile.ZipFile(T + "/out/乙书 - 某人.epub")
eq(sorted(n for n in b.namelist() if n.startswith("OEBPS/Text/")), ["OEBPS/Text/p07.xhtml", "OEBPS/Text/p08.xhtml", "OEBPS/Text/p09.xhtml"], "乙书没有封面页：从版权页起，到丙书的封面页之前")
eq(("name=\"cover\"" in b.read("OEBPS/content.opf").decode(), re.findall(r'<text>([^<]+)</text></navLabel><content src="([^"]+)"', b.read("OEBPS/toc.ncx").decode())),
   (False, [("版权信息", "Text/p07.xhtml"), ("目录", "Text/p08.xhtml"), ("唯一一章", "Text/p09.xhtml#x")]), "乙书：不登记封面；目录页里多列的「版权信息」「目录」不影响")
c3 = zipfile.ZipFile(T + "/out/丙 书 - 三毛.epub")
eq(sorted(n for n in c3.namelist() if n.startswith("OEBPS/Text/")), ["OEBPS/Text/p10.xhtml", "OEBPS/Text/p11.xhtml", "OEBPS/Text/p12.xhtml", "OEBPS/Text/pc.xhtml"], "丙书：封面页 + 三页")
allpages = sorted(n for z in (a, b, c3) for n in z.namelist() if n.startswith("OEBPS/Text/"))
eq(allpages, sorted("OEBPS/Text/%s.xhtml" % n for n in ORDER if n != "p00"), "除了总目录页，每一页恰好属于一本书")
eq(os.path.exists(T + "/out/甲书 - 三毛.epub.tmp"), False, "没留下临时文件")

# 不该拆的情况
f2 = dict(FILES); f2["p04"] = FILES["p04"].replace('href="p05.xhtml"', 'href="p09.xhtml"'); make(T + "/cross.epub", f2)
raises(lambda: sc.split(T + "/cross.epub", T + "/out2"), "指到书外", "一本书里有链接指到另一本书：默认拒绝")
eq(os.path.exists(T + "/out2/甲书 - 三毛.epub"), False, "拒绝时那一本不写出来")
infos2, _ = sc.split(T + "/cross.epub", T + "/out3", allow_dangling=True); eq(len(infos2[0]["dangling"]), 1, "明确允许时照拆，并把这个链接报出来")
n2 = NCX.replace(np(6, "第二章", WRONG), np(6, "根本没有的一章", WRONG)); make(T + "/miss.epub", ncx=n2)
raises(lambda: sc.split(T + "/miss.epub"), "定位不到", "导航目录里有一条在书里怎么也找不到：拒绝")
f3 = dict(FILES); f3["p00"] = page('<h1>总目录</h1><p><a href="p02.xhtml">甲书</a></p><p><a href="p10.xhtml">丙书</a></p>'); make(T + "/nomaster.epub", f3)
raises(lambda: sc.split(T + "/nomaster.epub"), "总目录", "开头没有和导航目录顶层一一对应的总目录页：拒绝")
single = '<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>' + np(1, "只有一本", WRONG) + '</navMap></ncx>'; make(T + "/single.epub", ncx=single)
raises(lambda: sc.split(T + "/single.epub"), "不像合集", "导航目录顶层只有一条：不是合集")
f4 = dict(FILES); f4["p00"] = page('<p><a href="p07.xhtml">甲书</a></p><p><a href="p02.xhtml">乙书</a></p><p><a href="p10.xhtml">丙书</a></p>'); make(T + "/order.epub", f4)
raises(lambda: sc.split(T + "/order.epub"), "不是依次往后", "总目录里各书的起点顺序是乱的：拒绝")
eq(sc.split(T + "/col.epub")[0][0]["files"], 6, "只分析不写文件也能跑")

# ============ 加固后的测试（待办 c44808：M1、M2、S1–S9）。每一条都现场造小合集，不依赖真实的书 ============
def variant(name, files=None, ncx=NCX, order=ORDER, **kw):
    """在基础合集上改几页，存成 T/name.epub，返回路径。files：{页名: 新内容}（也可以加新页，要同时给 order）。"""
    f = dict(FILES); f.update(files or {}); make(T + "/%s.epub" % name, f, order, ncx, **kw); return T + "/%s.epub" % name
def toc_of(z, opf_dir="OEBPS/"): return re.findall(r'<text>([^<]+)</text></navLabel><content src="([^"]+)"', z.read(opf_dir + "toc.ncx").decode())
def text_pages(z): return sorted(posix[len("OEBPS/Text/"):-6] for posix in z.namelist() if posix.startswith("OEBPS/Text/"))
SVG = '<div><svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1 1"><image xlink:href="../Images/a.jpg" width="1" height="1"/></svg></div>'

# ---- 防"测试太弱"：导航目录里的地址是"看起来合理但错"的，结果也必须取自书内目录页；清单顺序和阅读顺序不同也不影响
plaus = NCX.replace(np(5, "第一章", WRONG), np(5, "第一章", "Text/p06.xhtml#l1")).replace(np(6, "第二章", WRONG), np(6, "第二章", "Text/p04.xhtml#c1"))
i1, _ = sc.split(variant("plaus", ncx=plaus), T + "/o_plaus")
eq(toc_of(zipfile.ZipFile(T + "/o_plaus/甲书 - 三毛.epub"))[3:5], [("第一章", "Text/p04.xhtml#c1"), ("第二章", "Text/p05.xhtml#sc-1")], "导航目录里即使写了「合理但错」的地址，也不能信，取自书内目录页")
i1, _ = sc.split(variant("rev", manifest_order=list(reversed(ORDER))), T + "/o_rev")
eq(text_pages(zipfile.ZipFile(T + "/o_rev/甲书 - 三毛.epub")), ["p%02d" % i for i in range(1, 7)], "清单（manifest）里的顺序和阅读顺序（spine）不同时，以阅读顺序为准")

# ---- M1 封面页归属
i1, _ = sc.split(variant("svg", {"p01": page(SVG)}), T + "/o_svg")
eq((i1[0]["cover"], i1[0]["files"], i1[0]["cover_guess"]), ("a.jpg", 6, False), "M1：SVG 封面页（<svg><image xlink:href>）认得出，页面归甲书，封面图 a.jpg")
eq("OEBPS/Images/a.jpg" in zipfile.ZipFile(T + "/o_svg/甲书 - 三毛.epub").namelist(), True, "M1：SVG 封面引用的图片也被带上")
i1, _ = sc.split(variant("two", {"p01": page('<div><img alt="" src="../Images/a.jpg"/><img alt="" src="../Images/in.png"/></div>')}), T + "/o_two")
eq((i1[0]["cover"], i1[0]["files"]), ("a.jpg", 6), "M1：一页上有两张图的封面页认得出（取第一张当封面图）")
ILL = '<div class="ill"><img alt="" src="../Images/in.png"/></div>'                # 乙书前面、甲书最后的一页插图
o_ill = ORDER[:7] + ["pill"] + ORDER[7:]
raises(lambda: sc.split(variant("ill", {"pill": page(ILL)}, order=o_ill), T + "/o_ill"), "分不清", "M1：乙书没有封面、前一本末尾有一页纯插图页：样式和别的封面不同，分不清，报错而不是吞进乙书")
eq(os.path.exists(T + "/o_ill"), False, "M1：报错时没建输出目录")
ILL2 = '<div><img alt="" src="../Images/in.png"/></div>'                            # 样式和甲书封面页一模一样：页面本身分不清
raises(lambda: sc.split(variant("ill2", {"pill": page(ILL2)}, order=o_ill), T + "/o_ill2"), "--guess-covers", "M1/必改2：样式相同的插图页默认不再被偷走当封面：报错，点名《乙书》并提示开关")
eq(os.path.exists(T + "/o_ill2"), False, "必改2：报错时没建输出目录")
i1, _ = sc.split(variant("ill2", {"pill": page(ILL2)}, order=o_ill), T + "/o_ill2b", allow_cover_guess=True)
eq((i1[1]["cover_guess"], i1[1]["files"]), (True, 4), "显式允许推断后：当封面但标记 cover_guess（打印时有 ⚠ 提示）")
i1, _ = sc.split(variant("ill3", {"pill": page('<div class="cover-page"><img alt="" src="../Images/in.png"/></div>')}, order=o_ill), T + "/o_ill3")
eq((i1[1]["cover_guess"], i1[1]["files"]), (False, 4), "必改2：页面上有 class 含 cover 的证据，不算猜，默认就放行")
ncx_nc = NCX.replace(np(15, "封面", WRONG), "")
raises(lambda: sc.split(variant("nc", ncx=ncx_nc), T + "/o_nc"), "分不清", "M1：导航目录没写封面、紧挨着有纯图片页、样式又和确认过的封面不同（丙书是 <p> 包的）：报错")
nc2 = variant("nc2", {"pc": page('<div><img alt="" src="../Images/c.jpg"/></div>')}, ncx=ncx_nc)
raises(lambda: sc.split(nc2, T + "/o_nc2x"), "丙书", "样式相同但没写封面：默认报错并点名")
i1, _ = sc.split(nc2, T + "/o_nc2", allow_cover_guess=True)
eq((i1[2]["cover"], i1[2]["cover_guess"], i1[0]["cover_guess"]), ("c.jpg", True, False), "M1：样式相同才推断为封面（丙），有明确「封面」的（甲）不是推断")
raises(lambda: sc.split(variant("nocov", {"p01": page("<p>这是一页有字的页面，不是封面，里面字数超过二十个字所以不会被当成纯图片页。</p>")}), T + "/o_nocov"), "找不到封面页", "M1：导航目录写了封面但前一页不是纯图片页：报错")
raises(lambda: sc.split(variant("twoimg", {"pill": page(ILL)}, order=ORDER[:1] + ["pill"] + ORDER[1:]), T + "/o_twoimg"), "连着两页", "M1：封面前面还连着一页纯图片页：分不清，报错")

# ---- M2 同名覆盖
dup = {"p10": copyright("乙书", "某人", "9787000000035")}
raises(lambda: sc.split(variant("dup", dup), T + "/o_dup"), "一样", "M2：两本书名、作者都相同：报错")
eq(os.path.exists(T + "/o_dup") and os.listdir(T + "/o_dup"), False, "M2：报错时没写出任何文件")
raises(lambda: sc.split(variant("dup2", {"p10": copyright("乙书", "某人", "")}), T + "/o_dup2"), "一样", "M2：同样的情况（无 ISBN）也报错")
raises(lambda: sc.split(variant("dup3", {"p07": copyright("Ab", "X", ""), "p10": copyright("aB", "x", "")}), T + "/o_dup3"), "一样", "M2：只差大小写也算同名（有的文件系统不分大小写）")
os.makedirs(T + "/o_ex"); open(T + "/o_ex/甲书 - 三毛.epub", "w").write("旧文件")
raises(lambda: sc.split(T + "/col.epub", T + "/o_ex"), "已经有同名文件", "M2：输出目录里已经有同名文件：不覆盖")
eq((open(T + "/o_ex/甲书 - 三毛.epub").read(), os.listdir(T + "/o_ex")), ("旧文件", ["甲书 - 三毛.epub"]), "M2：旧文件原样保留，也没写别的")

# ---- S1 找标题时不能"找到目录页自己"
f = {"p03": page('<h1>目录</h1><div>第一章</div><div><a href="p05.xhtml#c2">第二章</a></div><div><a href="p06.xhtml#l1">书信</a></div>'),
     "p04": page('<h2>第一章</h2><p>甲一正文，见<a href="p05.xhtml">下一章</a>。</p><p><img alt="" src="../Images/in.png"/></p>'), "p05": page('<h2 id="c2">第二章</h2><p>甲二正文。</p>')}
sc.split(variant("s1", f), T + "/o_s1"); z = zipfile.ZipFile(T + "/o_s1/甲书 - 三毛.epub")
eq(toc_of(z)[3], ("第一章", "Text/p04.xhtml#sc-1"), "S1：目录页里的「第一章」没有链接时，指到正文的标题（不是目录页自己）")
eq(z.read("OEBPS/Text/p03.xhtml").decode(), f["p03"], "S1：目录页没被改动")

# ---- S2 目录页靠"标题是目录"来认，不靠"链接最多"
many = '<h1>版权信息</h1><p>书名：甲书</p><p>作者：三毛</p><p>出版社：某某出版社</p><p>出版日期：2017-03-01</p><p>ISBN：978-7-0000-0001-1</p>' + "".join('<p><a href="p05.xhtml">注%d</a></p>' % k for k in range(8))
sc.split(variant("s2", {"p02": page(many)}), T + "/o_s2"); z = zipfile.ZipFile(T + "/o_s2/甲书 - 三毛.epub")
eq(toc_of(z)[2], ("目录", "Text/p03.xhtml"), "S2：版权页上有很多链接也不会被当成目录页")
raises(lambda: sc.split(variant("s2b", {"p04": FILES["p03"]}), T + "/o_s2b"), "分不清", "S2：开头几页里有两页都以「目录」为标题：报错")
raises(lambda: sc.split(variant("s2c", {"p03": page('<h1>引言</h1><div><a href="p04.xhtml#c1">第一章</a></div>')}), T + "/o_s2c"), "找不到标题为「目录」", "S2：导航目录有「目录」而找不到目录页：报错（不去猜链接最多的那页）")

# ---- S3 顺序对不上不静默
f = {"p03": page('<h1>目录</h1><div><a href="p05.xhtml#c2">第二章</a></div><div><a href="p04.xhtml#c1">第一章</a></div><div><a href="p06.xhtml#l1">书信</a></div>'), "p05": page('<h2 id="c2">第二章</h2><p>甲二正文。</p>')}
raises(lambda: sc.split(variant("s3", f), T + "/o_s3"), "对不上", "S3：目录页里章节顺序和导航目录相反（要越过还没用掉的条目才找得到）：报错")
f = {"p03": page('<h1>目录</h1><div><a href="p04.xhtml#c1">第一章</a></div><div><a href="p06.xhtml#l1">前言杂项</a></div><div><a href="p05.xhtml#c2">第二章</a></div><div><a href="p06.xhtml#l1">书信</a></div>'), "p05": page('<h2 id="c2">第二章</h2><p>甲二正文。</p>')}
sc.split(variant("s3b", f), T + "/o_s3b"); z = zipfile.ZipFile(T + "/o_s3b/甲书 - 三毛.epub")      # 书内目录页多出一条导航目录没有的：允许跳过
eq(toc_of(z)[3:5], [("第一章", "Text/p04.xhtml#c1"), ("第二章", "Text/p05.xhtml#c2")], "S3：目录页里多出导航目录没有的条目：可以越过")

# ---- S4 回退匹配不能落到正文段落上
f = {"p03": page('<h1>目录</h1><div><a href="p04.xhtml#c1">第一章</a></div><div>第二章</div><div><a href="p06.xhtml#l1">书信</a></div>'),
     "p04": page('<h2 id="c1">第一章</h2><p>甲一正文，见<a href="p05.xhtml">下一章</a>。</p><p>第二章</p><p><img alt="" src="../Images/in.png"/></p>')}
raises(lambda: sc.split(variant("s4", f), T + "/o_s4"), "分不清", "应改3：前一个文件的正文里有个只写着「第二章」的段落、后一个文件有 h 标题：不同类型同时命中，报错")
f1 = dict(f); f1["p04"] = page('<h2 id="c1">第一章</h2><p>甲一正文，见<a href="p05.xhtml">下一章</a>。</p><p><img alt="" src="../Images/in.png"/></p>'); f1["p05"] = page('<h2>第二章</h2><p>第二章</p><p>甲二正文。</p>')
sc.split(variant("s4a", f1), T + "/o_s4a"); z = zipfile.ZipFile(T + "/o_s4a/甲书 - 三毛.epub")
eq(toc_of(z)[4], ("第二章", "Text/p05.xhtml#sc-1"), "应改3：h 标题和普通段落在同一个文件里：认 h 标题")
eq(z.read("OEBPS/Text/p04.xhtml").decode(), f1["p04"], "S4：别的页没被动")
f2 = dict(f); f2["p05"] = page('<p>第二章</p><p>甲二正文。</p>')
raises(lambda: sc.split(variant("s4b", f2), T + "/o_s4b"), "分不清", "S4：没有 h 标题、只有两个普通段落都叫「第二章」：报错")
f3 = dict(f2); f3["p04"] = FILES["p04"]; f3["p05"] = page('<p>第二章</p><p>甲二正文。</p>'); f3["p03"] = f["p03"]
sc.split(variant("s4c", f3), T + "/o_s4c"); eq(toc_of(zipfile.ZipFile(T + "/o_s4c/甲书 - 三毛.epub"))[4], ("第二章", "Text/p05.xhtml#sc-1"), "S4：只有一个普通段落符合时可以用（原来三毛合集里就是这种）")

# ---- S5 中途失败不留半成品
os.makedirs(T + "/o_s5")                                          # 先建好：这样能看出"里面什么都没留下"（新建的目录失败时会被整个删掉，见应改4）
raises(lambda: sc.split(variant("s5", {"p12": page('<h2 id="y">丙的一章</h2><p>丙正文，见<a href="p02.xhtml">甲书版权页</a>。</p>')}), T + "/o_s5"), "指到书外", "S5：第三本失败")
eq(os.listdir(T + "/o_s5"), [], "S5：失败后输出目录里什么都没有（前两本没有留下，临时目录也清掉了）")
sc.split(T + "/col.epub", T + "/o_s5ok"); eq(sorted(os.listdir(T + "/o_s5ok")), ["丙 书 - 三毛.epub", "乙书 - 某人.epub", "甲书 - 三毛.epub"], "S5：全部成功时才出现三本，没有多余的临时文件或目录")

# ---- S6 文件名里的斜杠等
eq(sc.safe_name("A/B\\C:D"), "A B C D", "S6：斜杠、反斜杠、冒号换成空格")
eq((sc.safe_name(".."), sc.safe_name("  "), sc.safe_name("/"), len(sc.safe_name("长" * 300).encode()), sc.safe_name("长" * 300, 80).count("长")), ("无题", "无题", "无题", 78, 26), "应改5：空的 / 全是点 / 太长（按 UTF-8 字节数截断：80 字节装 26 个汉字，不切半个字）")
sc.split(variant("s6", {"p02": copyright("甲/../书", "三毛/Echo", "978-7-0000-0001-1")}), T + "/o_s6")
eq(sorted(os.listdir(T + "/o_s6")), ["丙 书 - 三毛.epub", "乙书 - 某人.epub", "甲 .. 书 - 三毛 Echo.epub"], "S6：书名 / 作者里的斜杠不会让文件跑进子目录或输出目录之外")
eq(all(os.path.isfile(os.path.join(T, "o_s6", n)) for n in os.listdir(T + "/o_s6")), True, "S6：输出目录里都是普通文件")

# ---- S7 起点不在文件开头
mid = {"p07": page('<p>上一本末尾的几句话，不应该出现在乙书里。</p>' + FILES["p07"][len(H):-len(E)].replace("<h1>", '<h1 id="mid">', 1))}
def master_variant(name, files, href):
    f = dict(files); f["p00"] = FILES["p00"].replace('href="p07.xhtml"', 'href="%s"' % href); return variant(name, f)
raises(lambda: sc.split(master_variant("s7", mid, "p07.xhtml#mid"), T + "/o_s7"), "不在文件开头", "S7：总目录指向文件中间的一个位置（前面还有别的文字）：报错")
raises(lambda: sc.split(master_variant("s7b", {}, "p07.xhtml#nowhere"), T + "/o_s7b"), "不在文件开头", "S7：锚点根本不存在：报错")
top = {"p07": FILES["p07"].replace("<h1>", '<h1 id="top">', 1)}
i1, _ = sc.split(master_variant("s7c", top, "p07.xhtml#top"), T + "/o_s7c"); eq(i1[1]["files"], 3, "S7：锚点就在文件最前面：正常")

# ---- S8 版权页字段带空格
sp = page('<h1>版权信息</h1><p>书　名：　甲书</p><p>作 者： 三毛 </p><p>出版 社：某某出版社</p><p>出版 日期： 2017-03-01</p><p>I S B N ：978-7-0000-0001-1</p>')
i1, _ = sc.split(variant("s8", {"p02": sp}), T + "/o_s8")
eq((i1[0]["title"], i1[0]["author"], i1[0]["publisher"], i1[0]["date"], i1[0]["isbn"]), ("甲书", "三毛", "某某出版社", "2017-03-01", "978-7-0000-0001-1"), "S8：字段名里夹空格 / 全角空格、冒号前后有空格，也能取到")
eq(sc.meta_from_copyright(sc.Collection(T + "/col.epub"), {"start": 2})["isbn"], "978-7-0000-0001-1", "S8：原来的写法照常")

# ---- S9 空标签
for what, lab in (("空", ""), ("只有空格", "  ")):
    raises(lambda: sc.Collection(variant("s9", ncx=NCX.replace(np(5, "第一章", WRONG), np(5, lab, WRONG)))), "是空的", "S9：导航目录里有一条文字%s：报错并指出是第几条" % what)
raises(lambda: sc.Collection(variant("s9b", ncx=NCX.replace('<navLabel><text>第一章</text></navLabel>', ''))), "是空的", "S9：导航条目根本没有文字：报错")

# ---- 必改1 起点页本身就是封面页
def start_cover(name, **extra):
    f = {"p00": FILES["p00"].replace('href="p07.xhtml"', 'href="pill.xhtml"'), "pill": page(ILL), "p07": FILES["p07"]}; f.update(extra)
    return variant(name, f, ncx=NCX.replace(np(11, "版权信息", WRONG), np(11, "封面", WRONG) + np(19, "版权信息", WRONG)), order=o_ill)
i1, _ = sc.split(start_cover("sc1"), T + "/o_sc1")
eq((i1[1]["title"], i1[1]["author"], i1[1]["cover"], i1[1]["files"], i1[0]["files"], i1[1]["cover_guess"]), ("乙书", "某人", "in.png", 4, 6, False),
   "必改1：总目录直接指向封面页时，封面是起点页，作者取自它后面的版权页（不是佚名），上一本末尾的插图页不被偷走：甲书仍是 6 页")
eq(toc_of(zipfile.ZipFile(T + "/o_sc1/乙书 - 某人.epub"))[:2], [("封面", "Text/pill.xhtml"), ("版权信息", "Text/p07.xhtml")], "必改1：封面、版权信息各指各的页")
raises(lambda: sc.split(variant("sc2", {"p00": FILES["p00"].replace('href="p07.xhtml"', 'href="pill.xhtml"'), "pill": page(ILL)}, order=o_ill), T + "/o_sc2"), "没有「封面」", "必改1：起点页是纯图片页但导航目录没写封面：报错，不猜")
raises(lambda: sc.split(start_cover("sc3", p07=page(ILL)), T + "/o_sc3"), "没有版权页", "必改1：起点页之后紧跟的又是纯图片页：报错")

# ---- 应改4 新建的输出目录失败时一并删掉；已有的目录保留
raises(lambda: sc.split(variant("e1", {"p12": page('<h2 id="y">丙的一章</h2><p><a href="p02.xhtml">版权页</a></p>')}), T + "/o_new/sub"), "指到书外", "应改4：第三本失败")
eq(os.path.exists(T + "/o_new/sub"), False, "应改4：这次新建的输出目录失败后被删掉")
os.makedirs(T + "/o_old"); raises(lambda: sc.split(T + "/e1.epub", T + "/o_old"), "指到书外", "应改4：已有的输出目录也失败")
eq(os.listdir(T + "/o_old"), [], "应改4：原来就有的输出目录保留（空的）")

# ---- 应改5 文件名按字节截断
long_title = "长" * 120
sc.split(variant("lg", {"p02": copyright(long_title, "作" * 40, "978-7-0000-0001-1")}), T + "/o_lg")
nm = [n for n in os.listdir(T + "/o_lg") if n.startswith("长")][0]
eq((len(nm.encode("utf-8")) <= 255, nm.endswith(" - " + "作" * 20 + ".epub"), nm.split(" - ")[0] == "长" * 46), (True, True, True), "应改5：超长书名和作者截断后文件名不超过 255 字节、不切半个字（作者 60 字节=20 字，书名取剩下的 140 字节=46 字）")

# ---- 应改6 --check（不写文件）也查同名
raises(lambda: sc.split(variant("dupc", dup)), "一样", "应改6：只分析（不给输出目录）时同名也报错，结论和真拆一致")

# ---- 小问题：输出目录里已有文件的重名检查不分大小写
os.makedirs(T + "/o_ci"); open(T + "/o_ci/乙书 - 某人.EPUB", "w").write("旧")
raises(lambda: sc.split(T + "/col.epub", T + "/o_ci"), "已经有同名文件", "已有文件的重名检查也不分大小写")
print("全部通过：%d 项" % ok)
