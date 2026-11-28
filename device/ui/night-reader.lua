-- 夜间模式下，让原生阅读器换一种刷屏方式（步骤 635）。用 KOReader 自带的 luajit 运行（要它的 FFI）：
--   cd /mnt/us/koreader && DISPLAY=:0.0 ./luajit /mnt/us/claude/night-reader.lua watch <记进程号的文件> <每几页整屏刷一次，0 = 不刷>
--   cd /mnt/us/koreader && DISPLAY=:0.0 ./luajit /mnt/us/claude/night-reader.lua restore      把改过的窗口标题改回去，然后退出
--   cd /mnt/us/koreader && ./luajit /mnt/us/claude/night-reader.lua selftest                   只检查改标题的规则，不连界面
--   cd /mnt/us/koreader && DISPLAY=:0.0 ./luajit /mnt/us/claude/night-reader.lua probe        只看不改：现在会改哪个窗口、改成什么
-- 平时由 night.sh 起停，不用手动跑。
--
-- 为什么要它：原生阅读器翻页用的是"REAGL 波形 + 整屏全量更新"。白底时很干净（白→白那些像素波形里是不驱动的）；
-- 整屏反色之后底变成黑的，黑→黑要被完整驱动一遍，于是每翻一页整个黑底都跟着闪、拖影。
-- KOReader 夜间好看，不是因为它有一张"专用反色波形"——这块屏（Voyage）的波形文件里只有 8 张表，
-- 内核把 GL16_INV 指到了和 GC16 同一张（/sys/devices/platform/imx_epdc_fb/mxc_epdc_waveform_modes：gl16inv:0x2），
-- 而是因为它夜间用"局部更新"：只驱动变了的像素，黑底不动；再每隔几页整屏刷一次清残影。这里让原生阅读器也这么刷。
--
-- 怎么做到的：系统的窗口管理器按窗口标题里的参数决定怎么刷屏，阅读器窗口的标题里有 S:-2（"阅读器"方式）。
-- 把它改成 S:-1（"不指定"：自动选波形、局部更新），窗口管理器立刻照办；改成 S:0 则下一次重画整屏刷新。
-- 不改任何系统文件、不重启界面；标题里加一个记号 CN:1 表示"这是我改的"，改回去时只认这个记号。
-- 只写 WM_NAME（系统窗口只用它；要是多写一个 _NET_WM_NAME，窗口管理器以后就只看它，阅读器自己再改标题就没人理了）。
-- 阅读器自己改标题（比如选字时）会把 S:-2 写回来——这里盯着标题变化，再改一次。
-- 数页数：用 X 的 Damage 扩展看阅读器窗口"大面积重画"了几次。
require("jit").off()        -- 下面有 C 回调（X 出错处理）；从 JIT 编译过的代码里进回调会让进程直接死（步骤 632 的教训）

