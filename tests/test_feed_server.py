#!/usr/bin/env python3
"""NAS 接收服务（feed_server.py）的离线测试，重点是步骤 583 的备份包：python3 tests/test_feed_server.py
做法：把服务拷到临时目录里的 bin/ 下起一个真的进程（监听 127.0.0.1 的空闲端口），用 HTTP 真的传。"""
import http.client, io, os, shutil, socket, subprocess, sys, tarfile, tempfile, time
here = os.path.dirname(os.path.abspath(__file__))
ok = 0
def eq(got, want, what):
    global ok
    assert got == want, "%s\n  得到：%r\n  应为：%r" % (what, got, want); ok += 1

T = tempfile.mkdtemp(); ROOT = T + "/feed"; UP = T + "/state/up"; BIN = T + "/bin"; DATA = T + "/archive/kindle-voyage/data"
os.makedirs(ROOT); os.makedirs(BIN); shutil.copy(os.path.join(here, "..", "server", "feed_server.py"), BIN + "/kindle_feed_server.py")
open(ROOT + "/dash.txt", "w").write("hello")
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
srv = subprocess.Popen([sys.executable, BIN + "/kindle_feed_server.py", ROOT, UP, "127.0.0.1", str(port)], stderr=open(T + "/server.log", "w"))
try:
    for _ in range(50):
        try: socket.create_connection(("127.0.0.1", port), timeout=0.2).close(); break
        except OSError: time.sleep(0.1)
    def req(method, path, body=None, headers=None):
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=20); c.request(method, path, body=body, headers=headers or {}); r = c.getresponse(); d = r.read(); c.close(); return r.status, d
    def tgz(files):
        b = io.BytesIO()
        with tarfile.open(fileobj=b, mode="w:gz") as t:
            for name, data in files:
                ti = tarfile.TarInfo(name); ti.size = len(data); t.addfile(ti, io.BytesIO(data))
        return b.getvalue()
    backups = lambda: sorted(os.listdir(DATA)) if os.path.isdir(DATA) else []

    eq(req("GET", "/dash.txt"), (200, b"hello"), "只读目录照常提供")
    eq(req("PUT", "/up/clippings.txt", b"abc")[0], 200, "剪贴照常能传"); eq(open(UP + "/clippings.txt", "rb").read(), b"abc", "内容对")
    eq(req("PUT", "/up/status.json", b"{}")[0], 200, "状态照常能传")
    eq(req("PUT", "/up/evil.sh", b"x")[0], 404, "别的名字不收")
    eq(req("PUT", "/up/../feed/dash.txt", b"x")[0], 404, "带路径的名字不收"); eq(open(ROOT + "/dash.txt").read(), "hello", "只读目录里的文件没被动")
    eq(req("PUT", "/up/status.json", b"x" * (70 << 10))[0], 413, "超过大小上限不收")
    eq(req("GET", "/up/clippings.txt")[0], 404, "传上来的东西不会被再发出去")

    import hashlib
    MAN = "mnt/us/claude/backup-tmp/MANIFEST"
    FILES = [("mnt/us/documents/My Clippings.txt", b"clip"), ("mnt/us/documents/NAS/书 A.sdr/书 Aabc.azw3r", b"hl" * 40), ("mnt/us/claude/reading/2026-11-27", b"1200"),
             ("mnt/us/claude/backup-tmp/db/cc.db", b"db" * 500), ("mnt/us/koreader/settings.reader.lua", b"s"), ("mnt/us/emergency.sh", b"hook")]
    def manifest(files): return "".join("%s  %s\n" % (hashlib.md5(d).hexdigest(), n) for n, d in files).encode()
    def pack(files, man=None, listed=None): return tgz(files + ([(MAN, manifest(listed if listed is not None else files) if man is None else man)]))
    good = pack(FILES)
    st, body = req("PUT", "/up/kindle-data.tgz", good)
    eq((st, body), (200, b"ok %d\n" % len(good)), "好的备份包（清单里 6 个文件都在、指纹都对）：收下")
    eq(len(backups()), 1, "存进备份目录一份"); eq(backups()[0].startswith("kindle-data-20") and backups()[0].endswith(".tgz"), True, "文件名带时间")
    eq(open(os.path.join(DATA, backups()[0]), "rb").read(), good, "存下来的和传上来的逐字节相同")
    eq(open(UP + "/kindle-data.tgz", "rb").read(), good, "上传目录里也留着最新一份")
    bad = lambda blob, what: eq(req("PUT", "/up/kindle-data.tgz", blob)[0], 422, what)
    bad(b"this is not a tarball at all" * 100, "不是压缩包：拒收（Kindle 会记为失败）")
    bad(good[:len(good) // 2], "传了一半的压缩包：拒收")
    bad(tgz(FILES), "没有清单：拒收")
    bad(pack(FILES[:3], listed=FILES), "清单里列了 6 个、包里只有 3 个（打包中途出错的那种）：拒收（审查意见 1）")
    bad(pack([FILES[0], (FILES[1][0], b"changed")] + FILES[2:], listed=FILES), "有一个文件内容和清单里的指纹对不上：拒收")
    bad(pack(FILES[:3]), "清单只列了 3 个文件：太少，拒收")
    bad(pack(FILES, man=b"garbage line\n"), "清单格式不对：拒收")
    # 截在各种位置的包（先解开成 tar 再截，再压回去）
    import gzip as _gz
    raw = _gz.decompress(good)
    for cut, what in ((512 * 3, "截在第二个文件的头后面"), (len(raw) // 2, "截在中间"), (len(raw) - 2048, "只缺结尾")):
        bad(_gz.compress(raw[:cut]), "被截断的包（%s）：拒收" % what)
    bad(good[:-6] + b"\0" * 6, "压缩流尾部的校验和不对：拒收")
    many = io.BytesIO()
    with tarfile.open(fileobj=many, mode="w:gz") as t_:
        for i_ in range(20500): t_.addfile(tarfile.TarInfo("e/%d" % i_))
    bad(many.getvalue(), "两万多个空文件的包：拒收")
    # 小包声称里面有一个巨大的"长文件名"：检查时不许把内存撑大（审查意见 4）
    import struct
    def longname_bomb(size):
        ti = tarfile.TarInfo("././@LongLink"); ti.type = tarfile.GNUTYPE_LONGNAME; ti.size = size
        b = io.BytesIO(); g = _gz.GzipFile(fileobj=b, mode="wb"); g.write(ti.tobuf(tarfile.GNU_FORMAT))
        z = b"\0" * (1 << 20)
        for _ in range(size >> 20): g.write(z)
        g.close(); return b.getvalue()
    bomb = longname_bomb(600 << 20)
    eq(len(bomb) < (2 << 20), True, "炸弹包本身不到 2MB")
    import resource
    def rss_mb(pid):
        for line in open("/proc/%d/status" % pid):
            if line.startswith("VmHWM"): return int(line.split()[1]) // 1024
    before_mb = rss_mb(srv.pid); bad(bomb, "声称有 600MB 文件名的包：拒收"); after_mb = rss_mb(srv.pid)
    eq(after_mb - before_mb < 64, True, "检查它时服务的内存峰值没有明显变大（前 %d MB，后 %d MB）" % (before_mb, after_mb))
    eq((len(backups()), open(UP + "/kindle-data.tgz", "rb").read() == good), (1, True), "拒收的都不进备份目录，也不覆盖上一份好的")
    eq([f for f in os.listdir(UP) if f.endswith(".part")], [], "没留下半截文件")
    eq([f for f in os.listdir(DATA) if f.endswith(".part")], [], "备份目录里也没有半截文件")
    # 备份目录写不进去：明确回失败，不留半截文件（审查意见 9）
    os.rename(DATA, DATA + ".moved"); open(DATA, "w").write("这里本该是目录")
    eq(req("PUT", "/up/kindle-data.tgz", good)[0], 500, "存档目录不可用：回 500（Kindle 记为失败）")
    eq([f for f in os.listdir(UP) if f.endswith(".part")], [], "仍然不留半截文件")
    os.remove(DATA); os.rename(DATA + ".moved", DATA)
    # 旧包的保留规则（直接调函数）：最新 30 份 + 近 90 天每天最后一份 + 每月最后一份
    import importlib.util, datetime
    sys.argv = ["x", ROOT, UP, "127.0.0.1", "0"]
    spec = importlib.util.spec_from_file_location("fs", BIN + "/kindle_feed_server.py"); fs = importlib.util.module_from_spec(spec); spec.loader.exec_module(fs)
    now_ = time.mktime((2026, 11, 27, 12, 0, 0, 0, 0, -1)); names = []
    for d in range(0, 400):                                              # 400 天里每天 3 份
        day = datetime.date(2026, 11, 27) - datetime.timedelta(days=d)
        names += ["kindle-data-%s-%02d0000.tgz" % (day.strftime("%Y%m%d"), h) for h in (1, 9, 21)]
    names += ["别的文件.txt", "kindle-data-乱写的.tgz", "kindle-data-1.tgz", "kindle-data-20200101-0000.tgz", "kindle-data-20261127-090000.tgz.123.456.part"]
    gone = set(fs.prune(names, now_)); kept = [n for n in names if n not in gone]
    eq(all(n in kept for n in sorted(n for n in names if n.startswith("kindle-data-2026112"))[-30:]), True, "最新的 30 份都留着")
    eq(("kindle-data-20261001-210000.tgz" in kept, "kindle-data-20261001-090000.tgz" in kept), (True, False), "57 天前那天：只留当天最后一份")
    eq(("kindle-data-20260630-210000.tgz" in kept, "kindle-data-20260629-210000.tgz" in kept, "kindle-data-20260615-210000.tgz" in kept), (True, False, False), "150 天前：只留每个月最后一份")
    eq(all(n in kept for n in ("别的文件.txt", "kindle-data-乱写的.tgz", "kindle-data-1.tgz", "kindle-data-20200101-0000.tgz", "kindle-data-20261127-090000.tgz.123.456.part")), True, "名字不合规的文件一律不碰（包括排在最前面的）")
    eq(len(kept) < 30 + 92 + 15 + 3, True, "400 天、1200 份里最后留下 %d 份" % len(kept))
    eq(fs.prune(["kindle-data-20261127-010000.tgz"], now_), [], "只有一份：不删")
    eq(srv.poll(), None, "服务一直活着")
finally:
    srv.terminate(); srv.wait()
print("全部通过：%d 项" % ok)
