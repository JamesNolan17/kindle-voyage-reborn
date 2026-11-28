#!/usr/bin/env python3
"""第二次换正文时用（步骤 599）：书已经从"原版"换成过"一版"，划线迁过一次，其中有的没迁成（一版里没有那段字）或只迁了一部分；
现在"二版"把那些字补回来了。把 Kindle 上一版现在的记录文件迁到二版，同时把上次没迁成 / 只迁了一部分的划线，按原版的记录补回来。

用法：remap_restore.py 一版.azw3 二版.azw3 一版现在的记录文件夹 输出文件夹 原版.azw3 原版的记录文件夹 上次装到一版上的记录文件夹
  输出文件夹里：新的 *.azw3r / *.azw3f（文件名和"一版现在的记录"相同）、report.json（合并后的结果）、
               report-archive.json（原版 → 二版的对照，给划线档案 `--move` 用：档案里记的是原版的位置号）

规则：
  · 以一版现在的记录为底（用户换书之后新划的、读到的位置，都在这里）：逐条迁到二版（remap_sidecar 的办法）。
  · 原版的每条划线也迁到二版（一字不差或改了几个字的才算数），按"划线的创建时间"和底子里的对上号：
      - 底子里有同一条：位置以"原版 → 二版"的为准（上次只迁了一部分的，这次变回整句）；
      - 底子里没有，而且上次装到一版上的记录里也没有（= 上次没迁成，不是用户后来自己删的）：补一条回去；
      - 底子里没有，但上次装上去的记录里有（= 用户在一版里自己删掉了）：不补。
退出码：0 = 做完；3 = 输入有问题；7 = 记录文件和书对不上（位置不在字边界上），什么都没写。"""
import glob, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kf8text, krds, remap_sidecar as R

HL = "annotation.personal.highlight"


def hl_blocks(tk):
    """记号流里每条划线：(创建时间, 开始下标, 结束下标)。"""
    out = []
    for name, s, e in R.blocks(tk):
        if name == HL and tk[s + 3][0] == "L": out.append((tk[s + 3][1], s, e))
    return out


def merge(v1_raw, v2_raw, cur_r, cur_f, orig_raw, orig_r, inst_r):
    """返回 (新 azw3r 记号, 新 azw3f 记号, 合并报告, 原版→二版的报告)。"""
    nr, nf, rep = R.remap(v1_raw, v2_raw, cur_r, cur_f)                       # 底子：一版 → 二版
    _, _, rep_o = R.remap(orig_raw, v2_raw, orig_r, None)                     # 原版 → 二版
    rep["restored"] = []; rep["misaligned_orig"] = rep_o["misaligned"]
    if rep["misaligned"] or rep_o["misaligned"]: return nr, nf, rep, rep_o
    # 原版的划线块和它的报告条目按顺序一一对应（remap 就是按这个顺序走的）
    ann_o = [(name, s, e) for name, s, e in R.blocks(orig_r) if (name or "").startswith("annotation.personal.")]
    assert len(ann_o) == len(rep_o["annotations"]), "原版的块数和报告条数对不上"
    base = {c: (s, e) for c, s, e in hl_blocks(nr)}
    was_installed = set(c for c, _, _ in hl_blocks(inst_r))
    # 底子里每条划线在报告里的条目（同样按顺序）
    ann_b = [(name, s, e) for name, s, e in R.blocks(cur_r) if (name or "").startswith("annotation.personal.")]
    idx_b = {cur_r[s + 3][1]: i for i, (name, s, e) in enumerate(ann_b) if name == HL and cur_r[s + 3][0] == "L"}
    add = []
    for (name, s, e), a in zip(ann_o, rep_o["annotations"]):
        if name != HL or a["how"] not in ("exact", "near"): continue
        c = orig_r[s + 3][1]
        if c in base:
            bs, be = base[c]
            if [int(nr[bs + 1][1]), int(nr[bs + 2][1])] != a["new"]:
                item = rep["annotations"][idx_b[c]]
                rep["restored"].append({"what": "整句", "ctime": c, "from": item.get("new"), "to": a["new"], "text": a["new_text"], "old_loc": a["old_loc"]})
                nr[bs + 1], nr[bs + 2] = ("U", str(a["new"][0])), ("U", str(a["new"][1]))
                item.update({"how": a["how"], "new": a["new"], "new_loc": a["new_loc"], "new_text": a["new_text"], "note": "按原版的划线补回整句"})
        elif c not in was_installed:
            blk = list(orig_r[s:e + 1]); blk[1], blk[2] = ("U", str(a["new"][0])), ("U", str(a["new"][1]))
            add.append(blk)
            rep["restored"].append({"what": "补回", "ctime": c, "to": a["new"], "text": a["new_text"], "old_loc": a["old_loc"]})
            rep["annotations"].append({"kind": "highlight", "old": a["old"], "old_loc": a["old_loc"], "old_text": a["old_text"], "how": a["how"], "new": a["new"],
                                       "new_loc": a["new_loc"], "new_text": a["new_text"], "note": "上次没迁成，这次按原版补回"})
    if add:
        trees = [(s, e) for name, s, e in R.blocks(nr) if name == "saved.avl.interval.tree" and any(s < s2 and e2 < e for n2, s2, e2 in R.blocks(nr) if n2 == HL)]
        if not trees:      # 底子里一条划线都没有：找一棵空树放不下类型信息，不硬造
            raise ValueError("一版现在的记录里没有划线的树，补不回去")
        s, e = trees[0]
        assert nr[s + 1][0] == "I"
        nr[s + 1] = ("I", nr[s + 1][1] + len(add))
        for blk in add: nr[e:e] = blk; e += len(blk)
    for name, s, e in R.blocks(nr):           # 核对：每棵树的计数 = 里面的块数
        if name == "saved.avl.interval.tree":
            inside = sum(1 for n2, s2, e2 in R.blocks(nr) if s < s2 and e2 < e and (n2 or "").startswith("annotation.personal."))
            assert nr[s + 1] == ("I", inside), "树的计数和块数对不上"
    return nr, nf, rep, rep_o


