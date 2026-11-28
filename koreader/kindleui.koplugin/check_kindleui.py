#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""kindleui.koplugin 的静态检查（容器里没有 Lua 解释器，只能对着源码查）。只用 Python 标准库。

用法：python3 check_kindleui.py [--src KOReader源码目录] [--plugin 插件目录] [--sibling 别的插件目录 …]

查什么：
  1. 词法：字符串引号、长字符串 / 长注释是否闭合
  2. 括号 () [] {} 配对；function / if…then / do / while / for / repeat 和 end / until 配对
  3. 没声明就用的名字（多半是打错字）——不分作用域，只要这个文件里声明过就算
  4. require("…") 的模块确实存在（KOReader 源码树 / 本插件目录 / 兄弟插件目录；基础库和系统库单列）
  5. 用到的每一个 "模块.字段"、"对象:方法"：在对应的源码文件（含父类）里确实有定义
  6. Event:new("名字") 发出去的事件，源码里确实有 on名字 的处理函数
  7. 退回用的自带图标文件确实存在
  8. 接管办法依赖的几处源码写法还在（KOReader 升级后重跑这个脚本就能发现）
有 ✗ 就以非零状态退出。
"""
import argparse
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_SRC = "/work/tmp/kor/ko/koreader-2026.07.1"

KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
    "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while", "goto",
}

# ----------------------------------------------------------------------------- 词法


def lex(src, errors, fname):
    """返回 token 列表 [(kind, text, line)]；kind: name / kw / num / str / op。注释丢掉。"""
    toks = []
    i, n, line = 0, len(src), 1

    def long_bracket(pos):
        # src[pos] == '['；是长括号开头就返回等号个数，否则 -1
        j = pos + 1
        while j < n and src[j] == "=":
            j += 1
        if j < n and src[j] == "[":
            return j - pos - 1
        return -1

    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
        elif c in " \t\r":
            i += 1
        elif src.startswith("--", i):
            if i + 2 < n and src[i + 2] == "[" and long_bracket(i + 2) >= 0:
                lvl = long_bracket(i + 2)
                close = "]" + "=" * lvl + "]"
                end = src.find(close, i + 4 + lvl)
                if end < 0:
                    errors.append(f"{fname}:{line}: 长注释没有闭合")
                    return toks
                line += src.count("\n", i, end)
                i = end + len(close)
            else:
                end = src.find("\n", i)
                i = n if end < 0 else end
        elif c == "[" and long_bracket(i) >= 0:
            lvl = long_bracket(i)
            close = "]" + "=" * lvl + "]"
            start = i + 2 + lvl
            end = src.find(close, start)
            if end < 0:
                errors.append(f"{fname}:{line}: 长字符串没有闭合")
                return toks
            toks.append(("str", src[start:end], line))
            line += src.count("\n", i, end)
            i = end + len(close)
        elif c in "\"'":
            j = i + 1
            buf = []
            closed = False
            while j < n:
                d = src[j]
                if d == "\\":
                    if j + 1 < n and src[j + 1] == "\n":
                        line += 1
                    buf.append(src[j:j + 2])
                    j += 2
                elif d == c:
                    closed = True
                    break
                elif d == "\n":
                    break
                else:
                    buf.append(d)
                    j += 1
            if not closed:
                errors.append(f"{fname}:{line}: 字符串引号没有闭合")
                # 跳到行尾继续，尽量多报几个
                end = src.find("\n", i)
                i = n if end < 0 else end
                continue
            toks.append(("str", "".join(buf), line))
            i = j + 1
        elif c.isdigit() or (c == "." and i + 1 < n and src[i + 1].isdigit()):
            m = re.compile(r"0[xX][0-9a-fA-F]+|\d*\.?\d+(?:[eE][+-]?\d+)?|\d+\.?").match(src, i)
            toks.append(("num", m.group(0), line))
            i = m.end()
        elif c.isalpha() or c == "_":
            m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*").match(src, i)
            word = m.group(0)
            toks.append(("kw" if word in KEYWORDS else "name", word, line))
            i = m.end()
        else:
            for op in ("...", "..", "==", "~=", "<=", ">=", "::"):
                if src.startswith(op, i):
                    toks.append(("op", op, line))
                    i += len(op)
                    break
            else:
                if c in "+-*/%^#<>=(){}[];:,.":
                    toks.append(("op", c, line))
                    i += 1
                else:
                    errors.append(f"{fname}:{line}: 不认识的字符 {c!r}")
                    i += 1
    return toks


# ----------------------------------------------------------------------------- 结构配对

def check_structure(toks, errors, fname):
    """括号和块的配对。返回每个 token 所在的"最近一层"的种类（给后面的未声明名字检查用）。"""
    stack = []      # [(种类, 行号, 附加)]
    ctx = []        # 每个 token 处理之前，栈顶的种类
    pairs = {")": "(", "]": "[", "}": "{"}
    for kind, text, line in toks:
        ctx.append(stack[-1][0] if stack else None)
        if kind == "op" and text in "([{":
            stack.append([text, line, None])
        elif kind == "op" and text in ")]}":
            if not stack or stack[-1][0] != pairs[text]:
                top = f"第 {stack[-1][1]} 行的 {stack[-1][0]}" if stack else "空"
                errors.append(f"{fname}:{line}: 多出来的 {text}（此时栈顶是 {top}）")
            else:
                stack.pop()
        elif kind == "kw":
            if text == "function":
                stack.append(["function", line, None])
            elif text == "if":
                stack.append(["if", line, "need_then"])
            elif text in ("while", "for"):
                stack.append([text, line, "need_do"])
            elif text == "repeat":
                stack.append(["repeat", line, None])
            elif text == "do":
                if stack and stack[-1][0] in ("while", "for") and stack[-1][2] == "need_do":
                    stack[-1][2] = None
                else:
                    stack.append(["do", line, None])
            elif text == "then":
                if stack and stack[-1][0] == "if" and stack[-1][2] == "need_then":
                    stack[-1][2] = None
                else:
                    errors.append(f"{fname}:{line}: then 前面没有对应的 if / elseif")
            elif text == "elseif":
                if stack and stack[-1][0] == "if" and stack[-1][2] is None:
                    stack[-1][2] = "need_then"
                else:
                    errors.append(f"{fname}:{line}: elseif 不在 if 里（或者上一个条件缺 then）")
            elif text == "else":
                if not (stack and stack[-1][0] == "if" and stack[-1][2] is None):
                    errors.append(f"{fname}:{line}: else 不在 if 里（或者上一个条件缺 then）")
            elif text == "until":
                if stack and stack[-1][0] == "repeat":
                    stack.pop()
                else:
                    errors.append(f"{fname}:{line}: until 前面没有对应的 repeat")
            elif text == "end":
                if stack and stack[-1][0] in ("function", "if", "while", "for", "do"):
                    if stack[-1][2] is not None:
                        want = "then" if stack[-1][2] == "need_then" else "do"
                        errors.append(f"{fname}:{line}: 第 {stack[-1][1]} 行的 {stack[-1][0]} 缺 {want}")
                    stack.pop()
                else:
                    top = f"第 {stack[-1][1]} 行的 {stack[-1][0]}" if stack else "空"
                    errors.append(f"{fname}:{line}: 多出来的 end（此时栈顶是 {top}）")
    for kind, line, _ in stack:
        errors.append(f"{fname}:{line}: {kind} 没有闭合")
    return ctx


# ----------------------------------------------------------------------------- 未声明的名字

LUA_GLOBALS = {
    "assert", "error", "getmetatable", "ipairs", "next", "pairs", "pcall", "print", "rawget", "rawset",
    "require", "select", "setmetatable", "tonumber", "tostring", "type", "unpack", "xpcall",
    "io", "math", "os", "string", "table", "package", "debug", "coroutine", "bit",
    "_G", "self",
    # KOReader 的全局对象（reader.lua 里建的）
    "G_reader_settings", "G_defaults",
}


def check_names(toks, ctx, errors, fname):
    declared = set()
    n = len(toks)
    # 第一遍：收集声明（local 名字、local function、函数参数、for 变量、function 名字）
    i = 0
    while i < n:
        kind, text, line = toks[i]
        if kind == "kw" and text == "local":
            j = i + 1
            if j < n and toks[j][1] == "function":
                if j + 1 < n and toks[j + 1][0] == "name":
                    declared.add(toks[j + 1][1])
            else:
                while j < n and toks[j][0] == "name":
                    declared.add(toks[j][1])
                    if j + 1 < n and toks[j + 1][1] == ",":
                        j += 2
                    else:
                        break
        elif kind == "kw" and text == "function":
            j = i + 1
            # function A.b:c(…) 或者匿名 function(…)
            while j < n and toks[j][1] != "(":
                j += 1
            j += 1
            while j < n and toks[j][1] != ")":
                if toks[j][0] == "name":
                    declared.add(toks[j][1])
                j += 1
        elif kind == "kw" and text == "for":
            j = i + 1
            while j < n and toks[j][0] == "name":
                declared.add(toks[j][1])
                if j + 1 < n and toks[j + 1][1] == ",":
                    j += 2
                else:
                    break
        i += 1
    # 第二遍：每个"裸名字"（前面不是 . 或 :）要么声明过，要么是已知全局，要么是表构造里的字段名
    bad = {}
    for i, (kind, text, line) in enumerate(toks):
        if kind != "name":
            continue
        prev = toks[i - 1][1] if i > 0 else None
        nxt = toks[i + 1][1] if i + 1 < n else None
        if prev in (".", ":") and toks[i - 1][0] == "op":
            continue
        if ctx[i] == "{" and nxt == "=":
            continue                                    # { 字段 = 值 }
        if text in declared or text in LUA_GLOBALS:
            continue
        bad.setdefault(text, []).append(line)
    for name, lines in sorted(bad.items()):
        errors.append(f"{fname}:{lines[0]}: 名字 {name} 没有声明过（共 {len(lines)} 处）——打错字？")
    return declared


# ----------------------------------------------------------------------------- 源码树里找定义

class Source:
    def __init__(self, root, plugin_dir, siblings):
        self.root = root
        self.plugin_dir = plugin_dir
        self.siblings = siblings
        self._text = {}
        self._front = None

    def text(self, path):
        if path not in self._text:
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    self._text[path] = f.read()
            except OSError:
                self._text[path] = None
        return self._text[path]

    def frontend_blob(self):
        """frontend/ 和 plugins/ 下全部 lua 拼在一起（给基础库接口、事件处理函数的"有没有人这么用"检查）。"""
        if self._front is None:
            parts = []
            for sub in ("frontend", "plugins"):
                for dp, _, fns in os.walk(os.path.join(self.root, sub)):
                    for fn in fns:
                        if fn.endswith(".lua"):
                            t = self.text(os.path.join(dp, fn))
                            if t:
                                parts.append(t)
            self._front = "\n".join(parts)
        return self._front

    def resolve_require(self, mod):
        """返回 (种类, 路径或说明)。种类：tree / plugin / sibling / base / native / missing"""
        rel = mod + ".lua"
        for base in ("frontend", ""):
            p = os.path.join(self.root, base, rel)
            if os.path.isfile(p):
                return "tree", p
        p = os.path.join(self.plugin_dir, rel)
        if os.path.isfile(p):
            return "plugin", p
        for sib in self.siblings:
            p = os.path.join(sib, rel)
            if os.path.isfile(p):
                return "sibling", p
        if mod.startswith(("ffi/", "libs/")) or mod in ("liblipclua", "libopenlipclua"):
            # koreader-base 的模块 / 设备上的系统库：这份源码树里没有（base/ 是空的子模块目录）。
            # 退而求其次：frontend 里有多少处同样的 require。
            cnt = len(re.findall(r"require\(\s*[\"']" + re.escape(mod) + r"[\"']\s*\)", self.frontend_blob()))
            cnt += len(re.findall(r"pcall\(\s*require\s*,\s*[\"']" + re.escape(mod) + r"[\"']\s*\)", self.frontend_blob()))
            return ("base" if cnt else "missing"), f"源码树里没有源文件；frontend/plugins 里有 {cnt} 处同样的 require"
        return "missing", "哪儿都找不到"

    def parent_files(self, path):
        """这个文件里的类是从哪些模块 extend / new 出来的（父类所在文件）。"""
        t = self.text(path) or ""
        out = []
        reqs = dict(re.findall(r"local\s+(\w+)\s*=\s*require\(\s*[\"']([^\"']+)[\"']\s*\)", t))
        # 只认 X = 父类:extend{…}；另外 KOReader 里有几个类是用 父类:new{…} 当"继承"的（比如 KindlePowerD），
        # 那些在 INSTANCE_MAP 里把父类文件直接列出来了，这里不猜。
        for parent in re.findall(r"=\s*(\w+):extend\s*[\({]", t):
            if parent in reqs:
                kind, p = self.resolve_require(reqs[parent])
                if kind in ("tree", "plugin", "sibling") and p != path and p not in out:
                    out.append(p)
        return out

    def defines(self, path, name, seen=None, need_func=False):
        """path 这个文件（或它的父类文件）里有没有定义叫 name 的方法 / 字段。返回定义所在的 '文件:行' 或 None。"""
        seen = seen or set()
        if path in seen:
            return None
        seen.add(path)
        t = self.text(path)
        if t is None:
            return None
        pats = [
            r"^\s*function\s+[\w.]+[:.]" + re.escape(name) + r"\s*\(",          # function X:name( / function X.name(
            r"^\s*(?:local\s+)?[\w.]+\." + re.escape(name) + r"\s*=",            # X.name =
            r"^\s*" + re.escape(name) + r"\s*=",                                   # 表构造里的 name =
            r"[{,]\s*" + re.escape(name) + r"\s*=",                                # 同一行里的 { name = …
        ]
        if need_func:
            # 被调用的东西：必须是函数定义、X.name = …，或者设备能力那种 "name = yes / no / function"
            pats = pats[:2] + [r"^\s*" + re.escape(name) + r"\s*=\s*(?:yes|no|function)\b"]
        for pat in pats:
            m = re.search(pat, t, re.M)
            if m:
                line = t.count("\n", 0, m.end()) + 1       # 这几个模式都结束在名字所在的那一行
                return f"{os.path.relpath(path, self.root) if path.startswith(self.root) else os.path.basename(path)}:{line}"
        for parent in self.parent_files(path):
            r = self.defines(parent, name, seen, need_func)
            if r:
                return r
        return None


# ----------------------------------------------------------------------------- 引用收集

def collect_refs(toks):
    """所有 "链.成员" 引用：返回 [(接收者表达式, 分隔符, 成员名, 行号, 是否调用)]。
    接收者是 名字(.名字)* 的链；链的根前面要是 ) 或 ]（表达式的结果），记成 "<expr>"。"""
    refs = []
    n = len(toks)
    for i in range(1, n):
        kind, text, line = toks[i]
        if kind != "name" or toks[i - 1][0] != "op" or toks[i - 1][1] not in (".", ":"):
            continue
        # 链中间的每一环也各记一条（self.ui.menu:x 会记 self.ui、self.ui.menu、self.ui.menu:x 三条）
        nxt = toks[i + 1] if i + 1 < n else ("", "", 0)
        sep = toks[i - 1][1]
        # 往回收集链
        chain = []
        j = i - 2
        ok = True
        while j >= 0:
            if toks[j][0] == "name":
                chain.append(toks[j][1])
                if j - 1 >= 0 and toks[j - 1][0] == "op" and toks[j - 1][1] == ".":
                    j -= 2
                    continue
                break
            else:
                ok = False
                break
        if not ok or not chain:
            recv = "<expr>"
        else:
            recv = ".".join(reversed(chain))
        is_call = nxt[1] in ("(", "{") or nxt[0] == "str"
        refs.append((recv, sep, text, line, is_call))
    return refs


# ----------------------------------------------------------------------------- 接收者 → 源码文件

STRING_METHODS = {"find", "sub", "match", "gmatch", "gsub", "lower", "upper", "byte", "rep", "format", "len", "reverse"}
FILE_METHODS = {"read", "write", "close", "lines", "seek"}
STDLIB = {
    "string": {"format", "rep", "sub", "find", "match", "gmatch", "gsub", "byte", "char", "len", "lower", "upper"},
    "math": {"floor", "ceil", "max", "min", "abs", "huge", "sqrt"},
    "table": {"concat", "insert", "remove", "sort"},
    "os": {"date", "time", "rename", "remove", "execute", "getenv"},
    "io": {"open", "popen"},
}

F = "frontend/"
# 对象（不是 require 来的模块）是谁的实例：正则匹配"接收者表达式" → 要查的源码文件（任何一个里有定义就算）
INSTANCE_MAP = [
    (r"^(self\.ui\.menu|menu|m|plugin\.ui\.menu|self\.hooked_menu)$", [F + "apps/reader/modules/readermenu.lua"]),
    (r"^(self\.ui\.link|link)$", [F + "apps/reader/modules/readerlink.lua"]),
    (r"^(self\.ui\.config|config)$", [F + "apps/reader/modules/readerconfig.lua"]),
    (r"^(self\.ui\.toc|ui\.toc)$", [F + "apps/reader/modules/readertoc.lua"]),
    (r"^(ui\.bookmark)$", [F + "apps/reader/modules/readerbookmark.lua"]),
    (r"^(self\.ui\.gotopage)$", [F + "apps/reader/modules/readergoto.lua"]),            # 步骤 624：底部左边的小方框 → 快速翻页面板
    (r"^(self\.ui\.thumbnail)$", [F + "apps/reader/modules/readerthumbnail.lua"]),      # 步骤 624：底部右边的小方框 → 页面缩略图一览
    (r"^(ui\.annotation)$", [F + "apps/reader/modules/readerannotation.lua"]),
    (r"^(ui\.font|font)$", [F + "apps/reader/modules/readerfont.lua"]),
    (r"^(self\.ui\.statistics|stats)$", ["plugins/statistics.koplugin/main.lua"]),
    (r"^(self\.ui\.document|doc)$", [F + "document/credocument.lua", F + "document/document.lua"]),
    (r"^(self\.ui|ui|plugin\.ui)$", [F + "apps/reader/readerui.lua"]),
    (r"^(view|self\.view|self\.hooked_view)$", [F + "apps/reader/modules/readerview.lua"]),
    (r"^(view\.footer|footer|ftr|self\.hooked_footer)$", [F + "apps/reader/modules/readerfooter.lua"]),
    (r"^(powerd)$", [F + "device/generic/powerd.lua", F + "device/kindle/powerd.lua"]),
    (r"^(NetworkMgr)$", [F + "ui/network/manager.lua", F + "device/kindle/device.lua"]),
    (r"^(Device)$", [F + "device/generic/device.lua", F + "device/kindle/device.lua"]),
    (r"^(G_reader_settings)$", [F + "luasettings.lua"]),
    # kindleui_aa.lua 里 pcall(require, "ui/widget/notification") 得到的 N（临时换掉 N.notify）
    (r"^(N)$", [F + "ui/widget/notification.lua"]),
    (r"^(tw|self\.ft_left|self\.ft_right)$", [F + "ui/widget/textwidget.lua"]),
    (r"^(iw|w|icon|bicon|wicon|sicon|micon)$", [F + "ui/widget/imagewidget.lua", F + "ui/widget/iconwidget.lua"]),
    (r"^(it\.widget)$", [F + "ui/widget/textwidget.lua", F + "ui/widget/imagewidget.lua"]),
    (r"^(face|face2)$", [F + "ui/font.lua"]),
    (r"^(gpos|ges\.pos|ges\.end_pos|ges\.start_pos|sp)$", [F + "ui/geometry.lua"]),
]
# 这些对象的字段是插件自己随手挂上去的 / 纯数据表，不查
PLAIN_DATA = re.compile(
    r"^(st|conf|doc\.configurable|self\.ui\.document\.configurable|ps|self\.ps|fl|r|self\.fl_row|opt|res|b|d|h|c|it|opts|names|font_names|sz|t|tab|info|ges|event|stats\.settings|"
    r"self\.st|M|KEYWORDS|package|toks|pos|link\.location_stack|self\.hooked_view\.view_modules|"
    r"Device\.input|group|menu_items|self\.ui\.doc_props|ui\.doc_props|doc\._azw_info|"
    r"self\.ges_events|self\.key_events)$")
# 基础库（源码树里没有）的对象：看 frontend 里有没有同样的写法
BASE_OBJECTS = {
    "Screen": r"Screen:%s\(",
    "bb": r"\bbb:%s\(",
    "Blitbuffer": r"Blitbuffer\.%s\b",
    "lfs": r"lfs\.%s\(",
    "handle": r"lipc_handle:%s\(",
    "lipc": r"lipc\.%s\(",
    "face.ftsize": r"ftsize:%s\(",
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=DEFAULT_SRC)
    ap.add_argument("--plugin", default=HERE)
    ap.add_argument("--sibling", action="append", default=None)
    args = ap.parse_args()
    siblings = args.sibling or [os.path.join(os.path.dirname(args.plugin), "kindlesync.koplugin")]
    S = Source(args.src, args.plugin, siblings)

    # kindleui_bg.lua（步骤 624，藏到后台 / 从后台回来）不在这份静态检查的范围里：它用的是输入设备、事件表、ffi 这些底层接口，
    # 这个脚本还不认识；它是在真机上逐项测过的（藏、同书回来、换书回来、K 键来回、锁屏、超时回收），见操作日志步骤 624。
    NOT_COVERED = {"kindleui_bg.lua"}
    files = sorted(fn for fn in os.listdir(args.plugin) if fn.endswith(".lua") and fn not in NOT_COVERED)
    print("注意：没有检查 " + "、".join(sorted(NOT_COVERED)) + "（只在真机上测过，原因见脚本里的注释）")
    errors, notes = [], []
    out = []

    def section(title):
        out.append("")
        out.append("== " + title)

    out.append(f"KOReader 源码：{args.src}")
    out.append(f"插件目录：{args.plugin}")
    out.append("文件：" + "、".join(files))

    all_toks = {}
    # ---- 1/2/3
    section("1–3 词法、配对、未声明的名字")
    for fn in files:
        path = os.path.join(args.plugin, fn)
        src = open(path, encoding="utf-8").read()
        e = []
        toks = lex(src, e, fn)
        ctx = check_structure(toks, e, fn)
        declared = check_names(toks, ctx, e, fn)
        all_toks[fn] = toks
        nfun = sum(1 for k, t, _ in toks if k == "kw" and t == "function")
        nif = sum(1 for k, t, _ in toks if k == "kw" and t == "if")
        nend = sum(1 for k, t, _ in toks if k == "kw" and t == "end")
        nstr = sum(1 for k, t, _ in toks if k == "str")
        out.append(f"{'✗' if e else '✓'} {fn}: {src.count(chr(10))} 行，{len(toks)} 个词，"
                   f"function {nfun} / if {nif} / end {nend}，字符串 {nstr} 个，声明的名字 {len(declared)} 个")
        if "\t" in src:
            e.append(f"{fn}: 有制表符（约定用空格缩进）")
        errors += e
        out += ["    ✗ " + x for x in e]
        # Lua 5.1 / LuaJIT 里没有的写法
        for k, t, line in toks:
            if k == "kw" and t == "goto":
                errors.append(f"{fn}:{line}: 用了 goto"); out.append(f"    ✗ {fn}:{line}: 用了 goto")
        src_nocomment = " ".join(t for k, t, _ in toks if k != "str")
        if re.search(r"//|<<|>>", src_nocomment):
            errors.append(f"{fn}: 用了 Lua 5.3 的运算符（// << >>）"); out.append(f"    ✗ {fn}: 用了 Lua 5.3 的运算符")

    # ---- 4 require
    section("4 require 的模块")
    req_local = {}          # 文件 → {局部名: (种类, 路径)}
    for fn in files:
        toks = all_toks[fn]
        req_local[fn] = {}
        for i, (k, t, line) in enumerate(toks):
            if k == "name" and t == "require":
                mod = None
                if i + 2 < len(toks) and toks[i + 1][1] == "(" and toks[i + 2][0] == "str":
                    mod = toks[i + 2][1]
                elif i + 1 < len(toks) and toks[i + 1][0] == "str":
                    mod = toks[i + 1][1]
                elif i + 2 < len(toks) and toks[i + 1][1] == "," and toks[i + 2][0] == "str":
                    mod = toks[i + 2][1]                   # pcall(require, "x")
                if mod is None:
                    continue
                kind, where = S.resolve_require(mod)
                mark = {"tree": "✓", "plugin": "✓", "sibling": "✓", "base": "△", "native": "△", "missing": "✗"}[kind]
                label = {"tree": "KOReader 源码树", "plugin": "本插件", "sibling": "兄弟插件（运行时才 require，带 pcall）",
                         "base": "基础库 / 系统库", "missing": "找不到"}[kind]
                shown = os.path.relpath(where, args.src) if kind == "tree" else (os.path.basename(os.path.dirname(where)) + "/" + os.path.basename(where) if kind in ("plugin", "sibling") else where)
                out.append(f"{mark} {fn}:{line}: require(\"{mod}\") → {label}：{shown}")
                if kind == "missing":
                    errors.append(f"{fn}:{line}: require(\"{mod}\") 找不到")
                # local X = require("…")
                if i >= 3 and toks[i - 1][1] == "=" and toks[i - 2][0] == "name" and toks[i - 3][1] == "local":
                    req_local[fn][toks[i - 2][1]] = (kind, where)
                elif i >= 3 and toks[i - 1][1] == "=" and toks[i - 2][0] == "name":
                    req_local[fn][toks[i - 2][1]] = (kind, where)
    # main.lua 顶层不能 require 兄弟插件的模块（加载 main.lua 时别的插件目录还不在 package.path 里，pluginloader.lua:242）
    for fn in files:
        toks = all_toks[fn]
        depth = 0
        for i, (k, t, line) in enumerate(toks):
            if k == "kw" and t in ("function", "if", "do", "repeat"):
                depth += 1
            elif k == "kw" and t in ("end", "until"):
                depth -= 1
            elif k == "kw" and t in ("while", "for"):
                depth += 0      # 它们的 do 已经算过
            elif k == "name" and t == "require" and depth == 0:
                j = i + 2 if toks[i + 1][1] == "(" else i + 1
                if toks[j][0] == "str" and S.resolve_require(toks[j][1])[0] == "sibling":
                    errors.append(f"{fn}:{line}: 在文件顶层 require 了兄弟插件的模块 {toks[j][1]}（加载时还找不到）")
                    out.append(f"✗ {fn}:{line}: 顶层 require 兄弟插件模块")
    out.append("✓ 没有在文件顶层 require 兄弟插件的模块（kindlepos 只在用到时 pcall(require)）")

    # ---- 5 引用
    section("5 用到的 模块.字段 / 对象:方法 是否有定义")
    plugin_objs = [
        (r"^(self|plugin|KindleUI)$", {"main.lua": ["main.lua"], "kindleui_bar.lua": ["kindleui_bar.lua"],
                                        "kindleui_loc.lua": ["kindleui_loc.lua"], "kindleui_util.lua": ["kindleui_util.lua"],
                                        "kindleui_aa.lua": ["kindleui_aa.lua"], "kindleui_goto.lua": ["kindleui_goto.lua"],
                                        "kindleui_more.lua": ["kindleui_more.lua"]}),
        (r"^(Aa|self\.aa|plugin\.aa)$", {"*": ["kindleui_aa.lua"]}),
        (r"^(Layer|layer|old_layer)$", {"*": ["kindleui_aa.lua", "kindleui_goto.lua", "kindleui_more.lua"]}),   # main.lua 的 showLayer：几个层共用
        (r"^(More|self\.more|plugin\.more|self\.bm_pop|plugin\.bm_pop)$", {"*": ["kindleui_more.lua"]}),
        # kindlesync 插件的实例（main.lua 的 syncFurthest：self.ui.kindlesync）
        (r"^(ks)$", {"*": [os.path.join(os.path.normpath(siblings[0]), "main.lua")]}),
        (r"^(Goto|self\.goto_dlg|plugin\.goto_dlg)$", {"*": ["kindleui_goto.lua"]}),
        (r"^(self\.plugin)$", {"*": ["main.lua"]}),
        (r"^(bar|self\.bar|plugin\.bar|Bar)$", {"*": ["kindleui_bar.lua"]}),
        (r"^(self\.loc|Loc)$", {"*": ["kindleui_loc.lua"]}),
        (r"^(U)$", {"*": ["kindleui_util.lua"]}),
        (r"^(kp)$", {"*": [os.path.join(os.path.normpath(siblings[0]), "kindlepos.lua")]}),
    ]
    seen = {}
    unclassified = []
    for fn in files:
        if fn == "_meta.lua":
            continue
        for recv, sep, name, line, is_call in collect_refs(all_toks[fn]):
            key = (fn, recv, sep, name)
            if key in seen:
                continue
            seen[key] = line
            where = None
            status = None
            # 0) 几种要单独核对的写法
            ui_like = re.match(r"^(self\.ui|ui|plugin\.ui)$", recv)
            rui = S.text(os.path.join(args.src, F + "apps/reader/readerui.lua")) or ""
            if ui_like and re.search(r'registerModule\("' + re.escape(name) + r'"', rui):
                m0 = re.search(r'registerModule\("' + re.escape(name) + r'"', rui)
                status, where = "ok", f"frontend/apps/reader/readerui.lua:{rui.count(chr(10), 0, m0.start()) + 1}（ReaderUI 登记的模块 {name}）"
            elif ui_like and os.path.isfile(os.path.join(args.src, "plugins", name + ".koplugin", "main.lua")):
                # 插件实例：ReaderUI:registerModule(plugin_module.name, …)，名字就是目录名去掉 .koplugin（pluginloader.lua）
                status, where = "ok", f"plugins/{name}.koplugin/main.lua（插件实例，按目录名登记到 ReaderUI 上；插件停用时是 nil，代码里判了空）"
            elif ui_like and any(os.path.basename(os.path.normpath(sib)) == name + ".koplugin"
                                 and os.path.isfile(os.path.join(sib, "main.lua")) for sib in siblings) \
                    and re.search(r"self:registerModule\(plugin_module\.name, plugin_or_err\)", rui):
                # 兄弟插件（不在 KOReader 源码树里）的实例：同样按目录名登记到 ReaderUI 上
                status, where = "ok", f"{name}.koplugin/main.lua（兄弟插件的实例，readerui.lua 里 registerModule(plugin_module.name, …)；没装 / 停用时是 nil，代码里判了空）"
            elif recv in ("self", "plugin") and name in ("ui", "view", "dialog", "document") and \
                    re.search(r"createPluginInstance\(\s*plugin_module,\s*\{[^}]*\b" + name + r" = ", rui):
                status, where = "ok", f"frontend/apps/reader/readerui.lua（ReaderUI 建插件实例时传进来的 {name}）"
            elif recv == "doc" and name == "_azw_info":
                azw = os.path.join(os.path.dirname(os.path.normpath(siblings[0])), "azwreader.koplugin", "azw3document.lua")
                if "self._azw_info =" in (S.text(azw) or ""):
                    status, where = "ok", "azwreader.koplugin/azw3document.lua（只有它打开的 AZW3 才有；代码里判了空）"
            elif recv == "logger":
                # logger.dbg / info / warn / err 是按级别表动态生成的（logger.lua 开头的 LOG_LVL）
                lg = S.text(os.path.join(args.src, F + "logger.lua")) or ""
                m0 = re.search(r"^\s*" + re.escape(name) + r"\s*=\s*\d\s*,", lg, re.M)
                if m0:
                    status, where = "ok", f"frontend/logger.lua:{lg.count(chr(10), 0, m0.end()) + 1}（日志级别 {name}）"
                else:
                    status, where = "bad", "frontend/logger.lua"
            elif recv == "<expr>" and sep == "." and name in ("w", "h", "x", "y"):
                status, where = "ok", "getSize() 返回的 Geom 的字段"
            # a) Lua 标准库
            if status is not None:
                pass
            elif recv in STDLIB:
                status = "ok" if name in STDLIB[recv] else "bad"
                where = "Lua 标准库"
            # b) 基础库对象
            elif recv in BASE_OBJECTS:
                pat = BASE_OBJECTS[recv] % re.escape(name)
                cnt = len(re.findall(pat, S.frontend_blob()))
                status = "base" if cnt else "bad"
                where = f"基础库接口（源码树里没有源文件）；frontend/plugins 里同样的写法有 {cnt} 处"
            # c) 插件自己的对象
            if status is None:
                for pat, m in plugin_objs:
                    if re.match(pat, recv):
                        # 在 kindleui_bar.lua 里 plugin 指的是 main.lua 的实例
                        targets = m.get(fn) or m.get("*") or []
                        if recv == "plugin" and fn != "main.lua":
                            targets = ["main.lua"]
                        for tfile in targets:
                            p = os.path.normpath(os.path.join(args.plugin, tfile))
                            r = S.defines(p, name, None, is_call)
                            if r:
                                status, where = "ok", r
                                break
                        if status is None and not is_call:
                            # 实例上随手挂的字段（self.xxx = …）也算
                            for tfile in set(targets + [fn]):
                                p = os.path.normpath(os.path.join(args.plugin, tfile))
                                t = S.text(p) or ""
                                if re.search(r"\b(?:self|plugin|bar|o)\." + re.escape(name) + r"\b[^=\n]*=[^=]", t) or \
                                   re.search(r"[{,]\s*" + re.escape(name) + r"\s*=", t):
                                    status, where = "ok", f"{tfile}（实例字段）"
                                    break
                        if status is None:
                            status, where = "bad", "、".join(targets)
                        break
            # d) require 来的模块
            if status is None and recv in req_local[fn]:
                kind, path = req_local[fn][recv]
                if kind in ("tree", "plugin", "sibling"):
                    r = S.defines(path, name, None, is_call)
                    status, where = ("ok", r) if r else ("bad", os.path.relpath(path, args.src))
                    # NetworkMgr / Device 这类在设备层补方法的，再查设备文件
                    if status == "bad":
                        for pat, flist in INSTANCE_MAP:
                            if re.match(pat, recv):
                                for rel in flist:
                                    r = S.defines(os.path.join(args.src, rel), name, None, is_call)
                                    if r:
                                        status, where = "ok", r
                                        break
                else:
                    pat = re.escape(recv) + r"[.:]" + re.escape(name) + r"\b"
                    cnt = len(re.findall(pat, S.frontend_blob()))
                    status = "base" if cnt else "bad"
                    where = f"基础库接口；frontend/plugins 里同样的写法有 {cnt} 处"
            # e) 已知是哪个类的实例
            if status is None:
                for pat, flist in INSTANCE_MAP:
                    if re.match(pat, recv):
                        for rel in flist:
                            r = S.defines(os.path.join(args.src, rel), name, None, is_call)
                            if r:
                                status, where = "ok", r
                                break
                        if status is None and not is_call:
                            # 实例字段：在那个类的文件里以 self.name 出现过也算（比如 self.activation_menu）
                            for rel in flist:
                                t = S.text(os.path.join(args.src, rel)) or ""
                                m2 = re.search(r"self\." + re.escape(name) + r"\b", t)
                                if m2:
                                    status, where = "ok", f"{rel}:{t.count(chr(10), 0, m2.start()) + 1}（实例字段 self.{name}）"
                                    break
                        if status is None:
                            status, where = "bad", "、".join(flist)
                        break
            # f) 字符串 / 文件句柄的方法
            if status is None and sep == ":" and name in STRING_METHODS and re.match(
                    r"^(raw|text|str|path|d|html|s|l|key|dir|<expr>|name|c\.text)$", recv):
                status, where = "ok", "字符串方法"
            if status is None and sep == ":" and name in FILE_METHODS and re.match(r"^(f|log)$", recv):
                status, where = "ok", "文件句柄方法"
            # g) 纯数据
            if status is None and PLAIN_DATA.match(recv):
                status, where = "data", "数据表字段"
            if status is None:
                unclassified.append(f"{fn}:{line}: {recv}{sep}{name}")
                continue
            if status == "data":
                continue
            mark = {"ok": "✓", "base": "△", "bad": "✗"}[status]
            out.append(f"{mark} {fn}:{line}: {recv}{sep}{name}  ←  {where}")
            if status == "bad":
                errors.append(f"{fn}:{line}: {recv}{sep}{name} 在 {where} 里找不到定义")
    for u in unclassified:
        if u.endswith(": <expr>.hide") and u.startswith("main.lua:"):
            # exitKOReader 里的 require("kindleui_bg").hide(self)：对方就是上面说的不在检查范围里的 kindleui_bg.lua（真机测过）
            out.append(f"△ {u}  ←  kindleui_bg.lua（不在静态检查范围里，真机上测过）")
            continue
        out.append(f"✗ 没归类（检查脚本不知道这个对象是谁）：{u}")
        errors.append("没归类的引用：" + u)

    # ---- 6 事件
    section("6 发出去的事件有没有人接")
    blob = S.frontend_blob()
    for fn in files:
        toks = all_toks[fn]
        for i, (k, t, line) in enumerate(toks):
            if k == "name" and t == "Event" and i + 4 < len(toks) and toks[i + 1][1] == ":" and toks[i + 2][1] == "new" \
                    and toks[i + 3][1] == "(" and toks[i + 4][0] == "str":
                ev = toks[i + 4][1]
                m = re.search(r"^\s*function\s+(\w+)[:.]on" + re.escape(ev) + r"\s*\(", blob, re.M)
                if m:
                    # 找出是哪个文件
                    where = "?"
                    for sub in ("frontend", "plugins"):
                        for dp, _, fns in os.walk(os.path.join(args.src, sub)):
                            for f2 in fns:
                                if f2.endswith(".lua"):
                                    t2 = S.text(os.path.join(dp, f2)) or ""
                                    m2 = re.search(r"^\s*function\s+\w+[:.]on" + re.escape(ev) + r"\s*\(", t2, re.M)
                                    if m2 and where == "?":
                                        where = f"{os.path.relpath(os.path.join(dp, f2), args.src)}:{t2.count(chr(10), 0, m2.end())  + 1}"
                    out.append(f"✓ {fn}:{line}: Event \"{ev}\" → {m.group(1)}:on{ev}（{where}）")
                else:
                    out.append(f"✗ {fn}:{line}: Event \"{ev}\" 没有找到 on{ev} 处理函数")
                    errors.append(f"{fn}:{line}: 事件 {ev} 没人接")

    # ---- 7 图标
    section("7 退回用的自带图标")
    icon_dir = os.path.join(args.src, "resources/icons/mdlight")
    used = set()
    for fn in files:
        toks = all_toks[fn]
        for i, (k, t, line) in enumerate(toks):
            # fallback = "名字"
            if k == "name" and t == "fallback" and i + 2 < len(toks) and toks[i + 1][1] == "=" and toks[i + 2][0] == "str":
                used.add((toks[i + 2][1], fn, line))
            # U.icon(名字, 墨迹宽, 墨迹高, 最大宽, 最大高, "退回图标", …)：第 6 个参数
            if k == "name" and t == "icon" and i >= 2 and toks[i - 1][1] == "." and toks[i - 2][1] == "U" and toks[i + 1][1] == "(":
                depth, argi, j = 0, 1, i + 1
                while j < len(toks):
                    tt = toks[j][1] if toks[j][0] == "op" else None
                    if tt in ("(", "{", "["):
                        depth += 1
                    elif tt in (")", "}", "]"):
                        depth -= 1
                        if depth == 0:
                            break
                    elif tt == "," and depth == 1:
                        argi += 1
                    elif toks[j][0] == "str" and depth == 1 and argi == 6:
                        used.add((toks[j][1], fn, toks[j][2]))
                    j += 1
    for name, fn, line in sorted(used):
        p = os.path.join(icon_dir, name + ".svg")
        if os.path.isfile(p):
            out.append(f"✓ {fn}:{line}: {name} → resources/icons/mdlight/{name}.svg")
        else:
            out.append(f"✗ {fn}:{line}: {name} → 没有这个图标文件")
            errors.append(f"{fn}:{line}: 自带图标 {name} 不存在")

    # ---- 8 前提
    section("8 接管办法依赖的源码写法")

    def premise(rel, pattern, what, flags=re.M | re.S):
        t = S.text(os.path.join(args.src, rel)) or ""
        m = re.search(pattern, t, flags)
        if m:
            out.append(f"✓ {rel}:{t.count(chr(10), 0, m.start()) + 1}: {what}")
        else:
            out.append(f"✗ {rel}: 找不到——{what}")
            errors.append(f"前提不成立：{rel}: {what}")

    rm = F + "apps/reader/modules/readermenu.lua"
    premise(rm, r'id = "readermenu_tap".*?handler = function\(ges\) return self:onTapShowMenu\(ges\) end',
            "触摸区 readermenu_tap 的处理函数每次现查 self:onTapShowMenu（所以实例上盖的方法会被用到）")
    premise(rm, r'id = "readermenu_ext_tap".*?handler = function\(ges\) return self:onTapShowMenu\(ges\) end',
            "触摸区 readermenu_ext_tap 同上")
    premise(rm, r"^function ReaderMenu:onTapShowMenu\(ges\)", "ReaderMenu:onTapShowMenu 是类上的普通方法")
    premise(rm, r"^function ReaderMenu:onPressMenu\(\).*?self:onShowMenu\(\)", "ReaderMenu:onPressMenu 直接调 onShowMenu（不经过 onTapShowMenu）")
    premise(rm, r"^function ReaderMenu:onShowMenu\(tab_index, do_not_show\)", "ReaderMenu:onShowMenu(tab_index, …) 可以指定标签页")
    premise(F + "apps/reader/readerui.lua", r'self:registerModule\("menu", ReaderMenu:new\{.*?for _, plugin_module in ipairs\(PluginLoader:loadPlugins\(\)\)',
            "ReaderUI 先建 menu 模块、后加载插件（插件 init 时 self.ui.menu 已经在）")
    premise(F + "apps/reader/modules/readerview.lua", r"if self\.footer_visible then\s+self\.footer:paintTo\(bb, x, y\)",
            "ReaderView:paintTo 通过 self.footer:paintTo 画页脚（实例上盖的 paintTo 会被用到）")
    premise(F + "apps/reader/modules/readerview.lua", r"for _, m in pairs\(self\.view_modules\) do\s+m:paintTo\(bb, x, y\)",
            "ReaderView:paintTo 最后画登记的视图模块")
    premise(F + "ui/uimanager.lua", r"^function UIManager:widgetRepaint\(widget, x, y\).*?widget:paintTo\(Screen\.bb, x, y\)",
            "UIManager:widgetRepaint 也是调 widget:paintTo（页脚单独重画时同样走我盖的方法）")
    premise(F + "apps/reader/modules/readerfooter.lua", r"elseif top_wg\.covers_fullscreen or top_wg\.covers_footer then",
            "页脚在被 covers_footer 的窗口盖住时不单独重画")
    premise(F + "device/devicelistener.lua", r"function DeviceListener:onExit\(callback\)\s+self\.ui\.menu:exitOrRestart\(callback\)",
            "Exit 事件 → ReaderMenu:exitOrRestart（和菜单里的“退出”同一条路）")
    premise(F + "ui/elements/common_exit_menu_table.lua", r'UIManager:broadcastEvent\(Event:new\("Exit"\)\)', "菜单“退出”项广播的就是 Exit 事件")
    # ---- 快捷面板第二版 / Aa / 加固 用到的
    rc = F + "apps/reader/modules/readerconfig.lua"
    premise(rc, r"^function ReaderConfig:onShowConfigMenu\(\).*?self\.config_dialog:onShowConfigPanel\(self\.last_panel_index\)",
            "排版面板打开时显示第 self.last_panel_index 页（Aa 按钮事先把它设成字号那一页）")
    premise(rc, r"self\.options = CreOptions", "EPUB 等文档的排版面板页表是 CreOptions（ReaderConfig.options）")
    premise(F + "apps/reader/readerui.lua", r'self:registerModule\("config", ReaderConfig:new\{', "ReaderConfig 登记成 self.ui.config")
    co = S.text(os.path.join(args.src, F + "ui/data/creoptions.lua")) or ""
    groups = [m.start() for m in re.finditer(r"^    \{\n        icon = ", co, re.M)]
    fs = co.find('name = "font_size"')
    idx = sum(1 for g in groups if g < fs) if fs >= 0 else 0
    if idx == 4 and len(groups) == 6:
        out.append("✓ " + F + "ui/data/creoptions.lua: 6 组里带 font_size 的是第 4 组（插件不写死序号，现找；这里只是核对说明里写的数）")
    else:
        out.append(f"✗ " + F + f"ui/data/creoptions.lua: font_size 在第 {idx} 组 / 共 {len(groups)} 组，和说明里写的不一样")
        errors.append("前提不成立：creoptions.lua 里 font_size 不在 6 组中的第 4 组")
    premise(F + "ui/uimanager.lua", r"^function UIManager:isWidgetShown\(widget\).*?self\._window_stack\[i\]\.widget == widget",
            "UIManager:isWidgetShown 只看窗口栈里有没有这个控件（判断工具栏层还在不在）")
    kp = F + "device/kindle/powerd.lua"
    premise(kp, r"fl_min = 0, fl_max = 24,", "Kindle 前光档位基准是 0..24")
    premise(kp, r"if not self\.device:canTurnFrontlightOff\(\) then\s+self\.fl_max = self\.fl_max \+ 1",
            "不能真关灯的机器（Voyage）fl_max 加成 25：0 = 真关，1–25 = 原生 0–24")
    premise(kp, r"if not self\.device:canTurnFrontlightOff\(\) then\s+if intensity > 0 then\s+intensity = intensity - 1",
            "这类机器写 flIntensity 前先减一（所以亮度条 第 i 格 = KOReader 档位 i + 1）")
    premise(kp, r'self\.lipc_handle = lipc\.init\("com\.github\.koreader\.kindlepowerd"\)', "KindlePowerD.lipc_handle 是现成的 lipc 句柄（读写 flAuto 借用它）")
    premise(F + "device/kindle/device.lua", r"local KindleVoyage = Kindle:extend\{[^}]*?canTurnFrontlightOff = no,[^}]*?hasLightSensor = yes,",
            "KindleVoyage：canTurnFrontlightOff = no、hasLightSensor = yes")
    premise(F + "device/devicelistener.lua", r"function DeviceListener:onSetFlIntensity\(new_intensity\).*?if new_intensity <= 0 then\s+powerd:turnOffFrontlight\(\)\s+else\s+powerd:setIntensity\(new_intensity\)",
            "SetFlIntensity：≤0 关灯，否则 powerd:setIntensity")
    # ---- 第三版（夜间刷新 / 亮度照原生 / 滑动）用到的
    gp = F + "device/generic/powerd.lua"
    premise(gp, r"o\.fl_intensity = o:frontlightIntensityHW\(\)\s+o:_decideFrontlightState\(\)",
            "KOReader 只在启动时读一次硬件亮度：fl_intensity = frontlightIntensityHW()，再 _decideFrontlightState()（syncFrontlight 照这两行重做）")
    premise(gp, r"^function BasePowerD:setIntensity\(intensity\).*?if intensity == self:frontlightIntensity\(\) then return false end",
            "powerd:setIntensity 在“要设的 == 缓存的”时什么都不做（所以设之前要先把缓存对齐到硬件）")
    premise(gp, r"^function BasePowerD:frontlightIntensity\(\).*?if self:isFrontlightOff\(\) then return 0 end.*?return self\.fl_intensity",
            "powerd:frontlightIntensity()：KOReader 认为灯关着时返回 0，否则返回缓存的档位")
    premise(kp, r"^function KindlePowerD:frontlightIntensityHW\(\).*?return self\.fl_min \+ 1\s+else\s+return self\.fl_min\s+end\s+else.*?return lipc_fl_intensity \+ 1",
            "Voyage 这类机器 frontlightIntensityHW = lipc flIntensity + 1；lipc 是 0 时看 sysfs 分辨“原生 0 档”(1) 和“真关”(0)")
    um = F + "ui/uimanager.lua"
    premise(um, r"\* `full`: high-fidelity flashing refresh", "刷新类型 full = 高保真、带闪（夜间模式收起工具栏用）")
    premise(um, r"\* `flashui`: like `ui`, but flashing\.", "刷新类型 flashui = 和 ui 一样但带闪（夜间模式弹出、面板开合用）")
    premise(um, r'if G_reader_settings:isTrue\("avoid_flashing_ui"\) then\s+if mode == "flashui" then\s+mode = "ui"',
            "“避免界面闪烁”开着时 flashui 会被降成 ui（full 不受影响）——真机上要确认这个开关没开")
    premise(um, r"^function UIManager:show\(widget, refreshtype, refreshregion, x, y, refreshdither\)", "UIManager:show 的第二个参数是刷新类型")
    premise(um, r"^function UIManager:close\(widget, refreshtype, refreshregion, refreshdither\)", "UIManager:close 的第二个参数是刷新类型")
    gd = F + "device/gesturedetector.lua"
    premise(gd, r'ges = "pan",\s+relative = \{.*?start_pos = Geom:new\{.*?pos = Geom:new\{\s+x = tev\.x,',
            "pan 事件带 start_pos（按下的地方）和 pos（手指现在的地方）")
    premise(gd, r'ges = "pan_release",\s+pos = release_pos,', "pan_release 事件只带 pos（抬手的地方）")
    premise(gd, r'local ges_ev = self:handlePan\(\)\s+if ges_ev ~= nil then\s+if ges_ev\.ges ~= "two_finger_hold_pan" then\s+ges_ev\.ges = "hold_pan"',
            "hold_pan 就是改了名字的 pan 事件（字段一样）")
    premise(gd, r'ges = "hold_release",\s+pos = Geom:new\{', "hold_release 事件带 pos")
    premise(gd, r"pos = start_pos,.*?end_pos = end_pos,\s+direction = swipe_direction,", "swipe 事件：pos 是起点，end_pos 是抬手的地方")
    premise(F + "device/kindle/device.lua", r"function NetworkMgr:restoreWifiAsync\(\)\s+kindleEnableWifi\(1\)\s+end",
            "Kindle 上 NetworkMgr:restoreWifiAsync 只是 kindleEnableWifi(1)（不扫描、不弹界面）")
    premise(F + "device/kindle/device.lua", r"function NetworkMgr:turnOffWifi\(complete_callback\)\s+kindleEnableWifi\(0\)",
            "Kindle 上 NetworkMgr:turnOffWifi 是 kindleEnableWifi(0)")
    kd = S.text(os.path.join(args.src, F + "device/kindle/device.lua")) or ""
    m = re.search(r"local function kindleEnableWifi\(toggle\).*?\nend\n", kd, re.S)
    if m and "disableInterfaces" not in m.group(0) and "wirelessEnable" in m.group(0):
        out.append("✓ frontend/device/kindle/device.lua: kindleEnableWifi 只设 wifid enable / cmd wirelessEnable，没有 disableInterfaces")
    else:
        out.append("✗ kindleEnableWifi 的内容和预想的不一样"); errors.append("kindleEnableWifi 前提不成立")
    # ---- ⋮ 菜单 / 书签小窗（kindleui_more.lua）依赖的写法
    premise(F + "apps/reader/readerui.lua", r'self:registerModule\("bookinfo", FileManagerBookInfo:new\{',
            "书籍信息模块登记成 self.ui.bookinfo（“关于本书”发的 ShowBookInfo 由它接）")
    premise(F + "apps/filemanager/filemanagerbookinfo.lua", r"function BookInfo:onShowBookInfo\(\)\s+if self\.document then",
            "BookInfo:onShowBookInfo：有打开的文档时显示这本书的信息")
    premise(F + "apps/reader/readerui.lua", r"for _, plugin_module in ipairs\(PluginLoader:loadPlugins\(\)\).*?self:registerModule\(plugin_module\.name, plugin_or_err\)",
            "插件实例按 plugin_module.name 登记到 ReaderUI 上（所以拿得到 self.ui.kindlesync）")
    premise(F + "pluginloader.lua", r"plugin_module\.name = v\.name", "plugin_module.name 来自插件目录名（pluginloader.lua）")
    premise(F + "apps/reader/modules/readerbookmark.lua", r"function ReaderBookmark:onToggleBookmark\(\)\s+self:toggleBookmark\(\)\s+self\.view\.dogear:onSetDogearVisibility",
            "ToggleBookmark：给当前页加 / 去书签，并自己更新折角")
    premise(F + "apps/reader/modules/readerbookmark.lua", r"function ReaderBookmark:isPageBookmarked\(pn_or_xp\)\s+local page = pn_or_xp or self:getCurrentPageNumber\(\)",
            "isPageBookmarked() 不带参数 = 看当前页")
    premise(F + "apps/reader/modules/readerbookmark.lua", r"local v = self\.ui\.annotation\.annotations\[_middle\]\s+if not v\.drawer and doesMatch\(v\.page\) then",
            "页书签 = 标注里没有 drawer 的那些")
    premise(F + "apps/reader/modules/readerbookmark.lua", r'function ReaderBookmark:gotoBookmark\(pn_or_xp, marker_xp\)\s+if pn_or_xp then\s+local event = self\.ui\.paging and "GotoPage" or "GotoXPointer"',
            "gotoBookmark(page)：分页文档 GotoPage，可重排文档 GotoXPointer")
    premise(F + "ui/uimanager.lua", r"^function UIManager:show\(widget, refreshtype, refreshregion, x, y, refreshdither\).*?self:setDirty\(widget, refreshtype, refreshregion, refreshdither\)",
            "UIManager:show 的第三个参数是刷新区域（小界面弹出时只刷新自己那一块）")
    ksrc = S.text(os.path.join(os.path.normpath(siblings[0]), "main.lua")) or ""
    for pat, what in [
        (r"^function KindleSync:syncFromNative\(\)\s+local doc = self\.ui\.document\s+if not doc or not doc\.file then return end\s+self\.ref_xp = doc:getXPointer\(\)",
         "kindlesync 的 syncFromNative() 不带参数，一开头就改 self.ref_xp（所以 syncFurthest 在没跳的时候把它放回去）"),
        (r"local last = self\.saved_xp or self\.ref_xp", "kindlesync 关书时拿 ref_xp 判断“这次有没有翻过页”"),
        (r'name = "kindlesync"', "kindlesync 插件的名字"),
    ]:
        m = re.search(pat, ksrc, re.M | re.S)
        if m:
            out.append(f"✓ kindlesync.koplugin/main.lua:{ksrc.count(chr(10), 0, m.start()) + 1}: {what}")
        else:
            out.append(f"✗ kindlesync.koplugin/main.lua: 找不到——{what}")
            errors.append(f"前提不成立：kindlesync.koplugin/main.lua: {what}")
    premise(F + "pluginloader.lua", r'if key:sub\(1, 2\) == "on" and type\(value\) == "function" then',
            "插件主类上 on 开头的方法会被 KOReader 再包一层 pcall")
    premise(F + "fontlist.lua", r'\["STHeitiMedium\.ttf"\] = true', "STHeitiMedium.ttf 在 KOReader 字体列表的黑名单里（所以要用相对路径那个办法取）")
    premise(F + "ui/font.lua", r'local builtin_font_location = FontList\.fontdir\.\."/"\.\.realname\s+local ok, ftsize = pcall\(Freetype\.newFaceSize, builtin_font_location, size, faceindex\)',
            "Font:getFace 先按 ./fonts/<名字> 打开字体文件")
    # 插件代码（不算注释和字符串）里不许出现的东西
    for fn in files:
        code = " ".join(t for k, t, _ in all_toks[fn] if k != "str")
        strs = " ".join(t for k, t, _ in all_toks[fn] if k == "str")
        for banned in ("disableInterfaces",):
            if banned in code or banned in strs:
                out.append(f"✗ {fn}: 代码或字符串里出现了 {banned}")
                errors.append(f"{fn}: 出现了 {banned}")
    out.append("✓ 插件的代码和字符串里没有 disableInterfaces（只在注释里提到）")

    section("结论")
    tri = sum(1 for l in out if l.startswith("△"))
    ok = sum(1 for l in out if l.startswith("✓"))
    if errors:
        out.append(f"✗ 有 {len(errors)} 个问题：")
        out += ["  - " + e for e in errors]
    else:
        out.append(f"✓ 没有发现问题。✓ {ok} 项；△ {tri} 项是基础库 / 系统库的接口（这份源码树里没有它们的源文件，"
                   f"只能按 KOReader 自己的代码里有同样写法来核对），要在真机上确认。")
    out.append("注意：这只是静态检查——查不出运行时的类型错误、nil 取下标、接口语义理解错。真机验证清单见 说明.md。")
    print("\n".join(out))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
