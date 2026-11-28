#!/usr/bin/env python3
"""新书自动整理（步骤 553）。NAS 上普通用户运行（~/nas-admin/bin/ebook_autofix.py），Python 3.8，只用标准库。
投喂循环每分钟调一次；书库里每本书只检查一次，没有新书时只是查一下数据库就返回。

对每本有 EPUB 的书做三项检查，都是之前手工跑通过的固定规则（步骤 542、543、569）：
  0. 分发站塞进去的广告 / 水印（"本书由 XX 整理……下载"之类）和整页的募捐说明 → 删掉（ebook_declutter.py，规则名单写死在里面）。
  1. 目录是空的 → 按正文大标题重建（ebook_toc_from_headings.py）。至少要找到 3 个标题才动。
  2. 夹在正文里的注释 → 改成点一下弹出来的原生脚注（ebook_footnotes.py）。
     条件：能配上的至少 3 条，而且没配上的不超过配上的五分之一（配不上的多，说明这本书的写法不是规则认识的那种，整本不动）。
有要改的才动手：
  · 原来的 EPUB 先归档到 ~/nas-admin/archive/ebook-originals/（不删）
  · 改好的 EPUB 用 ebook_replace_content.py 换进书库，书库据此重新生成给 Kindle 的 AZW3
  · 改好的文件先自检（压缩包完整、目录文件是合法 XML、脚注的链接和注释个数对得上），不过关就不换
只有 AZW3 / MOBI、没有 EPUB 的书（步骤 582）：先请书库转一份 EPUB（状态 converting），EPUB 出现后照常检查；
  15 分钟还没转出来、或发起转换失败（比如书库登录不上）就记成"没有 EPUB"放行，不会一直卡着。只有 PDF 之类的书直接记"没有 EPUB"。
状态：~/nas-admin/state/ebook-autofix.json（书号 → 检查结果）。导出脚本靠它判断"这本书整理过了，可以送去 Kindle"。

用法：
  ebook_autofix.py              处理所有还没检查过的书
  ebook_autofix.py --dry        只报告会做什么，不改任何东西，也不记状态
  ebook_autofix.py --recheck N  把书号 N 重新检查一遍"""
import json, os, re, shutil, sqlite3, subprocess, sys, tempfile, time, zipfile
import xml.dom.minidom

H = "/volume1/homes/JamesNolan17"
LIB = H + "/Books/书库"
BIN = H + "/nas-admin/bin"
STATE = H + "/nas-admin/state/ebook-autofix.json"
ARCH = H + "/nas-admin/archive/ebook-originals"
sys.path.insert(0, BIN)
import ebook_toc_from_headings as toc
import ebook_footnotes as fn
import ebook_declutter as dc


def books():
    c = sqlite3.connect("file:%s/metadata.db?mode=ro" % LIB, uri=True, timeout=10)
    rows = c.execute("select b.id, b.title, b.path, group_concat(d.format || '|' || d.name, char(10)) from books b left join data d on d.book=b.id group by b.id").fetchall()
    c.close()
    out = []
    for bid, title, path, fmts in rows:
        f = dict(x.split("|", 1) for x in (fmts or "").split("\n") if "|" in x)
        out.append((bid, title, path, f))
    return out


CONVERT_WAIT = 900          # 请书库转 EPUB，最多等这么多秒


def to_epub(bid, src_fmt):
    """请书库把这本书转一份 EPUB（步骤 582）。只发起，不等结果；发起成功返回 ""，否则返回原因。"""
    import urllib.parse, urllib.request
    try:
        import ebook_covers as ec
        w = ec.Web()
        page = w.op.open(ec.CWA + "/admin/book/%d" % bid, timeout=30).read().decode("utf-8", "replace")
        tok = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', page).group(1)
        req = urllib.request.Request(ec.CWA + "/admin/book/convert/%d" % bid, data=urllib.parse.urlencode({"csrf_token": tok, "book_format_from": src_fmt, "book_format_to": "EPUB"}).encode(),
                                     headers={"X-CSRFToken": tok, "Referer": ec.CWA + "/admin/book/%d" % bid})
        st = w.op.open(req, timeout=60).status
        return "" if st == 200 else "HTTP %s" % st
    except SystemExit as e:
        return str(e)
    except Exception as e:
        return repr(e)


