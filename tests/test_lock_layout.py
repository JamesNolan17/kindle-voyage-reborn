#!/usr/bin/env python3
"""锁屏句子排版的离线测试（步骤 565）：python3 tests/test_lock_layout.py"""
import importlib.util, os
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("feed_gen", os.path.join(here, "..", "server", "feed_gen.py")); g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1
def check(text):
    got = g.lock_layout(text); assert got, text
    size, lines = got; cap, most = {s: (c, m) for s, c, m in g.LOCK_SIZES}[size]
    assert len(lines) <= most, (size, len(lines))
    for l in lines:
        assert g.lock_width(l) <= cap + 1e-6, (l, g.lock_width(l), cap)
        assert l[0] not in g.NO_START, "行首是标点：%r" % l
        assert l[-1] not in g.NO_END, "行尾是左引号：%r" % l
    return size, lines
T = "望着Tamaru 那教室里的黑板一般宽阔缄默的后背，青豆能想象出他心中安静的愤怒。"
size, lines = check(T)
eq(size, 14, "37 个字用最大的字号"); eq(lines[0].startswith("望着Tamaru那"), True, "英文单词后面不再单独折行（用户报的那个现象）")
eq("".join(lines), T.replace(" ", ""), "只是折行，一个字不少；汉字和英文之间的空格去掉")
eq(max(len(l) for l in lines) - min(len(l) for l in lines) <= 3, True, "几行差不多一样长")
eq(g.lock_layout("He said hello world to everyone here.")[1], ["He said hello world", "to everyone here."], "纯英文：按单词折（两行收成差不多长），单词之间的空格保留")
s, l = check("他说：“这个世界的体系在某个地方开始出现混乱。”她没有回答，只是看着窗外的月亮。两个月亮。")
eq(all(x[0] not in g.NO_START and x[-1] not in g.NO_END for x in l), True, "标点不上行首，左引号不留行尾")
long = "第一句话在这里结束。" + "这是很长很长的第二句话" * 30 + "。"
eq(g.lock_layout(long), (14, ["第一句话在这里结束。"]), "整段放不下：停在放得下的最后一个句号，不留半句")
eq(g.lock_layout("没有句号的超长一句" * 40), None, "连第一句都放不下：这条不上锁屏")
mid = "短的开头。" + "中等长度的句子，用来把字号挤小一点，" * 6 + "到这里结束。" + "后面还有一大段放不下的内容" * 20 + "。"
s, l = check(mid); eq("".join(l).endswith("到这里结束。"), True, "保留尽量多的整句")
eq(g.lock_tokens("it’s 1Q84年 don't"), ["it’s", " ", "1Q84年", "don't"], "英文单词、数字不拆开，“1Q84年”连在一起；英文之间的空格留着，汉字旁边的去掉")
eq(g.lock_layout("   "), None, "空的不要")
# ---- 步骤 597：句子清单带划线日期（quotes.json 第三项 → quotes.txt 第四栏、在线那份的出处后面）；老格式两项的照常 ----
import json, tempfile, shutil
T = tempfile.mkdtemp(); os.makedirs(T + "/nas-admin/state/kindle"); os.makedirs(T + "/feed"); g.H, g.FEED = T, T + "/feed"
Q = [["这是一句足够长的划线，用来测试日期。", "陆犯焉识", "2016.2.6"], ["这是老格式的一句，没有日期那一项。", "《百年孤独》"], ["日期那一项写坏了的也照常收进来。", "别的书", "2016-02-06; rm"], ["太短", "不收", "2016.2.6"]]
json.dump(Q, open(T + "/nas-admin/state/kindle/quotes.json", "w", encoding="utf-8"), ensure_ascii=False)
g.quotes_file(); rows = [l.split("\t") for l in open(T + "/feed/quotes.txt", encoding="utf-8").read().splitlines()]
eq([(r[1], r[3]) for r in rows], [("陆犯焉识", "2016.2.6"), ("百年孤独", ""), ("别的书", "")], "quotes.txt：第四栏是日期；老格式和写坏的日期是空的；太短的不收")
eq(all(len(r) == 4 and r[2] in ("10", "12", "14") for r in rows), True, "每行四栏，第三栏仍是字号（旧的 draw.sh 只读前三栏，不受影响）")
json.dump(Q[:1], open(T + "/nas-admin/state/kindle/quotes.json", "w", encoding="utf-8"), ensure_ascii=False)
eq(g.quote()[1], "——《陆犯焉识》  2016.2.6", "在线那份的出处后面带日期")
json.dump(Q[1:2], open(T + "/nas-admin/state/kindle/quotes.json", "w", encoding="utf-8"), ensure_ascii=False)
eq(g.quote()[1], "——《百年孤独》", "老格式：出处照旧")
shutil.rmtree(T)
print("全部通过：%d 项" % ok)
