#!/usr/bin/env python3
"""步骤 563（第四版，用户："1 可以做的更好"）。剪贴封面做成一页竖栏信笺：
双线边框 + 细栏线，右起竖排用户自己划过的句子，被划的两列压一道荧光笔那样的灰色笔触（边缘略毛、略出头），
句子下面小字出处，左下角一枚"剪贴"印章和一行小字。只用黑、白和两档灰，墨水屏上都显得出来。
用法：make_covers_v4.py 字体目录 输出目录 [正文字体文件名]      输出 clippings-v4*.jpg 和 preview-v4.jpg"""
import random, sys
from PIL import Image, ImageChops, ImageDraw, ImageFont
FD, OUT = sys.argv[1], sys.argv[2]
BODY_FONT = sys.argv[3] if len(sys.argv) > 3 else "LXGWWenKai-Regular.ttf"
S = 4; W, H = 330 * S, 504 * S
INK, PAPER, RULE, MARK, SOFT = 18, 247, 168, 176, 110
def font(name, size): return ImageFont.truetype("%s/%s" % (FD, name), int(size * S))
def finish(im, name):
    im = im.resize((330, 504), Image.LANCZOS); im.save("%s/%s.jpg" % (OUT, name), "JPEG", quality=93, optimize=False, progressive=False); return im
PUNCT = "，。、；："

def column(d, x, y, text, f, size, pitch, fill):
    for ch in text:
        if ch in PUNCT:
            d.text((x + 0.12 * size * S, y - 0.60 * size * S), ch, font=f, fill=fill); y += 0.42 * pitch * S; continue
        bb = d.textbbox((0, 0), ch, font=f); d.text((x - (bb[0] + bb[2]) / 2, y), ch, font=f, fill=fill); y += pitch * S
    return y
def units(text): return sum(0.42 if ch in PUNCT else 1 for ch in text)

def marker(x, y0, y1, half, rng):
    """一道竖着的荧光笔笔触：两边略毛，上下两头斜着收，整体略微歪一点。"""
    pts_l, pts_r = [], []
    lean = rng.uniform(-1.6, 1.6) * S
    n = 26
    for i in range(n + 1):
        t = i / n; y = y0 + (y1 - y0) * t; dx = lean * (t - 0.5)
        pts_l.append((x - half + dx + rng.uniform(-0.9, 0.9) * S, y))
        pts_r.append((x + half + dx + rng.uniform(-0.9, 0.9) * S, y))
    top = [(pts_l[0][0] + 2 * S, y0 - 5 * S), (pts_r[0][0] - 1 * S, y0 - 3 * S)]
    bot = [(pts_r[-1][0] - 2 * S, y1 + 5 * S), (pts_l[-1][0] + 1 * S, y1 + 2.5 * S)]
    return pts_l[:1] + top + pts_r + bot + pts_l[::-1]

def clippings(name, cols, marked, src, ncols=6, size=32, pitch=39.5):
    rng = random.Random(564)
    im = Image.new("L", (W, H), PAPER); d = ImageDraw.Draw(im)
    o, i = 13 * S, 18.5 * S                                  # 双线边框：外粗内细
    d.rectangle((o, o, W - o, H - o), outline=INK, width=int(2.2 * S))
    d.rectangle((i, i, W - i, H - i), outline=INK, width=max(1, int(0.7 * S)))
    cw = (W - 2 * i) / ncols
    for k in range(1, ncols): d.line((i + cw * k, i, i + cw * k, H - i), fill=RULE, width=max(1, int(0.55 * S)))
    cx = lambda k: W - i - cw * (k + 0.5)                    # 第 k 列（从右数）的中线
    top = 80 * S                                             # 右上角 78×70 那一块会被 Kindle 的进度角标盖住，正文从它下面开始
    f = font(BODY_FONT, size)
    layer = Image.new("L", (W, H), 255); ld = ImageDraw.Draw(layer)
    for k in marked:
        ld.polygon(marker(cx(k), top - 2 * S, top + (units(cols[k]) * pitch - 4) * S, 18.5 * S, rng), fill=MARK)
    im = ImageChops.multiply(im, layer); d = ImageDraw.Draw(im)
    end = 0
    for k, col in enumerate(cols): end = max(end, column(d, cx(k), top, col, f, size, pitch, INK))
    fs = font("FZVariable-YouSongJ.TTF", 11.5)               # 出处：最后一列正文的左边那一列，靠下
    k_src = len(cols); y = H - (len(src) * 14.5 + 86) * S
    for ch in src:
        bb = d.textbbox((0, 0), ch, font=fs)
        if ch in "《》—":                                    # 竖排里书名号和破折号要转 90 度
            g = Image.new("L", (int(16 * S), int(16 * S)), 0); gd = ImageDraw.Draw(g); gd.text((8 * S - (bb[0] + bb[2]) / 2, 8 * S - (bb[1] + bb[3]) / 2), ch, font=fs, fill=255)
            g = g.rotate(-90); im.paste(SOFT, (int(cx(k_src) - 8 * S), int(y - 1.5 * S)), g)
        else: d.text((cx(k_src) - (bb[0] + bb[2]) / 2, y), ch, font=fs, fill=SOFT)
        y += 14.5 * S
    # 左上角：题签（线装书封面上贴书名的那张签条）+ 一行小字。左下、右下两个角会被 Kindle 的勾号和菜单点盖住，不放东西
    sx = cx(ncols - 1); sw, sh = 33 * S, 62 * S; sy = 80 * S
    d.rounded_rectangle((sx - sw / 2, sy, sx + sw / 2, sy + sh), radius=3.5 * S, fill=INK)
    fz = font("STSongBold.ttf", 21)
    for n, ch in enumerate("剪贴"):
        bb = d.textbbox((0, 0), ch, font=fz); d.text((sx - (bb[0] + bb[2]) / 2, sy + (5 + n * 27.5) * S), ch, font=fz, fill=PAPER)
    cap = "划线与笔记"; fc = font("FZVariable-YouSongJ.TTF", 10.5); y = sy + sh + 12 * S
    for ch in cap:
        bb = d.textbbox((0, 0), ch, font=fc); d.text((sx - (bb[0] + bb[2]) / 2, y), ch, font=fc, fill=SOFT); y += 13.5 * S
    return finish(im, name)

Q1 = ["一闭上眼，耳中就能", "听见心脏在狂跳。", "世界与自己之间的", "界线模糊不清。"]
Q2 = ["这个世界的体系", "在某个地方", "开始出现混乱。"]
a = clippings("clippings-v4a", Q1, {2, 3}, "——《1Q84》", size=31, pitch=38)
b = clippings("clippings-v4b", Q2, {2}, "——《1Q84》", ncols=5, size=36, pitch=44)
sheet = Image.new("L", (2 * 350 + 20, 544), 200)
for n, im in enumerate((a, b)): sheet.paste(im, (20 + n * 350, 20))
sheet.convert("RGB").save(OUT + "/preview-v4.jpg", quality=92); print("好了")
