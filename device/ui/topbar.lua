-- 顶栏上的两个小东西（步骤 624、631；步骤 632 把原来的 k-badge.lua 和 night-btn.lua 并成这一份）。
-- 用 KOReader 自带的 luajit 运行，平时由 topbar.sh 管起停：
--     cd /mnt/us/koreader && DISPLAY=:0.0 ./luajit /mnt/us/claude/topbar.lua badge|night [记进程号的文件]
--   badge  "KOReader 模式开着"的徽标：把顶栏那个 K 换成深色圆角方块里的白 K。只是盖一张图，不接收点击（点它照样触发 K 按钮）。
--   night  全局夜间模式的开关：把顶栏最右边的"三个点"换成月亮（空心 = 关，实心 = 开）。整格可点，点了执行 night.sh toggle。
--          （用户说三个点基本不用；这个进程不在时三个点就回来了。）
-- 一个进程管一个东西：进程在 = 东西在，进程结束 = 露出原来的样子。所以"切换模式时换图标"就是起 / 停进程，这里不用管状态。
--
-- 做法：顶栏是界面框架的一个窗口（名字里带 N:searchBar，1072×106，8 位灰度）。在它里面建一个子窗口盖在目标位置上——
--   · 不改系统的任何文件，不用重启界面；主页和原生阅读器呼出的顶栏是同一个窗口，所以两处都有。
--   · 子窗口跟着顶栏显示 / 隐藏 / 移动。
--   · 屏幕键盘出来时（在搜索，顶栏整个变成输入框）把自己藏起来，键盘收起再出来。
--   · 顶栏窗口被销毁（界面重启）时退出；看守每十几秒调一次 topbar.sh sync，会把它重新拉起来。
-- 位置都是对着真机截图量的（固件 5.13.6，Voyage 1072×1448）；别的机型 / 固件要重量。
-- 整个程序不用即时编译（解释执行就够快了）。原因：下面给窗口系统登记了一个"出错时回调"，它会在别的窗口调用进行到一半时被调回来；
-- LuaJIT 规定被编译过的代码里不能发生这种回调，一发生整个进程就退出。步骤 632 上线当天就遇到了：切换应用时别的窗口刚好被销毁，
-- 查它的属性触发了回调，月亮按钮的进程就没了（看守十几秒后把它拉了回来）。
require("jit").off()
local ffi = require("ffi")
ffi.cdef[[
typedef struct _XDisplay Display; typedef unsigned long XID; typedef XID Window; typedef struct _XGC *GC; typedef struct _XImage XImage;
typedef union { int type; long pad[24]; } XEvent;
typedef struct { int type; unsigned long serial; int send_event; Display *display; Window event; Window window; } XAnyWinEvent;
typedef struct { int x, y, width, height, border_width, depth; void *visual; Window root; int c_class, bit_gravity, win_gravity, backing_store;
  unsigned long backing_planes, backing_pixel; int save_under; unsigned long colormap; int map_installed, map_state; long all_event_masks, your_event_mask, do_not_propagate_mask; int override_redirect; void *screen; } XWindowAttributes;
int getpid(void);
Display *XOpenDisplay(const char *);
int XDefaultScreen(Display *); Window XRootWindow(Display *, int); void *XDefaultVisual(Display *, int); int XDefaultDepth(Display *, int);
int XQueryTree(Display *, Window, Window *, Window *, Window **, unsigned int *);
int XFetchName(Display *, Window, char **); int XFree(void *);
int XGetWindowAttributes(Display *, Window, XWindowAttributes *);
Window XCreateSimpleWindow(Display *, Window, int, int, unsigned int, unsigned int, unsigned int, unsigned long, unsigned long);
int XSelectInput(Display *, Window, long); int XMapRaised(Display *, Window); int XUnmapWindow(Display *, Window); int XFlush(Display *); int XNextEvent(Display *, XEvent *);
GC XCreateGC(Display *, XID, unsigned long, void *);
XImage *XCreateImage(Display *, void *, unsigned int, int, int, char *, unsigned int, unsigned int, int, int);
int XPutImage(Display *, XID, GC, XImage *, int, int, int, int, unsigned int, unsigned int);
typedef int (*XErrorHandler)(Display *, void *); XErrorHandler XSetErrorHandler(XErrorHandler);
]]
local X = ffi.load("X11")
local IW, IH = 50, 50                                   -- 图标都是 50×50
local HERE = (arg[0] or ""):match("^(.*)/[^/]*$") or "."
local ICONS = dofile(HERE .. "/topbar-icons.lua")       -- 像素数据（make_topbar_icons.py 生成）
local NIGHT_STATE, NIGHT_TOGGLE = "/mnt/us/claude/night-mode", "sh /mnt/us/claude/night.sh toggle >/dev/null 2>&1"
local function night_on() local f = io.open(NIGHT_STATE, "r"); if not f then return false end; local s = f:read("*l"); f:close(); return s == "on" end

