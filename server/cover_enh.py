#!/usr/bin/env python3
"""封面在 Kindle 黑白小图上的增强（步骤 613/614）。只用标准库 + NAS 自带的 ImageMagick（NAS 上没有 PIL / numpy）。
用法（测试）：cover_enh.py 源封面.jpg 输出.jpg 书名 作者 [a|b]
  a = 只增强：按"底色上的字是深还是浅"提亮或压暗底色，底色很彩而字深时改取最亮通道，拉开明暗，锐化
  b = a + 整张封面按比例缩小放在上面（不裁、不盖住图案），下面白底写书名和作者
做法：先让 ImageMagick 出一张 165×252 的小样（原始 RGB / 灰度字节），用纯 Python 看它的底色亮度、彩度、深浅像素的比例，
定下参数，再让 ImageMagick 按参数出正式的图。"""
import os, subprocess, sys
TW, TH, SW, SH = 330, 504, 165, 252
FONT_DIR = os.path.expanduser("~/nas-admin/state/kindle/fonts")
BOLD, KAI = FONT_DIR + "/NotoSansSC-Bold.otf", FONT_DIR + "/LXGWWenKai-Regular.ttf"

def im(args, **kw): return subprocess.run(["convert"] + args, capture_output=True, timeout=90, **kw)

