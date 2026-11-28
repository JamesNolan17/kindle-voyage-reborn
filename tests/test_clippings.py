#!/usr/bin/env python3
"""clippings.py 的离线测试（步骤 564）：python3 tests/test_clippings.py"""
import importlib.util, os, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("clippings", os.path.join(here, "..", "server", "clippings.py")); c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1

HTML = ("<h2>第一章</h2><p>多年以后的故事从这里开始，没有人知道结局。</p>"
        "<p>他在屋里来回踱步。“世上正发生着不可思议的事情，”他对乌尔苏拉说，“就在那边，在河的另一边，各种魔法机器应有尽有，而我们却还像驴子一样生活。”乌尔苏拉没有理他。</p>"
        "<p>很多年以后，面对行刑队，奥雷里亚诺上校将会回想起父亲带他去见识冰块的那个遥远的下午。那时的马孔多是一个二十户人家的村落。</p>"
        "<p>他说：“不！我不会让你一个人去那个地方的。”她没有回答。</p><p>他说：是的。我知道这件事迟早会发生的，只是没想到这么快。</p>"
        "<p>“你到底要去什么地方呢？”她问。想了想……还是算了，明天再说这件事情吧。</p>"
        "<p>面朝大海，春暖花开</p><p>从明天起，和每一个亲人通信。</p>"
        "<p>Oh! What a wonderful day it was. 然后是中文的一句话。</p>")
BODY, BOUNDS = c.body_and_bounds(HTML)
eq(BODY, c.norm(c.TAG.sub("", HTML)), "带边界的正文和原来的算法逐字相同（章节定位不受影响）")
def comp(t):
    k = BODY.find(c.norm(t)); assert k >= 0, t
    full, at = c.complete(t, BODY, k, BOUNDS); return c.polish(full, BODY, at)
same = lambda t, what: eq(comp(t), t, what)

FULL = "“世上正发生着不可思议的事情，”他对乌尔苏拉说，“就在那边，在河的另一边，各种魔法机器应有尽有，而我们却还像驴子一样生活。”"
eq(comp(FULL[1:]), FULL, "漏了开头的引号 → 补上")
eq(comp(FULL[1:-13]), FULL, "结尾差十来个字 → 补到句号和右引号")
eq(comp(FULL[1:-1]), FULL, "句号有了只差右引号 → 只补右引号，不把下一句接上来（审查 3a）")
eq(comp("踱步。" + FULL[:-22]), "踱步。" + FULL, "开头带了上一句的两个字：那一头不补也不删（第二轮审查），结尾照常补到句号")
eq(comp("乌尔苏拉没有理他。很多"), "乌尔苏拉没有理他。很多", "结尾带了下一句的两个字：不把下一句整句拉进来")
same("乌尔苏拉没有理他。", "本来就完整的不动")
eq(comp("面对行刑队，奥雷里亚诺上校将会回想起父亲带他去见识冰块的那个遥远的下午。"), "很多年以后，面对行刑队，奥雷里亚诺上校将会回想起父亲带他去见识冰块的那个遥远的下午。", "开头差 6 个字 → 补上")
same("冰块的那个遥远的下午。", "开头离句首太远：不补（故意只划半句）")
same("“不！我不会让你一个人去那个地方的。”", "以左引号开头的完整引语：一个字不动（审查 3b：以前会删掉“不！）")
same("是的。我知道这件事迟早会发生的，只是没想到这么快。", "冒号后面开头的短句：不删字（审查 3b），也不把“他说：”补进来")
eq(comp("不！我不会让你一个人去那个地方的。”"), "“不！我不会让你一个人去那个地方的。”", "冒号 + 引号后面：只补回引号")
eq(comp("我知道这件事迟早会发生的，只是没想到这么快。"), "我知道这件事迟早会发生的，只是没想到这么快。", "前一句以句号结束：这里就是句首，不动")
eq(comp("“你到底要去什么地方呢？”她问"), "“你到底要去什么地方呢？”她问。", "结尾的“她问”不删，补上句号（审查 3b 尾部）")
same("想了想……还是算了，明天再说这件事情吧。", "省略号后面的字不会被删（审查 3b）")
same("多年以后的故事从这里开始，没有人知道结局。", "一章的第一句：不会把章节标题接到前面（审查 3c）")
same("面朝大海，春暖花开", "没有标点的诗行：不会把下一行接上来（审查 3c）")
same("Oh! What a wonderful day it was.", "英文不动（审查 3b）")
same("然后是中文的一句话。", "前面是英文：不往回补")
eq(c.complete("书里找不到的一句话", BODY, 5, BOUNDS), ("书里找不到的一句话", 5), "原文里对不上：原样返回")
eq(c.complete("乌尔苏拉 没有\n理他", BODY, BODY.find("乌尔苏拉没有理他"), BOUNDS)[0], "乌尔苏拉 没有\n理他。", "中间的空白和换行保留")