-- 两种东西各自的参数。win = 子窗口在顶栏窗口里的位置和大小；icon = 图标在子窗口里的位置；
-- pick() 返回现在该画哪张图；click 有值 = 这个子窗口自己接收点击，点了执行它
local KINDS = {
    -- K 图标的位置 (588,17) 是拿截图和图标逐像素对出来的
    badge = { win = { 588, 17, 50, 50 }, icon = { 0, 0 }, pick = function() return "badge" end },
    -- "三个点"那一整格（白底，不碰顶栏上下的线和左边的分隔线），月亮画在格子中间。
    -- 整格可点：第一版窗口只有图标那么大（约 4 毫米见方），手指点偏一点就落到旁边去了
    night = { win = { 962, 3, 108, 100 }, icon = { 29, 24 }, pick = function() return night_on() and "night_on" or "night_off" end, click = NIGHT_TOGGLE },
}
local kind = KINDS[arg[1] or ""]
if not kind then io.stderr:write("用法：topbar.lua badge|night [记进程号的文件]\n"); os.exit(2) end

local dpy = X.XOpenDisplay(os.getenv("DISPLAY") or ":0.0")
if dpy == nil then io.stderr:write("topbar: 连不上窗口系统\n"); os.exit(1) end
local scr = X.XDefaultScreen(dpy); local root = X.XRootWindow(dpy, scr)
if X.XDefaultDepth(dpy, scr) ~= 8 then io.stderr:write("topbar: 屏幕不是 8 位灰度，不画\n"); os.exit(1) end
-- 查别人的窗口时它可能刚好没了：这种错误不要让整个进程退出（默认的处理是直接退出）。回调对象要留着引用。
local on_error = ffi.cast("XErrorHandler", function() return 0 end)
X.XSetErrorHandler(on_error)

-- 把顶层窗口（从底到顶）过一遍，对每个有名字的调 fn(序号, 窗口, 名字)
local function each_toplevel(fn)
    local r, p, kids, n = ffi.new("Window[1]"), ffi.new("Window[1]"), ffi.new("Window*[1]"), ffi.new("unsigned int[1]")
    if X.XQueryTree(dpy, root, r, p, kids, n) == 0 then return end
    for i = 0, n[0] - 1 do
        local name = ffi.new("char*[1]")
        if X.XFetchName(dpy, kids[0][i], name) ~= 0 and name[0] ~= nil then
            local s = ffi.string(name[0]); X.XFree(name[0])
            fn(i, kids[0][i], s)
        end
    end
    if kids[0] ~= nil then X.XFree(kids[0]) end
end
local bar
each_toplevel(function(_, w, name) if not bar and name:find("N:searchBar", 1, true) then bar = w end end)
if not bar then io.stderr:write("topbar: 没找到顶栏窗口\n"); os.exit(2) end

