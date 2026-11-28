#!/usr/bin/env python3
"""做出改过的三个程序包，把 Kindle 顶栏的 goodreads / 商店两个按钮换成 同步 / KOReader（步骤 577）。只用标准库 + PIL，离线运行。
用法：build_ui.py 原包目录（/opt/amazon/ebook/lib 的副本） 输出目录 KOReader官方logo.png
改三样（别的一个字节不动，做完自己核对）：
  searchbar-assets.jar   discovery*.png → 系统自带的同步图标（ic_actions_sync_*，原样缩到 50×50）；store*.png → KOReader 标志
  kaf-zh.jar             ChromeResources_zh 里一个字符串："商店" → "KOReader"
  kaf.jar                ChromeLayoutResourceBundle 里一个字符串："goodreads" → "同步"；
                         ChromeResources、ChromeBarController、GoodreadsWidgetController$1 里的应用名 → 我们登记的应用名
                         StoreWidgetController$1 里商店的应用名 → 我们登记的应用名
  Reader-utils.jar       （步骤 587）在书里点这两个按钮走的是阅读器自己的一套：SwitchAppUtils、SwitchAppUtils$GrokAction、SwitchAppUtils$StoreAction
                         里的 Goodreads / 商店应用名 → 我们登记的应用名
"""
import io, os, struct, sys, zipfile
from PIL import Image
SRC, OUT, LOGO = sys.argv[1], sys.argv[2], sys.argv[3]
# 按钮的目标只能是不带路径的应用名（带斜杠的会被转义，应用管理器查不到——11-27 实测）。
# 这两个名字登记在 /var/local/appreg.db 里（ui-buttons.sh 负责登记），各自指向 /mnt/us/claude/ 下的一个小脚本。
SYNC_TARGET = "com.claude.sync"
KO_TARGET = "com.claude.koreader"
A = "com/amazon/kindle/restricted/systembar/resources/assets/"


def utf8_entries(data):
    assert data[:4] == b"\xca\xfe\xba\xbe"
    n = struct.unpack_from(">H", data, 8)[0]; p = 10; i = 1; out = []
    while i < n:
        t = data[p]
        if t == 1:
            ln = struct.unpack_from(">H", data, p + 1)[0]; out.append((p, ln, data[p + 3:p + 3 + ln])); p += 3 + ln
        elif t in (3, 4): p += 5
        elif t in (5, 6): p += 9; i += 1
        elif t in (7, 8, 16): p += 3
        elif t in (9, 10, 11, 12, 18): p += 5
        elif t == 15: p += 4
        else: raise ValueError("常量池里有不认识的类型 %d" % t)
        i += 1
    return out, p                                              # p = 常量池结束的位置


def patch_class(data, mapping):
    """把常量池里等于某个旧字符串的 Utf8 条目换成新字符串（每个旧字符串必须正好出现一次）。常量池之后的内容原样。"""
    ents, end = utf8_entries(data); out = bytearray(data[:10]); pos = 10; done = {}
    for p, ln, raw in ents:
        out += data[pos:p]; s = raw.decode("utf-8")
        if s in mapping:
            new = mapping[s].encode("utf-8"); assert b"\x00" not in new and len(new) < 65535
            out += b"\x01" + struct.pack(">H", len(new)) + new; done[s] = done.get(s, 0) + 1
        else: out += data[p:p + 3 + ln]
        pos = p + 3 + ln
    out += data[pos:]
    assert all(done.get(k) == 1 for k in mapping), "要改的字符串没找到或不止一处：%r" % done
    assert bytes(out[len(out) - (len(data) - end):]) == data[end:], "常量池之后的内容变了"
    return bytes(out)


def rewrite_jar(src, dst, replace):
    zin = zipfile.ZipFile(src); zout = zipfile.ZipFile(dst, "w"); hit = set()
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename in replace: data = replace[info.filename]; hit.add(info.filename)
        ni = zipfile.ZipInfo(info.filename, info.date_time); ni.compress_type = info.compress_type; ni.external_attr = info.external_attr; ni.create_system = info.create_system
        zout.writestr(ni, data)
    zout.close(); assert hit == set(replace), "有要替换的文件在包里没找到：%r" % (set(replace) - hit)
    a, b = zipfile.ZipFile(src), zipfile.ZipFile(dst)
    assert b.testzip() is None and a.namelist() == b.namelist()
    assert all(a.read(n) == b.read(n) for n in a.namelist() if n not in replace), "别的文件变了"


