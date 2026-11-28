#!/usr/bin/env python3
"""把 AZW3 / MOBI 里的正文原始字节流解出来（只支持不加密、PalmDOC 压缩，书库转出来的都是这种）。只用标准库。
Kindle 的划线和阅读位置记的就是这个字节流里的偏移（位置号 ≈ 偏移 ÷ 150 + 1），所以书的内容变了以后要靠它重新定位（步骤 571）。
用法：kf8text.py 书.azw3 [输出文件]      不给输出文件就只打印长度和开头"""
import struct, sys


def palmdoc(data):
    out = bytearray(); i = 0; n = len(data)
    while i < n:
        c = data[i]; i += 1
        if c >= 0xC0: out.append(0x20); out.append(c ^ 0x80)
        elif c >= 0x80:
            c = (c << 8) | data[i]; i += 1
            dist = (c >> 3) & 0x7FF; ln = (c & 7) + 3
            for _ in range(ln): out.append(out[-dist])
        elif c >= 0x09 or c == 0: out.append(c)
        else: out += data[i:i + c]; i += c
    return bytes(out)


def rawml(path):
    d = open(path, "rb").read()
    nrec = struct.unpack_from(">H", d, 76)[0]
    offs = [struct.unpack_from(">I", d, 78 + 8 * i)[0] for i in range(nrec)] + [len(d)]
    rec = lambda i: d[offs[i]:offs[i + 1]]
    r0 = rec(0)
    comp, _, tlen, tcount, _, enc = struct.unpack_from(">HHIHHH", r0, 0)
    assert r0[16:20] == b"MOBI", "不是 MOBI / AZW3"
    assert enc == 0, "这本书加密了，解不了"
    assert comp in (1, 2), "压缩方式 %d 不支持" % comp
    hlen = struct.unpack_from(">I", r0, 20)[0]
    flags = struct.unpack_from(">H", r0, 0xF2)[0] if hlen >= 0xE4 else 0
    out = bytearray()
    for i in range(1, tcount + 1):
        r = rec(i)
        for bit in range(15, 0, -1):                       # 每条记录尾巴上可能挂着的附加数据：倒着读变长整数，按它切掉
            if flags & (1 << bit):
                size = 0; shift = 0
                for b in reversed(r[-4:]):
                    size |= (b & 0x7F) << shift; shift += 7
                    if b & 0x80: break
                r = r[:-size] if size else r
        if flags & 1: r = r[:-((r[-1] & 3) + 1)]             # 跨记录的多字节字符补丁
        out += palmdoc(r) if comp == 2 else r
    return bytes(out[:tlen]) if len(out) >= tlen else bytes(out)


if __name__ == "__main__":
    t = rawml(sys.argv[1]); print("正文字节流 %d 字节（约 %d 个位置）" % (len(t), len(t) // 150 + 1))
    if len(sys.argv) > 2: open(sys.argv[2], "wb").write(t)
    else: print(t[:300].decode("utf-8", "replace"))
