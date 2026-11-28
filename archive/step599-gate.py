#!/usr/bin/env python3
"""步骤 599 的闸：从典藏版换到补全版，文字只多不少，所以每一条划线都必须迁成（不许有找不到的、只剩一半的），读到的位置必须对上。"""
import json, sys
r = json.load(open(sys.argv[1], encoding="utf-8")); bad = []
for a in r["annotations"]:
    if a["how"] not in ("exact", "near", "point"): bad.append("没迁成：%s %s" % (a["how"], (a.get("old_text") or "")[:30]))
for p in r["points"]:
    if p["what"] in ("lpr", "fpr") and p["new"] is None: bad.append("读到的位置对不上：%s %d" % (p["what"], p["old"]))
if r.get("misaligned") or r.get("misaligned_orig"): bad.append("位置不在字边界上")
print("闸：" + ("通过（%d 条划线；补回 %d 处：%s）" % (len(r["annotations"]), len(r.get("restored", [])), "、".join(x["what"] for x in r.get("restored", []))) if not bad else "不通过：" + "；".join(bad)))
sys.exit(1 if bad else 0)