def png(im):
    buf = io.BytesIO(); im.save(buf, "PNG"); return buf.getvalue()


def icon_like(model, glyph):
    """glyph：黑字透明底的 RGBA。照 model（原来的 50×50 灰度图标）的底色和前景色画成同样规格。"""
    m = model.convert("L"); bg = m.getpixel((0, 0)); lo, hi = m.getextrema(); fg = lo if bg > 128 else hi
    g = glyph.convert("RGBA").resize(m.size, Image.LANCZOS); alpha = g.split()[3]
    out = Image.new("L", m.size, bg); out.paste(fg, (0, 0), alpha); return out


def ko_glyph(size=50):
    """KOReader 的按钮：一个极简的 K——竖笔下端带书签的小缺口（取自 KOReader 标志里那条书签），两条斜笔。线条粗细和旁边的"主页""后退"一致。"""
    from PIL import ImageDraw
    S = 8; im = Image.new("L", (size * S, size * S), 0); d = ImageDraw.Draw(im); w = 4.6 * S
    x0, x1, top, bot = 13 * S, 13 * S + w, 8 * S, 42 * S
    d.polygon([(x0, top), (x1, top), (x1, bot), ((x0 + x1) / 2, bot - 3.4 * S), (x0, bot)], fill=255)          # 竖笔 + 书签缺口
    cx, cy, ex = x1 + 0.6 * S, 25 * S, 37.5 * S
    for ey in (top, bot):                                                                                      # 两条斜笔
        d.line([(cx, cy), (ex, ey)], fill=255, width=int(w))
    d.rectangle((0, 0, size * S, top - 1), fill=0); d.rectangle((0, bot + 1, size * S, size * S), fill=0)      # 斜笔出头的部分裁平
    d.polygon([(x0, bot), ((x0 + x1) / 2, bot - 3.4 * S), (x1, bot), (x1, bot + S), (x0, bot + S)], fill=0)
    alpha = im.resize((size, size), Image.LANCZOS)
    return Image.merge("RGBA", (Image.new("L", (size, size), 0),) * 3 + (alpha,))


os.makedirs(OUT, exist_ok=True)
# ---- 图标 ----
sysres = zipfile.ZipFile(SRC + "/systembarresources.jar"); assets = zipfile.ZipFile(SRC + "/searchbar-assets.jar")
rep = {}
sync_default = Image.open(io.BytesIO(sysres.read(A + "ic_actions_sync_default.png"))).convert("RGBA")
la = sync_default.split(); sync_glyph = Image.merge("RGBA", (Image.new("L", sync_default.size, 0),) * 3 + (la[3] if sync_default.getpixel((0, 0))[3] == 0 else la[0].point(lambda v: 255 - v),))
for suffix in ("", "_active", "_disabled"):
    for name, glyph in (("discovery", sync_glyph), ("store", ko_glyph())):
        key = A + "search_bar/%s%s.png" % (name, suffix)
        model = Image.open(io.BytesIO(assets.read(key)))
        rep[key] = png(icon_like(model, glyph))
