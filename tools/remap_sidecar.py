#!/usr/bin/env python3
"""给一本读过的书换正文（换版本、去广告、修注释）时，把 Kindle 上这本书的划线 / 笔记 / 书签 / 读到哪，挪到新正文里对应的地方。
步骤 593（通用化了步骤 571 的手工做法，待办 b0432b）。只用标准库；不联网、不碰 Kindle——只读两本书和旧的记录文件，写出新的记录文件和一份报告。

用法：remap_sidecar.py 旧书.azw3 新书.azw3 旧记录文件夹 输出文件夹
      旧记录文件夹 = 从 Kindle 上那本书的 .sdr 里取回的 *.azw3r（划线、笔记、书签）和 *.azw3f（读到哪、阅读速度）
      输出文件夹里：同名的新 *.azw3r / *.azw3f，和 report.json（每一条：原来在哪、原文、现在在哪、现在的文字、怎么对上的）

原理：Kindle 记的位置 = 正文字节流里的字节数 − 16（步骤 593 在两本书、11 条划线上核对过）；位置号 = 位置 ÷ 150 + 1。
每条划线按"它划的那段字"到新正文里去找：
  exact    一字不差（不计空白和引号样式）找到，而且只有一处（或者按前后文能确定是哪一处）
  near     新版改了几个字：按最像的那一段算，头尾对齐到那段话
  partial  只有一部分还在（新版删了半句）：只划还在的那部分
  gone     新版里没有这段了：不放进新记录文件（报告里留着原文，划线档案里也留着）
"读到哪"这类单个位置：取它后面的一小段字去找；那里的字新版没有，就往后挪到第一处两版都有的地方。
任何对不上的都写进报告，不猜。退出码：0 = 都处理了（含 gone）；3 = 输入有问题；7 = 记录文件不是这本旧书的（位置不在字边界上），没有写出任何东西。"""
import bisect, collections, difflib, glob, json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kf8text, krds

DELTA = 16                                   # Kindle 的位置 + 16 = 正文字节流里的下标
TOKEN = re.compile(rb"<[^>]*>|&#?\w{1,8};")
SKIP = re.compile(rb"<(head|style|script)\b.*?</\1\s*>", re.S | re.I)
BLOCK = re.compile(rb"^</?(p|div|h[1-6]|br|li|tr|blockquote|body|section)\b", re.I)
ENT = {"amp": "&", "lt": "<", "gt": ">", "quot": '"', "apos": "'", "nbsp": " "}
QUOTES = dict.fromkeys("“”„‟〝〞＂「」『』", '"'); QUOTES.update(dict.fromkeys("‘’‚‛＇", "'"))
ENDERS = "。！？!?…"


def text_map(raw):
    """正文字节流 → 三个等长的表：每个字、它开始的字节下标、它结束的字节下标。标签不算字；段落之间插一个 "\\n"（宽度 0）。"""
    chars, st, en = [], [], []
    skip = [(m.start(), m.end()) for m in SKIP.finditer(raw)]
    skip_at = [a for a, _ in skip]

    def add_text(a, b):
        i = a
        for c in raw[a:b].decode("utf-8", "replace"):
            n = len(c.encode("utf-8")) if c != "�" else 1
            chars.append(c); st.append(i); en.append(i + n); i += n
        # 解码出错（半个字）时字节数可能对不上：对不上就把这一段的最后一个字的结尾钉在段尾，后面的不受影响
        if chars and i != b and b > a: en[-1] = b

    def add_span(a, b):                       # a..b 之间没有 head/style 的部分才算
        k = bisect.bisect_right(skip_at, a) - 1
        if k >= 0 and skip[k][1] > a: a = min(b, skip[k][1])
        while a < b:
            k = bisect.bisect_left(skip_at, a)
            nxt = skip[k][0] if k < len(skip) and skip[k][0] < b else b
            pos = a
            for m in TOKEN.finditer(raw, a, nxt):
                add_text(pos, m.start())
                tok = m.group()
                if tok[:1] == b"&":
                    name = tok[1:-1].decode("ascii", "replace")
                    try: c = chr(int(name[2:], 16)) if name[:2].lower() == "#x" else chr(int(name[1:])) if name[:1] == "#" else ENT.get(name)
                    except ValueError: c = None
                    if c is None:               # 不认识的：当普通字
                        add_text(m.start(), m.end())
                    else:
                        chars.append(c); st.append(m.start()); en.append(m.end())
                elif BLOCK.match(tok) and chars and chars[-1] != "\n":
                    chars.append("\n"); st.append(m.start()); en.append(m.start())
                pos = m.end()
            add_text(pos, nxt)
            a = skip[k][1] if nxt != b else b
    add_span(0, len(raw))
    return chars, st, en


