#!/usr/bin/env python3
"""看 Kindle 屏幕的波形表里到底是什么（步骤 637）。

波形 = 一张查找表：第几帧 × 像素原来的灰度 × 要变成的灰度 → 这一帧给这个像素加什么电压
（0 不加；1 负压，往黑推；2 正压，往白推）。一次刷新就是把这样的几十帧依次打出去。
表按"模式"分（这台 Voyage：0 INIT、1 DU、2 GC16、3 GL16、4 REAGL、5 REAGLD、6 A2、7 DU4/GL4），
每个模式再按温度分段。

输入是 Kindle 上 /proc/eink/waveform/data 的内容（内核里已经展开好的格式，不是压缩的 .wbf）：
  0x00  48 字节文件头（和 .wbf 的头相同：批次、版本、模式数 − 1 在 0x25、温度段数 − 1 在 0x26……）
  0x30  温度分界，每个 1 字节（段数 + 1 个）
  之后  一块缓冲区（起点 = 48 + 温度段数 + 1），里面的地址都相对它的起点、都是 8 字节小端：
        · 开头是每个模式一个地址 → 指向"每个温度段一个地址"的表 → 指向一段数据：
          8 字节帧数，后面每帧 1024 字节 = 32×32 个格子，格子下标 = 目标灰度 × 32 + 原来的灰度
        · 32 级里实际只用 16 级（偶数下标）：0 = 黑，30 = 白
这个结构是对着真文件一步步验证出来的（帧数能整除、净驱动量矩阵反对称、DU 只有"目标是黑 / 白"的格子有内容）。
取文件：注意 /proc 里这个文件有 6.7 MB，照常 cat 即可（tools/kindle-wf-dump.sh）。

用法：
  kindle_waveform.py info 文件                 文件头、温度分段、每个模式每个温度段的帧数、哪些模式的表完全相同
  kindle_waveform.py show 文件 模式 温度段       打印几个典型变化的电压序列（. 不加  - 往黑  + 往白）
  kindle_waveform.py plot 文件 输出.png 字体.ttf  画一张说明图（要 Pillow）
"""
import struct
import sys

NAMES = {0: "INIT", 1: "DU", 2: "GC16", 3: "GL16", 4: "REAGL", 5: "REAGLD", 6: "A2", 7: "DU4/GL4"}
K, G, W = 0, 16, 30                    # 黑、中灰、白 在 32 级里的下标


class Waveform:
    def __init__(self, raw: bytes):
        self.raw = raw
        h = raw[:48]
        self.wbf_size = struct.unpack_from("<I", h, 4)[0]
        self.serial = struct.unpack_from("<I", h, 8)[0]
        self.fpl_platform = h[13]
        self.fpl_lot = struct.unpack_from("<H", h, 14)[0]
        self.mode_version, self.wf_version, self.wf_subversion = h[16], h[17], h[18]
        self.frame_rate = h[23]                                   # 0x85 → 85 帧 / 秒
        self.modes, self.temps = h[37] + 1, h[38] + 1
        self.temp_bounds = list(raw[48 : 48 + self.temps + 1])
        self.base = 48 + self.temps + 1
        self.mode_off = [self._q(8 * m) for m in range(self.modes)]

    def _q(self, off):
        return struct.unpack_from("<Q", self.raw, self.base + off)[0]

    def block(self, mode, temp):
        """(帧数, 数据)：数据[帧 * 1024 + 目标 * 32 + 原来]"""
        o = self._q(self.mode_off[mode] + 8 * temp)
        n = self._q(o)
        if not 0 < n < 4096:
            raise ValueError(f"模式 {mode} 温度段 {temp} 的帧数 {n} 不像话")
        s = self.base + o + 8
        return n, self.raw[s : s + n * 1024]

    def seq(self, mode, temp, src, dst):
        n, b = self.block(mode, temp)
        return [b[f * 1024 + dst * 32 + src] & 3 for f in range(n)]

    def hz(self):
        return int(f"{self.frame_rate:x}")                         # 文件里 0x85 就是十进制的 85