rewrite_jar(SRC + "/searchbar-assets.jar", OUT + "/searchbar-assets.jar", rep)
# ---- 文字和目标 ----
C = "com/amazon/kindle/restricted/device/chrome/resources/"
zh = zipfile.ZipFile(SRC + "/kaf-zh.jar").read(C + "ChromeResources_zh.class")
# 顶栏按钮点了去哪儿（应用名）在三个地方各有一份：基础资源表 ChromeResources、中文资源表 ChromeResources_zh、控制代码 ChromeBarController。
# 11-27 实测：只改中文表不行，只改控制代码也不行（点按钮照样打开 Goodreads）——所以三处一起改成"脚本启动器/脚本路径"。
IDS = {"com.lab126.booklet.discovery": SYNC_TARGET, "com.lab126.store": KO_TARGET}
zh_map = dict(IDS); zh_map["商店"] = "KOReader"
rewrite_jar(SRC + "/kaf-zh.jar", OUT + "/kaf-zh.jar", {C + "ChromeResources_zh.class": patch_class(zh, zh_map)})
B = "com/amazon/kindle/restricted/device/chrome/ChromeBarController.class"
kaf = zipfile.ZipFile(SRC + "/kaf.jar")
# 第四处（11-27 实测前三处都改了还是打开 Goodreads）：顶栏里的"Goodreads 控件"自己带着应用名并发起切换
G = [n for n in kaf.namelist() if n.endswith("/GoodreadsWidgetController$1.class")]; assert len(G) == 1; G = G[0]
# 第五处：商店按钮。和 Goodreads 一样，顶栏里有个"商店控件"类自己带着应用名并发起切换（离线把所有带这个常量的类列出来才找到；
# 之前试过 kafui 的 ComponentResources 和 SwitchAppAction 自己的常量，都不是——后者只是用来判断"是不是商店"好记一条统计）。
SA = [n for n in kaf.namelist() if n.endswith("/StoreWidgetController$1.class")]; assert len(SA) == 1; SA = SA[0]
rewrite_jar(SRC + "/kaf.jar", OUT + "/kaf.jar", {C + "ChromeLayoutResourceBundle.class": patch_class(kaf.read(C + "ChromeLayoutResourceBundle.class"), {"goodreads": "同步"}),
                                                 C + "ChromeResources.class": patch_class(kaf.read(C + "ChromeResources.class"), IDS),
                                                 B: patch_class(kaf.read(B), IDS),
                                                 G: patch_class(kaf.read(G), {"com.lab126.booklet.discovery": SYNC_TARGET}),
                                                 SA: patch_class(kaf.read(SA), {"com.lab126.store": KO_TARGET})})
# ---- 阅读界面（步骤 587）：在书里点顶栏那两个按钮，由阅读器的 ReaderUIImpl 接手，用 Reader-utils.jar 里的 SwitchAppUtils 发起切换。
# 应用名在三个类里各有一份（主类一份两个都有；"去 Goodreads""去商店"两个动作类各带自己的）。三处一起改，免得像主页那次一样试好几轮。
R = "com/amazon/ebook/booklet/reader/utils/"
ru = zipfile.ZipFile(SRC + "/Reader-utils.jar")
rewrite_jar(SRC + "/Reader-utils.jar", OUT + "/Reader-utils.jar", {
    R + "SwitchAppUtils.class": patch_class(ru.read(R + "SwitchAppUtils.class"), IDS),
    R + "SwitchAppUtils$GrokAction.class": patch_class(ru.read(R + "SwitchAppUtils$GrokAction.class"), {"com.lab126.booklet.discovery": SYNC_TARGET}),
    R + "SwitchAppUtils$StoreAction.class": patch_class(ru.read(R + "SwitchAppUtils$StoreAction.class"), {"com.lab126.store": KO_TARGET})})
for j in ("searchbar-assets.jar", "kaf-zh.jar", "kaf.jar", "Reader-utils.jar"): print("%-22s 原 %8d 字节 → 新 %8d 字节" % (j, os.path.getsize(SRC + "/" + j), os.path.getsize(OUT + "/" + j)))
# 预览：原来的六个图标 + 新的六个
names = ["discovery", "discovery_active", "discovery_disabled", "store", "store_active", "store_disabled", "home", "settings_active"]
new = zipfile.ZipFile(OUT + "/searchbar-assets.jar"); sheet = Image.new("L", (len(names) * 60 + 10, 130), 200)
for k, n in enumerate(names):
    for row, z in enumerate((assets, new)): sheet.paste(Image.open(io.BytesIO(z.read(A + "search_bar/%s.png" % n))).convert("L"), (10 + k * 60, 10 + row * 60))
sheet.resize((sheet.size[0] * 3, sheet.size[1] * 3), Image.NEAREST).save(OUT + "/icons-preview.png")