def nrm(c):
    return QUOTES.get(c, c)


class Doc:
    def __init__(self, raw):
        self.raw = raw
        self.chars, self.st, self.en = text_map(raw)
        self.ni = [i for i, c in enumerate(self.chars) if not c.isspace() and c not in "​﻿"]      # 参加比对的字（去掉空白）
        self.n = "".join(nrm(self.chars[i]) for i in self.ni)

    def span_of_bytes(self, b0, b1):
        """字节区间 [b0, b1) → 比对用的下标区间 [a, b)。"""
        st = [self.st[i] for i in self.ni] if not hasattr(self, "_nst") else self._nst
        self._nst = st
        return bisect.bisect_left(st, b0), bisect.bisect_left(st, b1)

    def bytes_of_span(self, a, b):
        """比对用的下标区间 [a, b) → 字节区间（头一个字的开头，最后一个字的结尾）。"""
        return self.st[self.ni[a]], self.en[self.ni[b - 1]]

    def text(self, a, b):
        """这一段的文字，写法和 Kindle 的"我的剪贴"一样：段落之间一个空格。"""
        return re.sub(r"\s*\n\s*", " ", "".join(self.chars[self.ni[a]:self.ni[b - 1] + 1])).strip()

    def first_pos(self):
        """正文第一个字的位置（Kindle 的数法）。"""
        return self.st[self.ni[0]] - DELTA if self.ni else 0

    def sentence_start(self, a):
        """a 是不是一句话 / 一段话的开头。"""
        if a <= 0: return True
        i = self.ni[a] - 1
        while i >= 0 and self.chars[i].isspace():
            if self.chars[i] == "\n": return True
            i -= 1
        j = a - 1
        while j > 0 and self.n[j] in "\"'）)": j -= 1
        return self.n[j] in ENDERS or self.n[j] in "：:"

    def sentence_end(self, b):
        """b（不含）是不是正好落在一句话 / 一段话的结尾。"""
        if b >= len(self.n): return True
        if "\n" in self.chars[self.ni[b - 1] + 1:self.ni[b]]: return True
        j = b - 1
        while j > 0 and self.n[j] in "\"'）)": j -= 1
        return self.n[j] in ENDERS and self.n[b] not in "\"'）)" + ENDERS