def item(text, s, e, added, kind="highlight", title="百年孤独", author="加西亚·马尔克斯"):
    raw = "%s (%s)\r\n- 您在位置 #%d-%d的%s | 添加于 %s\r\n\r\n%s\r\n" % (title, author, s, e, "标注" if kind == "highlight" else "笔记", added, text)
    its = c.parse(raw, "t"); assert len(its) == 1, raw; return its[0], raw
A1 = "世上正发生着不可思议的事情，”他对乌尔苏拉说，“就在那边，在河的另一边，各种魔法机器应有尽有，而我们却还像驴子一样生活。”"
A2 = "踱步。“世上正发生着不可思议的事情，”他对乌尔苏拉说，“就在那边，在河的另一边，各种魔法机器"
rows = [item(A1, 142, 143, "2026年11月26日星期四 下午1:12:58"), item(A2, 142, 143, "2026年11月26日星期四 下午1:13:09"),
        item(A1, 142, 143, "2026年11月26日星期四 下午1:13:17"), item(A1, 142, 143, "2026年11月26日星期四 下午1:13:33"),
        item("乌尔苏拉没有理他。", 143, 143, "2026年11月26日星期四 下午1:20:00"), item("好句子", 143, 143, "2026年11月26日星期四 下午1:20:30", kind="笔记")]
store = {"items": {}, "alias": {}}
eq(c.absorb(store, [r[0] for r in rows]), 4, "6 块里有 3 块一字不差：档案里是 4 条")
items = list(store["items"].values())
eq([x.get("last") for x in items if x["text"] == A1], ["2026-11-26 13:13:33"], "一字不差又划一遍：记下最后一次的时间")
kept = c.tidy(items)
eq([(x["text"], x.get("last") or x["added"]) for x in kept], [(A1, "2026-11-26 13:13:33"), ("乌尔苏拉没有理他。", "2026-11-26 13:20:00")], "35 秒内重划 4 次只留最后一次（中间那次划歪的不留）；旁边另一句不受影响")
eq([n["text"] for n in kept[1]["notes"]], ["好句子"], "笔记挂在所在的划线上")
old = [item("各种魔法机器应有尽有", 142, 143, "2024年7月7日星期日 下午11:43:15")[0], item(A1, 142, 143, "2026年11月26日星期四 下午1:13:33")[0]]
eq([x["text"] for x in c.tidy(old)], [A1], "隔了很久的：短的被长的包住 → 留长的（原来的规则）")
trim = [item(A1, 142, 143, "2026年11月26日星期四 下午1:13:33")[0], item("世上正发生着不可思议的事情，", 142, 142, "2026年11月26日星期四 下午1:14:00")[0]]
eq([x["text"] for x in c.tidy(trim)], ["世上正发生着不可思议的事情，"], "几分钟内改短了：留最后一次（短的）")

