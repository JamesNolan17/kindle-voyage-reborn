-- 触屏记录器（步骤 645，排查"触屏失灵"用）。只读地旁听触摸屏设备 /dev/input/event1，把"手指按下 / 抬起"的变化记到文件里。
-- 不抢占设备、不改任何东西；别的程序照常收到触摸事件。用 KOReader 自带的 luajit 运行：
--   cd /mnt/us/koreader && ./luajit /mnt/us/claude/touchrec.lua /mnt/us/claude/touchrec.log
-- 每当"正按着的手指集合"变了就写一行：时间、按着几根、每根的编号和位置。手指只是移动不写（太多）。
-- 常驻（步骤 646，用户要求"持续跑个轻量化脚本监督着"）：由 touchrec.sh 起停，state-sync.sh 开机和切模式时保证它在跑。
-- 平时阻塞在读设备上，不触屏就不醒；日志超过 1 MB 自动换一份（留一份旧的 .1）。
-- 发现"一根手指按了 20 秒以上还没抬起、又有别的手指按下"时写一行 ⚠——这就是 11-28 那次失灵的样子。
-- 用途：系统日志里看到"每一下都被当成两根手指"，要分清是内核一直报告有一根手指没抬起（触摸芯片 / 驱动这一层），
-- 还是内核报告正常、上层（X 的手势识别）自己记错了。
local ffi = require("ffi")
ffi.cdef[[
struct input_event { long sec; long usec; unsigned short type; unsigned short code; int value; };
int open(const char *, int, ...); long read(int, void *, unsigned long);
]]
local PATH = arg[1] or "/mnt/us/claude/touchrec.log"
local out = assert(io.open(PATH, "a"))
local fd = ffi.C.open(arg[2] or "/dev/input/event1", 0)     -- 第二个参数只给自测用（touchrec-test.lua 喂一份造出来的事件）
if fd < 0 then out:write(os.date("%F %T") .. " 打不开触摸屏设备\n"); out:close(); os.exit(1) end
out:write(os.date("%F %T") .. " 开始记录\n"); out:flush()
local ev = ffi.new("struct input_event[64]")
local slot, slots, dirty, lines, warned = 0, {}, false, 0, false
local function dump(sec, usec)
  local n, parts = 0, {}
  for s = 0, 9 do
    local c = slots[s]
    if c and c.id and c.id >= 0 then
      n = n + 1; parts[#parts + 1] = string.format("槽%d#%d@(%s,%s)", s, c.id, tostring(c.x), tostring(c.y))
      c.since = c.since or sec
    elseif c then c.since = nil end
  end
  local oldest = 0
  for s = 0, 9 do local c = slots[s]; if c and c.since then oldest = math.max(oldest, sec - c.since) end end
  if n >= 2 and oldest >= 20 and not warned then
    out:write(string.format("%s ⚠ 可能卡住：有一根手指已经按了 %d 秒没抬起，又有别的手指按下\n", os.date("%F %T", sec), oldest)); warned = true
  elseif n == 0 then warned = false end
  out:write(string.format("%s.%03d 按着 %d 根 %s\n", os.date("%H:%M:%S", sec), usec / 1000, n, table.concat(parts, " ")))
  out:flush(); lines = lines + 1
  if lines % 200 == 0 then                       -- 日志太大就换一份
    local sz = out:seek("end")
    if sz and sz > 1048576 then out:close(); os.rename(PATH, PATH .. ".1"); out = assert(io.open(PATH, "a")); out:write(os.date("%F %T") .. " 换了一份新日志\n") end
  end
end
while true do
  local n = ffi.C.read(fd, ev, ffi.sizeof(ev))
  if n <= 0 then break end
  for i = 0, n / ffi.sizeof("struct input_event") - 1 do
    local e = ev[i]
    if e.type == 3 then
      if e.code == 0x2f then slot = e.value
      else
        local c = slots[slot] or {}; slots[slot] = c
        if e.code == 0x39 then c.id = e.value; dirty = true          -- 跟踪编号：-1 = 这根手指抬起了
        elseif e.code == 0x35 then c.x = e.value
        elseif e.code == 0x36 then c.y = e.value end
      end
    elseif e.type == 0 and e.code == 0 and dirty then
      dump(tonumber(e.sec), tonumber(e.usec)); dirty = false
    end
  end
end
