#!/usr/bin/env python3
"""步骤 593 的闸：迁移报告要和审过的一致——找不到的最多一条，而且必须是《妈妈的一封信》里那句；读到的位置必须对上。"""
import json, sys
r = json.load(open(sys.argv[1], encoding="utf-8")); bad = []
gone = [a for a in r["annotations"] if a["how"] == "gone"]
for a in gone:
    if "那天早晨在联副上" not in a.get("old_text", ""): bad.append("新版里找不到：#%d %s" % (a["old_loc"][0], a.get("old_text", "")[:30]))
if len(gone) > 1: bad.append("找不到的有 %d 条" % len(gone))
for p in r["points"]:
    if p["what"] in ("lpr", "fpr") and p["new"] is None: bad.append("读到的位置对不上：%s %d" % (p["what"], p["old"]))
if r.get("misaligned"): bad.append("位置不在字边界上")
print("闸：" + ("通过（%d 条划线 / 笔记，其中找不到 %d 条）" % (len(r["annotations"]), len(gone)) if not bad else "不通过：" + "；".join(bad)))
sys.exit(1 if bad else 0)