# 整理后的文件：逐块对应、可以反复整理、不会把放回去的条目当成新划线
raw = "﻿" + c.SEP.join(("\r\n﻿" if i else "") + r[1] for i, r in enumerate(rows)) + c.SEP + "\r\n"
decision = {x["key"]: None for x in items}
decision[kept[0]["key"]] = FULL; decision[kept[1]["key"]] = "乌尔苏拉没有理他。"; decision[kept[1]["notes"][0]["key"]] = "好句子"
alias, known = {}, {x["key"]: x for x in items}
text, dropped, changed = c.clean_text(raw, decision, alias, known)
eq((dropped, changed), (3, 1), "去掉 3 条重复、改 1 条正文")
eq(text.count(c.SEP), 3, "剩 3 块"); eq(text.startswith("﻿百年孤独"), True, "第一块被去掉后，文件仍以标题开头")
back = c.parse(text, "t")
eq([(x["text"], x["added"], x["s"], x["e"]) for x in back], [(FULL, "2026-11-26 13:13:33", 142, 143), ("乌尔苏拉没有理他。", "2026-11-26 13:20:00", 143, 143), ("好句子", "2026-11-26 13:20:30", 143, 143)], "位置和时间不变，正文是修好的")
eq(alias, {back[0]["key"]: {"key": kept[0]["key"], "added": "2026-11-26 13:13:33"}}, "换过正文的那块登记了别名（带时间）")
text2, d2, c2 = c.clean_text(text, decision, alias, known)
eq((text2, d2, c2), (text, 0, 0), "把整理过的再整理一遍：一个字不变")
eq(sum(1 for x in back if x["key"] not in known and not c.alias_of(alias, x)), 0, "放回去的条目不会被当成新划线")
store["alias"] = alias; eq((c.absorb(store, back), len(store["items"])), (0, 4), "整理过的文件再传上来：档案一条不多")
extra = text + "\r\n﻿" + item("那时的马孔多是一个二十户人家的村落。", 150, 151, "2026年11月27日星期五 上午9:00:00")[1] + c.SEP + "\r\n"
text3, d3, c3 = c.clean_text(extra, decision, alias, known)
eq((text3, d3, c3), (extra, 0, 0), "Kindle 后来追加的、档案里还没有的新划线：原样保留")
eq(c.clean_text("乱七八糟" + c.SEP + "\r\n", decision, alias, known)[0], "乱七八糟" + c.SEP + "\r\n", "认不出来的块原样保留")
eq(c.sig_of(b"abc"), "3-900150983cd24fb0", "指纹格式和 Kindle 上 wc -c + md5sum 前 16 位一致")

# ---- 审查 2：甲被乙顶掉、乙被丙顶掉、丙又被甲包住 → 以前三条全没了 ----
Cc = "而我们却还像驴子一样生活"
chain = [item(Cc, 10, 11, "2026年11月26日星期四 下午1:00:00")[0], item("，" + Cc + "。”乌尔", 10, 11, "2026年11月26日星期四 下午1:06:00")[0], item(Cc[2:-2], 10, 11, "2026年11月26日星期四 下午1:12:00")[0]]
eq([x["text"] for x in c.tidy(chain)], [Cc[2:-2]], "一串重划：最后一次留下，不会全军覆没")
# ---- 审查 4：只有页码的条目（PDF）----
def page_item(text, page, added):
    its = c.parse("某 PDF (某人)\r\n- 您在第 %d 页的标注 | 添加于 %s\r\n\r\n%s\r\n" % (page, added, text), "t"); assert len(its) == 1 and its[0]["s"] == 0 and its[0]["page"] == page; return its[0]
pdf = [page_item("人生的意义", 5, "2026年11月20日星期五 上午9:00:00"), page_item("他一直在寻找人生的意义，却始终没有找到。", 200, "2026年11月21日星期六 上午9:00:00")]
eq(len(c.tidy(pdf)), 2, "不同页上的两条：短的不会因为被另一页的长句“包住”而消失")
pdf2 = [page_item("人生的意义", 5, "2026年11月20日星期五 上午9:00:00"), page_item("他一直在寻找人生的意义。", 5, "2026年11月21日星期六 上午9:00:00")]
eq([x["text"] for x in c.tidy(pdf2)], ["他一直在寻找人生的意义。"], "同一页上被包住的：照旧合并")
# ---- NIT：同一位置、十分钟内、长得很像但其实是相邻的两句 ----
sim = [item("他对这片土地爱得深沉。", 20, 21, "2026年11月26日星期四 下午2:00:00")[0], item("他对这片土地爱得热烈。", 20, 21, "2026年11月26日星期四 下午2:01:00")[0]]
eq(len(c.tidy(sim, lambda it: (0, 100, 111) if "深沉" in it["text"] else (0, 111, 122))), 2, "原文里位置确定且不重叠：不算重划，两条都留")
eq(len(c.tidy(sim)), 1, "位置不确定时退回到“长得像就算重划”")

