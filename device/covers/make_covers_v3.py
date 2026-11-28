#!/usr/bin/env python3
"""步骤 563（第三版，用户："不可以看我喜欢蝴蝶就都模仿蝴蝶搞个圈圈，自己要创新"）。各做各的，不再套同一个版式：
  剪贴     一页竖排的字，其中一句被"划线"（黑底白字）——用的是用户自己划过的句子；左下一枚小印章
  KOReader 它的正式 logo 本身就是一本书的形状：放大到铺满整张封面（另一版：白底 + logo + 字标）
用法：make_covers_v3.py 字体目录 输出目录      输出 330×504 灰度 JPEG 和 preview-v3.jpg"""
import os, sys
from PIL import Image, ImageDraw, ImageFont
FD, OUT = sys.argv[1], sys.argv[2]
HERE = os.path.dirname(os.path.abspath(__file__))
S = 4; W, H = 330 * S, 504 * S
INK, PAPER = 16, 246
def font(name, size): return ImageFont.truetype("%s/%s" % (FD, name), int(size * S))
def finish(im, name):
    im = im.resize((330, 504), Image.LANCZOS); im.save("%s/%s.jpg" % (OUT, name), "JPEG", quality=92, optimize=False, progressive=False); return im

def vertical(d, x, y, text, f, size, pitch, fill):
    """从 (x, y) 往下竖着写一列字（x 是这一列的中线）。逗号句号挪到格子的右上角，像竖排书那样。返回这一列的底。"""
    for ch in text:
        bb = d.textbbox((0, 0), ch, font=f)
        if ch in "，。、；：":
            d.text((x + 0.10 * size * S, y - 0.62 * size * S), ch, font=f, fill=fill); y += 0.45 * pitch * S; continue
        d.text((x - (bb[0] + bb[2]) / 2, y), ch, font=f, fill=fill); y += pitch * S
    return y

def clippings(name, cols, marked, dark=False):
    """cols：从右到左的几列字；marked：哪几列是被划线的。dark=True 是黑底版。"""
    bg, fg = (INK, PAPER) if dark else (PAPER, INK)
    im = Image.new("L", (W, H), bg); d = ImageDraw.Draw(im)
    size, pitch, colgap = 31, 37, 56
    f = font("LXGWWenKai-Regular.ttf", size)
    x = W - 66 * S; top = 62 * S
    for i, col in enumerate(cols):
        n = sum(0.45 if ch in "，。、；：" else 1 for ch in col)
        if i in marked:                                   # 划线：整列压一条色块，字反白
            d.rounded_rectangle((x - 23 * S, top - 9 * S, x + 23 * S, top + (n * pitch + 3) * S), radius=5 * S, fill=fg)
            vertical(d, x, top, col, f, size, pitch, bg)
        else:
            vertical(d, x, top, col, f, size, pitch, fg if not dark else 200)
        x -= colgap * S
    # 左下：一枚小印章 + 一行小字
    sx, sy, sw = 34 * S, H - 96 * S, 40 * S
    d.rounded_rectangle((sx, sy, sx + sw, sy + sw * 1.72), radius=4 * S, fill=fg)
    fs = font("STSongBold.ttf", 21)
    for k, ch in enumerate("剪贴"):
        bb = d.textbbox((0, 0), ch, font=fs); d.text((sx + sw / 2 - (bb[0] + bb[2]) / 2, sy + (5 + k * 29) * S), ch, font=fs, fill=bg)
    fc = font("Futura-Medium.ttf", 9.5)
    d.text((sx + sw + 12 * S, sy + sw * 1.72 - 26 * S), "CLIPPINGS", font=fc, fill=fg if not dark else 200)
    d.text((sx + sw + 12 * S, sy + sw * 1.72 - 13 * S), "Highlights & Notes", font=fc, fill=130)
    return finish(im, name)

def logo_rgba():
    logo = Image.open(os.path.join(HERE, "koreader-logo-official.png")).convert("RGBA"); return logo.crop(logo.getbbox())

def koreader_full():
    """logo 放大到和封面一样高，左右各裁掉一点：整张封面就是那本"书"。青绿色画成黑，白色部分是白。"""
    logo = logo_rgba(); h = H; w = round(logo.size[0] * h / logo.size[1]); logo = logo.resize((w, h), Image.LANCZOS)
    r, g, b, a = logo.split()
    grey = r.point(lambda v: INK + (PAPER - INK) * v // 255)
    im = Image.new("L", (W, H), INK); im.paste(grey, ((W - w) // 2, 0), a)
    return finish(im, "koreader-full")

def koreader_light():
    """白底：logo 原样（黑白）放在中间偏上，下面是字标。"""
    im = Image.new("L", (W, H), PAPER); d = ImageDraw.Draw(im)
    logo = logo_rgba(); h = 250 * S; w = round(logo.size[0] * h / logo.size[1]); logo = logo.resize((w, h), Image.LANCZOS)
    r, g, b, a = logo.split(); grey = r.point(lambda v: INK + (PAPER - INK) * v // 255)
    im.paste(grey, ((W - w) // 2, 92 * S), a)
    f = font("Futura-Medium.ttf", 27); t = "KOReader"; tw = d.textlength(t, font=f); d.text(((W - tw) / 2, 380 * S), t, font=f, fill=INK)
    f2 = font("Futura-Medium.ttf", 10); t2 = "E-BOOK READER"; ws = [d.textlength(c, font=f2) for c in t2]; x = (W - sum(ws) - 3 * S * (len(t2) - 1)) / 2
    for c, cw in zip(t2, ws): d.text((x, 420 * S), c, font=f2, fill=120); x += cw + 3 * S
    return finish(im, "koreader-light")

Q1 = ["一闭上眼，耳中就能", "听见心脏在狂跳。", "世界与自己之间的", "界线模糊不清。"]
Q2 = ["这个世界的体系", "在某个地方", "开始出现混乱。"]
ims = [clippings("clippings-v3a", Q1, {2, 3}), clippings("clippings-v3b", Q2, {2}), clippings("clippings-v3c", Q1, {2, 3}, dark=True), koreader_full(), koreader_light()]
sheet = Image.new("L", (len(ims) * 350 + 20, 544), 200)
for i, im in enumerate(ims): sheet.paste(im, (20 + i * 350, 20))
sheet.convert("RGB").save(OUT + "/preview-v3.jpg", quality=90); print("好了")
