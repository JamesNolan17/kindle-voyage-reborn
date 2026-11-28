#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
check_menu_ids.py —— KOReader 自定义菜单排列（reader_menu_order.lua /
filemanager_menu_order.lua）的静态检查。只用标准库，不需要 Lua 解释器。

用法：
    python3 -I check_menu_ids.py [--ko KOReader源码目录] [--pt projecttitle.koplugin目录]
                                 [--dir 两个自定义文件所在目录]

做的事：
  1. 语法：用一个只认“return { 键 = { "字符串", ... }, ... }”这种子集的严格解析器
     读两个自定义文件；出现子集以外的任何东西都算错误（文件本来就只该有这些）。
  2. 取“已知 id 全集”：
       - 默认排列文件 frontend/ui/elements/{reader,filemanager}_menu_order.lua 里的全部 id；
       - 源码里注册的菜单项（menu_items.xxx = / common_settings.xxx = / common_info.xxx = /
         exit_settings.xxx =），范围是 frontend/ + plugins/*.koplugin + projecttitle。
  3. 报告：
       (a) 引用了但哪儿都不存在的 id；
       (b) 默认排列里有、但既没排进任何菜单也没进 KOMenu:disabled 的 id；
           以及“源码注册了、默认排列却没列”的 id（它们同样需要安置）；
       (c) 同一个 id 出现两次（含重复的键）；
       (d) 结构检查：容器必须是程序里已有的项、嵌套用的容器要有文字、
           默认容器是否都被重写、sorting_hint 的落点是否还在等；
       (e) 按 frontend/ui/menusorter.lua 的算法在 Python 里模拟一遍合并和排序，
           打印最终菜单树、孤儿项（NEW:）、会导致崩溃的情况。
           模拟两次：一次用“Kindle Voyage + 当前启用插件”的估计模型，
           一次用“所有 id 都存在”的压力模型（将来启用别的插件也不该出孤儿）。
退出码：有错误为 1，否则为 0。
"""
import argparse
import os
import random
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SEP = "----------------------------"
MB = "KOMenu:menu_buttons"
DIS = "KOMenu:disabled"
PER_PAGE = 10  # touchmenu.lua:471 max_per_page_default

# 设备上启用的插件（任务给定）。其余自带插件都停用。
ENABLED_PLUGINS = {
    "autostandby", "autosuspend", "exporter", "gestures", "kosync",
    "opds", "profiles", "statistics", "projecttitle",
}

# 插件只在某一种界面里注册菜单的情况（依据见注释）。
# 另外：main.lua 里写了 is_doc_only = true 的插件由 scan_sources() 自动判为只在看书界面
# （frontend/apps/filemanager/filemanager.lua:419 书架页不加载这类插件），
# 本版本里是 kosync、autoturn、coverimage、perceptionexpander。
PLUGIN_CONTEXTS = {
    "opds": {"fm"},              # plugins/opds.koplugin/main.lua:74 if not self.ui.document
    "projecttitle": {"fm"},      # projecttitle.koplugin/main.lua:204 if not self.ui.document
    "coverbrowser": {"fm"},      # plugins/coverbrowser.koplugin/main.lua:77（已停用，被 projecttitle 取代）
}

# 估计模型：在 Kindle Voyage（触屏、有翻页键、有前光）上不会出现的 id 及原因。
# 这只影响“设备上大概长什么样”的那棵树，不影响 (a)(b)(c) 的结论。
ABSENT_ON_VOYAGE = {
    "start_bq": "仅 Cervantes",
    "mass_storage_settings": "canToggleMassStorage = no",
    "mass_storage_actions": "canToggleMassStorage = no",
    "charging_led": "canToggleChargingLED = no",
    "file_ext_assoc": "canAssociateFileExtensions = no",
    "ignore_sleepcover": "仅 Kobo",
    "ignore_open_sleepcover": "仅 Kobo",
    "pageturn_power": "仅 Kobo",
    "color_rendering": "非彩屏",
    "fullscreen": "isAlwaysFullscreen() 为真",
    "screen_timeout": "仅 Android",
    "android_volume_keys": "仅 Android",
    "android_haptic_feedback": "仅 Android",
    "android_back_button": "仅 Android",
    "ignore_battery_optimizations": "仅 Android",
    "backspace_as_back": "没有实体键盘",
    "network_dismiss_scan": "hasWifiManager = no",
    "poweroff": "canPowerOff = no",
    "reboot": "canReboot = no",
    "autoshutdown": "canPowerOff = no",
    "autostandby": "autostandby 插件只在 PocketBook 上生效；canStandby = no",
    "toggle_bookmark": "仅非触屏设备",
    "start_content_selection": "仅非触屏设备",
    "typesetfootnotes": "仅非触屏设备",
    "plus_menu": "仅非触屏设备",
    "language_support": "没有启用任何语言支持插件时不出现",
}
# 取决于打开的文档类型，树里用 * 标出
DOC_DEPENDENT = {
    "change_font": "仅 EPUB 等可重排文档",
    "set_render_style": "仅可重排文档",
    "style_tweaks": "仅可重排文档",
    "typography": "仅可重排文档",
    "partial_rerendering": "仅可重排文档",
    "page_map": "仅可重排文档",
    "toc_alt_toc": "仅可重排文档",
    "hide_nonlinear_flows": "仅含非线性章节的文档",
    "bookmark_browsing_mode": "仅 PDF 等固定版式文档",
    "panel_zoom_options": "仅 PDF 等固定版式文档",
    "djvu_render_mode": "仅 DjVu",
}


# --------------------------------------------------------------------------
# 一、严格的 Lua 表子集解析器
# --------------------------------------------------------------------------
class LuaSubsetError(Exception):
    pass


def tokenize(text, start=0):
    """产出 (类型, 值, 行号)。类型：name / str / punct。"""
    i = start
    n = len(text)
    line = text.count("\n", 0, start) + 1
    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            i += 1
        elif c in " \t\r":
            i += 1
        elif text.startswith("--", i):
            m = re.match(r"--\[(=*)\[", text[i:])
            if m:
                close = "]" + m.group(1) + "]"
                j = text.find(close, i + m.end())
                if j < 0:
                    raise LuaSubsetError("第 %d 行：块注释没有结束" % line)
                line += text.count("\n", i, j)
                i = j + len(close)
            else:
                j = text.find("\n", i)
                i = n if j < 0 else j
        elif c in "\"'":
            j = i + 1
            buf = []
            while True:
                if j >= n or text[j] == "\n":
                    raise LuaSubsetError("第 %d 行：字符串没有结束" % line)
                if text[j] == "\\":
                    raise LuaSubsetError("第 %d 行：字符串里有反斜杠转义（子集不允许）" % line)
                if text[j] == c:
                    break
                buf.append(text[j])
                j += 1
            yield ("str", "".join(buf), line)
            i = j + 1
        elif c in "{}[]=,;":
            yield ("punct", c, line)
            i += 1
        elif c.isalpha() and c.isascii() or c == "_":
            m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", text[i:])
            yield ("name", m.group(0), line)
            i += m.end()
        else:
            raise LuaSubsetError("第 %d 行：出现子集以外的字符 %r" % (line, c))


class TableParser:
    """table := '{' { key '=' '{' { 字符串 } '}' } '}'"""

    def __init__(self, tokens):
        self.toks = tokens
        self.cur = None
        self.advance()

    def advance(self):
        self.cur = next(self.toks, ("eof", None, -1))

    def expect(self, kind, value=None):
        k, v, ln = self.cur
        if k != kind or (value is not None and v != value):
            raise LuaSubsetError("第 %s 行：期望 %s %s，实际是 %s %r"
                                 % (ln, kind, value or "", k, v))
        self.advance()
        return v, ln

    def at(self, kind, value=None):
        return self.cur[0] == kind and (value is None or self.cur[1] == value)

    def parse_order_table(self):
        """返回 [(键, 行号, [(子项, 行号), ...]), ...]"""
        fields = []
        self.expect("punct", "{")
        while not self.at("punct", "}"):
            if self.at("punct", "["):
                self.advance()
                key, ln = self.expect("str")
                self.expect("punct", "]")
            else:
                key, ln = self.expect("name")
            self.expect("punct", "=")
            fields.append((key, ln, self.parse_string_list()))
            if self.at("punct", ",") or self.at("punct", ";"):
                self.advance()
            elif not self.at("punct", "}"):
                raise LuaSubsetError("第 %s 行：两个键之间缺逗号" % self.cur[2])
        self.expect("punct", "}")
        return fields

    def parse_string_list(self):
        items = []
        self.expect("punct", "{")
        while not self.at("punct", "}"):
            items.append(self.expect("str"))
            if self.at("punct", ",") or self.at("punct", ";"):
                self.advance()
            elif not self.at("punct", "}"):
                raise LuaSubsetError("第 %s 行：两个字符串之间缺逗号" % self.cur[2])
        self.expect("punct", "}")
        return items


def parse_user_file(path):
    """自定义文件必须严格是：注释 + return { ... } + 注释。"""
    with open(path, "rb") as f:
        raw = f.read()
    if raw.startswith(b"\xef\xbb\xbf"):
        raise LuaSubsetError("文件开头有 BOM，LuaJIT 的 dofile 可能不认")
    text = raw.decode("utf-8")
    p = TableParser(tokenize(text))
    p.expect("name", "return")
    fields = p.parse_order_table()
    if not p.at("eof"):
        raise LuaSubsetError("第 %s 行：return {...} 后面还有内容" % p.cur[2])
    return fields


def parse_default_file(path):
    """默认文件形如：local order = { ... }  if ... end  return order。只取那张表。"""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    m = re.search(r"local\s+order\s*=\s*", text)
    if not m:
        raise LuaSubsetError("%s 里找不到 local order =" % path)
    p = TableParser(tokenize(text, m.end()))
    return p.parse_order_table()


def fields_to_order(fields):
    """[(键, 行, [(子, 行)])] -> {键: [子...]}（后写的键覆盖先写的，和 Lua 一样）"""
    return {k: [c for c, _ in children] for k, _, children in fields}


# --------------------------------------------------------------------------
# 二、扫描源码里注册的菜单项
# --------------------------------------------------------------------------
REG_RE = re.compile(
    r"(?<![\w.])(?:self\.)?(menu_items|common_settings|common_info|exit_settings)"
    r"(?:\.([A-Za-z_][A-Za-z0-9_]*)|\[\"([^\"]+)\"\])\s*=(?!=)\s*(\S*)")
TAB_RE = re.compile(r"^ {8}([a-z_]+) = \{\s*\n\s+icon = \"([^\"]+)\"", re.M)


def strip_lua_comments(text):
    """去掉块注释和整行注释，保持行号不变。"""
    def blank(m):
        return re.sub(r"[^\n]", " ", m.group(0))
    text = re.sub(r"--\[(=*)\[.*?\]\1\]", blank, text, flags=re.S)
    text = re.sub(r"(?m)^[ \t]*--.*$", blank, text)
    return text


def file_contexts(rel, plugin):
    """这个源文件注册的菜单项出现在哪种界面：reader / fm。"""
    if plugin:
        return set(PLUGIN_CONTEXTS.get(plugin, {"reader", "fm"}))
    base = os.path.basename(rel)
    if base == "readermenu.lua":
        return {"reader"}
    if base == "filemanagermenu.lua":
        return {"fm"}
    # frontend/apps/filemanager/filemanager.lua:411-413 在书架页也注册这三个模块
    if base in ("readerdictionary.lua", "readerwikipedia.lua", "readerdevicestatus.lua"):
        return {"reader", "fm"}
    if "apps/reader/modules/" in rel:
        return {"reader"}
    if base == "filemanagerfilesearcher.lua":   # :28 if not self.ui.document
        return {"fm"}
    if base == "filemanagerbookinfo.lua":       # :56 if self.document
        return {"reader"}
    return {"reader", "fm"}


def scan_file(path, rel, plugin, registry):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = strip_lua_comments(f.read())
    except OSError:
        return
    ctx = file_contexts(rel, plugin)
    for m in REG_RE.finditer(text):
        ident = m.group(2) or m.group(3)
        rhs = m.group(4)
        if rhs.startswith("nil") or ident == MB:
            continue
        # 形如 exit_settings.exit_menu = exit_settings.exit 的改名（仅在不能重启的设备上发生），
        # 不是新的注册点
        if re.match(r"(menu_items|common_settings|common_info|exit_settings)\.", rhs):
            continue
        line = text.count("\n", 0, m.start()) + 1
        head = text[m.end():].split("\n", 4)[:4]   # 本行余下部分 + 后三行
        head_txt = "\n".join(head)
        # 只有“= {”这种就地写出的表，后面几行才是它自己的字段；
        # “= dofile(...)”“= self:getXxx()”这类看不到内容，文字未知
        inline = rhs.startswith("{")
        if not inline:
            head_txt = ""
        label = None
        lm = re.search(r"(?m)^\s*text\s*=\s*(?:T\()?_\(\"([^\"]*)\"", head_txt)
        if lm:
            label = lm.group(1)
        entry = {
            "id": ident,
            "src": "%s:%d" % (rel, line),
            "plugin": plugin,
            "ctx": ctx,
            "inline_table": inline,
            "label": label,
            "has_text": bool(re.search(r"(?m)^\s*text\s*=", head_txt)),
            "has_text_func": bool(re.search(r"(?m)^\s*text_func\s*=", head_txt)),
            "icon": (re.search(r"(?m)^\s*icon\s*=\s*\"([^\"]+)\"", head_txt) or [None, None])[1],
            "hint": (re.search(r"sorting_hint\s*=\s*\(?\"([^\"]+)\"", head_txt) or [None, None])[1],
        }
        registry.setdefault(ident, []).append(entry)


def scan_sources(ko, pt):
    registry = {}
    tabs = {"reader": {}, "fm": {}}
    for root, _dirs, files in os.walk(os.path.join(ko, "frontend")):
        for fn in sorted(files):
            if fn.endswith(".lua"):
                p = os.path.join(root, fn)
                scan_file(p, os.path.relpath(p, ko), None, registry)
    plug_dir = os.path.join(ko, "plugins")
    if os.path.isdir(plug_dir):
        for d in sorted(os.listdir(plug_dir)):
            if d.endswith(".koplugin"):
                name = d[:-len(".koplugin")]
                try:
                    with open(os.path.join(plug_dir, d, "main.lua"), encoding="utf-8",
                              errors="replace") as f:
                        if re.search(r"is_doc_only\s*=\s*true", strip_lua_comments(f.read())):
                            PLUGIN_CONTEXTS.setdefault(name, {"reader"})
                except OSError:
                    pass
                for root, _dirs, files in os.walk(os.path.join(plug_dir, d)):
                    for fn in sorted(files):
                        if fn.endswith(".lua"):
                            p = os.path.join(root, fn)
                            scan_file(p, os.path.relpath(p, ko), name, registry)
    if pt and os.path.isdir(pt):
        for fn in sorted(os.listdir(pt)):
            if fn.endswith(".lua"):
                scan_file(os.path.join(pt, fn), "projecttitle.koplugin/" + fn,
                          "projecttitle", registry)
    for ctx, rel in (("reader", "frontend/apps/reader/modules/readermenu.lua"),
                     ("fm", "frontend/apps/filemanager/filemanagermenu.lua")):
        with open(os.path.join(ko, rel), encoding="utf-8") as f:
            text = f.read()
        for m in TAB_RE.finditer(text):
            line = text.count("\n", 0, m.start()) + 1
            tabs[ctx][m.group(1)] = (m.group(2), "%s:%d" % (rel, line))
    return registry, tabs


def plugin_enabled(name):
    return name is None or name in ENABLED_PLUGINS or name.lower() in ENABLED_PLUGINS


def build_models(registry, tabs, ctx, default_order):
    """返回 (设备估计模型, 压力模型)。模型：id -> {text, hint, tab, label, note}"""
    device, stress = {}, {}
    for ident, (icon, _src) in tabs[ctx].items():
        node = {"text": None, "hint": None, "tab": True, "label": "[图标 %s]" % icon}
        device[ident] = dict(node)
        stress[ident] = dict(node)
    for ident, entries in registry.items():
        for e in entries:
            if e["icon"] and not e["has_text"]:      # plus_menu：也是只有图标的标签页
                node = {"text": None, "hint": e["hint"], "tab": True,
                        "label": "[图标 %s]" % e["icon"]}
            else:
                node = {"text": e["label"] or ident, "hint": e["hint"], "tab": False,
                        "label": e["label"]}
            if ctx not in e["ctx"]:
                continue
            # 压力模型：本界面里不管哪个插件、哪种设备、哪种文档，全算存在
            if ident not in stress or (e["hint"] and not stress[ident].get("hint")):
                if not (ident in stress and stress[ident]["tab"]):
                    stress[ident] = dict(node)
            if plugin_enabled(e["plugin"]) and ident not in ABSENT_ON_VOYAGE:
                if ident not in device:
                    device[ident] = dict(node)
    # 默认排列里列了、源码扫描没扫到注册点的 id：压力模型里也当它存在
    for key, children in default_order.items():
        for ident in [key] + children:
            if ident not in (SEP, MB, DIS) and ident not in stress:
                stress[ident] = {"text": ident, "hint": None, "tab": False, "label": None}
    return device, stress


# --------------------------------------------------------------------------
# 三、MenuSorter:sort 的 Python 移植（frontend/ui/menusorter.lua:48-188）
# --------------------------------------------------------------------------
def find_by_id(root, needle):
    """menusorter.lua:194-220"""
    items = list(root["array"])
    i = 0
    while i < len(items):
        v = items[i]
        if v.get("id") == needle:
            return v
        sub = v.get("sub") or v
        for child in sub.get("array", []):
            if child.get("id"):
                items.append(child)
        i += 1
    return None


def simulate(order, model, key_order=None):
    problems = []        # 会坏事的
    notes = []           # 仅提示
    item_table = {k: {"text": v["text"], "hint": v["hint"], "tab": v["tab"],
                      "label": v.get("label"), "array": []} for k, v in model.items()}
    item_table[MB] = {"text": None, "hint": None, "tab": False, "array": []}
    menu_table = {}
    sub_menus = []
    keys = list(order.keys()) if key_order is None else key_order
    for oid in keys:                                   # :52
        olist = order[oid]
        if oid in item_table:                          # :54
            node = item_table[oid]
            menu_table[oid] = node
            node["id"] = oid
            tmp = []
            for cid in olist:                          # :58
                if cid in item_table and cid in order:     # :60 子菜单占位
                    sub_menus.append(cid)
                    tmp.append({"id": cid, "placeholder": True, "array": []})
                elif cid == SEP:                       # :67
                    tmp.append(None)
                elif cid in item_table:                # :70
                    it = item_table.pop(cid)           # :74
                    it["id"] = cid
                    tmp.append(it)
            for v in tmp:                              # :83-100 压缩并处理分隔线
                if v is None:
                    if node["array"]:
                        node["array"][-1]["separator"] = True
                else:
                    node["array"].append(v)
        elif oid not in (DIS, "plus_menu"):            # :102
            notes.append("menu id not found（容器 %s 在设备上不存在，它的子项会变成孤儿）" % oid)
    changed = True
    while changed:                                     # :114-134
        changed = False
        for sm in sub_menus:
            if sm in menu_table:
                pos = find_by_id(menu_table[MB], sm)
                if pos is not None:
                    changed = True
                    content = menu_table[sm]
                    pos["text"] = content.get("text")
                    pos["label"] = content.get("label")
                    pos["tab"] = content.get("tab")
                    pos["sub"] = content
                    pos["placeholder"] = False
                    del menu_table[sm]
                    item_table.pop(sm, None)
    tabs = []
    for ph in menu_table[MB]["array"]:                 # :138-147
        if ph.get("sub") is not None:
            tabs.append(ph["sub"])
        else:
            problems.append("顶层标签页 %s 不是容器，被丢弃" % ph.get("id"))
    root = {"array": tabs}
    for d in order.get(DIS, []):                       # :149-156
        item_table.pop(d, None)
    item_table.pop(MB, None)                           # :159
    orphans = []      # 没有 sorting_hint：带 NEW: 前缀进第一个标签页
    hinted = []       # 有 sorting_hint：自动挂到指定菜单末尾（默认排列下也是这样）
    for k in sorted(item_table):                       # :162
        v = item_table[k]
        hint = v.get("hint")
        v["id"] = k
        if v.get("text"):
            v["orphan"] = True
            if v["array"]:
                v["sub"] = {"array": list(v["array"])}
        if hint:                                       # :179-182
            target = find_by_id(root, hint)
            if target is None:
                problems.append("孤儿项 %s 的 sorting_hint=%s 在菜单里找不到 → "
                                "menusorter.lua:181 对 nil 取下标，打开菜单时崩溃" % (k, hint))
                continue
            (target.get("sub") or target)["array"].append(v)
            hinted.append((k, hint))
        else:
            if not tabs:
                problems.append("没有任何标签页，孤儿项 %s 无处可放 → 崩溃" % k)
                continue
            tabs[0]["array"].append(v)                 # :184
            if v.get("text"):
                orphans.append((k, "以“NEW: ”开头出现在第一个标签页末尾"))
            else:
                problems.append("孤儿项 %s 没有文字（是个标签页），会被塞进第一个标签页" % k)

    def walk(node, path):                              # 找没解析成功的占位
        if node["array"] and node["array"][-1].get("separator"):
            notes.append("%s 的最后一项后面带分隔线（只是不好看）" % " > ".join(path))
        for ch in node["array"]:
            if ch.get("placeholder"):
                problems.append("容器 %s 在 %s 下只剩空壳（没有文字、点不开）"
                                % (ch["id"], " > ".join(path)))
            if ch.get("sub"):
                if ch.get("tab") and path:
                    problems.append("标签页 %s 被嵌套进 %s，它没有文字" % (ch["id"], " > ".join(path)))
                walk(ch["sub"], path + [ch["id"]])
    for t in tabs:
        walk(t, [t.get("id", "?")])
    return tabs, orphans, hinted, problems, notes


def tree_signature(tabs):
    def sig(node):
        out = []
        for ch in node["array"]:
            out.append((ch.get("id"), bool(ch.get("separator")),
                        tuple(sig(ch["sub"])) if ch.get("sub") else None))
        return out
    return [(t.get("id"), sig(t)) for t in tabs]


def count_entries(node):
    return len(node["array"])


def print_tree(tabs, out):
    def fmt(ch):
        label = ch.get("label")
        s = ch.get("id") or "?"
        if label and label != s:
            s += "  「%s」" % label
        if ch.get("orphan"):
            s = "NEW: " + s
        if ch.get("id") in DOC_DEPENDENT:
            s += "  *"
        return s

    def walk(node, indent):
        for ch in node["array"]:
            if ch.get("sub") is not None:
                n = count_entries(ch["sub"])
                pages = (n + PER_PAGE - 1) // PER_PAGE
                extra = "（%d 项" % n + ("，%d 页" % pages if pages > 1 else "") + "）"
                out.append("%s▸ %s  %s" % (indent, fmt(ch), extra))
                walk(ch["sub"], indent + "    ")
            else:
                out.append("%s- %s" % (indent, fmt(ch)))
            if ch.get("separator"):
                out.append("%s  ────" % indent)

    for i, t in enumerate(tabs, 1):
        out.append("标签页 %d：%s  %s（%d 项）"
                   % (i, t.get("id"), t.get("label") or "", count_entries(t)))
        walk(t, "    ")


# --------------------------------------------------------------------------
# 四、检查主体
# --------------------------------------------------------------------------
def check_one(ctx, title, user_path, default_path, registry, tabs, out):
    errors = 0
    out.append("=" * 72)
    out.append("%s：%s" % (title, os.path.basename(user_path)))
    out.append("=" * 72)

    # 1. 语法
    try:
        fields = parse_user_file(user_path)
    except (LuaSubsetError, UnicodeDecodeError, OSError) as e:
        out.append("[语法] 错误：%s" % e)
        return 1
    out.append("[语法] 通过：严格子集解析成功，共 %d 个键、%d 个条目（含分隔线）。"
               % (len(fields), sum(len(c) for _, _, c in fields)))
    default_fields = parse_default_file(default_path)
    default_order = fields_to_order(default_fields)
    user_order = fields_to_order(fields)

    default_ids = set()
    for k, children in default_order.items():
        default_ids.add(k)
        default_ids.update(children)
    default_ids -= {SEP, MB, DIS}
    other_default = set()
    for other in ("reader_menu_order.lua", "filemanager_menu_order.lua"):
        o = fields_to_order(parse_default_file(os.path.join(os.path.dirname(default_path), other)))
        for k, children in o.items():
            other_default.add(k)
            other_default.update(children)
    known = default_ids | other_default | set(registry) | set(tabs[ctx]) | {"plus_menu"}

    # 2. (c) 重复
    out.append("")
    out.append("(c) 同一个 id 出现两次：")
    seen_keys, dup = {}, []
    for k, ln, _c in fields:
        if k in seen_keys:
            dup.append("键 %s 定义了两次（第 %d 行和第 %d 行，Lua 只保留后一个）" % (k, seen_keys[k], ln))
        seen_keys[k] = ln
    seen_child = {}
    for k, _ln, children in fields:
        for c, ln in children:
            if c == SEP:
                continue
            if c in seen_child:
                dup.append("%s 出现两次：%s（第 %d 行）和 %s（第 %d 行）"
                           % (c, seen_child[c][0], seen_child[c][1], k, ln))
            else:
                seen_child[c] = (k, ln)
    if dup:
        errors += len(dup)
        out.extend("    ✗ " + d for d in dup)
    else:
        out.append("    无。")

    placed = set()          # 排进了某个菜单的
    disabled = set(user_order.get(DIS, []))
    for k, children in user_order.items():
        if k != DIS:
            placed.update(c for c in children if c != SEP)

    # 3. (a) 不存在的 id
    out.append("")
    out.append("(a) 引用了但哪儿都不存在的 id（默认排列、源码注册点、插件里都没有）：")
    referenced = (placed | disabled | set(user_order)) - {MB, DIS, SEP}
    unknown = sorted(referenced - known)
    if unknown:
        errors += len(unknown)
        out.extend("    ✗ " + u for u in unknown)
    else:
        out.append("    无。（共引用 %d 个不同的 id）" % len(referenced))

    # 4. (b) 默认有、这里没安置
    out.append("")
    out.append("(b) 默认排列里有、但既没排进菜单也没进 KOMenu:disabled 的 id：")
    missing = sorted(default_ids - placed - disabled)
    if missing:
        errors += len(missing)
        for mid in missing:
            out.append("    ✗ %s" % mid)
    else:
        out.append("    无。（默认排列共 %d 个 id，全部有去处）" % len(default_ids))
    out.append("    源码里在本界面注册、默认排列却没列的 id（默认下就是孤儿），是否已安置：")
    extra = []
    for ident, entries in sorted(registry.items()):
        for e in entries:
            if ctx in e["ctx"] and ident not in default_ids and ident not in tabs[ctx]:
                if ident in placed or ident in disabled:
                    state = "已列入"
                elif e["hint"]:
                    state = "未列入，靠 sorting_hint 自动归位"
                else:
                    state = "未列入 ✗ 会成为 NEW: 孤儿"
                en = "启用" if plugin_enabled(e["plugin"]) else "停用的插件 %s" % e["plugin"]
                if ident in ABSENT_ON_VOYAGE:
                    en += "；Voyage 上不出现：" + ABSENT_ON_VOYAGE[ident]
                extra.append((ident, state, en, e["src"], e["hint"]))
    if extra:
        for ident, state, en, src, hint in extra:
            out.append("      · %s —— %s（%s；%s%s）"
                       % (ident, state, en, src, "；sorting_hint=" + hint if hint else ""))
    else:
        out.append("      无。")

    # 5. (d) 结构
    out.append("")
    out.append("(d) 结构检查：")
    struct = []
    warn = []
    if MB not in user_order:
        struct.append("没有 KOMenu:menu_buttons")
    top = user_order.get(MB, [])
    for t in top:
        if t not in tabs[ctx]:
            struct.append("menu_buttons 里的 %s 不是带图标的标签页" % t)
        if t not in user_order and t not in default_order:
            struct.append("标签页 %s 没有对应的键" % t)
    not_overridden = sorted(set(default_order) - set(user_order) - {MB, DIS})
    for k in not_overridden:
        warn.append("默认容器 %s 没有在自定义文件里重写，会保留默认内容" % k)
    for k in user_order:
        if k in (MB, DIS):
            continue
        entries = registry.get(k, [])
        is_tab = k in tabs[ctx] or k == "plus_menu"
        if not is_tab and not any(ctx in e["ctx"] for e in entries):
            struct.append("容器 %s 在本界面没有注册点：不能新建容器（menusorter.lua:54），"
                          "它的子项会变成孤儿" % k)
            continue
        refs = [p for p, children in user_order.items() if p != DIS and k in children]
        if k in disabled:
            if user_order[k]:
                struct.append("%s 已禁用但还带着子项，子项会一起消失" % k)
            if refs:
                struct.append("%s 既被禁用又被 %s 引用" % (k, refs))
            continue
        if not refs:
            struct.append("容器 %s 没被任何菜单引用也没禁用 → 变成孤儿（NEW:）" % k)
        if is_tab and refs != [MB]:
            struct.append("标签页 %s 只能放在 menu_buttons 里（它没有文字，不能嵌套）" % k)
        if not is_tab:
            if k not in default_order:
                warn.append("%s 在默认排列里不是容器；把普通项当容器用会丢掉它自己的功能" % k)
            for e in entries:
                if ctx in e["ctx"]:
                    if not e["has_text"] or e["has_text_func"]:
                        struct.append("嵌套容器 %s 没有固定文字 text（%s），"
                                      "menusorter.lua:124 只拷贝 text，显示会是空的" % (k, e["src"]))
    # sorting_hint 的落点
    reachable = set()

    def reach(k):
        if k in reachable:
            return
        reachable.add(k)
        for c in user_order.get(k, default_order.get(k, [])):
            if c != SEP:
                reach(c)
    for t in top:
        reach(t)
    hints = {}
    for ident, entries in registry.items():
        for e in entries:
            if e["hint"]:
                hints.setdefault(e["hint"], set()).add(ident)
    for target, who in sorted(hints.items()):
        if target not in reachable:
            if target in default_ids or target in tabs[ctx]:
                struct.append("sorting_hint 落点 %s 不在菜单里（%s 若成为孤儿会崩溃）"
                              % (target, ", ".join(sorted(who))))
    unreachable = sorted(c for c in placed if c not in reachable)
    for c in unreachable:
        struct.append("%s 排在一个够不着的容器里（从标签页点不到）" % c)
    if struct:
        errors += len(struct)
        out.extend("    ✗ " + s for s in struct)
    else:
        out.append("    无错误。")
    for w in warn:
        out.append("    ! " + w)
    out.append("    被禁用（KOMenu:disabled）：%s" % (", ".join(user_order.get(DIS, [])) or "无"))
    out.append("    嵌套容器及其文字来源：")
    for k in user_order:
        if k in (MB, DIS) or k in tabs[ctx] or k in disabled or k == "plus_menu":
            continue
        for e in registry.get(k, []):
            if ctx in e["ctx"]:
                out.append("      · %s 「%s」 %s" % (k, e["label"], e["src"]))
    out.append("    标签页图标（写死在源码里）：")
    for t in top:
        if t in tabs[ctx]:
            out.append("      · %s → %s.svg   （%s）" % (t, tabs[ctx][t][0], tabs[ctx][t][1]))

    # 6. (e) 模拟
    merged = dict(default_order)
    merged.update(user_order)                 # menusorter.lua:37-39 按键整块覆盖
    device, stress = build_models(registry, tabs, ctx, default_order)
    out.append("")
    out.append("(e) 按 menusorter.lua 的算法模拟：")
    for name, model in (("设备估计模型（Kindle Voyage + 启用的插件）", device),
                        ("压力模型（所有已知 id 都存在）", stress)):
        t, orphans, hinted, problems, notes = simulate(merged, model)
        base = tree_signature(t)
        stable = True
        rnd = random.Random(20261128)
        for _ in range(200):                  # Lua 的 pairs() 顺序不定：打乱键的顺序重跑
            ks = list(merged.keys())
            rnd.shuffle(ks)
            t2, _o2, _h2, _p2, _n2 = simulate(merged, model, ks)
            if tree_signature(t2) != base:
                stable = False
                break
        out.append("  ── %s" % name)
        out.append("     标签页数：%d；孤儿项（NEW:）：%d；会坏事的问题：%d；结果与键的遍历顺序无关：%s"
                   % (len(t), len(orphans), len(problems), "是" if stable else "否 ✗"))
        for o, how in orphans:
            out.append("     ✗ 孤儿 %s：%s" % (o, how))
        for o, hint in hinted:
            out.append("     · %s 没列在排列里，靠 sorting_hint 自动挂到 %s 末尾（默认排列下也一样，不算错）"
                       % (o, hint))
        for p in problems:
            out.append("     ✗ " + p)
        for n in notes:
            out.append("     ! " + n)
        errors += len(problems) + (0 if stable else 1)
        if model is device:
            errors += len(orphans)
            out.append("")
            out.append("  最终菜单树（设备估计模型；设备上不存在的项已略去；")
            out.append("  「」里是源码中的英文原文，中文界面会显示翻译；* = 取决于文档类型）：")
            lines = []
            print_tree(t, lines)
            out.extend("    " + ln for ln in lines)
            absent = sorted(c for c in placed
                            if c not in device and c in known)
            out.append("")
            out.append("  排了位置、但按估计在这台设备上不会出现的 id（%d 个，出现条件满足时自动归位）："
                       % len(absent))
            row = []
            for a in absent:
                why = ABSENT_ON_VOYAGE.get(a)
                if not why:
                    ents = registry.get(a, [])
                    if not ents:
                        why = "本版本源码里没有注册点"
                    elif all(not plugin_enabled(e["plugin"]) for e in ents):
                        why = "插件 %s 已停用" % ents[0]["plugin"]
                    elif all(ctx not in e["ctx"] for e in ents):
                        why = "只在另一种界面注册"
                    else:
                        why = "?"
                row.append("%s（%s）" % (a, why))
            for r in row:
                out.append("      · " + r)
        else:
            errors += len(orphans)
        out.append("")
    out.append("本文件小结：%s" % ("没有错误" if errors == 0 else "%d 处错误 ✗" % errors))
    out.append("")
    return errors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ko", default="/work/tmp/kor/ko/koreader-2026.07.1")
    ap.add_argument("--pt", default="/work/tmp/kor/pt/projecttitle.koplugin")
    ap.add_argument("--dir", default=HERE)
    args = ap.parse_args()

    out = []
    out.append("KOReader 自定义菜单排列静态检查")
    out.append("源码：%s" % args.ko)
    out.append("封面墙插件：%s" % args.pt)
    out.append("启用的插件：%s" % ", ".join(sorted(ENABLED_PLUGINS)))
    registry, tabs = scan_sources(args.ko, args.pt)
    out.append("源码扫描：%d 个注册的菜单 id；标签页 reader=%s，filemanager=%s"
               % (len(registry), sorted(tabs["reader"]), sorted(tabs["fm"])))
    out.append("")
    elem = os.path.join(args.ko, "frontend/ui/elements")
    total = 0
    total += check_one("reader", "看书时的菜单",
                       os.path.join(args.dir, "reader_menu_order.lua"),
                       os.path.join(elem, "reader_menu_order.lua"), registry, tabs, out)
    total += check_one("fm", "书架页的菜单",
                       os.path.join(args.dir, "filemanager_menu_order.lua"),
                       os.path.join(elem, "filemanager_menu_order.lua"), registry, tabs, out)
    out.append("=" * 72)
    out.append("总结：%s" % ("两个文件都没有错误。" if total == 0 else "共 %d 处错误 ✗" % total))
    print("\n".join(out))
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
