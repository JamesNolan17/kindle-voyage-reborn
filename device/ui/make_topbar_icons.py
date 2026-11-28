#!/usr/bin/env python3
"""生成顶栏小图标（步骤 624 / 631；步骤 632 把三处零散的生成代码并成这一个）。在装了 Pillow 的机器上运行：
    python3 make_topbar_icons.py
产出（都在本目录）：
  topbar-icons.lua   三张 50×50 的 8 位灰度图（十六进制字符串），给 topbar.lua 用：K 徽标、月亮（开 / 关）
  k-badge.png  night-on.png  night-off.png   同样三张图的 PNG，给 KOReader 的 kindleui 插件用
      （装到 Kindle 的 /mnt/us/claude/ui/kindleui-icons/ 下，文件名分别是 koreader.png、night_on.png、night_off.png）
图都是这里画的，不含任何系统素材。白底（255）黑图（0）：屏幕是 8 位灰度，一个像素一个字节。
"""
import binascii, os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

N, S = 50, 8            # 成品 50×50；先放大 8 倍画，再缩小，边缘才平滑
HERE = os.path.dirname(os.path.abspath(__file__))


def k_glyph():
    """极简的 K：竖笔下端带书签的小缺口，两条斜笔（和顶栏原来那个 K 图标是同一个画法，见 build_ui.py）。返回覆盖度图。"""
    im = Image.new("L", (N * S, N * S), 0); d = ImageDraw.Draw(im); w = 4.6 * S
    x0, x1, top, bot = 13 * S, 13 * S + w, 8 * S, 42 * S
    d.polygon([(x0, top), (x1, top), (x1, bot), ((x0 + x1) / 2, bot - 3.4 * S), (x0, bot)], fill=255)
    cx, cy, ex = x1 + 0.6 * S, 25 * S, 37.5 * S
    for ey in (top, bot):
        d.line([(cx, cy), (ex, ey)], fill=255, width=int(w))
    d.rectangle((0, 0, N * S, top - 1), fill=0); d.rectangle((0, bot + 1, N * S, N * S), fill=0)
    d.polygon([(x0, bot), ((x0 + x1) / 2, bot - 3.4 * S), (x1, bot), (x1, bot + S), (x0, bot + S)], fill=0)
    return im.resize((N, N), Image.LANCZOS)


def k_badge():
    """"KOReader 模式开着"的徽标：深色圆角方块里一个白 K。灰阶收成 16 级（和步骤 624 上线的那张逐像素相同）。"""
    big = Image.new("L", (N * S, N * S), 0)
    ImageDraw.Draw(big).rounded_rectangle((3 * S, 3 * S, 47 * S, 47 * S), radius=9 * S, fill=255)
    plate = big.resize((N, N), Image.LANCZOS)
    k = k_glyph().resize((40, 40), Image.LANCZOS); kk = Image.new("L", (N, N), 0); kk.paste(k, (5, 5))
    out = Image.new("L", (N, N), 255); out.paste(0, (0, 0), ImageChops.subtract(plate, kk))
    return out.point(lambda v: int(round(v / 255 * 15)) * 255 // 15)


def moon(filled):
    """月亮：实心 = 夜间模式开；空心（约 4 像素的轮廓，和旁边图标的笔画差不多粗）= 关。"""
    im = Image.new("L", (N * S, N * S), 0); c = 25 * S; r = 19 * S
    ImageDraw.Draw(im).ellipse((c - r, c - r, c + r, c + r), fill=255)
    cut = Image.new("L", (N * S, N * S), 0); ox, oy, r2 = 10 * S, -7 * S, 17 * S
    ImageDraw.Draw(cut).ellipse((c + ox - r2, c + oy - r2, c + ox + r2, c + oy + r2), fill=255)
    full = ImageChops.subtract(im, cut)
    mask = full if filled else ImageChops.subtract(full, full.filter(ImageFilter.MinFilter(2 * int(4.2 * S) + 1)))
    out = Image.new("L", (N, N), 255); out.paste(0, (0, 0), mask.resize((N, N), Image.LANCZOS))
    return out


def lua_hex(name, im):
    h = binascii.hexlify(im.tobytes()).decode()
    return "%s =\n%s\n    \"\",\n" % (name, "\n".join('    "%s" ..' % h[i:i + 100] for i in range(0, len(h), 100)))


if __name__ == "__main__":
    icons = {"badge": k_badge(), "night_on": moon(True), "night_off": moon(False)}
    with open(os.path.join(HERE, "topbar-icons.lua"), "w", encoding="utf-8") as f:
        f.write("-- 顶栏小图标的像素（50×50，8 位灰度，十六进制）。由 make_topbar_icons.py 生成，不要手改。\nreturn {\n")
        for k, im in icons.items():
            f.write(lua_hex(k, im))
        f.write("}\n")
    icons["badge"].save(os.path.join(HERE, "k-badge.png"), optimize=True)
    icons["night_on"].save(os.path.join(HERE, "night-on.png")); icons["night_off"].save(os.path.join(HERE, "night-off.png"))
    print("已生成 topbar-icons.lua 和三张 PNG")
