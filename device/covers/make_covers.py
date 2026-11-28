#!/usr/bin/env python3
"""给 Kindle 主页上几个没有封面的条目画封面（步骤 563）。风格跟用户选的《1Q84》蝴蝶封面成一套：黑底、大白圆、圆里一个图形、上方一行字、下方标题。
用法：make_covers.py 字体目录 输出目录 [蝴蝶原图]      输出 330×504 灰度 JPEG（Kindle 缩略图的规格）和一张合在一起的预览图。"""
import sys
from PIL import Image, ImageDraw, ImageFont
FD, OUT = sys.argv[1], sys.argv[2]
S = 3; W, H = 330 * S, 504 * S
BG, FG = 14, 240
def font(name, size): return ImageFont.truetype("%s/%s" % (FD, name), size * S)
def centered(d, y, text, f, fill, spacing=0):
    if spacing:                                   # 手工字距
        ws = [d.textlength(ch, font=f) for ch in text]; total = sum(ws) + spacing * S * (len(text) - 1); x = (W - total) / 2
        for ch, w in zip(text, ws): d.text((x, y * S), ch, font=f, fill=fill); x += w + spacing * S
    else:
        w = d.textlength(text, font=f); d.text(((W - w) / 2, y * S), text, font=f, fill=fill)
def base(top, title, sub):
    im = Image.new("L", (W, H), BG); d = ImageDraw.Draw(im)
    centered(d, 34, top, font("Futura-Medium.ttf", 30 if len(top) > 8 else 38), FG, spacing=2)
    cx, cy, r = W // 2, 232 * S, 118 * S
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=FG)
    centered(d, 384, title, font("STHeitiMedium.ttf", 30) if any(ord(c) > 0x2e80 for c in title) else font("Futura-Medium.ttf", 30), FG, spacing=3 if any(ord(c) > 0x2e80 for c in title) else 1)
    centered(d, 428, sub, font("STHeitiMedium.ttf", 13) if any(ord(c) > 0x2e80 for c in sub) else font("Futura-Medium.ttf", 13), 200, spacing=1)
    return im, d, cx, cy, r
def finish(im, name):
    im = im.resize((330, 504), Image.LANCZOS); im.save("%s/%s.jpg" % (OUT, name), "JPEG", quality=90, optimize=False, progressive=False); return im
def clippings():
    im, d, cx, cy, r = base("CLIPPINGS", "我的剪贴", "划线 · 笔记")
    # 圆里：三行"文字"，中间一行被划线（粗黑条），上下是细线
    x0, x1 = cx - 66 * S, cx + 66 * S
    for i, y in enumerate((-52, -30)): d.rounded_rectangle((x0, cy + y * S, x1 - (22 * S if i == 0 else 0), cy + (y + 5) * S), radius=2 * S, fill=150)
    d.rounded_rectangle((x0 - 6 * S, cy - 12 * S, x1 + 6 * S, cy + 12 * S), radius=4 * S, fill=BG)
    for i, y in enumerate((26, 48)): d.rounded_rectangle((x0, cy + y * S, x1 - (40 * S if i == 1 else 0), cy + (y + 5) * S), radius=2 * S, fill=150)
    return finish(im, "clippings")
def dictionary():
    im, d, cx, cy, r = base("DICTIONARY", "字典", "查词")
    f = font("STSongMedium.ttf", 150); bb = d.textbbox((0, 0), "字", font=f)
    d.text((cx - (bb[0] + bb[2]) / 2, cy - (bb[1] + bb[3]) / 2), "字", font=f, fill=BG)
    return finish(im, "dictionary")
def koreader():
    """圆里放 KOReader 的正式 logo（官方仓库 resources/koreader.png，同目录 koreader-logo-official.png）。
    墨水屏是灰度的：logo 的青绿色画成近黑，白色部分保持白。"""
    import os
    im, d, cx, cy, r = base("KOREADER", "KOReader", "阅读器")
    logo = Image.open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "koreader-logo-official.png")).convert("RGBA")
    logo = logo.crop(logo.getbbox())                       # 去掉四周的透明边
    h = 150 * S; w = round(logo.size[0] * h / logo.size[1]); logo = logo.resize((w, h), Image.LANCZOS)
    rr, gg, bb, aa = logo.split()
    grey = rr.point(lambda v: BG + (FG - BG) * v // 255)   # 红色通道：青绿 ≈ 0 → 近黑，白 = 255 → 白
    im.paste(grey, (cx - w // 2, cy - h // 2), aa)
    return finish(im, "koreader")
ims = [clippings(), dictionary(), koreader()]
if len(sys.argv) > 3:
    b = Image.open(sys.argv[3]).convert("L").resize((330, 504), Image.LANCZOS); b.save("%s/1q84-butterfly.jpg" % OUT, "JPEG", quality=90, optimize=False, progressive=False); ims.insert(0, b)
sheet = Image.new("L", (len(ims) * 350 + 20, 544), 255)
for i, im in enumerate(ims): sheet.paste(im, (20 + i * 350, 20))
sheet.convert("RGB").save("%s/preview.jpg" % OUT, quality=88)
print("好了：", [("%dx%d" % im.size) for im in ims])
