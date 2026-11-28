#!/usr/bin/env python3
"""Kindle 笔记 / 进度文件（.azw3r / .azw3f，KRDS 格式）的读写。只做"原样解析成记号流、再原样写回"，保证没改的部分逐字节相同。
记号：('B',bool) ('I',int) ('L',long) ('U',str或None) ('D',double) ('H',short) ('F',float) ('Y',byte) ('C',char) ('{',名字) ('}',)"""
import struct, sys
SIG = b"\x00\x00\x00\x00\x00\x1a\xb1\x26"
def parse(data):
    assert data[:8] == SIG, "不是 KRDS 文件"
    p = 8; out = []
    def utf():
        nonlocal p
        null = data[p]; p += 1
        if null: return None
        n = struct.unpack_from(">H", data, p)[0]; p += 2; s = data[p:p + n].decode("utf-8"); p += n; return s
    while p < len(data):
        t = struct.unpack_from(">b", data, p)[0]; p += 1
        if t == 0: out.append(("B", bool(data[p]))); p += 1
        elif t == 1: out.append(("I", struct.unpack_from(">i", data, p)[0])); p += 4
        elif t == 2: out.append(("L", struct.unpack_from(">q", data, p)[0])); p += 8
        elif t == 3: out.append(("U", utf()))
        elif t == 4: out.append(("D", struct.unpack_from(">d", data, p)[0])); p += 8
        elif t == 5: out.append(("H", struct.unpack_from(">h", data, p)[0])); p += 2
        elif t == 6: out.append(("F", struct.unpack_from(">f", data, p)[0])); p += 4
        elif t == 7: out.append(("Y", data[p])); p += 1
        elif t == 9: out.append(("C", struct.unpack_from(">H", data, p)[0])); p += 2
        elif t == -2: out.append(("{", utf()))
        elif t == -1: out.append(("}",))
        else: raise ValueError("位置 %d 遇到不认识的类型 %d" % (p - 1, t))
    return out
def dump(tokens):
    b = bytearray(SIG)
    def utf(s):
        if s is None: return b"\x01"
        e = s.encode("utf-8"); return b"\x00" + struct.pack(">H", len(e)) + e
    for t in tokens:
        k = t[0]
        if k == "B": b += b"\x00" + (b"\x01" if t[1] else b"\x00")
        elif k == "I": b += b"\x01" + struct.pack(">i", t[1])
        elif k == "L": b += b"\x02" + struct.pack(">q", t[1])
        elif k == "U": b += b"\x03" + utf(t[1])
        elif k == "D": b += b"\x04" + struct.pack(">d", t[1])
        elif k == "H": b += b"\x05" + struct.pack(">h", t[1])
        elif k == "F": b += b"\x06" + struct.pack(">f", t[1])
        elif k == "Y": b += b"\x07" + bytes([t[1]])
        elif k == "C": b += b"\x09" + struct.pack(">H", t[1])
        elif k == "{": b += b"\xfe" + utf(t[1])
        elif k == "}": b += b"\xff"
    return bytes(b)
def show(tokens):
    ind = 0
    for t in tokens:
        if t[0] == "}": ind -= 1; print("  " * ind + "}")
        elif t[0] == "{": print("  " * ind + "{ " + str(t[1])); ind += 1
        else: print("  " * ind + "%s %r" % t)
if __name__ == "__main__":
    for f in sys.argv[1:]:
        d = open(f, "rb").read(); tk = parse(d); print("=====", f[-46:], len(d), "字节，原样写回一致：", dump(tk) == d); show(tk)