def fmt(seq):
    return "".join(".-+?"[v] for v in seq)


def cmd_info(w):
    print(f"面板平台 {w.fpl_platform:#x}，批次 {w.fpl_lot:#06x}，序号 {w.serial:#x}；波形版本 {w.wf_version:#x}.{w.wf_subversion:#x}，"
          f"模式版本 {w.mode_version:#x}，{w.hz()} 帧 / 秒；原 .wbf 长 {w.wbf_size} 字节，手上这份 {len(w.raw)} 字节")
    print(f"{w.modes} 个模式；{w.temps} 个温度段，分界（℃）：{w.temp_bounds}")
    print("每个模式在每个温度段的帧数：")
    for m in range(w.modes):
        print(f"  {m} {NAMES.get(m, '?'):8s}", " ".join(f"{w.block(m, t)[0]:3d}" for t in range(w.temps)))
    print("哪些模式的表有差别（所有温度段一起比；不同的格子 = 目标灰度, 原来灰度）：")
    for a in range(w.modes):
        for b in range(a + 1, w.modes):
            if [w.block(a, t)[0] for t in range(w.temps)] != [w.block(b, t)[0] for t in range(w.temps)]:
                continue
            cells = set()
            for t in range(w.temps):
                x, y = w.block(a, t)[1], w.block(b, t)[1]
                cells |= {((k % 1024) // 32, k % 32) for k in range(len(x)) if x[k] != y[k]}
            what = "完全相同" if not cells else f"{len(cells)} 个格子不同：{sorted(cells)[:9]}"
            print(f"  {NAMES.get(a)} 和 {NAMES.get(b)}：{what}")


def cmd_show(w, mode, temp):
    n = w.block(mode, temp)[0]
    print(f"{NAMES.get(mode, mode)}，{w.temp_bounds[temp]}–{w.temp_bounds[temp + 1]}℃，{n} 帧（{n / w.hz():.2f} 秒）。. 不加  - 往黑  + 往白")
    for name, s, d in (("白→白", W, W), ("黑→黑", K, K), ("白→黑", W, K), ("黑→白", K, W), ("灰→灰", G, G), ("白→灰", W, G), ("黑→灰", K, G)):
        print(f"  {name}  {fmt(w.seq(mode, temp, s, d))}")


def cmd_plot(w, out, font_path):
    from PIL import Image, ImageDraw, ImageFont
    SURF, INK, INK2, GRID = "#fcfcfb", "#0b0b0b", "#52514e", "#e4e3df"
    UP, DOWN = "#2a78d6", "#e34948"                                # 往白推 / 往黑推（位置也分上下，不只靠颜色）
    temp = next(t for t in range(w.temps) if w.temp_bounds[t] <= 25 < w.temp_bounds[t + 1])
    F = lambda px: ImageFont.truetype(font_path, px)
    f_title, f_h, f_txt, f_small = F(40), F(32), F(27), F(23)
    rows = (("白 → 白", W, W), ("黑 → 黑", K, K), ("白 → 黑", W, K), ("黑 → 白", K, W), ("灰 → 灰", G, G))
    sections = (
        (2, "GC16：整屏闪刷用", "每个像素都被完整驱动一遍，连不变的白、不变的黑也要闪一下。"),
        (3, "GL16（REAGL 的表和它完全相同）：翻页用", "和 GC16 只差一处：白→白 不驱动。黑→黑 照样完整驱动——反色后的整片黑底就是它。"),
        (1, "DU：快速黑白", "只管变黑 / 变白，不变的不动，所以快，但没有灰度。"),
    )
    Wd, M, LAB = 1240, 44, 150
    n_max = max(w.block(m, temp)[0] for m, _, _ in sections)
    cw = (Wd - 2 * M - LAB) / n_max                                # 每帧的宽度
    RH, BAR = 78, 26                                              # 每行高度、柱子高度
    H = 250 + sum(120 + RH * (len(rows) if m != 1 else 2) + 40 for m, _, _ in sections) + 330
    im = Image.new("RGB", (Wd, H), SURF); d = ImageDraw.Draw(im)
    y = M
    d.text((M, y), "Voyage 屏幕的波形表里是什么", font=f_title, fill=INK); y += 62
    n25 = w.block(2, temp)[0]
    d.text((M, y), f"每一格 = 1 帧（1/{w.hz()} 秒）里给这个像素加的电压。{w.temp_bounds[temp]}–{w.temp_bounds[temp + 1]}℃ 这一档，一次刷新 {n25} 帧 ≈ {n25 / w.hz():.2f} 秒。",
           font=f_small, fill=INK2); y += 44
    # 图例
    d.rounded_rectangle((M, y + 2, M + 22, y + 2 + BAR), 4, fill=UP); d.text((M + 32, y), "往白推（正压）：画在线上方", font=f_small, fill=INK)
    d.rounded_rectangle((M + 470, y + 2, M + 492, y + 2 + BAR), 4, fill=DOWN); d.text((M + 502, y), "往黑推（负压）：画在线下方", font=f_small, fill=INK)
    d.text((M + 940, y), "空着 = 不加电压", font=f_small, fill=INK2); y += 70
    for mode, title, note in sections:
        n = w.block(mode, temp)[0]
        d.text((M, y), title, font=f_h, fill=INK); y += 46
        d.text((M, y), note, font=f_small, fill=INK2); y += 50
        for name, s, t in (rows if mode != 1 else rows[2:4]):
            seq = w.seq(mode, temp, s, t); mid = y + RH // 2
            d.text((M, mid - 18), name, font=f_txt, fill=INK)
            x0 = M + LAB
            d.line((x0, mid, x0 + cw * n, mid), fill=GRID, width=2)
            for f, v in enumerate(seq):
                xa, xb = x0 + f * cw + 1, x0 + (f + 1) * cw - 1
                if v == 2: d.rectangle((xa, mid - BAR, xb, mid - 2), fill=UP)
                elif v == 1: d.rectangle((xa, mid + 2, xb, mid + BAR), fill=DOWN)
            driven = sum(1 for v in seq if v in (1, 2))
            if driven == 0:
                d.text((x0 + 12, mid - 40), "全程不驱动", font=f_small, fill=INK2)
            y += RH
        y += 40
    # 温度
    d.text((M, y), "同一张 GC16 表，不同温度要打多少帧", font=f_h, fill=INK); y += 52
    fr = [w.block(2, t)[0] for t in range(w.temps)]
    bw = (Wd - 2 * M) / w.temps; top = y; base = y + 170
    for t, n in enumerate(fr):
        xa = M + t * bw + 4; xb = M + (t + 1) * bw - 4; hgt = 150 * n / max(fr)
        d.rounded_rectangle((xa, base - hgt, xb, base), 4, fill="#2a78d6")
        tw = d.textlength(str(n), font=f_small); d.text(((xa + xb - tw) / 2, base - hgt - 28), str(n), font=f_small, fill=INK)
        lab = f"{w.temp_bounds[t]}–{w.temp_bounds[t + 1]}"; tw = d.textlength(lab, font=f_small)
        d.text(((xa + xb - tw) / 2, base + 8), lab, font=f_small, fill=INK2)
    d.line((M, base, Wd - M, base), fill=GRID, width=2)
    d.text((M, base + 44), "横轴：温度段（℃）。越冷墨水越粘，同一个变化要推得越久——这张表是按面板和温度标定出来的。", font=f_small, fill=INK2)
    im = im.crop((0, 0, Wd, base + 44 + 60)); im.save(out); print(out, im.size)


def main(argv):
    if len(argv) < 3:
        print(__doc__); return 2
    w = Waveform(open(argv[2], "rb").read())
    if argv[1] == "info": cmd_info(w)
    elif argv[1] == "show" and len(argv) >= 5: cmd_show(w, int(argv[3]), int(argv[4]))
    elif argv[1] == "plot" and len(argv) >= 5: cmd_plot(w, argv[3], argv[4])
    else:
        print(__doc__); return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
