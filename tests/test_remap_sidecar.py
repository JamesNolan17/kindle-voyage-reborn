#!/usr/bin/env python3
"""remap_sidecar.py 的离线测试：用造出来的"正文字节流"和记录文件记号。python3 test_remap_sidecar.py"""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import krds, remap_sidecar as R

N = [0]
def ok(cond, what):
    N[0] += 1
    if not cond: print("✗", what); sys.exit(1)

HEAD = '<?xml version="1.0"?><html><head><title>书名在这里不算正文</title><style>p{color:red}</style></head><body>'
def page(*paras): return (HEAD + "".join('<p class="c" aid="X%d">%s</p>' % (i, p) for i, p in enumerate(paras)) + "</body></html>").encode("utf-8")

P1 = "去年冬天的一个清晨，荷西和我坐在马德里的公园里。那天的气候非常寒冷，我将自己由眼睛以下都盖在大衣下面。"
P2 = "“你明年有什么大计划？”他问我。“没什么特别的，过完复活节以后想去非洲。”我说。"
P3 = "起码这些妇女能多得些常识，虽然这些常识并不能使她们的生活更幸福和健康些。有一天下午，我正在教她们数数目。"
P4 = "夜已深了，迷宫山像鬼魅似的被我丢在后面，我正由小熊星座引着往北开。“三毛，还要化石么？”荷西呻吟似的问着我。"
P5 = "从那天起，只要是他同事，看见我都假装咳嗽，想再骗猪肉干吃，包括回教徒在内。（我没再给回教朋友吃，那是不道德的。）"
OLD = page(P1, P2, P3, P4, P5)

def pos(raw, text, occ=0):
    """text 在 raw 里的 Kindle 位置区间。"""
    b = text.encode("utf-8"); i = -1
    for _ in range(occ + 1): i = raw.index(b, i + 1)
    return i - 16, i + len(b) - 16

def hl(a, b, kind="highlight", extra=()): return [("{", "annotation.personal." + kind), ("U", str(a)), ("U", str(b)), ("L", 1), ("L", 1), ("U", "0￼0")] + list(extra) + [("}",)]
def sidecar(*trees):
    """trees：[(类型号, [划线块, …]), …]"""
    tk = [("L", 1), ("I", 5), ("{", "font.prefs"), ("U", "x"), ("}",), ("{", "annotation.cache.object"), ("I", len(trees))]
    for typ, items in trees:
        tk += [("I", typ), ("{", "saved.avl.interval.tree"), ("I", len(items))]
        for it in items: tk += it
        tk += [("}",)]
    return tk + [("}",), ("{", "ReaderMetrics"), ("U", "m"), ("}",)]
def progress(lpr, hist): return [("L", 1), ("{", "fpr"), ("U", str(lpr)), ("L", -1), ("}",), ("{", "page.history.store"), ("I", 1), ("{", "page.history.record"), ("U", str(hist)), ("L", 5), ("}",), ("}",),
                                 ("{", "lpr"), ("Y", 2), ("U", str(lpr)), ("L", 9), ("}",)]
def spans(tk): return [(int(tk[i + 1][1]), int(tk[i + 2][1])) for i, t in enumerate(tk) if t[0] == "{" and (t[1] or "").startswith("annotation.personal.")]
def at(raw, p): return raw[p[0] + 16:p[1] + 16].decode("utf-8")

# ---- 字和字节的对照 ----
chars, st, en = R.text_map('<html><head><title>T</title></head><body><p>甲&amp;乙</p><p>a&#x4e19;&nbsp;b</p></body></html>'.encode())
txt = "".join(chars)
ok(txt.replace("\n", "") == "甲&乙a丙 b", "标签、实体、head 处理：%r" % txt)
ok("T" not in txt, "head 里的标题不算正文")
raw0 = '<html><head><title>T</title></head><body><p>甲&amp;乙</p><p>a&#x4e19;&nbsp;b</p></body></html>'.encode()
i = chars.index("乙"); ok(raw0[st[i]:en[i]].decode() == "乙", "字的字节区间")
i = chars.index("&"); ok(raw0[st[i]:en[i]] == b"&amp;", "实体的字节区间是整个实体")
ok(txt.count("\n") >= 1 and all(st[k] == en[k] for k, c in enumerate(chars) if c == "\n"), "段落之间有一个宽度为 0 的换行")
ok(all(st[k] <= st[k + 1] and en[k] <= st[k + 1] for k in range(len(st) - 1)), "下标单调")

