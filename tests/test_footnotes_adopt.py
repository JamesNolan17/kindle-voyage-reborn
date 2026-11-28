#!/usr/bin/env python3
"""没有标记的注释补标记（步骤 568）的离线测试：python3 tests/test_footnotes_adopt.py"""
import importlib.util, os
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("fn", os.path.join(here, "..", "ebook", "footnotes.py")); f = importlib.util.module_from_spec(spec); spec.loader.exec_module(f)
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1
P1 = '<p class="c">他去了马孔多<sup>①</sup>，那里很热。</p><ul><li>① 马孔多，虚构的村子。</li></ul>'
P2 = '<p class="c">旧箱子里存放的衣服才永远散发着<span>罗勒</span>的淡淡香气。</p><br class="x"/><div class="k"> </div><ul class="l"><li class="i"><span><span>① 罗勒，英文名为 Basil，草本。——互动百科</span></span></li></ul>'
P3 = '<p class="c">像何塞这样的男人，村里再没有第二个。</p>'
page = '<html><body>' + P1 + P2 + P3 + '</body></html>'
s, linked, left = f.convert_xhtml(page, "t")
eq((linked, left), (2, 0), "新书：一条正常配上，一条没有标记的按“罗勒”补上")
eq(s.count('epub:type="noteref"'), 2, "两处正文链接"); eq(s.count('<aside epub:type="footnote"'), 2, "两条弹出式注释")
eq('罗勒</span><a class="fnref" id="fnref-t-2" href="#fn-t-2" epub:type="noteref"><sup>①</sup></a>' in s or '罗勒<a class="fnref" id="fnref-t-2" href="#fn-t-2" epub:type="noteref"><sup>①</sup></a>' in s, True, "标记补在“罗勒”后面")
eq("<ul" in s.split('<div class="footnotes">')[0], False, "正文里不再夹着注释列表")
eq("英文名为 Basil，草本。——互动百科" in s.split('<div class="footnotes">')[1], True, "注释文字搬到了脚注区")
s2, l2, u2 = f.convert_xhtml(s, "t"); eq((s2, l2, u2), (s, 0, 0), "再跑一遍：一个字不变")
# 已经转过的书里漏下的一条（《百年孤独》的实际情况）
done, _, _ = f.convert_xhtml('<html><body>' + P1 + P3 + '</body></html>', "t")
late = done.replace(P3, P2 + P3)
s3, l3, u3 = f.convert_xhtml(late, "t")
eq((l3, u3), (1, 0), "已转过的文件：只补漏下的那一条"); eq(s3.count('id="fn-t-2"'), 1, "编号接着已有的往下排，不重号"); eq(s3.count('<div class="footnotes">'), 1, "脚注区还是一个")
eq(s3.count('epub:type="noteref"'), s3.count('<aside epub:type="footnote"'), "正文链接数 = 注释数")
# 不该动的情况
nohead = late.replace("罗勒</span>的淡淡香气", "香草</span>的淡淡香气")
eq(f.convert_xhtml(nohead, "t")[1:], (0, 1), "前一段里找不到这个词：不动，算一条没配上")
far = late.replace(P2, P2.replace('<br class="x"/>', '<p>中间隔着另一段。</p>'))
eq(f.convert_xhtml(far, "t")[1], 0, "注释和那一段之间隔着别的文字：按紧挨着的那一段找，找不到就不动")
plain = '<html><body><p>要点如下，首先要准备。</p><ul><li>① 首先，准备材料。</li><li>② 然后，开始动手。</li></ul></body></html>'
eq(f.convert_xhtml(plain, "t"), (plain, 0, 2), "根本不用这种脚注写法的文件（只是带圈数字的列表）：一个字不动")
print("全部通过：%d 项" % ok)
