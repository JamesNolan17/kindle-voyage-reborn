#!/usr/bin/env python3
"""给 Kindle 锁屏生成几张极简的灰度背景（1072x1448）：淡淡的天、月亮或太阳、层层远山、一点雾和颗粒（步骤 530）。
上面三分之二留得很亮，给文字用；山在下面。用法：make_backgrounds.py 输出目录 [张数]"""
import math, os, random, sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter

W, H = 1072, 1448
INFO = {}            # 步骤 592：make() 顺手记下这张图最前面那层山的基准高度，用来算底部小字放在哪
STAT_H = 27          # 锁屏最下面那行小字（7 号字）实际占 27 行像素；fbink 的 top=N 时字从第 N+1 行开始（真机截图量的）


def stat_top(front_base):
    """底部小字的 top 值：让它在"最前面那层山的基准线到屏幕底边"这条带子里上下居中。"""
    return int(round((front_base + H) / 2 - STAT_H / 2 - 1))


def ridge(rng, base, amp, rough):
    """一条山脊线：几层不同频率的正弦叠加，每张图的相位随机。"""
    ph = [(rng.uniform(0, 6.28), rng.uniform(0.6, 1.4)) for _ in range(6)]
    ys = []
    for x in range(W):
        y = 0
        for i, (p, k) in enumerate(ph):
            f = (i + 1) * rough * k
            y += math.sin(x / W * 6.28 * f + p) / (i + 1) ** 1.25
        ys.append(base - amp * (0.5 + 0.5 * y / 1.9))
    return ys


def make(seed):
    rng = random.Random(seed)
    im = Image.new("L", (W, H), 255)
    px = im.load()
    top, bot = rng.randint(240, 250), rng.randint(214, 228)
    for y in range(H):                                    # 天：自上而下略微变深
        v = int(top + (bot - top) * (y / H) ** 1.6)
        for x in range(W): px[x, y] = v
    d = ImageDraw.Draw(im)
    # 月亮 / 太阳：一圈柔光 + 一个亮圆，位置每张不同
    cx, cy, r = rng.randint(650, 900), rng.randint(150, 300), rng.randint(58, 92)
    halo = Image.new("L", (W, H), 0); hd = ImageDraw.Draw(halo)
    hd.ellipse((cx - r * 2.6, cy - r * 2.6, cx + r * 2.6, cy + r * 2.6), fill=70)
    halo = halo.filter(ImageFilter.GaussianBlur(r * 0.9))
    im = Image.composite(Image.new("L", (W, H), 255), im, halo)
    # 步骤 565：以前月亮是白底上的白圆加一圈很淡的细线（灰度 205、2 像素），墨水屏上几乎看不见。
    # 现在先算出月亮的形状（圆月，或者挖掉一块的弯月），里面涂白，外面描一圈 6 像素的深灰边。
    moon = Image.new("L", (W, H), 0); md = ImageDraw.Draw(moon)
    md.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    if rng.random() < 0.5:                                # 一半的图是弯月
        o = rng.choice((-1, 1)) * r * rng.uniform(0.45, 0.7)
        md.ellipse((cx - r * 1.03 + o, cy - r * 1.03, cx + r * 1.03 + o, cy + r * 1.03), fill=0)      # 挖掉的圆略大一点、上下对齐：两个尖是尖的
    edge = ImageChops.subtract(moon.filter(ImageFilter.MaxFilter(13)), moon)
    im.paste(255, (0, 0), moon); im.paste(96, (0, 0), edge)
    # 远山：从远到近 6 层，越近越深、起伏越大；每层之间压一层薄雾
    n = 6
    for i in range(n):
        base = 940 + i * 82 + rng.randint(-14, 14)
        if i == n - 1: INFO["front_base"] = base
        ys = ridge(rng, base, 120 + i * 26, 0.8 + i * 0.35)
        shade = int(200 - i * 31 - rng.randint(0, 6))
        layer = Image.new("L", (W, H), 0); ld = ImageDraw.Draw(layer)
        ld.polygon([(0, H)] + [(x, ys[x]) for x in range(W)] + [(W, H)], fill=255)
        im = Image.composite(Image.new("L", (W, H), shade), im, layer)
        mist = Image.new("L", (W, H), 0); md = ImageDraw.Draw(mist)
        my = base + 40
        md.rectangle((0, my, W, my + 70), fill=rng.randint(26, 46))
        mist = mist.filter(ImageFilter.GaussianBlur(34))
        im = Image.composite(Image.new("L", (W, H), 255), im, mist)
    # 几只鸟（有的图有）
    d = ImageDraw.Draw(im)
    if rng.random() < 0.6:
        bx, by = rng.randint(180, 520), rng.randint(520, 760)
        for _ in range(rng.randint(2, 5)):
            x, y, s = bx + rng.randint(-90, 90), by + rng.randint(-50, 50), rng.randint(7, 12)
            d.arc((x - s, y - s // 2, x, y + s // 2), 200, 340, fill=120, width=2)
            d.arc((x, y - s // 2, x + s, y + s // 2), 200, 340, fill=120, width=2)
    # 一点纸的颗粒感
    grain = Image.effect_noise((W, H), 9).point(lambda v: v)
    im = Image.blend(im, grain, 0.035)
    return im


if __name__ == "__main__":
    out = sys.argv[1]; n = int(sys.argv[2]) if len(sys.argv) > 2 else 8
    os.makedirs(out, exist_ok=True)
    for i in range(n):
        make(20261126 + i * 7919).save(os.path.join(out, "bg%02d.png" % i), optimize=True)
        # 步骤 592：每张图配一个 .pos 文件，里面是底部小字的 top 值（draw.sh 读它；没有就用默认值）
        with open(os.path.join(out, "bg%02d.pos" % i), "w") as fh: fh.write("%d\n" % stat_top(INFO["front_base"]))
        print("bg%02d：最前面那层山的基准线 %d → 小字 top=%d" % (i, INFO["front_base"], stat_top(INFO["front_base"])))
    print("生成了", n, "张")
