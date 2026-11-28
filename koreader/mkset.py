#!/usr/bin/env python3
"""步骤 608：在 KOReader 自己写出的 settings.reader.lua 上改若干项，生成新文件。用法：mkset.py 旧文件 新文件"""
import re, sys
src, dst = sys.argv[1], sys.argv[2]
L = open(src, encoding="utf-8").read().split("\n")
TOP = {  # 顶层：键 → Lua 值（单行）
    "home_dir": '"/mnt/us/documents/NAS"', "lastdir": '"/mnt/us/documents/NAS"', "lock_home_folder": "true",
    "start_with": '"filemanager"', "filemanagermenu_tab_index": "1",
    "cre_font": '"LXGW WenKai"', "copt_font_size": "24", "copt_line_spacing": "130",
    "copt_h_page_margins": "{ [1] = 25, [2] = 25, }", "copt_t_page_margin": "20", "copt_b_page_margin": "15",
    "text_lang_default": '"zh-CN"',
}
FOOT = {  # 阅读页底栏：一行小字 + 细进度条
    "all_at_once": "true", "time": "false", "battery": "false", "pages_left": "false", "book_time_to_read": "false",
    "page_progress": "true", "chapter_time_to_read": "true", "percentage": "true",
    "progress_style_thin": "true", "progress_bar_position": '"alongside"', "toc_markers": "true",
    "item_prefix": '"compact_items"', "items_separator": '"dot"', "text_font_size": "12", "hide_empty_generators": "true",
}
PLUG_OFF = ["vocabbuilder"]
PLUG_ON = ["kosync", "opds"]      # NAS 上已有进度同步服务和书库 OPDS（步骤 554），留着
out = []; block = None; seen_top = set(); seen_foot = set()
for line in L:
    m = re.match(r'^    \["([^"]+)"\] = (.*)$', line)
    if m and block is None:
        k, v = m.group(1), m.group(2)
        if v == "{":
            block = k
            if k in TOP: seen_top.add(k)          # 已经是多行的表（KOReader 自己重写过）：保留原样
        if k in TOP and v != "{": line = '    ["%s"] = %s,' % (k, TOP[k]); seen_top.add(k)
        elif k == "lastfile": continue
        out.append(line); continue
    if block is not None:
        if line == "    },":
            if block == "footer":
                for k in sorted(set(FOOT) - seen_foot): out.append('        ["%s"] = %s,' % (k, FOOT[k]))
            if block == "plugins_disabled":
                have = {re.match(r'^        \["([^"]+)"\]', x).group(1) for x in out if re.match(r'^        \["([^"]+)"\] = true,$', x)}
                for k in PLUG_OFF:
                    if k not in have: out.append('        ["%s"] = true,' % k)
            block = None; out.append(line); continue
        m2 = re.match(r'^        \["([^"]+)"\] = (.*),$', line)
        if block == "plugins_disabled" and m2 and m2.group(1) in PLUG_ON: continue
        if block == "footer" and m2 and m2.group(1) in FOOT:
            line = '        ["%s"] = %s,' % (m2.group(1), FOOT[m2.group(1)]); seen_foot.add(m2.group(1))
        out.append(line); continue
    if line == "}":
        for k in sorted(set(TOP) - seen_top): out.append('    ["%s"] = %s,' % (k, TOP[k]))
    out.append(line)
open(dst, "w", encoding="utf-8").write("\n".join(out))
print("顶层改了", sorted(seen_top), "新增", sorted(set(TOP) - seen_top), "底栏改了", len(seen_foot), "新增", sorted(set(FOOT) - seen_foot))
