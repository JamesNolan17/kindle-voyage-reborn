#!/usr/bin/env python3
"""读 Java .class 文件常量池里的字符串（只读，离线分析用，步骤 573）。用法：classconst.py 包.jar 类路径 [过滤正则]"""
import re, struct, sys, zipfile


def utf8_constants(data):
    assert data[:4] == b"\xca\xfe\xba\xbe"
    n = struct.unpack_from(">H", data, 8)[0]; p = 10; out = []; i = 1
    while i < n:
        t = data[p]
        if t == 1:
            ln = struct.unpack_from(">H", data, p + 1)[0]; out.append((i, p, data[p + 3:p + 3 + ln].decode("utf-8", "replace"))); p += 3 + ln
        elif t in (3, 4): p += 5
        elif t in (5, 6): p += 9; i += 1
        elif t in (7, 8, 16): p += 3
        elif t in (9, 10, 11, 12, 18): p += 5
        elif t == 15: p += 4
        else: raise ValueError("常量池里有不认识的类型 %d" % t)
        i += 1
    return out


if __name__ == "__main__":
    z = zipfile.ZipFile(sys.argv[1]); rx = re.compile(sys.argv[3]) if len(sys.argv) > 3 else None
    for i, p, s in utf8_constants(z.read(sys.argv[2])):
        if rx is None or rx.search(s): print(i, repr(s)[:200])
