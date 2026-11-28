#!/usr/bin/env python3
"""Kindle 用的小网页服务（步骤 543，替换原来的 python3 -m http.server）。Python 3.8，只用标准库。

  kindle_feed_server.py <只读提供的目录> <上传存放目录> <监听地址> [端口=8490]

和原来一样：只读提供一个目录（仪表盘数据、书单、书、封面）。
新增：Kindle 可以把少数几个固定名字的文件传上来（它那边没有别的办法把划线交给 NAS）：
  PUT /up/clippings.txt   Kindle 的"我的剪贴"原文件（上限 16MB）
  PUT /up/status.json     Kindle 的状态小结（上限 64KB，留给以后的阅读进度接力）
  PUT /up/kindle-data.tgz Kindle 的个人数据备份包（步骤 583，上限 32MB）：包里带一份清单（每个文件的指纹），这里照着清单逐个核对，
                          全对才按时间存进备份目录（本脚本所在目录的上一级/archive/kindle-voyage/data/）；不合格回 422，Kindle 记为失败。
                          旧包的保留：最新 30 份 + 近 90 天每天最后一份 + 每月最后一份
只收这三个名字，写到上传目录里（不在只读提供的目录里，所以传上来的东西不会被再发出去），先写临时文件再改名。
传上来的内容只当数据解析，不执行。"""
import gzip, hashlib, http.server, os, shutil, subprocess, sys, tarfile, threading, time

ROOT, UP, BIND = sys.argv[1], sys.argv[2], sys.argv[3]
PORT = int(sys.argv[4]) if len(sys.argv) > 4 else 8490
ALLOW = {"clippings.txt": 16 << 20, "status.json": 64 << 10, "kindle-data.tgz": 32 << 20}
BACKUPS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "archive", "kindle-voyage", "data")
MANIFEST = "mnt/us/claude/backup-tmp/MANIFEST"
UNPACKED_MAX = 256 << 20          # 备份包解开后最多这么大（正常是几 MB）
READ_MAX = 4 << 20                # 检查时一次最多读这么多（防"声明自己有一个巨大的文件名"之类的包把内存撑爆）


class Guard:
    """包在解压流外面：限制单次读取和总读取量。tarfile 只通过它读。"""
    def __init__(self, f): self.f, self.total = f, 0
    def read(self, n=-1):
        if n is None or n < 0 or n > READ_MAX: raise ValueError("read of %r bytes refused" % n)
        d = self.f.read(n); self.total += len(d)
        if self.total > UNPACKED_MAX: raise ValueError("archive unpacks to more than %d bytes" % UNPACKED_MAX)
        return d
    def seek(self, pos, whence=0):
        if whence != 0 or pos < 0 or pos > UNPACKED_MAX: raise ValueError("seek refused")
        return self.f.seek(pos)
    def tell(self): return self.f.tell()
    def seekable(self): return True


def check_backup(path):
    """步骤 583：检查 Kindle 传来的备份包。包里必须有一份清单（每行"指纹  路径"），清单里的每个文件都得在包里、指纹对得上。
    返回 (文件数, "")；不合格返回 (0, 原因)。只读、不解到磁盘、不执行；内存用量有上限。"""
    try:
        with gzip.open(path, "rb") as g:
            with tarfile.open(fileobj=Guard(g), mode="r:", encoding="utf-8", errors="surrogateescape") as t:
                seen, want, members = {}, None, 0
                for m in t:
                    members += 1
                    if members > 20000: return 0, "too many members"          # 正常是几百个；防"几十万个空文件"的包白白耗内存
                    if not m.isfile(): continue
                    f = t.extractfile(m); h = hashlib.md5(); keep = [] if m.name == MANIFEST else None
                    while True:
                        chunk = f.read(65536)
                        if not chunk: break
                        h.update(chunk)
                        if keep is not None: keep.append(chunk)
                    seen[m.name] = h.hexdigest()
                    if keep is not None: want = b"".join(keep).decode("utf-8", "surrogateescape")
            while g.read(65536): pass                                   # 读到压缩流的结尾：尾部的校验和不对会在这里报错
    except Exception as e:
        return 0, "unreadable archive: %r" % e
    if want is None: return 0, "no manifest in archive"
    n = 0
    for line in want.split("\n"):
        if not line.strip(): continue
        digest, _, name = line.partition("  ")
        if len(digest) != 32 or not name: return 0, "bad manifest line: %r" % line[:80]
        if seen.get(name) != digest: return 0, "manifest mismatch: %r" % name[:120]
        n += 1
    if n < 5: return 0, "manifest lists only %d files" % n
    return n, ""


