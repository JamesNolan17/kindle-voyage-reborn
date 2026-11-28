#!/work/tools/ebook-venv/bin/python
"""把书库里某本书"将要送去 Kindle 的那个 AZW3"取回来解包，报告它实际的样子（步骤 582）。在 Claude 的容器里跑（要用 ebook-venv 里的 mobi 库）。
用法：/work/tools/ebook-venv/bin/python -I /work/homelab/nas/ebook/verify_kindle_file.py 书号
输出一段 JSON：目录有几条和每条的名字、正文字数、还剩几处广告（用 declutter.py 同一份规则）、弹出式脚注个数、文件大小和指纹。
只读：不改书库、不改 Kindle。放行前和告诉用户"好了"之前各看一眼，结论以这里看到的为准，不以整理脚本自己的说法为准。"""
import hashlib, html, importlib.util, json, os, re, shutil, subprocess, sys, tempfile, zipfile

bid = int(sys.argv[1])
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("dc", os.path.join(here, "declutter.py")); dc = importlib.util.module_from_spec(spec); spec.loader.exec_module(dc)
FIND = ("import sqlite3,glob,os,sys;L='/volume1/homes/JamesNolan17/Books/书库';"
        "c=sqlite3.connect('file:%s/metadata.db?mode=ro'%L,uri=True);r=c.execute('select path,title from books where id=?',(int(sys.argv[1]),)).fetchone();"
        "f=glob.glob(os.path.join(glob.escape(os.path.join(L,r[0])),'*.azw3')) if r else [];print((f[0] if f else '')+'\\t'+(r[1] if r else ''))")
out = subprocess.run(["ssh", "-o", "ConnectTimeout=10", "synology", "python3 -c \"%s\" %d" % (FIND, bid)], capture_output=True, text=True, timeout=60).stdout.strip()
path, _, title = out.partition("\t")
if not path: print(json.dumps({"book": bid, "error": "书库里这本书没有 AZW3（或没有这个书号）"}, ensure_ascii=False)); sys.exit(1)
work = tempfile.mkdtemp(prefix="verify-%d-" % bid, dir="/work/tmp"); src = os.path.join(work, "in"); os.makedirs(src)
local = os.path.join(src, "book.azw3")
with open(local, "wb") as fh:
    r = subprocess.run(["ssh", "-o", "ConnectTimeout=10", "synology", "cat '%s'" % path.replace("'", "'\\''")], stdout=fh, timeout=300)
if r.returncode != 0 or os.path.getsize(local) < 4096: print(json.dumps({"book": bid, "error": "取不回文件 %s" % path}, ensure_ascii=False)); sys.exit(1)
import mobi
tmp, epub = mobi.extract(local)
try:
    z = zipfile.ZipFile(epub); names = z.namelist()
    ncx = next((n for n in names if n.lower().endswith(".ncx")), None)
    toc = [html.unescape(t) for t in re.findall(r"<navLabel>\s*<text>([^<]*)</text>", z.read(ncx).decode("utf-8", "replace"))] if ncx else []
    pages = [n for n in names if n.lower().endswith((".xhtml", ".html", ".htm"))]
    ads, chars, notes, samples = 0, 0, 0, []
    for n in pages:
        s = z.read(n).decode("utf-8", "replace")
        _, gone = dc.clean_xhtml(s)
        ads += len(gone); samples += [g[1][:80] for g in gone][:3]
        chars += len(re.sub(r"\s+", "", html.unescape(re.sub(r"<[^>]+>", "", s))))
        notes += len(re.findall(r'epub:type="noteref"', s))
    res = {"book": bid, "title": title, "file": os.path.basename(path), "bytes": os.path.getsize(local), "md5": hashlib.md5(open(local, "rb").read()).hexdigest(),
           "toc_entries": len(toc), "toc": toc[:60], "text_chars": chars, "pages": len(pages), "ads_left": ads, "ad_samples": samples[:5], "popup_footnotes": notes}
    print(json.dumps(res, ensure_ascii=False, indent=1))
finally:
    shutil.rmtree(tmp, ignore_errors=True); shutil.rmtree(work, ignore_errors=True)
