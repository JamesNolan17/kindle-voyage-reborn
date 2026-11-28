-- touchrec.lua 的自测（步骤 646）。在 Kindle 上跑：cd /mnt/us/koreader && ./luajit /mnt/us/claude/touchrec-test.lua
-- 造一份触摸事件喂给记录器（不碰真的触摸屏，也不碰真的日志），核对三件事：
--   1. 正常的按下 / 抬起各记一行；  2. 一根手指按了 25 秒没抬起、又来一根 → 有且只有一行 ⚠；  3. 日志超过 1 MB 会换一份。
local ffi = require("ffi")
ffi.cdef[[ struct input_event { long sec; long usec; unsigned short type; unsigned short code; int value; }; ]]
local EV, LOG = "/tmp/touchrec-test.ev", "/tmp/touchrec-test.log"
local f = assert(io.open(EV, "wb"))
local function ev(sec, t, c, v)
  local e = ffi.new("struct input_event", { sec = sec, usec = 0, type = t, code = c, value = v })
  f:write(ffi.string(e, ffi.sizeof(e)))
end
local function down(sec, slot, id, x, y) ev(sec, 3, 0x2f, slot); ev(sec, 3, 0x39, id); ev(sec, 3, 0x35, x); ev(sec, 3, 0x36, y); ev(sec, 0, 0, 0) end
local function up(sec, slot) ev(sec, 3, 0x2f, slot); ev(sec, 3, 0x39, -1); ev(sec, 0, 0, 0) end
local T = 1795000000
down(T, 0, 1, 100, 200); up(T + 1, 0)                         -- 正常的一下
down(T + 10, 0, 2, 5, 700)                                    -- 这根不抬
down(T + 35, 1, 3, 500, 500); up(T + 36, 1)                   -- 25 秒后又来一根 → ⚠
down(T + 40, 1, 4, 500, 500); up(T + 41, 1)                   -- 再来一根：不重复 ⚠
up(T + 50, 0)
for i = 1, 300 do down(T + 100 + i, 0, 10 + i, 1, 1); up(T + 100 + i, 0) end   -- 600 行，够触发"换一份"的检查
f:close()
os.remove(LOG .. ".1")
local l = assert(io.open(LOG, "w")); l:write(string.rep(string.rep("x", 99) .. "\n", 10600)); l:close()   -- 先垫到 1 MB 多一点
os.execute("./luajit /mnt/us/claude/touchrec.lua " .. LOG .. " " .. EV)
local function slurp(p) local h = io.open(p); if not h then return "" end; local s = h:read("*a"); h:close(); return s end
local old, new = slurp(LOG .. ".1"), slurp(LOG)
local all = old .. new
local function count(s, pat) local n = 0; for _ in s:gmatch(pat) do n = n + 1 end; return n end
local ok = true
local function check(name, cond, got) print((cond and "通过 " or "没过 ") .. name .. (got and ("（" .. tostring(got) .. "）") or "")); ok = ok and cond end
check("按下 / 抬起一共记了 608 行", count(all, "按着 %d 根") == 608, count(all, "按着 %d 根"))
check("第一下：按着 1 根，位置 (100,200)", all:find("按着 1 根 槽0#1@%(100,200%)", 1) ~= nil)
check("两根同时按着记到了", all:find("按着 2 根 槽0#2@%(5,700%) 槽1#3@%(500,500%)") ~= nil)
check("⚠ 有且只有一行", count(all, "⚠") == 1, count(all, "⚠"))
check("⚠ 里写的是 25 秒", all:find("按了 25 秒") ~= nil)
check("日志换了一份（旧的超过 1 MB，新的很小）", #old > 1048576 and #new > 0 and #new < 100000, #old .. " / " .. #new)
os.remove(EV); os.remove(LOG); os.remove(LOG .. ".1")
print(ok and "全部通过" or "有没过的"); os.exit(ok and 0 or 1)