def prune(names, now=None):
    """决定备份目录里哪些旧包可以删。留：最新的 30 份；近 90 天每天的最后一份；每个月的最后一份（一直留）。返回要删的文件名。"""
    now = time.time() if now is None else now
    stamp = lambda f: f[len("kindle-data-"):-len(".tgz")]             # 20261127-031500
    ok = sorted(f for f in names if f.startswith("kindle-data-") and f.endswith(".tgz") and len(stamp(f)) == 15 and stamp(f).replace("-", "").isdigit())
    keep = set(ok[-30:])
    day_limit = time.strftime("%Y%m%d", time.localtime(now - 90 * 86400))
    last_of = {}
    for f in ok:
        last_of["m" + stamp(f)[:6]] = f
        if stamp(f)[:8] >= day_limit: last_of["d" + stamp(f)[:8]] = f
    keep.update(last_of.values())
    return [f for f in ok if f not in keep]


def store_backup(path):
    """检查刚传上来的备份包，没问题就按时间存进 BACKUPS，并按 prune() 的规则清掉旧包。返回 (成功?, 说明)。"""
    n, why = check_backup(path)
    if not n: return False, why
    os.makedirs(BACKUPS, exist_ok=True)
    dst = os.path.join(BACKUPS, "kindle-data-%s.tgz" % time.strftime("%Y%m%d-%H%M%S"))
    part = "%s.%d.%d.part" % (dst, os.getpid(), threading.get_ident())
    try:
        shutil.copyfile(path, part); os.replace(part, dst)
    finally:
        if os.path.exists(part): os.remove(part)
    for f in prune(os.listdir(BACKUPS)):
        try: os.remove(os.path.join(BACKUPS, f))
        except OSError: pass
    return True, "%d files verified -> %s" % (n, os.path.basename(dst))


def tidy_now():
    """步骤 564：刚收到 Kindle 的剪贴文件，马上让归档程序跑一遍（不等每分钟的循环），
    这样 Kindle 在同一次同步里就能把整理好的那份取回去。起不来也不影响上传本身。"""
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        log = open(os.path.join(os.path.dirname(here), "logs", "kindle-clippings.log"), "ab")
        p = subprocess.Popen([sys.executable, os.path.join(here, "kindle_clippings.py")], stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                             close_fds=True, start_new_session=True)
        log.close()
        threading.Thread(target=p.wait, daemon=True).start()               # 收尸，免得留下僵尸进程
    except Exception as e:
        sys.stderr.write("%s 没能触发划线归档：%r\n" % (time.strftime("%F %T"), e))


class Handler(http.server.SimpleHTTPRequestHandler):
    timeout = 180                                                       # 对面半路没了动静：3 分钟后放手，不让线程和半截文件一直挂着

    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def do_PUT(self):
        name = self.path[4:] if self.path.startswith("/up/") else ""
        if name not in ALLOW:
            self.send_error(404, "not accepted"); return
        try:
            n = int(self.headers.get("Content-Length", "-1"))
        except ValueError:
            n = -1
        if n <= 0 or n > ALLOW[name]:
            self.send_error(413, "bad size"); return
        os.makedirs(UP, exist_ok=True)
        tmp = os.path.join(UP, ".%s.%d.%d.part" % (name, os.getpid(), threading.get_ident()))
        try:
            left = n
            with open(tmp, "wb") as fh:                                 # 边收边写盘（备份包可能有几十 MB，不整个放在内存里）
                while left > 0:
                    chunk = self.rfile.read(min(left, 65536))
                    if not chunk: break
                    fh.write(chunk); left -= len(chunk)
            if left:
                self.send_error(400, "short body"); return
            if name == "kindle-data.tgz":
                good, why = store_backup(tmp)
                sys.stderr.write("%s 备份包 %d 字节：%s\n" % (time.strftime("%F %T"), n, why))
                if not good:
                    self.send_error(422, "bad archive"); return
            os.replace(tmp, os.path.join(UP, name))
        except Exception as e:                                          # 写盘或存档出错（磁盘满、目录不可写、对面断线）：明确回失败
            sys.stderr.write("%s 收 %s 时出错：%r\n" % (time.strftime("%F %T"), name, e))
            try: self.send_error(500, "store failed")
            except Exception: pass
            return
        finally:
            if os.path.exists(tmp): os.remove(tmp)                      # 任何没走到"改名成正式文件"的情况都不留半截文件
        if name == "clippings.txt": tidy_now()
        body = b"ok %d\n" % n
        self.send_response(200)
        self.send_header("Content-Type", "text/plain"); self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s %s\n" % (time.strftime("%F %T"), self.client_address[0], fmt % args))


if __name__ == "__main__":
    try:                                                                # 启动时清掉上次留下的半截文件（进程被结束时来不及清的）
        for f in os.listdir(UP):
            p = os.path.join(UP, f)
            if f.startswith(".") and f.endswith(".part") and time.time() - os.path.getmtime(p) > 600: os.remove(p)      # 只清放了 10 分钟以上的（另一个监听进程可能正在收）
    except OSError:
        pass
    http.server.ThreadingHTTPServer((BIND, PORT), Handler).serve_forever()
