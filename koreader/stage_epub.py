#!/usr/bin/env python3
"""步骤 608：把已经导出到 Kindle 的书的 EPUB 版复制到一个暂存目录（给 KOReader 用，它读不了 AZW3）。NAS 上跑，只读书库。
用法：stage_epub.py 暂存目录"""
import json, os, shutil, sqlite3, sys, hashlib
H = os.path.expanduser("~"); lib = H + "/Books/书库"; out = sys.argv[1]
skip = set(json.load(open(H + "/nas-admin/state/kindle/no-export.json")))
os.makedirs(out, exist_ok=True)
c = sqlite3.connect("file:%s/metadata.db?mode=ro" % lib, uri=True, timeout=5)
rows = c.execute("select b.id, b.title, b.path, d.name, (select group_concat(a.name, '、') from books_authors_link l join authors a on a.id=l.author where l.book=b.id) "
                 "from books b join data d on d.book=b.id and d.format='EPUB' order by b.id").fetchall()
for bid, title, path, name, authors in rows:
    if bid in skip: print("跳过（不导出）", bid, title); continue
    src = "%s/%s/%s.epub" % (lib, path, name)
    fn = ("%s - %s.epub" % (title, (authors or "").replace("|", ","))).replace("/", "／").replace(":", "：")
    shutil.copyfile(src, os.path.join(out, fn))
    print(hashlib.md5(open(src, "rb").read()).hexdigest(), os.path.getsize(src), fn)
