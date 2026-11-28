#!/usr/bin/env python3
"""从 Kindle 自己的波形表生成一份"夜间表"（步骤 640）。

思路：不让驱动把画面反色，而是让波形表自己"黑白对调"——系统照常画白底黑字，表把"逻辑灰度 L"
显示成"实际灰度 30 − L"。于是：
  · 每个普通格子用的都是原厂为那个**实际变化**标定好的序列：新表[逻辑 s → d] = 原表[实际 30−s → 30−d]。
    没有一帧电压是自己编的。
  · 驱动里给白底做的那套处理（REAGL：把变化的字旁边的白底像素标成 29 / 31 两个特殊级）照常工作，
    只是现在"逻辑白底"实际是黑底，于是黑底也有了残影清理：
      → 31（末尾一串正负交替的小脉冲）：原表的脉冲正负对调，再让它收尾时净往黑压几帧（--cleanup=topoff，默认；
         只对调、不加压的版本在真机上清不掉轮廓）。这是整张表里唯一不是原厂序列的地方。
      → 29（这个像素单独闪一下）：用原厂 GC16 的"黑 → 黑"。
      → 30（没变的底）：和原来一样不驱动。
  · 哪些格子有内容、哪些是空的，和原表一模一样（各模式的"性格"不变）；帧数、文件大小、文件头、INIT 表都不变。

输入 / 输出都是 /proc/eink/waveform/data 的格式（见 kindle_waveform.py）。

用法：
  night_waveform.py gen   原厂文件 输出文件     生成，并自检
  night_waveform.py check 原厂文件 夜间文件     只自检（核对一份已有的夜间文件确实是从这份原厂文件来的）
  night_waveform.py patch 原厂文件 夜间文件 输出  做一份"补丁"给 Kindle 上的 wf-apply.lua 用：只含两份文件不同的那些字节段

补丁格式（小端）：6 字节 "KWFP1\n"；u32 缓冲区长度（文件长度 − 头）；u32 段数；每段：u32 缓冲区内偏移、u32 长度、原厂字节、夜间字节。
偏移相对"缓冲区起点"（文件里 48 + 温度段数 + 1 的位置；内核里就是 mxc_epdc_wvaddr 指的那个物理地址）。
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kindle_waveform import Waveform  # noqa: E402

WHITE_BLOCK = (29, 30, 31)           # 白，和挨着它的两个特殊级
FLIP = bytes((0, 2, 1, 3)) + bytes(range(4, 256))    # 往黑 ↔ 往白


def phys(level):
    """逻辑灰度在夜间表里对应的实际灰度"""
    return 0 if level in WHITE_BLOCK else 30 - level


def source_mode(mode):
    """取"实际变化"的序列时查哪张表：GC16 / GL16 / REAGL / REAGLD 都查 GC16（它们除了白那一块以外本来就相同，
    而对调之后要用到的正是 GC16 里白那一块的原厂序列）；别的模式查自己"""
    return 2 if mode in (2, 3, 4, 5) else mode


def cells(w, mode, temp):
    """{(原来, 目标): 每帧一个值的 bytes}"""
    n, b = w.block(mode, temp)
    return n, {(s, d): bytes(b[f * 1024 + d * 32 + s] & 3 for f in range(n)) for s in range(32) for d in range(32)}


# "变化的字旁边的底色像素"（驱动标成 31 的那些）用什么序列清理：
#   pulse    原厂白底小脉冲的正负对调（步骤 640 第一版；真机上清不掉轮廓残影）
#   refresh  原厂 GC16 的"黑 → 黑"整段刷新（和标成 29 的像素一样；净推动 0）。真机上也清不掉——
#            我的解释：残影是"比黑浅一点"，一正一负相抵的序列把它推浅又推回来，差值还在；要清掉得净往黑推、让它在黑这一头"到底"。
#   topoff   对调后的小脉冲，但最后三分之一里"往白"的帧也改成"往黑"：前面照旧正负交替把颗粒晃松，最后连续往黑压。
#            25℃ 时是 15 帧里净往黑 5 帧。**这是自己编的序列，不是原厂标定的**，每次都有一点净推动。
#            另外保证每个温度段至少净往黑 MIN_NET 帧。真机上看过的只有 24–27℃ 这一段（净 5 帧）。
CLEANUP = "topoff"          # 默认就是真机上用的这一版；pulse / refresh 只留着复现当时的对照
MIN_NET = 3


def topoff(seq: bytes) -> bytes:
    f = bytearray(seq.translate(FLIP))
    act = [i for i, v in enumerate(f) if v in (1, 2)]
    if not act: return bytes(f)
    cut = act[-1] - (act[-1] - act[0] + 1) // 3                # 有内容的那一段的最后三分之一
    for i in act:
        if i > cut and f[i] == 2: f[i] = 1
    # 至少净往黑 MIN_NET 帧（步骤 641）：33–43℃ 两段的原厂脉冲只有 5、7 帧，"最后三分之一"里没有往白的帧可改，
    # 结果净值只有 1 帧——等于真机上清不掉轮廓的第一版。从末尾往前继续把往白的帧改成往黑，直到够数。
    for i in reversed(act):
        if f.count(1) - f.count(2) >= MIN_NET: break
        if f[i] == 2: f[i] = 1
    return bytes(f)


def night_cells(w, mode, temp):
    n, W = cells(w, mode, temp)
    gn, G = cells(w, source_mode(mode), temp)
    if gn != n:
        raise ValueError(f"模式 {mode} 和它要查的表帧数不同（{n} / {gn}）")
    null = bytes(n)
    out = {}
    for (s, d), seq in W.items():
        if seq == null:
            out[(s, d)] = null                                   # 原来不驱动的格子，仍然不驱动
            continue
        for x in (s, d):
            if x % 2 and x not in WHITE_BLOCK:
                raise ValueError(f"模式 {mode} 的格子 {s}→{d} 用到了没见过的特殊级 {x}")
        if d == 31 and CLEANUP == "pulse":
            out[(s, d)] = seq.translate(FLIP)                    # 清理脉冲：正负对调
            continue
        if d == 31 and CLEANUP == "topoff":
            out[(s, d)] = topoff(seq)
            continue
        new = G[(phys(s), phys(d))]
        if new == null:
            raise ValueError(f"模式 {mode} 的格子 {s}→{d} 对调后没有可用的原厂序列")
        out[(s, d)] = new
    return n, out


def generate(raw: bytes) -> bytes:
    w = Waveform(raw)
    out = bytearray(raw)
    for mode in range(1, w.modes):                               # 0 = INIT，不动
        for temp in range(w.temps):
            n, N = night_cells(w, mode, temp)
            o = w._q(w.mode_off[mode] + 8 * temp)
            start = w.base + o + 8
            for f in range(n):
                frame = bytearray(1024)
                for (s, d), seq in N.items():
                    frame[d * 32 + s] = seq[f]
                out[start + f * 1024 : start + (f + 1) * 1024] = frame
    return bytes(out)


def check(stock: bytes, night: bytes):
    """返回 (检查项数, 不对的说明列表)"""
    a, b = Waveform(stock), Waveform(night)
    bad, n_checks = [], 0

    def ok(cond, what):
        nonlocal n_checks
        n_checks += 1
        if not cond:
            bad.append(what)

    ok(len(stock) == len(night), "文件大小变了")
    ok(stock[: a.base] == night[: b.base], "文件头或温度分界变了")
    ok(a.mode_off == b.mode_off, "模式表变了")
    last = a.base + a._q(a.mode_off[a.modes - 1] + 8 * (a.temps - 1))
    end_tables = last + 8 + a.block(a.modes - 1, a.temps - 1)[0] * 1024
    ok(stock[end_tables:] == night[end_tables:], "8 张表之后的附加数据变了")
    for t in range(a.temps):
        ok(a.block(0, t) == b.block(0, t), f"INIT 表变了（温度段 {t}）")
    for m in range(1, a.modes):
        g = source_mode(m)
        for t in range(a.temps):
            n, W = cells(a, m, t); n2, N = cells(b, m, t); _, G = cells(a, g, t)
            null = bytes(n)
            ok(n == n2, f"模式 {m} 温度段 {t} 帧数变了")
            ok(all(3 not in v for v in N.values()), f"模式 {m} 温度段 {t} 出现了数值 3")
            ok({k for k, v in W.items() if v != null} == {k for k, v in N.items() if v != null}, f"模式 {m} 温度段 {t}：有内容的格子集合变了")
            # 普通格子：新表[s→d] == 原厂[30−s → 30−d]（查 GC16 或自己）
            ok(all(N[(s, d)] == G[(30 - s, 30 - d)] for s in range(0, 30, 2) for d in range(0, 30, 2) if W[(s, d)] != null),
               f"模式 {m} 温度段 {t}：普通格子不是原厂序列的对调")
            # 逻辑白（实际黑）这一头
            ok(all(N[(s, d)] == G[(0, 30 - d)] for s in WHITE_BLOCK for d in range(0, 30, 2) if W[(s, d)] != null), f"模式 {m} 温度段 {t}：从白出发的格子不对")
            ok(all(N[(s, d)] == G[(30 - s, 0)] for s in range(0, 30, 2) for d in (29, 30) if W[(s, d)] != null), f"模式 {m} 温度段 {t}：变成白的格子不对")
            ok(all(N[(s, d)] == G[(0, 0)] for s in WHITE_BLOCK for d in (29, 30) if W[(s, d)] != null), f"模式 {m} 温度段 {t}：白 → 白（要驱动的）不是原厂的黑 → 黑")
            if CLEANUP == "pulse":
                ok(all(N[(s, 31)] == W[(s, 31)].translate(FLIP) for s in range(32)), f"模式 {m} 温度段 {t}：清理脉冲不是原来的正负对调")
            elif CLEANUP == "topoff":
                ok(all(N[(s, 31)] == topoff(W[(s, 31)]) for s in range(32)), f"模式 {m} 温度段 {t}：清理格子不是预期的收尾脉冲")
            else:
                ok(all(N[(s, 31)] == G[(0, 0)] for s in range(32) if W[(s, 31)] != null), f"模式 {m} 温度段 {t}：清理格子不是原厂的黑 → 黑")
            # 每个格子的净推动量：对调后的"逻辑 s→d"应当等于原厂"实际 30−s → 30−d"的净推动量（电荷上没有新东西）
            net = lambda v: v.count(2) - v.count(1)
            ok(all(net(N[(s, d)]) == net(G[(phys(s), phys(d))]) for (s, d) in N if d != 31 and W[(s, d)] != null), f"模式 {m} 温度段 {t}：净推动量对不上")
            lim = 2 if CLEANUP != "topoff" else max(MIN_NET, (sum(v in (1, 2) for v in W[(30, 31)]) + 2) // 3 + 1)
            ok(all(abs(net(N[(s, 31)])) <= lim and net(N[(s, 31)]) <= 0 for s in range(32) if W[(s, 31)] != null), f"模式 {m} 温度段 {t}：清理脉冲的净推动量超出预期（上限 {lim} 帧，只许往黑）")
            if CLEANUP == "topoff":
                ok(all(-net(N[(s, 31)]) >= MIN_NET for s in range(32) if W[(s, 31)] != null), f"模式 {m} 温度段 {t}：清理脉冲净往黑不到 {MIN_NET} 帧")
    return n_checks, bad


def make_patch(stock: bytes, night: bytes) -> bytes:
    import struct
    base = Waveform(stock).base
    a, b = stock[base:], night[base:]
    if stock[:base] != night[:base] or len(a) != len(b):
        raise ValueError("两份文件的头或长度不同，不能做补丁")
    runs, i, n = [], 0, len(a)
    while i < n:
        if a[i] == b[i]:
            i += 1; continue
        j = last = i
        while j < n and j - last <= 16:                      # 相隔不到 16 字节的不同处并成一段
            if a[j] != b[j]: last = j
            j += 1
        runs.append((i, last + 1 - i)); i = last + 1
    out = bytearray(b"KWFP1\n") + struct.pack("<II", n, len(runs))
    for off, ln in runs:
        out += struct.pack("<II", off, ln) + a[off : off + ln] + b[off : off + ln]
    return bytes(out)


def main(argv):
    global CLEANUP
    if len(argv) > 1 and argv[1].startswith("--cleanup="):
        CLEANUP = argv[1].split("=", 1)[1]; argv = [argv[0]] + argv[2:]
        if CLEANUP not in ("pulse", "refresh", "topoff"):
            print("--cleanup 只能是 pulse、refresh 或 topoff"); return 2
    if len(argv) == 5 and argv[1] == "patch2":                   # 两份夜间文件之间的补丁（"原厂"一栏 = 第一份，"夜间"一栏 = 第二份）
        a, b = open(argv[2], "rb").read(), open(argv[3], "rb").read()
        p = make_patch(a, b); open(argv[4], "wb").write(p)
        import hashlib, struct
        print(f"补丁 {argv[4]}：{len(p)} 字节，{struct.unpack_from('<I', p, 10)[0]} 段；整份 md5 第一份 {hashlib.md5(a).hexdigest()} 第二份 {hashlib.md5(b).hexdigest()}")
        return 0
    if len(argv) == 5 and argv[1] == "patch":
        stock, night = open(argv[2], "rb").read(), open(argv[3], "rb").read()
        n, bad = check(stock, night)
        if bad:
            print(f"自检 {n} 项，{len(bad)} 项不对，没有做补丁"); return 1
        p = make_patch(stock, night); open(argv[4], "wb").write(p)
        import hashlib, struct
        base = Waveform(stock).base
        print(f"补丁 {argv[4]}：{len(p)} 字节，{struct.unpack_from('<I', p, 10)[0]} 段；缓冲区 md5 原厂 {hashlib.md5(stock[base:]).hexdigest()} 夜间 {hashlib.md5(night[base:]).hexdigest()}；"
              f"整份 md5 原厂 {hashlib.md5(stock).hexdigest()} 夜间 {hashlib.md5(night).hexdigest()}")
        return 0
    if len(argv) != 4 or argv[1] not in ("gen", "check"):
        print(__doc__); return 2
    stock = open(argv[2], "rb").read()
    if argv[1] == "gen":
        night = generate(stock)
        n, bad = check(stock, night)
        if bad:
            print(f"自检 {n} 项，{len(bad)} 项不对，没有写文件："); [print("  " + x) for x in bad[:20]]; return 1
        open(argv[3], "wb").write(night)
        changed = sum(1 for x, y in zip(stock, night) if x != y)
        print(f"已生成 {argv[3]}（{len(night)} 字节，和原厂相比改了 {changed} 字节）；自检 {n} 项全过")
        return 0
    n, bad = check(stock, open(argv[3], "rb").read())
    print(f"自检 {n} 项，{len(bad)} 项不对"); [print("  " + x) for x in bad[:20]]
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
