#!/usr/bin/env python3
"""从书库（Calibre-Web-Automated）里删掉指定书号的书。用法：cwa_delete.py 书号 [书号…]   用书库网页自己的删除接口（出厂默认账号）。"""
import os, re, sqlite3, sys, time, urllib.parse, urllib.request
sys.path.insert(0, os.path.expanduser("~/nas-admin/bin"))
import ebook_covers as ec
def titles():
    c = sqlite3.connect("file:%s/metadata.db?mode=ro" % ec.LIB, uri=True, timeout=10)
    r = dict(c.execute("select id, title from books").fetchall()); c.close(); return r
before = titles(); w = ec.Web()
for bid in [int(x) for x in sys.argv[1:]]:
    if bid not in before: print("书号 %d 不在书库里，跳过" % bid); continue
    page = w.op.open(ec.CWA + "/admin/book/%d" % bid, timeout=30).read().decode("utf-8", "replace")
    tok = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', page).group(1)
    req = urllib.request.Request(ec.CWA + "/delete/%d" % bid, data=urllib.parse.urlencode({"csrf_token": tok}).encode(),
                                 headers={"X-CSRFToken": tok, "Referer": ec.CWA + "/admin/book/%d" % bid})
    r = w.op.open(req, timeout=60); print("删除 %d《%s》：HTTP %s %s" % (bid, before[bid], r.status, re.sub(r"\s+", " ", r.read().decode("utf-8", "replace"))[:120]))
time.sleep(3)
after = titles(); print("删除前：", before); print("删除后：", after)
