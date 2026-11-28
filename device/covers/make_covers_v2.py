#!/usr/bin/env python3
"""步骤 563（第二版）：照用户选的《1Q84》蝴蝶封面的版式来画——顶上一行细长大字、偏右的大月亮、一个从左边"咬"进月亮的黑色剪影、
一个小灰点（原封面的红点）、底部标题 + 两行小字 + 页脚。
用法：make_covers_v2.py 字体目录 输出目录      输出 330×504 灰度 JPEG：clippings-a/b/c.jpg、dictionary-a/b.jpg 和 preview-v2.jpg"""
import sys
from PIL import Image, ImageDraw, ImageFont, ImageChops
FD, OUT = sys.argv[1], sys.argv[2]
S = 4; W, H = 330 * S, 504 * S
BG, FG, ACC = 12, 242, 120
CX, CY, R = 182 * S, 223 * S, 118 * S                     # 月亮的位置和大小，量自蝴蝶封面
def font(name, size): return ImageFont.truetype("%s/%s" % (FD, name), int(size * S))
def is_cjk(t): return any(ord(c) > 0x2e80 for c in t)
def spaced(d, cx, y, text, f, fill, track=0.0):
    ws = [d.textlength(ch, font=f) for ch in text]; total = sum(ws) + track * S * (len(text) - 1); x = cx - total / 2
    for ch, w in zip(text, ws): d.text((x, y * S), ch, font=f, fill=fill); x += w + track * S
def fit_top(d, text, width=262):                           # 顶上那行：Futura，拉到差不多满宽（像 MURAKAMI）
    size = 60
    while size > 20:
        f = font("Futura-Medium.ttf", size); total = sum(d.textlength(ch, font=f) for ch in text) + 1.5 * S * (len(text) - 1)
        if total <= width * S: break
        size -= 1
    bb = d.textbbox((0, 0), text, font=f); spaced(d, W / 2, 58 - (bb[1] + bb[3]) / 2 / S, text, f, FG, track=1.5)
def canvas(top):
    im = Image.new("L", (W, H), BG); d = ImageDraw.Draw(im); fit_top(d, top)
    d.ellipse((CX - R, CY - R, CX + R, CY + R), fill=FG); return im, d
def bottom(d, title, accent_idx, sub1, sub2, foot):
    f = font("FZVariable-YouSongJ.TTF", 31) if is_cjk(title) else font("Futura-Medium.ttf", 31)
    ws = [d.textlength(ch, font=f) for ch in title]; track = 6 * S if is_cjk(title) else 1 * S; x = W / 2 - (sum(ws) + track * (len(title) - 1)) / 2
    for i, (ch, w) in enumerate(zip(title, ws)): d.text((x, 372 * S), ch, font=f, fill=ACC + 40 if i == accent_idx else FG); x += w + track
    for y, t in ((417, sub1), (433, sub2)):
        if t: spaced(d, W / 2, y, t, font("FZVariable-YouSongJ.TTF", 11.5) if is_cjk(t) else font("Futura-Medium.ttf", 11.5), 225, track=1.2 if is_cjk(t) else 0.4)
    spaced(d, W / 2, 468, foot, font("Futura-Bold.ttf", 9.5), FG, track=0.3)
def glyph_mask(text, fname, size, center):                 # 一个字形的蒙版，中心放在 center
    m = Image.new("L", (W, H), 0); d = ImageDraw.Draw(m); f = font(fname, size); bb = d.textbbox((0, 0), text, font=f)
    d.text((center[0] - (bb[0] + bb[2]) / 2, center[1] - (bb[1] + bb[3]) / 2), text, font=f, fill=255); return m
def dot(d, x, y, r, fill): d.ellipse((x - r * S, y - r * S, x + r * S, y + r * S), fill=fill)
def finish(im, name):
    im = im.resize((330, 504), Image.LANCZOS); im.save("%s/%s.jpg" % (OUT, name), "JPEG", quality=92, optimize=False, progressive=False); return im

def clippings_a():      # 一个巨大的前引号从左上咬进月亮
    im, d = canvas("CLIPPINGS")
    m = glyph_mask("“", "Baskerville-Bold.ttf", 330, (CX - 40 * S, CY - 26 * S))
    moon = Image.new("L", (W, H), 0); ImageDraw.Draw(moon).ellipse((CX - R, CY - R, CX + R, CY + R), fill=255)
    m = ImageChops.multiply(m, moon)                      # 只在月亮里面留黑，别盖到顶上的字
    im.paste(BG, (0, 0), m); d = ImageDraw.Draw(im)
    dot(d, CX + 60 * S, CY + 60 * S, 7, ACC)
    bottom(d, "剪贴", -1, "划线与笔记", "Highlights & Notes", "Kindle Voyage"); return finish(im, "clippings-a")
def clippings_b():      # 一道荧光笔：从封面左边缘划进月亮的粗黑条，上下各有细细的"字行"
    im, d = canvas("CLIPPINGS")
    for y, x1 in ((-58, 70), (-36, 86), (36, 80), (58, 52)):
        d.rounded_rectangle((CX - 78 * S, CY + y * S - 2 * S, CX + x1 * S, CY + y * S + 2 * S), radius=2 * S, fill=170)
    d.rounded_rectangle((-40 * S, CY - 17 * S, CX + 62 * S, CY + 17 * S), radius=17 * S, fill=BG)
    dot(d, CX + 84 * S, CY, 7, ACC)
    bottom(d, "剪贴", -1, "划线与笔记", "Highlights & Notes", "Kindle Voyage"); return finish(im, "clippings-b")
def clippings_c():      # 一条书签丝带从上方垂进月亮
    im, d = canvas("CLIPPINGS")
    x0, x1, yb = CX - 62 * S, CX - 14 * S, CY + 46 * S
    d.polygon([(x0, CY - R - 8 * S), (x1, CY - R - 8 * S), (x1, yb), ((x0 + x1) / 2, yb - 26 * S), (x0, yb)], fill=BG)
    dot(d, CX + 40 * S, CY + 34 * S, 7, ACC)
    bottom(d, "剪贴", -1, "划线与笔记", "Highlights & Notes", "Kindle Voyage"); return finish(im, "clippings-c")
def dictionary_a():     # 一个巨大的宋体"字"，被月亮的边裁掉一部分
    im, d = canvas("DICTIONARY")
    m = glyph_mask("字", "STSongBold.ttf", 250, (CX - 22 * S, CY + 18 * S))
    moon = Image.new("L", (W, H), 0); ImageDraw.Draw(moon).ellipse((CX - R, CY - R, CX + R, CY + R), fill=255)
    im.paste(BG, (0, 0), m); d = ImageDraw.Draw(im)
    dot(d, CX + 70 * S, CY + 62 * S, 7, ACC)
    bottom(d, "字典", -1, "查词", "Dictionaries", "Kindle Voyage"); return finish(im, "dictionary-a")
names = [clippings_a(), clippings_b(), clippings_c(), dictionary_a()]
ref = Image.open(OUT + "/1q84-butterfly.jpg")
sheet = Image.new("L", ((len(names) + 1) * 350 + 20, 544), 255)
for i, im in enumerate([ref] + names): sheet.paste(im, (20 + i * 350, 20))
sheet.convert("RGB").save(OUT + "/preview-v2.jpg", quality=90); print("好了")