def hist_mode(vals, bins=24):
    h = [0] * bins
    for v in vals: h[min(bins - 1, v * bins // 256)] += 1
    k = max(range(bins), key=lambda i: h[i]); return (k + 0.5) / bins

def analyse_rgb(raw):
    n = len(raw) // 3; lum = [0] * n; sat = [0] * n
    for i in range(n):
        r, g, b = raw[3 * i], raw[3 * i + 1], raw[3 * i + 2]
        lum[i] = (299 * r + 587 * g + 114 * b) // 1000; sat[i] = max(r, g, b) - min(r, g, b)
    bg = hist_mode(lum)
    near = [i for i in range(n) if abs(lum[i] / 255.0 - bg) < 0.06]
    s = sum(sat[i] for i in near) / 255.0 / max(1, len(near))
    top = lum[: SW * int(SH * 0.62)]
    darker = sum(1 for v in top if v / 255.0 < bg - 0.22) / len(top); lighter = sum(1 for v in top if v / 255.0 > bg + 0.22) / len(top)
    return bg, s, darker, lighter

def gray_ops(use_max):
    """把彩色图变成灰度的 ImageMagick 参数。use_max：四分之三取"三个通道里最亮的"，四分之一取亮度。"""
    if not use_max: return ["-colorspace", "Gray"]
    return ["(", "+clone", "-separate", "-evaluate-sequence", "Max", ")", "(", "-clone", "0", "-colorspace", "Gray", ")", "-delete", "0",
            "-compose", "blend", "-define", "compose:args=25", "-composite", "-compose", "Over", "+define", "compose:args", "-colorspace", "Gray"]   # 用完把合成方式改回默认，不然后面加边、扩画布都会按 25% 混合，整张图被冲白

def params(src):
    r = im([src + "[0]", "-resize", "%dx%d!" % (SW, SH), "-depth", "8", "rgb:-"])
    if r.returncode != 0 or len(r.stdout) != SW * SH * 3: raise RuntimeError("小样没出来")
    bg, sat, darker, lighter = analyse_rgb(r.stdout)
    # 底色很彩：字深的，或者底色又深又浓的（深红、深蓝上印黑字，按亮度转会黑成一片）→ 取最亮通道把底色抬起来
    use_max = (sat > 0.30 and darker >= lighter * 0.6 and bg < 0.6) or (sat > 0.45 and bg < 0.42)
    r = im([src + "[0]"] + gray_ops(use_max) + ["-contrast-stretch", "1%x1%", "-resize", "%dx%d!" % (SW, SH), "-depth", "8", "gray:-"])
    if r.returncode != 0 or len(r.stdout) != SW * SH: raise RuntimeError("灰度小样没出来")
    g = r.stdout; bg2 = hist_mode(g)
    top = g[: SW * int(SH * 0.62)]
    darker = sum(1 for v in top if v / 255.0 < bg2 - 0.22) / len(top); lighter = sum(1 for v in top if v / 255.0 > bg2 + 0.22) / len(top)
    gamma = None
    if 0.14 <= bg2 <= 0.78:            # 0.14 以下是真正的黑底（多半配白字），不动
        import math
        # 只有明显是"浅字为主"的封面（浅色像素是深色的 5 倍以上）才把底色压暗；其余一律提亮——书名多半是黑字，提亮了才看得清，
        # 代价是封面上的小号白字会淡掉（步骤 615：《万水千山走遍》《雨季不再来》原来被压暗，黑书名看不清）
        target = 0.26 if (lighter > darker * 5 and bg2 < 0.55) else 0.80
        gamma = min(2.2, max(0.30, math.log(target) / math.log(max(bg2, 1e-3))))
    return use_max, gamma

def tone_ops(use_max, gamma):
    ops = gray_ops(use_max) + ["-contrast-stretch", "1%x1%"]
    if gamma: ops += ["-evaluate", "Pow", "%.3f" % gamma]
    return ops + ["-function", "Polynomial", "1.10,-0.05", "-unsharp", "0x1.2+1.2+0.008"]

def text_w(font, size, s):
    """估算一行字的宽度（像素）。NAS 上的 ImageMagick 禁用了 label:（量不了字宽），所以按字估：汉字、全角标点算一个字号宽，
    英文字母数字算 0.58 个，空格 0.3 个。黑体下这个估算偏宽一点点，够用来决定字号和换行。"""
    w = 0.0
    for ch in s:
        o = ord(ch)
        w += 1.0 if o >= 0x2E80 else (0.3 if ch == " " else 0.58)
    return int(w * size + 0.5)

def wrap(font, size, s, maxw):
    lines, cur = [], ""
    for ch in s:
        if ch == " " and not cur: continue
        if cur and text_w(font, size, cur + ch) > maxw: lines.append(cur); cur = ch
        else: cur += ch
    if cur: lines.append(cur)
    return lines

def make(src, dst, title, author, style="b"):
    use_max, gamma = params(src); tone = tone_ops(use_max, gamma)
    if style == "a":
        r0 = subprocess.run(["identify", "-format", "%w %h", src + "[0]"], capture_output=True, text=True, timeout=30).stdout.split()
        near = len(r0) >= 2 and abs((int(r0[0]) / int(r0[1])) / (TW / TH) - 1) <= 0.12
        fit = ["-resize", "%dx%d!" % (TW, TH)] if near else ["-resize", "%dx%d^" % (TW, TH), "-gravity", "center", "-extent", "%dx%d" % (TW, TH)]
        r = im([src + "[0]"] + tone + fit + ["-quality", "88", "-interlace", "JPEG", dst])
        if r.returncode != 0: raise RuntimeError(r.stderr.decode("utf-8", "replace")[:200])
        return
    # 书名条的排法要躲开 Kindle 主页盖在封面上的东西（步骤 614 真机上看到的）：主页会在封面左下角盖一个 ✓ 圆标、右下角盖一个 ⋮，
    # 各占最下面约 62 像素高、左右各约 62 像素宽（按 330×504 的缩略图算）。所以：书名放在条的上半截（整行宽度都能用），
    # 作者放在最下面正中（两个标记之间）；书名一行放不下时排两行，第二行只用中间那一段，作者就不写了。
    bh = 112; ah = TH - bh; side = 62
    size, lines = 40, [title]
    while size >= 30 and text_w(BOLD, size, title) > TW - 16: size -= 2
    if text_w(BOLD, size, title) > TW - 16:                                 # 一行放不下：分两行
        size = 30
        while size >= 20:
            best = None
            for k in range(1, len(title)):
                a, b = title[:k].strip(), title[k:].strip()
                if not a or not b: continue
                wa, wb = text_w(BOLD, size, a), text_w(BOLD, size, b)
                if wa > TW - 16 or wb > TW - 2 * side: continue
                score = abs(wa - wb) - (60 if title[k - 1] == " " or title[k] == " " else 0)   # 两行尽量一样长；原来有空格的地方优先断
                if best is None or score < best[0]: best = (score, [a, b])
            if best: lines = best[1]; break
            size -= 2
        else:
            lines = [title[: max(1, (TW - 16) // 20)]]; size = 20
    lh = int(size * 1.16)
    ty = ah + (8 if len(lines) == 1 else 4) + (40 - size) // 2 * (1 if len(lines) == 1 else 0)
    args = [src + "[0]"] + tone + ["-resize", "%dx%d" % (TW, ah), "-bordercolor", "gray35", "-shave", "1x1", "-border", "1x1",
            "-background", "white", "-gravity", "North", "-extent", "%dx%d" % (TW, TH), "-fill", "black", "-font", BOLD, "-pointsize", str(size)]
    for i, l in enumerate(lines): args += ["-annotate", "+0+%d" % (ty + i * lh - int(size * 0.18)), l]
    if author and len(lines) == 1:
        au = author
        while len(au) > 2 and text_w(KAI, 19, au) > TW - 2 * side - 8: au = au[:-2] + "…"
        args += ["-fill", "gray27", "-font", KAI, "-pointsize", "19", "-annotate", "+0+%d" % (TH - 40), au]
    r = im(args + ["-colorspace", "Gray", "-quality", "88", "-interlace", "JPEG", dst])
    if r.returncode != 0: raise RuntimeError(r.stderr.decode("utf-8", "replace")[:200])

if __name__ == "__main__":
    make(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5] if len(sys.argv) > 5 else "b")