def find(new, q, hint=None, ctx=""):
    """在新正文里找 q（已经是比对用的字串）。hint = 估计它在新正文的哪个下标附近（有多处时用）；ctx = 它在旧书里紧挨着的前文。
    返回 {"how": exact|near|partial|gone, "a", "b", "cover", "note"}。"""
    if not q: return {"how": "gone", "note": "空的"}
    hits, p = [], new.n.find(q)
    while p >= 0 and len(hits) < 50: hits.append(p); p = new.n.find(q, p + 1)
    if len(hits) == 1: return {"how": "exact", "a": hits[0], "b": hits[0] + len(q), "cover": 1.0}
    if len(hits) > 1:
        for k in (30, 15, 8):                 # 用前文分辨是哪一处
            c = ctx[-k:]
            same = [h for h in hits if c and new.n[max(0, h - len(c)):h] == c]
            if len(same) == 1: return {"how": "exact", "a": same[0], "b": same[0] + len(q), "cover": 1.0, "note": "有 %d 处一样的，按前文定的" % len(hits)}
        if len(q) >= 12 and hint is not None:
            h = min(hits, key=lambda x: abs(x - hint))
            return {"how": "exact", "a": h, "b": h + len(q), "cover": 1.0, "note": "有 %d 处一样的，取离原位置最近的" % len(hits)}
        return {"how": "gone", "note": "新版里有 %d 处一样的短句，分不清是哪一处" % len(hits)}
    # 一字不差的没有：找最像的一段
    k = 6 if len(q) >= 12 else max(2, len(q) // 2)
    step = max(1, (len(q) - k) // 40)
    votes = collections.Counter()
    for off in range(0, max(1, len(q) - k + 1), step):
        g, p, seen = q[off:off + k], -1, 0
        while seen < 20:
            p = new.n.find(g, p + 1)
            if p < 0: break
            votes[(p - off) // 64] += 1; seen += 1
    best = None
    for bucket, _ in votes.most_common(6):
        w0 = max(0, bucket * 64 - 96); w1 = min(len(new.n), bucket * 64 + 64 + len(q) + 96)
        blocks = [m for m in difflib.SequenceMatcher(None, q, new.n[w0:w1], autojunk=False).get_matching_blocks() if m.size >= 2]
        if not blocks: continue
        main = max(blocks, key=lambda m: m.size); diag = main.b - main.a
        slack = max(12, len(q) // 6)
        keep = [m for m in blocks if abs((m.b - m.a) - diag) <= slack]
        got = sum(m.size for m in keep)
        if best is None or got > best[0]: best = (got, w0, keep)
    if not best: return {"how": "gone", "note": "新版里找不到"}
    got, w0, keep = best
    cover = got / len(q)
    a, b = w0 + keep[0].b, w0 + keep[-1].b + keep[-1].size
    head, tail = keep[0].a, len(q) - keep[-1].a - keep[-1].size          # 旧文字头尾没对上的字数
    if cover >= 0.8 and 0.75 <= (b - a) / len(q) <= 1.3:
        # 头尾差的那几个字：新版在那里换了字。往外挪到这句话的头 / 尾（最多挪"没对上的字数 + 4"个字），挪不到就不挪
        if head:
            for x in range(a, max(-1, a - head - 5), -1):
                if new.sentence_start(x): a = x; break
        if tail:
            for x in range(b, min(len(new.n), b + tail + 5) + 1):
                if new.sentence_end(x): b = x; break
        return {"how": "near", "a": a, "b": b, "cover": round(cover, 3)}
    if got >= 12 and cover >= 0.25:
        for x in (a, a - 1, a - 2):           # 差一两个标点就到句子头 / 尾的，带上
            if x >= 0 and new.sentence_start(x): a = x; break
        for x in (b, b + 1, b + 2):
            if x <= len(new.n) and new.sentence_end(x): b = x; break
        return {"how": "partial", "a": a, "b": b, "cover": round(cover, 3), "note": "只有一部分还在"}
    return {"how": "gone", "note": "新版里找不到（最像的一段只对上 %d%%）" % round(cover * 100)}


def map_point(old, new, pos, reach=50):
    """单个位置（读到哪、书签）：取它后面的 40 个字去新正文里找；找不到就一段一段往后挪，最多挪 reach 段（默认约 2000 字）。
    返回 (新位置或 None, 说明)。"""
    a, _ = old.span_of_bytes(pos + DELTA, pos + DELTA)
    if a >= len(old.n): return (max(0, len(new.raw) - DELTA - 1), "原来就在书的末尾")
    hint = a * len(new.n) // max(1, len(old.n))
    for tries in range(0, reach):
        x = a + tries * 40
        if x >= len(old.n): break
        q = old.n[x:x + 40]
        if len(q) < 12: break
        r = find(new, q, hint, old.n[max(0, x - 30):x])
        if r["how"] in ("exact", "near"):
            b0, _ = new.bytes_of_span(r["a"], r["a"] + 1)
            if tries == 0:                    # 原位置落在两个字之间的标记里（比如一页的开头）：新位置也留同样的余量，但不越过前一个字
                gap = old.st[old.ni[a]] - (pos + DELTA)
                room = b0 - (new.en[new.ni[r["a"] - 1]] if r["a"] > 0 else 0)
                b0 -= max(0, min(gap, room))
            return (b0 - DELTA, "一样的地方" if tries == 0 and r["how"] == "exact" else
                    "那里的字新版改过，对到最像的地方" if tries == 0 else "那里的字新版没有，往后挪了约 %d 个字" % (tries * 40))
    return (None, "那里和它后面约 %d 个字，新版里都没有" % (reach * 40))


def blocks(tk):
    """记号流里每个块：(名字, 开始下标, 结束下标(含那个 '}'))。"""
    out, stack = [], []
    for i, t in enumerate(tk):
        if t[0] == "{": stack.append((t[1], i))
        elif t[0] == "}":
            name, s = stack.pop(); out.append((name, s, i))
    assert not stack, "记录文件的块没配上"
    return out


def isnum(t):
    return t[0] == "U" and isinstance(t[1], str) and t[1].isdigit()


def remap(old_raw, new_raw, tk_r, tk_f):
    """返回 (新的 azw3r 记号, 新的 azw3f 记号, 报告)。传进来的记号表不改。"""
    old, new = Doc(old_raw), Doc(new_raw)
    rep = {"annotations": [], "points": [], "misaligned": [], "old_bytes": len(old_raw), "new_bytes": len(new_raw)}
    starts, ends = set(old.st), set(old.en)        # 旧书里每个字开始 / 结束的字节下标
    tk_r = list(tk_r); drop = []
    for name, s, e in blocks(tk_r):
        if not (name or "").startswith("annotation.personal."): continue
        assert isnum(tk_r[s + 1]) and isnum(tk_r[s + 2]), "%s 的位置不是两个数" % name
        p0, p1 = int(tk_r[s + 1][1]), int(tk_r[s + 2][1])
        kind = name.split(".")[-1]
        item = {"kind": kind, "old": [p0, p1], "old_loc": [p0 // 150 + 1, p1 // 150 + 1]}
        extra = [t[1] for t in tk_r[s + 3:e] if t[0] == "U" and t[1] and not t[1].isdigit() and "￼" not in t[1]]
        if extra: item["note_text"] = extra[-1]
        if p1 > p0:
            # 审查（必须改 2）：划线的两头应该正好落在旧书里某个字的开头和结尾。落不上 = 这份记录文件不是这本旧书的
            # （比如已经迁过一遍了）：记下来，调用方据此拒绝，不能再迁一遍。
            if p0 + DELTA not in starts or p1 + DELTA not in ends: rep["misaligned"].append([p0, p1])
            a, b = old.span_of_bytes(p0 + DELTA, p1 + DELTA)
            item["old_text"] = old.text(a, b) if b > a else ""
            r = find(new, old.n[a:b], a * len(new.n) // max(1, len(old.n)), old.n[max(0, a - 30):a]) if b > a else {"how": "gone", "note": "旧位置上没有字"}
            item["how"] = r["how"]
            for k in ("cover", "note"):
                if k in r: item[k] = r[k]
            if r["how"] != "gone":
                b0, b1 = new.bytes_of_span(r["a"], r["b"])
                item["new"] = [b0 - DELTA, b1 - DELTA]; item["new_text"] = new.text(r["a"], r["b"])
        else:
            np_, why = map_point(old, new, p0)
            item["how"] = "gone" if np_ is None else "point"; item["note"] = why
            if np_ is not None: item["new"] = [np_, np_]
        if "new" in item:
            item["new_loc"] = [item["new"][0] // 150 + 1, item["new"][1] // 150 + 1]
            tk_r[s + 1], tk_r[s + 2] = ("U", str(item["new"][0])), ("U", str(item["new"][1]))
        else:
            drop.append((s, e))
        rep["annotations"].append(item)
    # 去掉新版里没有的：块删掉，它所在那棵树的计数减一
    for s, e in sorted(drop, reverse=True):
        owner = max((b for b in blocks(tk_r) if b[0] == "saved.avl.interval.tree" and b[1] < s and b[2] > e), key=lambda b: b[1])
        c = owner[1] + 1
        assert tk_r[c][0] == "I" and tk_r[c][1] >= 1, "树的计数不对"
        tk_r[c] = ("I", tk_r[c][1] - 1)
        del tk_r[s:e + 1]
    for name, s, e in blocks(tk_r):           # 核对：每棵树的计数 = 里面的块数
        if name == "saved.avl.interval.tree":
            inside = sum(1 for n2, s2, e2 in blocks(tk_r) if s < s2 and e2 < e and (n2 or "").startswith("annotation.personal."))
            assert tk_r[s + 1] == ("I", inside), "树的计数和块数对不上"

    def points(tk, label):
        tk = list(tk)
        for name, s, e in blocks(tk):
            if name in ("fpr", "lpr", "page.history.record"):
                idx = [i for i in range(s + 1, e) if isnum(tk[i])]
                if not idx: continue
                i = idx[0]; p = int(tk[i][1])
                np_, why = map_point(old, new, p, 1 if name == "page.history.record" else 50)
                if np_ is None and name == "page.history.record":      # 翻页历史（"返回"用的）：对不上就指到书的开头，不留一个乱指的位置
                    np_, why = new.first_pos(), why + "；翻页历史指到书的开头"
                rep["points"].append({"file": label, "what": name, "old": p, "old_loc": p // 150 + 1, "new": np_,
                                      "new_loc": None if np_ is None else np_ // 150 + 1, "note": why})
                if np_ is not None: tk[i] = ("U", str(np_))
        return tk
    return points(tk_r, "azw3r"), (points(tk_f, "azw3f") if tk_f is not None else None), rep


def main(argv):
    if len(argv) != 5: print(__doc__); return 3
    old_book, new_book, sdr, out = argv[1:]
    rs, fs = sorted(glob.glob(os.path.join(sdr, "*.azw3r"))), sorted(glob.glob(os.path.join(sdr, "*.azw3f")))
    if len(rs) != 1 or len(fs) > 1: print("旧记录文件夹里要正好一个 .azw3r（找到 %d 个）、至多一个 .azw3f（找到 %d 个）" % (len(rs), len(fs))); return 3
    tk_r = krds.parse(open(rs[0], "rb").read()); tk_f = krds.parse(open(fs[0], "rb").read()) if fs else None
    assert krds.dump(tk_r) == open(rs[0], "rb").read(), "这个记录文件读进来再写出去不一样，不敢改"
    if fs: assert krds.dump(tk_f) == open(fs[0], "rb").read(), "这个进度文件读进来再写出去不一样，不敢改"
    nr, nf, rep = remap(kf8text.rawml(old_book), kf8text.rawml(new_book), tk_r, tk_f)
    if rep["misaligned"]:
        print("这份记录文件里有 %d 条划线的位置不在旧书的字边界上（%s…）：它不是这本旧书的记录（已经迁过了？），不迁。" % (len(rep["misaligned"]), rep["misaligned"][:3])); return 7
    os.makedirs(out, exist_ok=True)
    for src, tk in ((rs[0], nr),) + (((fs[0], nf),) if fs else ()):
        data = krds.dump(tk); assert krds.parse(data) == tk
        open(os.path.join(out, os.path.basename(src)), "wb").write(data)
    json.dump(rep, open(os.path.join(out, "report.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    cnt = collections.Counter(x["how"] for x in rep["annotations"])
    print("划线 / 笔记 / 书签 %d 条：%s" % (len(rep["annotations"]), "、".join("%s %d" % kv for kv in sorted(cnt.items()))))
    for x in rep["annotations"]:
        print("  [%s] #%d-%d → %s  %s" % (x["how"], x["old_loc"][0], x["old_loc"][1], "#%d-%d" % tuple(x["new_loc"]) if "new_loc" in x else "（不放）", x.get("note", "")))
    for x in rep["points"]:
        print("  [%s %s] %d (#%d) → %s  %s" % (x["file"], x["what"], x["old"], x["old_loc"], "%d (#%d)" % (x["new"], x["new_loc"]) if x["new"] is not None else "不动", x["note"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