# ---- 旧对旧：什么都不该变 ----
h = [hl(*pos(OLD, "荷西和我坐在马德里的公园里。")), hl(*pos(OLD, P3[:35])), hl(*pos(OLD, "想再骗猪肉干吃，包括回教徒在内。（我没再给回教朋友吃，那是不道德的。）"))]
tk = sidecar((1, h)); tf = progress(pos(OLD, "迷宫山像鬼魅")[0], 40)
nr, nf, rep = R.remap(OLD, OLD, tk, tf)
ok(nr == tk and nf == tf, "旧对旧：记号一个不变")
ok([x["how"] for x in rep["annotations"]] == ["exact"] * 3, "旧对旧：都是 exact")
ok(krds.parse(krds.dump(nr)) == nr, "写出去再读回来一样")

# ---- 前面多了一篇、后面的整体后移 ----
NEW = page("新版多出来的一篇序，旧版没有。" * 20, P1, P2, P3, P4, P5)
nr, nf, rep = R.remap(OLD, NEW, tk, tf)
ok([at(NEW, s) for s in spans(nr)] == [at(OLD, s) for s in spans(tk)], "整体后移：新位置上的字和原来一字不差")
ok(spans(nr) != spans(tk), "整体后移：位置确实变了")
lp = [p for p in rep["points"] if p["what"] == "lpr"][0]
ok(NEW[lp["new"] + 16:].decode().startswith("迷宫山像鬼魅"), "读到哪：跟着挪到同一句")
ok([t for t in nf if t[0] == "U"][0][1] == str(lp["new"]) and nf[-3] == ("U", str(lp["new"])), "fpr 和 lpr 都改了")
ok(tk[7:] != nr[7:] and tk == sidecar((1, h)), "传进去的记号表没被改")
hist = [p for p in rep["points"] if p["what"] == "page.history.record"][0]
ok(P1[:8] in NEW[hist["new"] + 16:hist["new"] + 200].decode("utf-8", "ignore") and hist["new"] < pos(NEW, P1[:8])[0], "翻页历史落在标记里：挪到同一段的前面：%r" % hist)

# ---- 新版改了几个字（near）：划到新版对应的那一整句 ----
NEW2 = page(P1, P2.replace("他问我", "荷西问我"), P3.replace("起码", "至少").replace("健康些。", "健康。"), P4.replace("化石么", "化石吗"), P5)
tk2 = sidecar((1, [hl(*pos(OLD, P3[:35])), hl(*pos(OLD, "“三毛，还要化石么？”荷西呻吟似的问着我。"))]))
nr, nf, rep = R.remap(OLD, NEW2, tk2, None)
ok(nf is None, "没有进度文件也行")
ok([x["how"] for x in rep["annotations"]] == ["near", "near"], "改了几个字 → near：%r" % [x["how"] for x in rep["annotations"]])
ok(at(NEW2, spans(nr)[0]) == "至少这些妇女能多得些常识，虽然这些常识并不能使她们的生活更幸福和健康。", "头尾换了字：对齐到新版那一整句：%r" % at(NEW2, spans(nr)[0]))
ok(at(NEW2, spans(nr)[1]) == "“三毛，还要化石吗？”荷西呻吟似的问着我。", "中间换了字")
ok(rep["annotations"][0]["new_text"] == at(NEW2, spans(nr)[0]), "报告里的新文字 = 新位置上的字")

# ---- 新版删了半句（partial）、整段没有了（gone） ----
NEW3 = page(P1, P3, P4, "从那天起，只要是他同事，看见我都假装咳嗽，想再骗猪肉干吃。")
tk3 = sidecar((1, [hl(*pos(OLD, P5)), hl(*pos(OLD, P2[:20])), hl(*pos(OLD, "荷西和我坐在马德里的公园里。"))]))
nr, nf, rep = R.remap(OLD, NEW3, tk3, progress(pos(OLD, P2[5:])[0], pos(OLD, P2[5:])[0]))
hows = [x["how"] for x in rep["annotations"]]
ok(hows == ["partial", "gone", "exact"], "删了半句 → partial；整段没了 → gone：%r" % hows)
ok(at(NEW3, spans(nr)[0]) == "从那天起，只要是他同事，看见我都假装咳嗽，想再骗猪肉干吃。", "partial：只划还在的那半句（带上句号）：%r" % at(NEW3, spans(nr)[0]))
ok(len(spans(nr)) == 2, "gone 的那条不在新记录文件里")
ok(nr[nr.index(("{", "saved.avl.interval.tree")) + 1] == ("I", 2), "树的计数跟着减一")
ok("old_text" in rep["annotations"][1] and "new" not in rep["annotations"][1], "gone 的在报告里留着原文")
lp = [p for p in rep["points"] if p["what"] == "lpr"][0]
hist = [p for p in rep["points"] if p["what"] == "page.history.record"][0]
ok(hist["new"] == R.Doc(NEW3).first_pos() and "书的开头" in hist["note"], "翻页历史对不上时指到书的开头，不往后乱找：%r" % hist)
ok(lp["new"] is not None and NEW3[lp["new"] + 16:].decode("utf-8", "ignore")[:10] in P3 and pos(NEW3, P3)[0] <= lp["new"] < pos(NEW3, P3)[0] + 60 and "往后挪" in lp["note"], "读到的那段没了：往后挪到第一处两版都有的地方：%r" % lp)