# ---- 步骤 572：书换过版本，同一句话的位置号从 #142 变成 #130；用户重新划了一遍 ----
moved = [item(FULL[1:], 142, 143, "2026年11月26日星期四 下午1:13:33")[0], item(FULL, 130, 131, "2026年11月26日星期四 下午11:36:00")[0], item("乌尔苏拉没有理他。", 131, 131, "2026年11月26日星期四 下午11:37:00")[0]]
where = lambda it: (0, BODY.find(c.norm(it["text"])), BODY.find(c.norm(it["text"])) + len(c.norm(it["text"])))
eq([x["text"] for x in c.tidy(moved, where)], [FULL, "乌尔苏拉没有理他。"], "位置号对不上、但在原文里是同一处：旧的那条并掉，旁边另一句不受影响")
eq(len(c.tidy(moved)), 3, "不知道原文位置时不敢合并（位置号不重叠）")
same_twice = [item("乌尔苏拉没有理他。", 10, 10, "2026年11月20日星期五 下午1:00:00")[0], item("乌尔苏拉没有理他。", 900, 900, "2026年11月21日星期六 下午1:00:00")[0]]
eq(len(c.tidy(same_twice, lambda it: None)), 2, "同一句话在书里出现两次（原文位置不确定）：两条都留")

# ---- 经 build() 的端到端：真的读文件、写文件；书库用替身 ----
import json, shutil
def world(clip_text):
    T = tempfile.mkdtemp(); os.makedirs(T + "/state/up"); os.makedirs(T + "/feed"); os.makedirs(T + "/out")
    c.STATE, c.OUT, c.IMPORT, c.STORE, c.FEED, c.LIB = T + "/state", T + "/out", T + "/out/导入", T + "/state/clippings.json", T + "/feed", T + "/nolib"
    open(T + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(clip_text); return T
def run_build(): sys.argv[1:] = ["--force"]; return c.build()
def feed(T): return open(T + "/feed/clippings-clean.txt", encoding="utf-8", newline="").read(), open(T + "/feed/clippings-clean.sig").read().strip()
def kfile(blocks): return "".join(("\r\n" if i else "") + "\ufeff" + b + c.SEP for i, b in enumerate(blocks)) + "\r\n"
c.library_epub = lambda title: "fake.epub" if title == "百年孤独" else None
c.chapters = lambda ep: [("第一章", BODY, BOUNDS)]
# 审查 1：先划了完整的 Q，11 秒后又草草重划成 P（少了头尾）。P 补全后和 Q 一字不差。
Q = FULL; P = FULL[1:-13]
T = world(kfile([item(Q, 142, 143, "2026年11月26日星期四 下午1:12:58")[1], item(P, 142, 143, "2026年11月26日星期四 下午1:13:09")[1], item("乌尔苏拉没有理他。", 143, 143, "2026年11月26日星期四 下午1:20:00")[1]]))
r1 = run_build(); t1, s1 = feed(T)
eq([x["text"] for x in c.parse(t1, "t")], [FULL, "乌尔苏拉没有理他。"], "第一轮：两次划线合成一条完整的")
eq(s1.split("|")[0], c.sig_of(open(T + "/state/up/clippings.txt", "rb").read()), "sig 的前一半是上传那份的指纹")
eq(s1.split("|")[1], c.sig_of(t1.encode("utf-8")), "sig 的后一半是整理后那份的指纹")
for rnd in (2, 3):                                                 # Kindle 换上整理版再传回来，反复几轮
    open(T + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(t1); run_build(); tn, sn = feed(T)
    eq(tn, t1, "第 %d 轮：整理版传回来，那条划线还在，文件一个字不变（审查 1：以前会消失）" % rnd)
    eq(sn.split("|")[0], sn.split("|")[1], "第 %d 轮：sig 前后一样 → Kindle 不会再换" % rnd)
eq(len(json.load(open(c.STORE, encoding="utf-8"))["items"]), 3, "档案里仍然只有最初的 3 条原始记录")
# 第二轮审查：别名指向的原始条目后来被合并掉了，用户又在同一处划出和修好的文字一模一样的一句 → 以前这条会两头落空
T2 = world(kfile([item(P, 142, 143, "2026年11月20日星期五 下午1:00:00")[1]]))
run_build(); d1, _ = feed(T2); eq([x["text"] for x in c.parse(d1, "t")], [FULL], "第 1 天：草草的 P 被补成完整的一句")
N = FULL[1:-13] + "却还像驴子一样生活。”乌尔苏拉没有理他。"
d2in = d1 + "\r\n\ufeff" + item(N, 142, 143, "2026年11月21日星期六 下午1:00:00")[1] + c.SEP + "\r\n"
open(T2 + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(d2in); run_build(); d2, _ = feed(T2)
eq(len(c.parse(d2, "t")), 1, "第 2 天：划了更长的一段，旧的那条被它包住、合并掉")
d3in = d2 + "\r\n\ufeff" + item(FULL, 142, 143, "2026年11月22日星期日 下午1:00:00")[1] + c.SEP + "\r\n"
open(T2 + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(d3in); run_build(); d3, _ = feed(T2)
st = json.load(open(c.STORE, encoding="utf-8"))
eq(any(x["text"] == FULL and x["added"] == "2026-11-22 13:00:00" for x in st["items"].values()), True, "第 3 天：正好划出和修好的文字一样的一句 → 收进了档案")
eq("2026年11月22日" in d3 or "2026年11月21日" in d3, True, "第 3 天：Kindle 文件里这一处仍有划线（被更长的那条包住属正常合并）")
shutil.rmtree(T2)
# 第二轮审查：一本书解析失败，只是那本书的条目原样不动，别的书照常整理
T3 = world(kfile([item(P, 142, 143, "2026年11月26日星期四 下午1:13:09")[1], item("别的书里多带了逗号，", 5, 6, "2026年11月26日星期四 下午3:00:00", title="别的书", author="某人")[1]]))
c.library_epub = lambda title: "fake.epub" if title == "百年孤独" else None
def boom(ep): raise ValueError("模拟：这本书解析失败")
c.chapters = boom
r = run_build(); d, sg = feed(T3); got = c.parse(d, "t")
eq([x["text"] for x in got], [P, "别的书里多带了逗号"], "解析失败的那本原样不动；另一本照常修")
c.chapters = lambda ep: [("第一章", BODY, BOUNDS)]
shutil.rmtree(T3); c.STATE, c.OUT, c.IMPORT, c.STORE, c.FEED = T + "/state", T + "/out", T + "/out/导入", T + "/state/clippings.json", T + "/feed"
# 审查 8：书库这一轮读不了 → 不生成新的整理版（不把修好的改回去）；恢复后照常
os.remove(T + "/feed/clippings-clean.txt"); os.remove(T + "/feed/clippings-clean.sig")
c.library_epub = lambda title: (c.LIB_TROUBLE.append("模拟：书库读不了"), None)[1]
r = run_build(); eq(os.path.exists(T + "/feed/clippings-clean.sig"), False, "书库数据库读不了的那一轮：不生成"); eq("书库有问题" in r["放回 Kindle 的剪贴"], True, "并且在日志里说明原因")
eq(json.load(open(c.STORE, encoding="utf-8"))["sig"], "", "也不记“已处理”：下一轮会重试")
# 书从书库里拿走了（不是故障）：以前修好的文字靠 shown 记录保持，不回退
c.library_epub = lambda title: None
run_build(); tn, sn = feed(T); eq(tn, t1, "书不在书库了：修好的那条保持原样，不改回去")
# 审查 7：档案文件坏了 → 停下，不当成空档案
open(c.STORE, "w").write("{坏了"); eq(run_build(), None, "档案读不了：这一轮不做"); eq(open(c.STORE).read(), "{坏了", "也不覆盖坏掉的档案（留给人看）")
shutil.rmtree(T)
# 多行正文：换进去以后仍是 CRLF
c.library_epub = lambda title: None
multi = item("第一行。\r\n第二行，", 5, 6, "2026年11月26日星期四 下午3:00:00", title="别的书", author="某人")
T = world(kfile([multi[1]])); run_build(); t, sg = feed(T)
eq(t.replace("\r\n", "").count("\n"), 0, "多行正文改写后没有混进单独的换行符"); eq(c.parse(t, "t")[0]["text"], "第一行。\n第二行", "只去掉了结尾多带的逗号")
shutil.rmtree(T)
# ---- 步骤 593：书换成了另一个版本，划线迁到新版——位置号和文字跟着换，时间不动；新版没有的那条原样留着 ----
NEWBODY_HTML = "<h2>结婚记</h2><p>序言没有了。</p><p>我拍了一下他的头：“齐天大圣孙悟空，这次不要忘了。”</p><p>起码这些妇女能多得些常识。</p>"
NB, NBD = c.body_and_bounds(NEWBODY_HTML)
c.library_epub = lambda title: "new.epub" if title == "撒哈拉" else None
c.chapters = lambda ep: [("结婚记", NB, NBD)]
tm = lambda text, s, e, added: item(text, s, e, added, title="撒哈拉", author="三毛")
A0 = tm('我拍了一下他的头，"齐天大圣', 168, 169, "2026年11月27日星期五 下午12:42:11")
A = tm('我拍了一下他的头，"齐天大圣孙悟空。这次不要忘记了。"', 168, 170, "2026年11月27日星期五 下午12:42:17")
B = tm("妈妈的信里的一句话，新版没有收。", 19, 21, "2026年11月27日星期五 上午11:51:59")
C = tm("起码这些妇女能多得些常识。", 341, 341, "2026年11月27日星期五 下午1:01:05")
OTHER = item("别的书不受影响。", 5, 6, "2026年11月26日星期四 下午3:00:00", title="别的书", author="某人")
T = world(kfile([B[1], A0[1], A[1], C[1], OTHER[1]])); run_build(); before, _ = feed(T)
report = {"annotations": [
    {"kind": "highlight", "old_loc": [168, 170], "old_text": A[0]["text"], "how": "near", "new_loc": [97, 99], "new_text": "我拍了一下他的头：“齐天大圣孙悟空，这次不要忘了。”"},
    {"kind": "highlight", "old_loc": [19, 21], "old_text": B[0]["text"], "how": "gone"},
    {"kind": "highlight", "old_loc": [341, 342], "old_text": C[0]["text"], "how": "exact", "new_loc": [268, 268], "new_text": "起码这些妇女能多得些常识。"}]}
st = json.load(open(c.STORE, encoding="utf-8")); snap = json.dumps(st["items"], sort_keys=True)
n, bad = c.register_moves(st, {"annotations": report["annotations"] + [{"kind": "highlight", "old_loc": [500, 501], "old_text": "档案里没有这句", "how": "exact", "new_loc": [1, 1], "new_text": "x"}]}, "撒哈拉")
eq((n, len(bad), st.get("moved", {})), (0, 1, {}), "有一条在档案里对不上：一条都不登记")
n, bad = c.register_moves(st, report, "撒哈拉")
eq((n, bad), (3, []), "三条都登记了（结束位置号差一也认：按起始位置号和文字对）")
eq(json.dumps(st["items"], sort_keys=True), snap, "档案里的原始记录一个字没改")
json.dump(st, open(c.STORE, "w", encoding="utf-8"), ensure_ascii=False); run_build(); after, sg = feed(T)
got = c.parse(after, "t")
eq([(x["title"], x["s"], x["e"], x["text"]) for x in got],
   [("撒哈拉", 19, 21, "妈妈的信里的一句话，新版没有收。"), ("撒哈拉", 97, 99, "我拍了一下他的头：“齐天大圣孙悟空，这次不要忘了。”"), ("撒哈拉", 268, 268, "起码这些妇女能多得些常识。"), ("别的书", 5, 6, "别的书不受影响。")],
   "放回 Kindle 的剪贴：迁过去的两条换了位置号和文字，新版没有的那条原样，草草的那次重划照旧并掉，别的书不动")
eq([x["added"] for x in got], [B[0]["added"], A[0]["added"], C[0]["added"], OTHER[0]["added"]], "时间一条都没变")
eq("位置 #97-99的标注" in after and "位置 #268的标注" in after and "#168" not in after and "#341" not in after, True, "位置时间那一行里只换了位置号（单个位置不写成范围）")
md = open(T + "/out/撒哈拉 - 三毛.md", encoding="utf-8").read()
eq(("旧版位置 168" in md, "## 旧版里的划线（新版没有这一段）" in md, "## 结婚记" in md, md.index("妈妈的信") < md.index("齐天大圣")), (True, True, True, True), "Markdown：迁过去的注明旧版位置、归进新版的章节；新版没有的单独一组放在最前")
n_items = len(json.load(open(c.STORE, encoding="utf-8"))["items"])
for rnd in (2, 3):                                                 # Kindle 换上这份再传回来
    open(T + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(after); run_build(); tn, sn = feed(T)
    eq(tn, after, "第 %d 轮：迁移后的剪贴传回来，一个字不变" % rnd)
    eq(sn.split("|")[0], sn.split("|")[1], "第 %d 轮：sig 前后一样" % rnd)
eq(len(json.load(open(c.STORE, encoding="utf-8"))["items"]), n_items, "传回来的不会被当成新划线收进档案")
# 迁移之后用户在新版里又划了一句：照常收
more = after + "\r\n﻿" + tm("序言没有了。", 3, 3, "2026年11月28日星期六 下午1:00:00")[1] + c.SEP + "\r\n"
open(T + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(more); run_build(); t4, _ = feed(T)
eq(len(c.parse(t4, "t")), 5, "迁移之后的新划线照常收"); eq(len(json.load(open(c.STORE, encoding="utf-8"))["items"]), n_items + 1, "档案多了一条")
# 审查 ⑤：迁移之后用户在新版里把迁过去的那句又划了一遍（位置号是新版的）→ 只出现一条，不是两条
again = t4 + "\r\n﻿" + tm("我拍了一下他的头：“齐天大圣孙悟空，这次不要忘了。”", 97, 99, "2026年11月29日星期日 下午1:00:00")[1] + c.SEP + "\r\n"
open(T + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(again); run_build(); t5, _ = feed(T)
eq(sum(1 for x in c.parse(t5, "t") if "齐天大圣" in x["text"]), 1, "迁移后在新版重划同一句：放回 Kindle 的剪贴里只有一条")
eq(open(T + "/out/撒哈拉 - 三毛.md", encoding="utf-8").read().count("齐天大圣孙悟空"), 1, "Markdown 里也只有一条")
# 审查 ⑤：新版里一条在原文里找不到的新划线，不会被归进"旧版里的划线"那一组
lost = t5 + "\r\n﻿" + tm("这句话新版的原文里找不到。", 150, 150, "2026年11月30日星期一 下午1:00:00")[1] + c.SEP + "\r\n"
open(T + "/state/up/clippings.txt", "w", encoding="utf-8", newline="").write(lost); run_build()
md = open(T + "/out/撒哈拉 - 三毛.md", encoding="utf-8").read()
eq(md.index("## 旧版里的划线") < md.index("妈妈的信") < md.index("## 结婚记") < md.index("原文里找不到"), True, "找不到位置的新划线跟着相邻的章节走，不进『旧版里的划线』组")
shutil.rmtree(T)
# ---- 步骤 596：隐藏名单里的书——档案里留着，产出里没有，Kindle 剪贴文件里它的块原样不动 ----
c.library_epub = lambda title: None
W1 = item("agricultural", 5, 5, "2016年2月10日星期三 下午3:00:00", title="单词书", author="新东方")
W2 = item("多带了逗号，", 9, 9, "2016年2月10日星期三 下午3:01:00", title="单词书", author="新东方")
K1 = item("别的书照常整理，", 5, 6, "2026年11月26日星期四 下午3:00:00", title="别的书", author="某人")
T = world(kfile([W1[1], W2[1], K1[1]])); c.HIDE = T + "/state/clippings-hide.json"
run_build(); eq(os.path.exists(T + "/out/单词书 - 新东方.md"), True, "没隐藏时：单词书有自己的一页")
eq(len(json.load(open(T + "/state/quotes.json", encoding="utf-8"))), 3, "没隐藏时：三句都在锁屏句子里")
eq(sorted(q[2] for q in json.load(open(T + "/state/quotes.json", encoding="utf-8"))), ["2016.2.10", "2016.2.10", "2026.11.26"], "步骤 597：锁屏句子带划线日期（去掉前导零）")
eq((c.qdate(""), c.qdate("乱写")), ("", ""), "没有时间的条目：日期是空串")
json.dump(["单词书"], open(c.HIDE, "w", encoding="utf-8"), ensure_ascii=False)
sys.argv[1:] = []; r = c.build(); eq(r is not None, True, "名单变了：不用 --force 也会重新生成")
eq(os.path.exists(T + "/out/单词书 - 新东方.md"), False, "隐藏后：那一页删掉了")
eq([q[1] for q in json.load(open(T + "/state/quotes.json", encoding="utf-8"))], ["别的书"], "隐藏后：锁屏句子里只剩别的书")
eq("agricultural" in open(T + "/out/我的划线.html", encoding="utf-8").read(), False, "隐藏后：网页里也没有")
eq(len(json.load(open(c.STORE, encoding="utf-8"))["items"]), 3, "档案里三条都还在")
t, _ = feed(T); eq([x["text"] for x in c.parse(t, "t")], ["agricultural", "多带了逗号，", "别的书照常整理"], "Kindle 的剪贴文件：隐藏的书的块一个字不动，别的书照常修")
open(c.HIDE, "w").write("{坏"); run_build(); eq(os.path.exists(T + "/out/单词书 - 新东方.md"), True, "名单读不了：当作没有名单（书又出现），不崩")
shutil.rmtree(T)
print("全部通过：%d 项" % ok)
