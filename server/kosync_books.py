#!/usr/bin/env python3
"""书库里每个书文件的"KOReader 文档指纹"（步骤 554）。NAS 上普通用户运行，Python 3.8，只用标准库。
进度同步协议里，一本书不是靠书名而是靠文件指纹来认的：KOReader 的做法是从文件里隔着越来越大的间距取 12 小块（每块 1024 字节）算 md5，
不用读完整个文件。这里照同样的办法给书库里每个 EPUB / AZW3 / MOBI / PDF 算一遍，存成 指纹 → 哪本书 的对照表，
这样客户端报上来一个指纹，就知道它说的是哪本书。
算法是照 KOReader 源码的 util.partialMD5 写的；是否和 Readest 实际发来的一致，要等手机第一次同步后对一下（见 requests.log）。
输出：~/nas-admin/state/kosync/books.json"""
import hashlib, json, os, sqlite3, time

H = "/volume1/homes/JamesNolan17"
LIB = H + "/Books/书库"
OUT = H + "/nas-admin/state/kosync/books.json"


def partial_md5(path):
    m = hashlib.md5(); step, size = 1024, 1024
    with open(path, "rb") as fh:
        for i in range(-1, 11):
            off = 0 if i < 0 else step << (2 * i)
            fh.seek(off)
            chunk = fh.read(size)
            if not chunk: break
            m.update(chunk)
    return m.hexdigest()


def opds_copy(bid, fmt):
    """手机从书库下载到的那一份：书库在下载时会把书名作者写进文件（只改 content.opf，正文不变；2026-11-26 实测两次下载逐字节相同），
    所以它的指纹和书库里存的那份不一样，要单独算。用书库的出厂默认账号下载到临时文件。"""
    import base64, tempfile, urllib.request
    req = urllib.request.Request("http://192.168.1.2:8083/opds/download/%d/%s/" % (bid, fmt.lower()),
                                 headers={"Authorization": "Basic " + base64.b64encode((os.environ.get("CWA_USER", "admin") + ":" + os.environ.get("CWA_PASS", "admin123")).encode()).decode()})
    with urllib.request.urlopen(req, timeout=120) as r, tempfile.NamedTemporaryFile(suffix="." + fmt.lower()) as tmp:
        while True:
            chunk = r.read(1 << 16)
            if not chunk: break
            tmp.write(chunk)
        tmp.flush()
        return partial_md5(tmp.name), os.path.getsize(tmp.name)


def main():
    c = sqlite3.connect("file:%s/metadata.db?mode=ro" % LIB, uri=True, timeout=10)
    rows = c.execute("select b.id, b.title, b.path, d.format, d.name from books b join data d on d.book=b.id").fetchall(); c.close()
    try: old = json.load(open(OUT, encoding="utf-8"))["books"]
    except Exception: old = {}
    done = {(b["id"], b["format"], b["mtime"]): (h, b) for h, b in old.items() if b.get("source") == "opds"}      # 下载版算过、书库文件没变的不重新下载
    out = {}
    for bid, title, path, fmt, name in rows:
        p = "%s/%s/%s.%s" % (LIB, path, name, fmt.lower())
        if not os.path.exists(p): continue
        mt = int(os.path.getmtime(p))
        out[partial_md5(p)] = {"id": bid, "title": title, "format": fmt, "source": "library", "file": os.path.relpath(p, LIB), "size": os.path.getsize(p), "mtime": mt}
        if fmt != "EPUB": continue
        if (bid, fmt, mt) in done:
            h, b = done[(bid, fmt, mt)]; out.setdefault(h, b); continue
        try:
            h, size = opds_copy(bid, fmt)
            out.setdefault(h, {"id": bid, "title": title, "format": fmt, "source": "opds", "file": os.path.relpath(p, LIB), "size": size, "mtime": mt})
        except Exception as e:
            print("书号 %d 的下载版没算成：%r" % (bid, e))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    json.dump({"at": time.strftime("%F %T"), "books": out}, open(OUT + ".tmp", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    os.replace(OUT + ".tmp", OUT)
    return out


if __name__ == "__main__":
    for h, b in main().items(): print(h, b["format"], b.get("source", ""), b["id"], b["title"])