# ---- 同一句话出现两处：按前文分辨；太短又分不清的不猜 ----
DUP_OLD = page("第一章的开头。山上有座庙，庙里有个老和尚在讲故事。", "中间隔着别的内容，" * 30, "第二章的开头。山上有座庙，庙里有个老和尚在讲故事。")
DUP_NEW = page("新加的话。" * 15, "第一章的开头。山上有座庙，庙里有个老和尚在讲故事。", "中间隔着别的内容，" * 30, "第二章的开头。山上有座庙，庙里有个老和尚在讲故事。")
q = "山上有座庙，庙里有个老和尚在讲故事。"
tk4 = sidecar((1, [hl(*pos(DUP_OLD, q, 1)), hl(*pos(DUP_OLD, q, 0))]))
nr, nf, rep = R.remap(DUP_OLD, DUP_NEW, tk4, None)
ok(spans(nr) == [pos(DUP_NEW, q, 1), pos(DUP_NEW, q, 0)], "两处一样的：各自对到自己那一处")
ok(all("按前文" in x.get("note", "") for x in rep["annotations"]), "报告里说明是按前文定的")
S_OLD = page("甲说：好的。", "乙说：好的。"); S_NEW = page("丙说：好的。", "丁说：好的。")
nr, nf, rep = R.remap(S_OLD, S_NEW, sidecar((1, [hl(*pos(S_OLD, "好的。", 1))])), None)
ok(rep["annotations"][0]["how"] == "gone" and spans(nr) == [], "短句有多处、前文也对不上：不猜，不放")

# ---- 笔记、书签（单个位置）也跟着挪；几种类型各一棵树 ----
b0 = pos(OLD, "夜已深了")[0]
tk5 = sidecar((0, [hl(b0, b0, "bookmark")]), (1, [hl(*pos(OLD, P3[:35]))]), (2, [hl(*pos(OLD, P3[:35]), kind="note", extra=[("U", "我的笔记：写得真好")])]))
nr, nf, rep = R.remap(OLD, NEW, tk5, None)
sp = spans(nr)
ok(sp[0][0] == sp[0][1] == pos(NEW, "夜已深了")[0], "书签挪到同一句")
ok(at(NEW, sp[1]) == P3[:35] and sp[2] == sp[1], "划线和它的笔记挪到同一处")
ok(("U", "我的笔记：写得真好") in nr and rep["annotations"][2].get("note_text") == "我的笔记：写得真好", "笔记的字原样留着")
NEW6 = page("完全是另一本书的内容，和原来毫无关系。" * 40)
nr, nf, rep = R.remap(OLD, NEW6, tk5, progress(b0, b0))
ok(spans(nr) == [] and [nr[i + 1] for i, t in enumerate(nr) if t == ("{", "saved.avl.interval.tree")] == [("I", 0)] * 3, "全都对不上：三棵树都清空，计数为 0")
ok([p["new"] for p in rep["points"] if p["what"] != "page.history.record"] == [None, None], "读到哪对不上：不动，报告里写明")
ok(nf[2] == ("U", str(b0)), "对不上的 lpr 保持原值")

# ---- 输入不对 ----
try: R.remap(OLD, NEW, [("{", "annotation.personal.highlight"), ("U", "abc"), ("U", "5"), ("}",)], None); ok(False, "位置不是数应该报错")
except AssertionError: ok(True, "")
# ---- 审查（必须改 2）：已经迁过一遍的记录文件再拿来迁（位置是新书的，不是旧书的）→ 认得出来 ----
nr1, _, rep1 = R.remap(OLD, NEW, tk, None)
ok(rep1["misaligned"] == [], "正常的记录文件：位置都在旧书的字边界上")
_, _, rep2 = R.remap(OLD, NEW, nr1, None)
ok(len(rep2["misaligned"]) >= 1, "把迁好的记录文件再当旧的迁一遍：认出位置不在旧书的字边界上（%d 条）" % len(rep2["misaligned"]))
import tempfile, shutil, struct
print("✓ remap_sidecar：%d 项检查全过" % N[0])
