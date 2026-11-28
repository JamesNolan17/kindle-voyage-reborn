#!/usr/bin/env python3
"""给一本书做"候选封面对照图"（在 Claude 的容器里跑，要用 PIL）。
用法：cover_sheet.py 书号 "书名" "作者" [张数]   → /work/tmp/covers/sheet-<书号>.jpg 和 cands-<书号>.json
候选来自 NAS 上的 ebook_covers.py find（固定来源、固定打分）。选定后：cover_pick.sh 书号 编号"""
import io, json, subprocess, sys, urllib.request
from PIL import Image, ImageDraw, ImageFont

bid, title, author = sys.argv[1], sys.argv[2], sys.argv[3]
n = int(sys.argv[4]) if len(sys.argv) > 4 else 6
out = subprocess.run(["ssh", "-o", "ConnectTimeout=10", "synology", "python3 ~/nas-admin/bin/ebook_covers.py find %s %s" % (json.dumps(title, ensure_ascii=False), json.dumps(author, ensure_ascii=False))],
                     capture_output=True, text=True, timeout=180).stdout
d = json.loads(out)
cands = d["candidates"][:n]
json.dump(cands, open("/work/tmp/covers/cands-%s.json" % bid, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
if not cands:
    print("没有候选", d.get("errors")); sys.exit(1)
UA = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120 Safari/537.36"}
font = None
for p in ("/work/tools/fonts/LXGWWenKai-Regular.ttf", "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc", "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
    try: font = ImageFont.truetype(p, 30); big = ImageFont.truetype(p, 64); break
    except Exception: pass
if font is None: font = big = ImageFont.load_default()
CW, CH, PAD, CAP = 400, 600, 24, 86
cols = 3; rows = (len(cands) + cols - 1) // cols
sheet = Image.new("RGB", (cols * (CW + PAD) + PAD, rows * (CH + CAP + PAD) + PAD), (245, 245, 245))
dr = ImageDraw.Draw(sheet)
for i, c in enumerate(cands):
    x = PAD + (i % cols) * (CW + PAD); y = PAD + (i // cols) * (CH + CAP + PAD)
    try:
        h = dict(UA); 
        if c.get("referer"): h["Referer"] = c["referer"]
        im = Image.open(io.BytesIO(urllib.request.urlopen(urllib.request.Request(c["url"], headers=h), timeout=40).read())).convert("RGB")
        im.thumbnail((CW, CH)); sheet.paste(im, (x + (CW - im.size[0]) // 2, y + (CH - im.size[1]) // 2))
    except Exception as e:
        dr.text((x + 20, y + 280), "图取不到", fill=(150, 0, 0), font=font)
    dr.ellipse((x + 8, y + 8, x + 92, y + 92), fill=(20, 20, 20))
    dr.text((x + 50, y + 50), str(i + 1), fill=(255, 255, 255), font=big, anchor="mm")
    dr.text((x, y + CH + 6), "%s  %d×%d" % (c["src"], c.get("w", 0), c.get("h", 0)), fill=(40, 40, 40), font=font)
    dr.text((x, y + CH + 44), ("%s / %s" % (c["title"], c["author"]))[:22], fill=(110, 110, 110), font=font)
sheet.save("/work/tmp/covers/sheet-%s.jpg" % bid, quality=85)
# 第二张：模拟墨水屏——转灰度、压到 16 级灰阶并抖动（Kindle 的屏就是 16 级灰度），再略微压低对比，接近实际观感
from PIL import ImageOps
g = ImageOps.autocontrast(sheet.convert("L"), cutoff=1)
g = g.point(lambda v: int(235 * (v / 255) ** 0.9) + 12)
pal = Image.new("P", (1, 1)); pal.putpalette(sum([[i * 17] * 3 for i in range(16)], []) + [0] * (768 - 48))
g = g.convert("RGB").quantize(palette=pal, dither=Image.FLOYDSTEINBERG).convert("L")
g.save("/work/tmp/covers/sheet-%s-eink.jpg" % bid, quality=88)
print("候选 %d 个 → /work/tmp/covers/sheet-%s.jpg（彩色）和 sheet-%s-eink.jpg（墨水屏效果）" % (len(cands), bid, bid))
