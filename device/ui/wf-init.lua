-- 把整块屏幕"归零"一次，并告诉显示控制器屏上现在是什么（步骤 640）。用 KOReader 自带的 luajit 运行：
--   cd /mnt/us/koreader && ./luajit /mnt/us/claude/wf-init.lua 0|255
-- 做的事：把显存整屏填成给定的灰度（0 = 黑，255 = 白），然后用 INIT 波形整屏刷新一次。
-- INIT 是面板自带的"不管原来是什么，来回推几遍，最后停在白"的序列（开机清屏用的就是它，这块屏 25℃ 时约 1.4 秒），
-- 它不看像素原来的状态，所以刷完之后实际屏幕一定是全白；而控制器记下的"屏上内容"是我们填进显存的那个灰度。
-- 用处：换波形表（wf-apply.lua）之后，让"控制器以为的"和"屏幕实际的"重新对上——
--   换成夜间表后填 0：  夜间表里"逻辑黑"就是"实际白"，对上了；
--   换回原厂表后填 255：原厂表里"逻辑白"就是"实际白"，对上了。
-- 之后再让各窗口重画（x-expose.lua），每个像素就从一个确知的状态出发，用的都是标定好的序列。
local ffi = require("ffi")
ffi.cdef[[
struct mxcfb_rect { uint32_t top, left, width, height; };
struct mxcfb_alt_buffer_data { uint32_t phys_addr, width, height; struct mxcfb_rect alt_update_region; };
struct mxcfb_update_data { struct mxcfb_rect update_region; uint32_t waveform_mode, update_mode, update_marker,
  hist_bw_waveform_mode, hist_gray_waveform_mode; int temp; unsigned flags; struct mxcfb_alt_buffer_data alt_buffer_data; };
struct mxcfb_update_marker_data { uint32_t update_marker, collision_test; };
int open(const char *, int, ...); int close(int); int ioctl(int, unsigned long, ...);
long write(int, const void *, unsigned long);
]]
local v = tonumber(arg[1]); if v ~= 0 and v ~= 255 then io.stderr:write("用法：wf-init.lua 0|255\n"); os.exit(1) end
local W, H, STRIDE = 1072, 1448, 1088        -- Voyage：每行 1088 字节（1072 个像素 + 16 字节补齐），8 位灰度
local fd = ffi.C.open("/dev/fb0", 2); if fd < 0 then io.stderr:write("打不开显存\n"); os.exit(1) end
local buf = string.rep(string.char(v), STRIDE * H)
if ffi.C.write(fd, buf, #buf) ~= #buf then io.stderr:write("显存没写全\n"); os.exit(1) end
local u = ffi.new("struct mxcfb_update_data")
u.update_region.top, u.update_region.left, u.update_region.width, u.update_region.height = 0, 0, W, H
u.waveform_mode = 0                 -- WAVEFORM_MODE_INIT
u.update_mode = 1                   -- 全量
u.update_marker = 4242
u.hist_bw_waveform_mode, u.hist_gray_waveform_mode = 0, 0
u.temp = 4097                       -- 用面板自己的温度
u.flags = 0
local MXCFB_SEND_UPDATE, MXCFB_WAIT_FOR_UPDATE_COMPLETE = 1078478382, 3221767727
if ffi.C.ioctl(fd, MXCFB_SEND_UPDATE, u) ~= 0 then io.stderr:write("刷屏请求没被接受\n"); os.exit(2) end
local m = ffi.new("struct mxcfb_update_marker_data"); m.update_marker = 4242
ffi.C.ioctl(fd, MXCFB_WAIT_FOR_UPDATE_COMPLETE, m)
ffi.C.close(fd)