-- 屏幕键盘出没出来：键盘窗口一直是"显示着"的，平时只是压在应用窗口下面，出来时被提到上面。
-- 所以看层次：键盘排在"最上面那个正显示着的应用窗口"之后 = 键盘在上面。
local attr = ffi.new("XWindowAttributes")
local function keyboard_up()
    local kb, app = -1, -1
    each_toplevel(function(i, w, name)
        local is_kb = name:find("N:keyboard", 1, true) ~= nil
        local is_app = name:find("L:A_N:application_ID", 1, true) ~= nil and not name:find("blankwindow", 1, true)
        if (is_kb or is_app) and X.XGetWindowAttributes(dpy, w, attr) ~= 0 and attr.map_state == 2 then      -- 2 = 正显示着
            if is_kb then kb = i else app = i end
        end
    end)
    return kb >= 0 and kb > app
end

local wx, wy, ww, wh = unpack(kind.win)
local win = X.XCreateSimpleWindow(dpy, bar, wx, wy, ww, wh, 0, 0, 255)      -- 白底
-- 事件：0x8000 = 需要重画；0x4 / 0x8 = 按下 / 抬起（选了按下，点击就归这个窗口，不再传给下面的顶栏——只有可点的才选）
X.XSelectInput(dpy, win, 0x8000 + (kind.click and (0x4 + 0x8) or 0))
X.XSelectInput(dpy, bar, 0x20000)              -- 顶栏窗口被销毁时通知
X.XSelectInput(dpy, root, 0x80000)             -- 顶层窗口的显示 / 隐藏 / 层次变化通知（用来看屏幕键盘出没出来）
local gc = X.XCreateGC(dpy, win, 0, nil)
local vis = X.XDefaultVisual(dpy, scr)
local images, pixels = {}, {}                  -- 像素缓冲区要留着引用，图像对象里只存了指针
local function image(name)
    if not images[name] then
        local p = ffi.new("char[?]", IW * IH); local i = 0
        for b in ICONS[name]:gmatch("%x%x") do p[i] = tonumber(b, 16); i = i + 1 end
        assert(i == IW * IH, "图标数据长度不对：" .. name)
        pixels[name] = p; images[name] = X.XCreateImage(dpy, vis, 8, 2, 0, p, IW, IH, 8, IW)      -- 2 = ZPixmap
    end
    return images[name]
end
local function paint() X.XPutImage(dpy, win, gc, image(kind.pick()), 0, 0, kind.icon[1], kind.icon[2], IW, IH); X.XFlush(dpy) end
local shown = false
local function place()
    local want = not keyboard_up()
    if want and not shown then X.XMapRaised(dpy, win); shown = true
    elseif not want and shown then X.XUnmapWindow(dpy, win); shown = false end
    X.XFlush(dpy)
end
place()
-- 窗口建好了再记进程号（topbar.sh 靠它判断这个东西在不在）
if arg[2] then local f = io.open(arg[2], "w"); if f then f:write(ffi.C.getpid(), "\n"); f:close() end end

local ev = ffi.new("XEvent"); local last_click = 0
while true do
    X.XNextEvent(dpy, ev)
    local t = ev.type
    if t == 12 then paint()                                   -- 需要重画
    elseif t == 5 and kind.click then                         -- 抬起 = 点了一下。两秒内不重复（防连点）
        if os.time() - last_click >= 2 then last_click = os.time(); os.execute(kind.click); paint() end
    elseif t == 17 then                                       -- 有窗口被销毁
        local d = ffi.cast("XAnyWinEvent*", ev)
        if d.window == bar or d.window == win then os.exit(0) end
    elseif t == 18 or t == 19 or t == 22 then                 -- 顶层窗口隐藏 / 显示 / 层次或位置变了：重新判断键盘在不在
        local d = ffi.cast("XAnyWinEvent*", ev)
        if d.window ~= win then place() end
    end
end