def no_epub_step(bid, title, f, prev, now_ts, convert=to_epub):
    """没有 EPUB 的书这一轮该怎么办。返回 (新的状态记录 或 None=不改状态, 日志里的一句话 或 None)。convert 只在测试里换掉。"""
    now = time.strftime("%F %T", time.localtime(now_ts))
    src = next((x for x in ("AZW3", "MOBI") if x in f), None)
    if prev and prev.get("result") == "converting":
        if now_ts - prev.get("since", 0) < CONVERT_WAIT: return None, None                       # 还在等书库转
        return ({"title": title, "result": "no-epub", "error": "请书库转 EPUB，等了 %d 分钟没出来" % (CONVERT_WAIT // 60), "from": prev.get("from"), "at": now},
                "书号 %d《%s》：请书库转 EPUB 超时，不整理了" % (bid, title))
    if not src:
        return {"title": title, "result": "no-epub", "at": now}, "书号 %d《%s》：没有 EPUB（只有 %s），这种格式不整理" % (bid, title, "/".join(sorted(f)) or "无")
    err = convert(bid, src)
    if err:
        return ({"title": title, "result": "no-epub", "error": "发起转 EPUB 失败：%s" % err[:200], "at": now},
                "书号 %d《%s》：没有 EPUB（只有 %s），请书库转一份但没成：%s" % (bid, title, "/".join(sorted(f)), err[:200]))
    return {"title": title, "result": "converting", "since": now_ts, "from": src, "at": now}, "书号 %d《%s》：没有 EPUB（只有 %s），已请书库从 %s 转一份" % (bid, title, "/".join(sorted(f)), src)


def check(epub):
    """返回 (要不要重建目录, 目录说明, 要不要改脚注, 脚注统计)。脚注统计里的 ads = 去广告的统计（步骤 569）。"""
    ads = dc.process(epub)
    tmsg, heads = toc.process(epub, None)
    do_toc = tmsg.startswith("重建目录") and len(heads) >= 3
    st = fn.process(epub)
    total = st["linked"] + st["existing"]              # 步骤 568：已经转过的书里又找到漏网的，也算（existing = 之前就是弹出式的条数）
    do_fn = st["linked"] >= 1 and total >= 3 and st["unmatched_notes"] * 5 <= total
    return do_toc, tmsg, do_fn, {"linked": st["linked"], "unmatched": st["unmatched_notes"], "files": st["files"], "existing": st["existing"],
                                 "ads": {"blocks": ads["blocks"], "pages": ads["pages"], "samples": ads["samples"][:8]}}


def verify(orig, new, do_toc, do_fn, notes):
    z = zipfile.ZipFile(new)
    if z.testzip() is not None: return "压缩包损坏"
    onames = zipfile.ZipFile(orig).namelist()
    gone = set(n for n in onames if os.path.basename(n) in notes.get("ads", {}).get("pages", []))      # 去广告时整页拿掉的
    if set(z.namelist()) != set(onames) - gone: return "文件清单和原书不一样"
    if notes.get("ads", {}).get("blocks") or gone:
        again = dc.process(new)
        if again["blocks"] or again["pages"]: return "去完广告再查还有 %d 处 / %d 页" % (again["blocks"], len(again["pages"]))
        for n in z.namelist():
            if n.lower().endswith((".opf", ".xhtml", ".html", ".htm")):
                try: xml.dom.minidom.parseString(zipfile.ZipFile(orig).read(n))
                except Exception: continue                             # 原书这个文件本来就不是合法 XML：不拿它当标准
                try: xml.dom.minidom.parseString(z.read(n))
                except Exception as e: return "去广告后 %s 不再是合法 XML：%r" % (n, e)
    if do_toc:
        ncx = [n for n in z.namelist() if n.endswith(".ncx")]
        try: xml.dom.minidom.parseString(z.read(ncx[0]))
        except Exception as e: return "目录文件不是合法 XML：%r" % e
        if len(re.findall(rb"<navPoint\b", z.read(ncx[0]))) < 3: return "重建出来的目录不到 3 条"
    if do_fn:
        refs = asides = 0
        for n in z.namelist():
            if n.lower().endswith((".xhtml", ".html", ".htm")):
                s = z.read(n)
                refs += len(re.findall(rb'epub:type="noteref"', s)); asides += len(re.findall(rb'<aside epub:type="footnote"', s))
        want = notes["linked"] + notes.get("existing", 0)
        if refs != asides or refs != want: return "脚注个数对不上：正文链接 %d，注释 %d，应为 %d" % (refs, asides, want)
    return ""


def main():
    dry = "--dry" in sys.argv
    recheck = int(sys.argv[sys.argv.index("--recheck") + 1]) if "--recheck" in sys.argv else None
    try: state = json.load(open(STATE, encoding="utf-8"))
    except Exception: state = {}
    for bid, title, path, f in books():
        key = str(bid)
        prev = state.get(key)
        if recheck != bid and prev and not (prev.get("result") == "no-epub" and "EPUB" in f) and prev.get("result") != "converting":
            continue
        folder = os.path.join(LIB, path)
        try:
            files = [os.path.join(folder, x) for x in os.listdir(folder)] if os.path.isdir(folder) else []
            fresh = not files or time.time() - max(os.path.getmtime(x) for x in files) < 60
        except OSError:
            fresh = True                                                # 文件正被书库挪动：下一轮再看
        if fresh:
            continue                                                    # 书库可能还在转换 / 写文件：下一轮再看
        now = time.strftime("%F %T")
        if "EPUB" not in f:
            if dry:
                what = "，正在等书库转 EPUB" if prev and prev.get("result") == "converting" else "，会请书库转一份" if ("AZW3" in f or "MOBI" in f) else ""
                print("%s 书号 %d《%s》：没有 EPUB（只有 %s）%s" % (now, bid, title, "/".join(sorted(f)) or "无", what)); continue
            new, msg = no_epub_step(bid, title, f, prev, time.time())
            if new is not None:
                state[key] = new                                        # 马上存盘：后面的书出了岔子也不会忘了"已经请书库转过"，不会重复发起
                json.dump(state, open(STATE + ".tmp", "w", encoding="utf-8"), ensure_ascii=False, indent=1); os.replace(STATE + ".tmp", STATE)
            if msg: print("%s %s" % (now, msg))
            continue
        epub = os.path.join(folder, f["EPUB"] + ".epub")
        try:
            do_toc, tmsg, do_fn, notes = check(epub)
        except Exception as e:
            if not dry: state[key] = {"title": title, "result": "check-failed", "error": repr(e), "at": now}
            print("%s 书号 %d《%s》：检查出错 %r，不动" % (now, bid, title, e)); continue
        info = {"title": title, "toc": tmsg, "notes": notes, "at": now}
        # 步骤 582：这本书原来没有 EPUB，是书库从 from 这个格式转出来的。这个标记一直带着，直到原来那份文件归档过为止
        # （不管中间是转换超时、还是先查出"不用整理"后来又被重查）。
        came_from = prev.get("from") if prev and not prev.get("original_source") else None
        if came_from: info["from"] = came_from
        do_ads = bool(notes["ads"]["blocks"] or notes["ads"]["pages"])
        if not do_toc and not do_fn and not do_ads:
            info["result"] = "clean"
            print("%s 书号 %d《%s》：不用整理（目录：%s；可改的脚注 %d 条、配不上的 %d 条）" % (now, bid, title, tmsg, notes["linked"], notes["unmatched"]))
            if not dry: state[key] = info
            continue
        plan = "、".join(x for x in ["去掉广告 / 水印 %d 处%s" % (notes["ads"]["blocks"], "、整页 %d 页" % len(notes["ads"]["pages"]) if notes["ads"]["pages"] else "") if do_ads else "",
                                    "重建目录" if do_toc else "", "脚注 %d 条改成弹出式" % notes["linked"] if do_fn else ""] if x)
        if dry:
            print("%s 书号 %d《%s》：会做 → %s（%s）" % (now, bid, title, plan, tmsg)); continue
        tmp = tempfile.mkdtemp(prefix="autofix-%d-" % bid)
        try:
            cur = epub
            if do_ads:
                dc.process(cur, tmp + "/0.epub"); cur = tmp + "/0.epub"
            if do_toc:
                toc.process(cur, tmp + "/1.epub"); cur = tmp + "/1.epub"
            if do_fn:
                fn.process(cur, tmp + "/2.epub"); cur = tmp + "/2.epub"
            bad = verify(epub, cur, do_toc, do_fn, notes)
            if bad:
                info.update(result="verify-failed", error=bad); state[key] = info
                print("%s 书号 %d《%s》：改好的文件自检没过（%s），不换，原书不动" % (now, bid, title, bad)); continue
            os.makedirs(ARCH, exist_ok=True)
            keep = "%s/%d-%s-%s.epub" % (ARCH, bid, re.sub(r'[\\/:*?"<>|\s]+', "_", title)[:60], time.strftime("%Y%m%d-%H%M%S"))
            shutil.copy2(epub, keep)
            if came_from and came_from in f:
                # 这本书原来只有 AZW3 / MOBI：换内容时书库里那份 AZW3 会被删掉重做，先把它也归档（"原件只归档、不删"）
                src0 = os.path.join(folder, "%s.%s" % (f[came_from], came_from.lower()))
                if os.path.exists(src0):
                    shutil.copy2(src0, "%s-原件.%s" % (keep[:-5], came_from.lower())); info["original_source"] = "%s-原件.%s" % (keep[:-5], came_from.lower()); info.pop("from", None)
            r = subprocess.run([sys.executable, BIN + "/ebook_replace_content.py", str(bid), cur], capture_output=True, text=True, timeout=480)
            ok = r.returncode == 0
            info.update(result="fixed" if ok else "replace-failed", did=plan, original=keep, log=(r.stdout + r.stderr)[-600:])
            state[key] = info
            print("%s 书号 %d《%s》：%s → %s；原书归档 %s" % (now, bid, title, plan, "已换进书库" if ok else "换进书库失败，见状态文件", os.path.basename(keep)))
        except Exception as e:
            info.update(result="fix-failed", error=repr(e)); state[key] = info
            print("%s 书号 %d《%s》：整理出错 %r" % (now, bid, title, e))
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
            if not dry:
                json.dump(state, open(STATE + ".tmp", "w", encoding="utf-8"), ensure_ascii=False, indent=1); os.replace(STATE + ".tmp", STATE)
    if not dry:
        json.dump(state, open(STATE + ".tmp", "w", encoding="utf-8"), ensure_ascii=False, indent=1); os.replace(STATE + ".tmp", STATE)


if __name__ == "__main__":
    main()
