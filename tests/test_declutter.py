#!/usr/bin/env python3
"""去广告 / 水印（步骤 569）的离线测试：python3 tests/test_declutter.py"""
import importlib.util, os, tempfile, zipfile
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("dc", os.path.join(here, "..", "ebook", "declutter.py")); d = importlib.util.module_from_spec(spec); spec.loader.exec_module(d)
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1
AD1 = '<p class="calibre_2"><span class="c1"><span class="bold">本书由「</span></span><a href="https://epubw.com"><span class="bold">ePUBw.COM</span></a><span>」整理，</span><a href="https://epubw.com">ePUBw.COM</a><span> 提供最新最全的优质电子书下载！！！</span></p>'
AD2 = '<p class="calibre_3"><sup><small><span>【更多得到系列图书、订阅专栏、喜马拉雅付费资源朋友圈首先分享 微信：boksharer，本书仅供学习，请勿他用】 </span></small></sup></p>'
BODY = '<p class="c">“这是我们这个时代最伟大的发明。”</p>'
PUB = '<p class="c">电话 （010）68423599 邮箱 editor@readinglife.com</p>'
TALK = '<p class="c">他说可以去 www.example.com 下载更多资料，但我没有去。这一段是正文里人物说的话，很长很长，' + "而且后面还有许多别的内容。" * 12 + '</p>'
page = "<html><body>" + BODY + AD2 + AD1 + PUB + TALK + "</body></html>"
s, gone = d.clean_xhtml(page)
eq(s, "<html><body>" + BODY + PUB + TALK + "</body></html>", "两条广告整段删掉；正文、出版社的电话邮箱、正文里提到网址的长段落一个字不动")
eq([g[0] for g in gone], ["微信荐书广告", "ePUBw 水印"], "报出删的是哪两类")
eq(d.clean_xhtml(s), (s, []), "再跑一遍：不变")
JUNK = "<html><body><p>以下内容为原PDF征求募捐页面，和本epub制作者无关：</p><p>主要：VeryCD页面： http://home.verycd.com/x</p><p>赞助方式：</p><p>2元赞助(http://item.taobao.com/item.htm?id=1)</p></body></html>"
eq(d.is_junk_page(JUNK), True, "募捐页认得出来"); eq(d.is_junk_page(page), False, "普通正文页不是")
eq(d.is_junk_page("<html><body><p>作者欢迎读者赞助本书的翻译工作。</p>" + "<p>正文正文正文。</p>" * 300 + "</body></html>"), False, "很长的正文里碰巧有“赞助”：不是")
def make(path, toc_points_to_junk):
    z = zipfile.ZipFile(path, "w"); z.writestr("mimetype", "application/epub+zip")
    z.writestr("OEBPS/content.opf", '<package><manifest>\n<item id="a" href="Text/a.xhtml" media-type="application/xhtml+xml"/>\n<item id="j" media-type="application/xhtml+xml" href="Text/junk.xhtml" />\n<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>\n</manifest><spine toc="ncx">\n<itemref idref="a"/>\n<itemref idref="j"/>\n</spine></package>')
    z.writestr("OEBPS/toc.ncx", '<ncx><navMap><navPoint><navLabel><text>一</text></navLabel><content src="Text/a.xhtml"/></navPoint>' + ('<navPoint><navLabel><text>赞助</text></navLabel><content src="Text/junk.xhtml"/></navPoint>' if toc_points_to_junk else "") + '</navMap></ncx>')
    z.writestr("OEBPS/Text/a.xhtml", page); z.writestr("OEBPS/Text/junk.xhtml", JUNK); z.close()
T = tempfile.mkdtemp(); make(T + "/in.epub", False)
st = d.process(T + "/in.epub", T + "/out.epub"); z = zipfile.ZipFile(T + "/out.epub")
eq((st["blocks"], st["pages"]), (2, ["junk.xhtml"]), "整本：2 处广告、1 页募捐页")
eq(sorted(z.namelist()), ["OEBPS/Text/a.xhtml", "OEBPS/content.opf", "OEBPS/toc.ncx", "mimetype"], "募捐页的文件拿掉了")
opf = z.read("OEBPS/content.opf").decode(); eq(("junk" in opf, 'idref="j"' in opf, 'idref="a"' in opf), (False, False, True), "清单和书脊里也拿掉了，别的不动")
eq(z.infolist()[0].filename + str(z.infolist()[0].compress_type), "mimetype0", "mimetype 仍是第一个、不压缩")
st2 = d.process(T + "/out.epub"); eq((st2["blocks"], st2["pages"]), (0, []), "处理过的再查：干净")
make(T + "/in2.epub", True); st3 = d.process(T + "/in2.epub", T + "/out2.epub")
eq((st3["pages"], st3["kept_pages"]), ([], ["OEBPS/Text/junk.xhtml"]), "目录里有指向它的：不整页拿掉，报出来")
eq("OEBPS/Text/junk.xhtml" in zipfile.ZipFile(T + "/out2.epub").namelist(), True, "文件还在")
# 步骤 581：《撒哈拉的故事》（奇书网）书末两行连在一起的广告，和开头的声明
Q1 = '<p>声明:本书由奇书网(www.qinkan.net)自网络收集整理制作,仅供交流学习使用,版权归原作者和出版社所有,如果喜欢,请支持正版.</p>'
Q2 = '<p>更多精彩，更多好书，尽在奇书网—http://Www.qinkan.net</p>'
Q3 = '<p>Txt,Epub,Mobi  <a href="http://www.qinkan.net">www.qinkan.net</a></p>'
LAST = '<p>我，走到轮胎做的圆椅垫里，慢慢的坐下去，好似一个君王。</p>'
FMT = '<p>他把书存成了 txt、epub 两种格式。</p>'
s3, gone3 = d.clean_xhtml("<html><body>" + Q1 + LAST + FMT + Q2 + Q3 + "</body></html>")
eq(s3, "<html><body>" + LAST + FMT + "</body></html>", "奇书网的三行都删掉；正文最后一句和提到格式名的正文不动")
eq(len(gone3), 3, "报出 3 处")
eq(d.clean_xhtml("<html><body><p>txt,epub</p><p>www.example.com</p></body></html>")[1], [], "只有格式名、或只有网址的段落：不删")
print("全部通过：%d 项" % ok)
