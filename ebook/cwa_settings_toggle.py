# 看 / 改书库（Calibre-Web-Automated，本机 8083）"CWA 设置"页上的开关。在 NAS 上运行，用书库出厂的默认账号登录。
# 用法：python3 cwa_settings_toggle.py                                  只看当前设置，不改
#       python3 cwa_settings_toggle.py apply on=名字,名字 off=名字 target=azw3   打开 / 关掉指定的勾选项、改自动转换的目标格式；其余原样提交回去
import os
import re, sys, json, urllib.request, urllib.parse, http.cookiejar
from html.parser import HTMLParser
B = "http://127.0.0.1:8083"
APPLY = len(sys.argv) > 1 and sys.argv[1] == "apply"
cj = http.cookiejar.CookieJar()
op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
def get(p):
    with op.open(B + p, timeout=30) as r: return r.read().decode("utf-8", "replace")
def post(p, pairs):
    req = urllib.request.Request(B + p, data=urllib.parse.urlencode(pairs).encode())
    with op.open(req, timeout=120) as r: return r.status, r.geturl(), r.read().decode("utf-8", "replace")
h = get("/login")
tok = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', h).group(1)
st, url, h = post("/login", [("csrf_token", tok), ("username", os.environ.get("CWA_USER", "admin")), ("password", os.environ.get("CWA_PASS", "admin123")), ("next", "/")])
if "logout" not in h.lower(): sys.exit("没登录上（默认密码可能已经改了）")

class P(HTMLParser):
    def __init__(self):
        super().__init__(); self.forms = []; self.cur = None; self.sel = None
    def handle_starttag(self, tag, a):
        a = dict(a)
        if tag == "form": self.cur = {"attrs": a, "fields": [], "buttons": []}; self.forms.append(self.cur)
        elif self.cur is None: return
        elif tag == "input":
            t = (a.get("type") or "text").lower(); n = a.get("name")
            if not n: return
            if t in ("checkbox", "radio"): self.cur["fields"].append([n, a.get("value", "on"), "checked" in a, t])
            elif t in ("submit", "button", "file"): self.cur["buttons"].append((n, a.get("value"), t))
            else: self.cur["fields"].append([n, a.get("value", ""), True, t])
        elif tag == "select": self.sel = [a.get("name"), None, None]
        elif tag == "option" and self.sel is not None:
            if self.sel[2] is None: self.sel[2] = a.get("value", "")
            if "selected" in a: self.sel[1] = a.get("value", "")
        elif tag == "button": self.cur["buttons"].append((a.get("name"), a.get("value"), a.get("type")))
        elif tag == "textarea" and a.get("name"): self.cur["fields"].append([a["name"], "", True, "textarea"])
    def handle_endtag(self, tag):
        if tag == "select" and self.sel is not None and self.cur is not None:
            if self.sel[0]: self.cur["fields"].append([self.sel[0], self.sel[1] if self.sel[1] is not None else (self.sel[2] or ""), True, "select"])
            self.sel = None
        elif tag == "form": self.cur = None
def parse():
    p = P(); p.feed(get("/cwa-settings"))
    f = [x for x in p.forms if any(n == "auto_convert" for n, *_ in x["fields"])]
    return f[0]
def state(form):
    return {("%s=%s" % (n, v) if t in ("checkbox", "radio") else n): (on if t in ("checkbox", "radio") else v) for n, v, on, t in form["fields"] if n != "csrf_token"}
f = parse()
print("表单:", {k: f["attrs"].get(k) for k in ("action", "method", "id")}, "按钮:", f["buttons"][:6])
before = state(f)
print("当前: 自动补元数据=%s  智能应用=%s  KOReader 同步=%s  转换目标=%s  提供方=%s / %s" % (before.get("auto_metadata_fetch_enabled=True"), before.get("auto_metadata_smart_application=True"), before.get("koreader_sync_enabled=True"), before.get("auto_convert_target_format"), before.get("metadata_providers_enabled"), before.get("metadata_provider_hierarchy")))
if not APPLY: sys.exit(0)
args = dict(x.split("=", 1) for x in sys.argv[2:] if "=" in x)
ON = set(filter(None, args.get("on", "").split(","))); OFF = set(filter(None, args.get("off", "").split(",")))
m0 = re.search(r'const currentHierarchyStr = "(.*?)";', get("/cwa-settings"))
try: order = json.loads(m0.group(1).replace('\\"', '"'))
except Exception: order = ["google", "douban", "ibdb", "dnb"]
pairs = []
for n, v, on, t in f["fields"]:
    if t in ("checkbox", "radio"):
        if (on or n in ON) and n not in OFF: pairs.append((n, v))
    elif n == "metadata_provider_hierarchy": pairs.append((n, json.dumps(order)))
    elif n == "metadata_providers_enabled": pairs.append((n, v or "{}"))
    elif n == "auto_convert_target_format" and "target" in args: pairs.append((n, args["target"]))
    else: pairs.append((n, v))
sub = [b for b in f["buttons"] if b[2] == "submit" and b[0]]
if sub: pairs.append((sub[0][0], sub[0][1] or ""))
st, url, h2 = post(f["attrs"].get("action") or "/cwa-settings", pairs)
print("提交返回:", st, url)
after = state(parse())
diff = {k: (before.get(k), after.get(k)) for k in set(before) | set(after) if before.get(k) != after.get(k)}
print("变化的项（改之前, 改之后）:", json.dumps(diff, ensure_ascii=False))
m = re.search(r'const currentHierarchyStr = "((?:[^"\\\\]|\\\\.)*)"', get("/cwa-settings"))
print("保存后的来源顺序:", m.group(1) if m else "没读到")
