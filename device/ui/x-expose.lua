-- 让屏幕上所有窗口重画一遍（步骤 631）。用 KOReader 自带的 luajit 运行：cd /mnt/us/koreader && DISPLAY=:0.0 ./luajit /mnt/us/claude/x-expose.lua
-- 用处：切换夜间模式（night.sh）之后，新的显示方式只对"之后画的东西"生效；这里盖一个全屏的空窗口再立刻撤掉，
-- 每个窗口都会收到"请重画"，于是整屏按新方式重新显示。不改任何窗口的内容。
local ffi = require("ffi")
ffi.cdef[[
typedef struct _XDisplay Display; typedef unsigned long Window;
typedef struct { unsigned long background_pixmap, background_pixel, border_pixmap, border_pixel; int bit_gravity, win_gravity, backing_store;
  unsigned long backing_planes, backing_pixel; int save_under; long event_mask, do_not_propagate_mask; int override_redirect; unsigned long colormap, cursor; } XSetWindowAttributes;
Display *XOpenDisplay(const char *); int XDefaultScreen(Display *); Window XRootWindow(Display *, int);
int XDisplayWidth(Display *, int); int XDisplayHeight(Display *, int);
Window XCreateWindow(Display *, Window, int, int, unsigned int, unsigned int, unsigned int, int, unsigned int, void *, unsigned long, XSetWindowAttributes *);
int XMapRaised(Display *, Window); int XDestroyWindow(Display *, Window); int XSync(Display *, int); int XCloseDisplay(Display *);
int usleep(unsigned int);
]]
local X = ffi.load("X11")
local dpy = X.XOpenDisplay(os.getenv("DISPLAY") or ":0.0"); if dpy == nil then os.exit(1) end
local scr = X.XDefaultScreen(dpy)
local a = ffi.new("XSetWindowAttributes"); a.override_redirect = 1      -- 不归窗口管理器管：不会被它摆布，也不改变别的窗口的层次
-- 0x200 = CWOverrideRedirect；不设背景，所以盖上去的这一瞬间什么都不画
local w = X.XCreateWindow(dpy, X.XRootWindow(dpy, scr), 0, 0, X.XDisplayWidth(dpy, scr), X.XDisplayHeight(dpy, scr), 0, 0, 1, nil, 0x200, a)
X.XMapRaised(dpy, w); X.XSync(dpy, 0); ffi.C.usleep(150000)
X.XDestroyWindow(dpy, w); X.XSync(dpy, 0); X.XCloseDisplay(dpy)
