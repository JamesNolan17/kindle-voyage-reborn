-- 把内核里正在用的波形表换成"夜间表"或换回原厂表（步骤 640）。用 KOReader 自带的 luajit 运行（要它的 FFI）：
--   cd /mnt/us/koreader && ./luajit /mnt/us/claude/wf-apply.lua status|night|stock 补丁文件 [设备 起点]
--     status  只看：现在是原厂表、夜间表，还是两者都不是。不写任何东西。
--     night   原厂 → 夜间；stock  夜间 → 原厂。已经是目标状态就什么都不做。
--   设备和起点不给时 = /dev/mem 和 /sys/devices/platform/imx_epdc_fb/mxc_epdc_wvaddr 里的物理地址（内核放波形表的地方）。
--   演练时给一个普通文件和表在文件里的起点（/proc/eink/waveform/data 的副本，起点 63），程序走完全相同的路。
-- 退出码：0 = 现在是目标状态（status：是原厂或夜间）；1 = 用法、打不开、补丁或地址不对；
--   3 = 内容和补丁里的"原厂 / 夜间"都对不上，一个字节都没写（status 时：也包括"一部分原厂一部分夜间"）。
--
-- 补丁（tools/night_waveform.py patch 做的）只含两张表不同的那些字节段，每段带着原厂字节和夜间字节。
-- 写之前的保险——往物理内存里写错地方会让系统崩溃，所以：
--   1. 先把补丁里的每一段和内存里的内容逐字节比一遍。每一段必须正好等于"原厂字节"或"夜间字节"；
--      有任何一段两者都不是，就说明这块内存不是我们以为的那张表（或者表被别人改过），直接退出，什么都不写。
--      （将近六万段、九十多万字节全部对上，才动手。）
--   2. 只写补丁里列出的字节段，别的地方不碰；写完再逐段读回核对。
--   3. 文件大小、表的结构（每个模式每个温度段的帧数）都不变，所以内核不需要重新分配或加载任何东西。
-- 这个改动只在内存里：重启后内核从机器自带的波形文件重新加载，一切还原。
local ffi = require("ffi")
ffi.cdef[[
int open(const char *, int, ...); int close(int);
void *mmap64(void *, size_t, int, int, int, int64_t); int munmap(void *, size_t);
int memcmp(const void *, const void *, size_t); void *memcpy(void *, const void *, size_t);
]]
local want, patch_path, dev, base = arg[1], arg[2], arg[3], arg[4]
if not (want == "status" or want == "night" or want == "stock") or not patch_path then
  io.stderr:write("用法：wf-apply.lua status|night|stock 补丁文件 [设备 起点]\n"); os.exit(1)
end
local function die(code, msg) io.stderr:write(msg, "\n"); os.exit(code) end

local f = io.open(patch_path, "rb"); if not f then die(1, "打不开补丁 " .. patch_path) end
local P = f:read("*a"); f:close()
if #P < 14 or P:sub(1, 6) ~= "KWFP1\n" then die(1, "这不是补丁文件") end
local p = ffi.cast("const uint8_t *", P)
local function u32(o) return p[o] + p[o + 1] * 256 + p[o + 2] * 65536 + p[o + 3] * 16777216 end
local buf_len, nrec = u32(6), u32(10)
if nrec < 1 or buf_len < 1 then die(1, "补丁是空的") end

if not dev then
  dev = "/dev/mem"
  local s = io.open("/sys/devices/platform/imx_epdc_fb/mxc_epdc_wvaddr"); if not s then die(1, "读不到波形表的地址") end
  base = s:read("*l"); s:close()
  -- 必须是 0x 开头的十六进制（不带 0x 的话会被当成十进制，变成一个完全不相干的地址），而且整张表要落在这台机器的内存范围里（512 MB：0x80000000–0x9fffffff）
  if not base or not base:match("^0x%x+$") then die(1, "波形表地址的写法不认识：" .. tostring(base)) end
  local b = tonumber(base)
  if not b or b < 0x80000000 or b + buf_len > 0xA0000000 then die(1, "波形表地址不在内存范围里：" .. base) end
end
base = tonumber(base); if not base or base <= 0 then die(1, "起点不对") end
local page = 4096
local map_off = base - base % page
local delta = base - map_off
local map_len = delta + buf_len
local writable = want ~= "status"
-- O_RDWR = 2，O_RDONLY = 0；O_SYNC = 0x101000（让 /dev/mem 的映射不经过缓存，写进去的东西显示控制器马上看得到）
local fd = ffi.C.open(dev, (writable and 2 or 0) + 0x101000)
if fd < 0 then die(1, "打不开 " .. dev) end
-- PROT_READ = 1，PROT_WRITE = 2，MAP_SHARED = 1
local m = ffi.C.mmap64(nil, map_len, writable and 3 or 1, 1, fd, map_off)
if m == ffi.cast("void *", -1) then die(1, "映射不了 " .. dev) end
local mem = ffi.cast("uint8_t *", m) + delta

-- 第一遍：只比不写。每段是原厂、夜间，还是都不是
local n_stock, n_night, n_other, bytes = 0, 0, 0, 0
local o = 14
local R_off, R_len, R_pos = {}, {}, {}        -- 每段：缓冲区内偏移、长度、它在补丁里的位置（后面跟着原厂字节，再后面是夜间字节）
for i = 1, nrec do
  if o + 8 > #P then die(1, "补丁文件不完整") end
  local off, len = u32(o), u32(o + 4)
  if len < 1 or off + len > buf_len or o + 8 + 2 * len > #P then die(1, "补丁文件不完整") end
  local old, new = p + o + 8, p + o + 8 + len
  local is_old = ffi.C.memcmp(mem + off, old, len) == 0
  local is_new = ffi.C.memcmp(mem + off, new, len) == 0
  if is_old then n_stock = n_stock + 1 elseif is_new then n_night = n_night + 1 else n_other = n_other + 1 end
  R_off[i], R_len[i], R_pos[i] = off, len, o + 8
  bytes = bytes + len; o = o + 8 + 2 * len
end
if o ~= #P then die(1, "补丁文件末尾有多余的内容") end
local state = n_other > 0 and "other" or (n_night == 0 and "stock" or (n_stock == 0 and "night" or "mixed"))
local names = { stock = "原厂表", night = "夜间表", mixed = "一部分原厂一部分夜间", other = "和原厂、夜间都对不上" }
print(string.format("现在：%s（%d 段 / %d 字节里：原厂 %d 段，夜间 %d 段，都不是 %d 段）", names[state], nrec, bytes, n_stock, n_night, n_other))
if state == "other" then die(3, "内容对不上，什么都没写") end
if want == "status" then os.exit((state == "stock" or state == "night") and 0 or 3) end
if state == want then print("已经是" .. names[want] .. "，不用写"); os.exit(0) end

-- 第二遍：写（"一部分原厂一部分夜间"是上次写到一半断了，接着写完即可——每段都已确认是两者之一）
local function target(i) return p + R_pos[i] + (want == "night" and R_len[i] or 0) end
for i = 1, nrec do ffi.C.memcpy(mem + R_off[i], target(i), R_len[i]) end
-- 第三遍：读回核对
local wrong = 0
for i = 1, nrec do
  if ffi.C.memcmp(mem + R_off[i], target(i), R_len[i]) ~= 0 then wrong = wrong + 1 end
end
ffi.C.munmap(m, map_len); ffi.C.close(fd)
if wrong > 0 then die(3, string.format("写完读回有 %d 段不对", wrong)) end
print("已换成" .. names[want] .. "，读回核对一致")