local MARK = "_CN:1_S:"
-- 标题 → 想要的新标题。已经改过的：换成新的值；没改过而且是阅读器方式（S:-2）的：改掉并打上记号；别的或者不用改：nil
local function set_s(name, s)
  if name:find(MARK, 1, true) then
    local new = name:gsub("_CN:1_S:%-?%d+", MARK .. s, 1)
    return new ~= name and new or nil
  end
  local a, b = name:find("_S:-2", 1, true)
  if a and (b == #name or name:sub(b + 1, b + 1) == "_") then return name:sub(1, a - 1) .. MARK .. s .. name:sub(b + 1) end
end
-- 改过的标题 → 原来的标题；没改过的：nil
local function unset(name)
  if name:find(MARK, 1, true) then return (name:gsub("_CN:1_S:%-?%d+", "_S:-2", 1)) end
end
local function is_reader(name)
  return name ~= nil and name:sub(1, 4) == "L:A_" and name:find("_ID:com.lab126.booklet.reader_", 1, true) ~= nil
end

if arg[1] == "selftest" then
  local R = "L:A_N:application_ID:com.lab126.booklet.reader_M:false_PC:N_RC:true_WT:true_ASR:true_O:URL_WTNB:true_WTPB:true_DM:N_S:-2"
  local n, bad = 0, 0
  local function eq(what, got, want) n = n + 1; if got ~= want then bad = bad + 1; print("不对：" .. what, tostring(got), tostring(want)) end end
  local a = set_s(R, "-1")
  eq("改成局部", a, R:sub(1, -6) .. "_CN:1_S:-1")
  eq("改过的不再改", set_s(a, "-1"), nil)
  eq("换成整屏刷", set_s(a, "0"), R:sub(1, -6) .. "_CN:1_S:0")
  eq("整屏刷换回局部", set_s(set_s(a, "0"), "-1"), a)
  eq("改回去", unset(a), R)
  eq("整屏刷状态改回去", unset(set_s(a, "0")), R)
  eq("没改过的不用改回去", unset(R), nil)
  local mid = "L:A_N:application_ID:com.lab126.booklet.reader_S:-2_DM:N"
  eq("参数在中间", set_s(mid, "-1"), "L:A_N:application_ID:com.lab126.booklet.reader_CN:1_S:-1_DM:N")
  eq("参数在中间改回去", unset(set_s(mid, "-1")), mid)
  eq("别的方式不碰", set_s(R:sub(1, -3) .. "-7", "-1"), nil)
  eq("S:-20 不是 S:-2", set_s(R .. "0", "-1"), nil)
  eq("没有 S 的不碰", set_s("L:A_N:application_ID:com.lab126.booklet.reader_M:false", "-1"), nil)
  eq("是阅读器", is_reader(R), true)
  eq("改过的也是阅读器", is_reader(a), true)
  eq("主页不是", is_reader("L:A_N:application_ID:com.lab126.booklet.home_M:false_S:-2"), false)
  eq("阅读器的顶栏不是", is_reader("L:C_N:topBar_BARTYPE:A_ID:com.lab126.booklet.reader_M:false_RC:true"), false)
  eq("空标题不是", is_reader(nil), false)
  print(string.format("%d 项，%d 项不对", n, bad)); os.exit(bad == 0 and 0 or 1)
end

local ffi = require("ffi")
ffi.cdef[[
typedef struct _XDisplay Display; typedef unsigned long Window; typedef unsigned long Atom;
typedef struct { short x, y; unsigned short width, height; } XRectangle;
typedef union { int type; long pad[24]; } XEvent;
typedef struct { int type; unsigned long serial; int send_event; Display *display; Window parent, window; } XCreateHead;
typedef struct { int type; unsigned long serial; int send_event; Display *display; Window event, window; } XDestroyHead;
typedef struct { int type; unsigned long serial; int send_event; Display *display; Window window; Atom atom; unsigned long time; int state; } XPropertyEvent;
typedef struct { int type; unsigned long serial; int send_event; Display *display; Window drawable; unsigned long damage; int level; int more;
  unsigned long timestamp; XRectangle area, geometry; } XDamageNotifyEvent;
typedef struct { unsigned long background_pixmap, background_pixel, border_pixmap, border_pixel; int bit_gravity, win_gravity, backing_store;
  unsigned long backing_planes, backing_pixel; int save_under; long event_mask, do_not_propagate_mask; int override_redirect; unsigned long colormap, cursor; } XSetWindowAttributes;
typedef int (*XErrorHandler)(Display *, void *);
Display *XOpenDisplay(const char *); int XDefaultScreen(Display *); Window XRootWindow(Display *, int);
int XQueryTree(Display *, Window, Window *, Window *, Window **, unsigned int *);
int XFetchName(Display *, Window, char **); int XStoreName(Display *, Window, const char *);
int XSelectInput(Display *, Window, long); int XNextEvent(Display *, XEvent *);
int XFree(void *); int XSync(Display *, int); int XCloseDisplay(Display *);
XErrorHandler XSetErrorHandler(XErrorHandler);
Atom XInternAtom(Display *, const char *, int); Window XGetSelectionOwner(Display *, Atom); int XSetSelectionOwner(Display *, Atom, Window, unsigned long);
Window XCreateWindow(Display *, Window, int, int, unsigned int, unsigned int, unsigned int, int, unsigned int, void *, unsigned long, XSetWindowAttributes *);
int XDamageQueryExtension(Display *, int *, int *); unsigned long XDamageCreate(Display *, Window, int); void XDamageSubtract(Display *, unsigned long, unsigned long, unsigned long);
int getpid(void); int usleep(unsigned int);
]]
local X = ffi.load("X11")
local okd, XD = pcall(ffi.load, "Xdamage")        -- 数页数用的 Damage 扩展在另一个库里；没有它就只是不数页、不定期整屏刷
local dpy = X.XOpenDisplay(os.getenv("DISPLAY") or ":0.0"); if dpy == nil then io.stderr:write("连不上界面\n"); os.exit(1) end
-- 窗口随时可能消失，对一个已经没了的窗口操作会报错；默认的处理是直接退出，这里改成不理
local on_error = ffi.cast("XErrorHandler", function() return 0 end); X.XSetErrorHandler(on_error)
local root = X.XRootWindow(dpy, X.XDefaultScreen(dpy))

local function name_of(w)
  local p = ffi.new("char *[1]")
  if X.XFetchName(dpy, w, p) == 0 or p[0] == nil then return nil end
  local s = ffi.string(p[0]); X.XFree(p[0]); return s
end
local function top_windows()
  local r, p, c, n = ffi.new("Window[1]"), ffi.new("Window[1]"), ffi.new("Window *[1]"), ffi.new("unsigned int[1]")
  local t = {}
  if X.XQueryTree(dpy, root, r, p, c, n) ~= 0 and c[0] ~= nil then
    for i = 0, n[0] - 1 do t[#t + 1] = c[0][i] end
    X.XFree(c[0])
  end
  return t
end

if arg[1] == "probe" then        -- 只看不改：连得上吗、Damage 扩展在吗、阅读器窗口现在的标题、会被改成什么
  local ev0, er0 = ffi.new("int[1]"), ffi.new("int[1]")
  print("Damage 扩展：" .. ((okd and XD.XDamageQueryExtension(dpy, ev0, er0) ~= 0) and ("有，事件号 " .. ev0[0]) or "没有"))
  print("已经有一个在跑：" .. tostring(X.XGetSelectionOwner(dpy, X.XInternAtom(dpy, "CLAUDE_NIGHT_READER", 0)) ~= 0))
  for _, w in ipairs(top_windows()) do
    local name = name_of(w)
    if is_reader(name) then print(string.format("0x%x  %s\n  → %s", tonumber(w), name, tostring(set_s(name, "-1") or "（不用改）"))) end
  end
  X.XCloseDisplay(dpy); os.exit(0)
end
if arg[1] == "restore" then
  for _, w in ipairs(top_windows()) do
    local name = name_of(w); local old = is_reader(name) and unset(name)
    if old then X.XStoreName(dpy, w, old) end
  end
  X.XSync(dpy, 0); X.XCloseDisplay(dpy); os.exit(0)
end
if arg[1] ~= "watch" or not arg[2] then io.stderr:write("用法见文件开头\n"); os.exit(2) end

-- 同一时间只留一个：用 X 的"选区"占位，进程一死自动让出
local sel = X.XInternAtom(dpy, "CLAUDE_NIGHT_READER", 0)
if X.XGetSelectionOwner(dpy, sel) ~= 0 then io.stderr:write("已经有一个在跑\n"); os.exit(0) end
local a = ffi.new("XSetWindowAttributes"); a.override_redirect = 1
local me = X.XCreateWindow(dpy, root, -10, -10, 1, 1, 0, 0, 2, nil, 0x200, a)      -- 2 = 只收输入、永不显示的窗口，只用来占位
X.XSetSelectionOwner(dpy, sel, me, 0); X.XSync(dpy, 0)
if X.XGetSelectionOwner(dpy, sel) ~= me then os.exit(0) end
local f = io.open(arg[2], "w"); if f then f:write(tostring(ffi.C.getpid()), "\n"); f:close() end

local every = tonumber(arg[3]) or 6        -- 每几页整屏刷一次；0 = 不刷
if every == 1 then every = 2 end
local dmg_ev, dmg_err = ffi.new("int[1]"), ffi.new("int[1]")
local has_damage = every > 0 and okd and XD.XDamageQueryExtension(dpy, dmg_ev, dmg_err) ~= 0
-- 想看它数页数对不对：先放一个 /tmp/claude-night-reader-debug 再启动，它会把每次判断记到 /tmp/claude-night-reader.log
local dbg = io.open("/tmp/claude-night-reader-debug") ~= nil
local function note(...) if dbg then local f = io.open("/tmp/claude-night-reader.log", "a"); if f then f:write(os.date("%H:%M:%S "), string.format(...), "\n"); f:close() end end end
local readers = {}        -- 窗口号 → 是否已经在数它的重画
local pages, flash_next, last_ts = 0, false, 0

local function check(w)
  local name = name_of(w)
  if not is_reader(name) then return end
  local id = tonumber(w)
  if readers[id] == nil then
    readers[id] = true
    if has_damage then XD.XDamageCreate(dpy, w, 0) end        -- 0 = 每块重画都报
  end
  local new = set_s(name, flash_next and "0" or "-1")
  if new then X.XStoreName(dpy, w, new); note("改标题 0x%x → %s", id, new:match("_CN:1_S:%-?%d+") or "?") end
end
local function recheck_all() for id in pairs(readers) do check(ffi.cast("Window", id)) end; X.XSync(dpy, 0) end

local PROP, SUB = 0x400000, 0x80000        -- 属性变化；子窗口的创建 / 销毁
X.XSelectInput(dpy, root, SUB)
for _, w in ipairs(top_windows()) do X.XSelectInput(dpy, w, PROP); check(w) end
X.XSync(dpy, 0)

local ev = ffi.new("XEvent")
while true do
  X.XNextEvent(dpy, ev)
  local t = ev.type
  if t == 16 then                                         -- 新窗口：以后它改标题要告诉我
    local e = ffi.cast("XCreateHead *", ev)
    if e.parent == root and e.window ~= me then X.XSelectInput(dpy, e.window, PROP) end
  elseif t == 17 then                                     -- 窗口没了
    readers[tonumber(ffi.cast("XDestroyHead *", ev).window)] = nil
  elseif t == 28 then                                     -- 标题变了（39 = WM_NAME）
    local e = ffi.cast("XPropertyEvent *", ev)
    if e.atom == 39 then check(e.window) end
  elseif has_damage and t == dmg_ev[0] then               -- 阅读器窗口重画了一块
    local e = ffi.cast("XDamageNotifyEvent *", ev)
    local big = e.area.width * e.area.height * 10 >= e.geometry.width * e.geometry.height * 6
    local ts = tonumber(e.timestamp)
    if big and (ts - last_ts > 500 or ts < last_ts) then  -- 大面积重画 = 翻了一页；半秒内的几次算同一页
      last_ts = ts
      XD.XDamageSubtract(dpy, e.damage, 0, 0)
      if flash_next then
        -- 这一页正在整屏刷。等窗口管理器把它送出去再改回局部（改早了这次整屏刷会被取消）
        note("这一页整屏刷"); ffi.C.usleep(1500000); flash_next = false; pages = 0; recheck_all()
      else
        pages = pages + 1; note("翻页 %d/%d（重画 %dx%d）", pages, every, e.area.width, e.area.height)
        if pages >= every - 1 then flash_next = true; recheck_all() end
      end
    end
  end
end
