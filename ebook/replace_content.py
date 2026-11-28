#!/usr/bin/env python3
"""把书库里某本书的正文换成一份改好的 EPUB，再让书库用它重新生成 AZW3（步骤 542）。书号、书名、作者、封面都不变。
用法：replace_content.py 书号 改好的.epub
步骤：上传 EPUB 作为这本书的一个格式 → 确认 EPUB 已在书的文件夹里 → 删掉旧的 AZW3 格式 → 让书库把 EPUB 转成 AZW3 → 等新 AZW3 出现。
任何一步不对就停，不往下做（比如 EPUB 没传上去就绝不删 AZW3）。"""
import glob, io, os, re, sqlite3, sys, time, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ebook_covers as ec

bid, epub = int(sys.argv[1]), sys.argv[2]
c = sqlite3.connect("file:%s/metadata.db?mode=ro" % ec.LIB, uri=True, timeout=10)
path = c.execute("select path from books where id=?", (bid,)).fetchone()[0]; c.close()
folder = os.path.join(ec.LIB, path)
ls = lambda ext: glob.glob(os.path.join(glob.escape(folder), "*." + ext))
print("书的文件夹：", path, "| 现有：", sorted(os.path.basename(x) for x in ls("*") if not x.endswith((".jpg", ".opf"))))
w = ec.Web()
page = w.op.open(ec.CWA + "/admin/book/%d" % bid, timeout=30).read().decode("utf-8", "replace")
tok = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', page).group(1)

def multipart(fields, files):
    bnd = "----r" + uuid.uuid4().hex; b = io.BytesIO()
    for k, v in fields: b.write(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % (bnd, k, v)).encode())
    for k, fn, data in files: b.write(("--%s\r\nContent-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\nContent-Type: application/epub+zip\r\n\r\n" % (bnd, k, fn)).encode() + data + b"\r\n")
    b.write(("--%s--\r\n" % bnd).encode()); return b.getvalue(), "multipart/form-data; boundary=" + bnd

import urllib.request, urllib.parse
def post(url, data, ctype=None, hdr=None):
    h = {"X-CSRFToken": tok, "Referer": ec.CWA + "/admin/book/%d" % bid}
    if ctype: h["Content-Type"] = ctype
    h.update(hdr or {})
    r = w.op.open(urllib.request.Request(ec.CWA + url, data=data, headers=h), timeout=180)
    return r.status, r.read().decode("utf-8", "replace")

# 1. 上传 EPUB
body, ct = multipart([("csrf_token", tok), ("book_id", str(bid))], [("btn-upload-format", "book.epub", open(epub, "rb").read())])
st, txt = post("/upload", body, ct)
print("上传 EPUB：HTTP", st, re.sub(r"\s+", " ", txt)[:160])
time.sleep(3)
if not ls("epub"): sys.exit("EPUB 没有出现在书的文件夹里，停。没有删任何东西。")
print("EPUB 已在：", os.path.basename(ls("epub")[0]), os.path.getsize(ls("epub")[0]))
old = ls("azw3")
# 2. 删旧 AZW3
if old:
    st, txt = post("/delete/%d/AZW3" % bid, urllib.parse.urlencode({"csrf_token": tok}).encode())
    print("删旧 AZW3：HTTP", st, re.sub(r"\s+", " ", txt)[:160])
    time.sleep(3)
    if ls("azw3"): sys.exit("旧 AZW3 还在，没删掉，停（书仍然可用，只是没换成新版）。")
# 3. 转换
st, txt = post("/admin/book/convert/%d" % bid, urllib.parse.urlencode({"csrf_token": tok, "book_format_from": "EPUB", "book_format_to": "AZW3"}).encode())
print("发起转换：HTTP", st)
for i in range(60):
    time.sleep(5)
    if ls("azw3") and os.path.getsize(ls("azw3")[0]) > 10000:
        time.sleep(4); print("新 AZW3：", os.path.basename(ls("azw3")[0]), os.path.getsize(ls("azw3")[0]), "（等了 %d 秒）" % ((i + 1) * 5)); break
else:
    sys.exit("等了 5 分钟新 AZW3 还没出现。EPUB 在书库里，AZW3 暂时没有，需要人看一下。")