def one(folder, ext):
    fs = sorted(glob.glob(os.path.join(folder, "*." + ext)))
    if len(fs) != 1: raise SystemExit("%s 里要正好一个 .%s（找到 %d 个）" % (folder, ext, len(fs)))
    return fs[0]


def main(argv):
    if len(argv) != 8: print(__doc__); return 3
    v1, v2, cur, out, orig, origdir, instdir = argv[1:]
    rfile, ffile = one(cur, "azw3r"), one(cur, "azw3f")
    cur_r, cur_f = krds.parse(open(rfile, "rb").read()), krds.parse(open(ffile, "rb").read())
    assert krds.dump(cur_r) == open(rfile, "rb").read() and krds.dump(cur_f) == open(ffile, "rb").read(), "记录文件读进来再写出去不一样，不敢改"
    orig_r, inst_r = krds.parse(open(one(origdir, "azw3r"), "rb").read()), krds.parse(open(one(instdir, "azw3r"), "rb").read())
    nr, nf, rep, rep_o = merge(kf8text.rawml(v1), kf8text.rawml(v2), cur_r, cur_f, kf8text.rawml(orig), orig_r, inst_r)
    if rep["misaligned"] or rep["misaligned_orig"]:
        print("记录文件和书对不上（位置不在字边界上：一版 %d 条、原版 %d 条），不迁。" % (len(rep["misaligned"]), len(rep["misaligned_orig"]))); return 7
    os.makedirs(out, exist_ok=True)
    for src, tk in ((rfile, nr), (ffile, nf)):
        data = krds.dump(tk); assert krds.parse(data) == tk
        open(os.path.join(out, os.path.basename(src)), "wb").write(data)
    json.dump(rep, open(os.path.join(out, "report.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    json.dump(rep_o, open(os.path.join(out, "report-archive.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("划线 %d 条：" % len(rep["annotations"]))
    for x in rep["annotations"]:
        print("  [%s] → %s  %s" % (x["how"], "#%d-%d" % tuple(x["new_loc"]) if "new_loc" in x else "（不放）", x.get("note", "")))
    for x in rep["restored"]: print("  ★ %s：%s" % (x["what"], x["text"][:40]))
    for x in rep["points"]:
        print("  [%s %s] %d → %s  %s" % (x["file"], x["what"], x["old"], x["new"] if x["new"] is not None else "不动", x["note"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
