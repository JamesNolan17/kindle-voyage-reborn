#!/usr/bin/env python3
"""把电子书里分发站塞进去的广告 / 水印去掉（步骤 569）。只用标准库，处理 EPUB。

网上流传的电子书常被经手的网站在每章末尾插一行"本书由 XX 整理……下载"、"更多资源加微信……"，有的还带着一整页原制作者的募捐说明。
这里按固定的规则清掉（规则是写死的名单，不是猜的；删了什么都逐条报出来）：
  1. 段落级：一个不超过 200 字的段落（p / div / li / 标题），去掉标签后的文字命中下面 RULES 里任何一条 → 整段删掉
  2. 整页级：一个正文文件总共不到 2000 字，内容是募捐 / 资源发布说明（命中 PAGE，且至少有两个网址），而且目录里没有指向它 → 整页从书里拿掉
其余内容一个字不动。出版社自己的版权页（电话、邮箱）不在规则里，不会动。
要加新的广告样式：往 RULES 里加一行（名字, 正则），并在 tests/test_declutter.py 里加一个例子。

用法：
  declutter.py in.epub out.epub        处理整本，打印删了什么
  declutter.py --check in.epub         只统计，不写文件"""
import html, os, posixpath, re, sys, zipfile

TAG = re.compile(r"<[^>]+>")
BLOCK = re.compile(r"<(p|div|li|h[1-6])\b[^>]*>((?:(?!<(?:p|div|li|h[1-6]|table|ul|ol|blockquote)\b).)*?)</\1>[ \t]*\n?", re.S)
RULES = [
    ("ePUBw 水印", r"本书由.{0,4}epubw\.?com.{0,4}整理"),
    ("ePUBw 水印", r"epubw\.?com.{0,8}提供.{0,14}电子书"),
    ("微信荐书广告", r"微信[:：]?boksharer"),
    ("微信荐书广告", r"更多.{0,24}(图书|专栏|资源).{0,40}仅供学习.{0,4}请勿他用"),
    ("分发站水印", r"本书(由|来自).{0,24}(www\.|\.com|\.net|\.cn|\.org).{0,30}(整理|制作|提供|下载)"),
    ("分发站水印", r"(更多|海量|最新).{0,10}(电子书|小说|好书).{0,16}(请访问|尽在|下载|关注).{0,40}(www\.|\.com|\.net|\.cn|微信|公众号)"),
    # 整段只有"格式名列表 + 网址"，比如书末的"Txt,Epub,Mobi www.qinkan.net"（步骤 581）
    ("分发站水印", r"^(txt|epub|mobi|azw3|pdf)([,，、/|](txt|epub|mobi|azw3|pdf))+(www\.|https?:)[\w./:-]{3,40}$"),
]
RULES = [(n, re.compile(r, re.I)) for n, r in RULES]
PAGE = re.compile(r"征求募捐|赞助方式|资源发布页面|欢迎.{0,12}赞助")
URL = re.compile(r"https?:\s*//|www\.", re.I)


def text_of(h):
    return re.sub(r"\s+", "", html.unescape(TAG.sub("", h))).replace(" ", "")


def clean_xhtml(s):
    """返回 (新内容, [(规则名, 被删段落的文字), …])"""
    gone = []

    def sub(m):
        t = text_of(m.group(2))
        if 0 < len(t) <= 200:
            for name, rx in RULES:
                if rx.search(t):
                    gone.append((name, t)); return ""
        return m.group(0)
    return BLOCK.sub(sub, s), gone


def is_junk_page(s):
    b = s.find("<body"); t = text_of(s[b if b >= 0 else 0:])
    return len(t) < 2000 and bool(PAGE.search(t)) and len(URL.findall(html.unescape(TAG.sub(" ", s)))) >= 2


def process(src, dst=None):
    zin = zipfile.ZipFile(src); names = zin.namelist()
    pages = [n for n in names if n.lower().endswith((".xhtml", ".html", ".htm"))]
    text = {n: zin.read(n).decode("utf-8", "replace") for n in pages}
    others = {n: zin.read(n).decode("utf-8", "replace") for n in names if n.lower().endswith((".ncx", ".opf")) or "nav" in os.path.basename(n).lower()}
    stats = {"blocks": 0, "by_rule": {}, "samples": [], "pages": [], "kept_pages": []}
    drop = []
    for n in pages:
        if not is_junk_page(text[n]): continue
        base = os.path.basename(n)
        linked = any(base in s for k, s in others.items() if k.lower().endswith(".ncx") or "nav" in os.path.basename(k).lower()) or any(base in s for k, s in text.items() if k != n)
        (stats["kept_pages"] if linked else drop).append(n)                  # 目录或别的页面指向它：不敢整页拿掉，留着并报出来
    stats["pages"] = [os.path.basename(n) for n in drop]
    out = zipfile.ZipFile(dst, "w") if dst else None
    if out and "mimetype" in names:
        out.writestr(zipfile.ZipInfo("mimetype"), zin.read("mimetype"), compress_type=zipfile.ZIP_STORED)
    for n in names:
        if n == "mimetype" or n in drop: continue
        data = zin.read(n)
        if n in text:
            s2, gone = clean_xhtml(text[n])
            for name, t in gone:
                stats["blocks"] += 1; stats["by_rule"][name] = stats["by_rule"].get(name, 0) + 1
                if t not in stats["samples"]: stats["samples"].append(t)
            if gone: data = s2.encode("utf-8")
        elif n.lower().endswith(".opf") and drop:
            s = data.decode("utf-8"); base = posixpath.dirname(n)
            for d in drop:
                rel = posixpath.relpath(d, base) if base else d
                m = re.search(r'<item\b[^>]*\bhref="%s"[^>]*/?>(?:\s*</item>)?[ \t]*\n?' % re.escape(rel), s)
                if not m: raise ValueError("书的清单里找不到 %s，不敢动" % rel)
                iid = re.search(r'\bid="([^"]+)"', m.group(0)).group(1)
                s = s.replace(m.group(0), "", 1)
                s, k = re.subn(r'<itemref\b[^>]*\bidref="%s"[^>]*/?>(?:\s*</itemref>)?[ \t]*\n?' % re.escape(iid), "", s)
                if k != 1: raise ValueError("书脊里 %s 出现了 %d 次，不敢动" % (iid, k))
            data = s.encode("utf-8")
        if out: out.writestr(n, data, compress_type=zipfile.ZIP_DEFLATED)
    if out: out.close()
    return stats


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 2 and a[0] == "--check": st = process(a[1])
    elif len(a) == 2: st = process(a[0], a[1])
    else: print(__doc__); sys.exit(2)
    print("广告 / 水印段落 %d 处（%s）；整页拿掉 %d 页 %s%s" % (st["blocks"], "，".join("%s %d" % kv for kv in st["by_rule"].items()) or "无", len(st["pages"]), st["pages"] or "",
                                              "；像广告页但目录里有它、没动：%s" % st["kept_pages"] if st["kept_pages"] else ""))
    for t in st["samples"]: print("   删：", t[:100])
