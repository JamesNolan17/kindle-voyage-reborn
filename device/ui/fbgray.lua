-- 读屏幕的全局"灰度方式"（步骤 631）：打印 grayscale=1（正常）或 grayscale=2（整屏反色）。
-- 用 KOReader 自带的 luajit 运行：cd /mnt/us/koreader && ./luajit /mnt/us/claude/fbgray.lua
-- 这是屏幕驱动一级的标志，对之后所有的刷屏都生效：原生界面、KOReader、锁屏、提示条全都跟着它。
-- KOReader 的夜间模式改的就是它；night.sh 用 fbdepth -H 改它，用这个小程序读它。
local ffi = require("ffi")
ffi.cdef[[
struct fb_bitfield { uint32_t offset, length, msb_right; };
struct fb_var_screeninfo { uint32_t xres, yres, xres_virtual, yres_virtual, xoffset, yoffset, bits_per_pixel, grayscale;
  struct fb_bitfield red, green, blue, transp; uint32_t nonstd, activate, height, width, accel_flags, pixclock, left_margin, right_margin,
  upper_margin, lower_margin, hsync_len, vsync_len, sync, vmode, rotate, colorspace, reserved[4]; };
int open(const char *, int); int close(int); int ioctl(int, unsigned long, ...);
]]
local fd = ffi.C.open("/dev/fb0", 0)
if fd < 0 then os.exit(1) end
local v = ffi.new("struct fb_var_screeninfo")
if ffi.C.ioctl(fd, 0x4600, v) ~= 0 then os.exit(1) end        -- 0x4600 = FBIOGET_VSCREENINFO
print("grayscale=" .. v.grayscale)
ffi.C.close(fd)
