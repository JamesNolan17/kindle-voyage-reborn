-- 开书接管程序（步骤 622）。由系统自带的 Lua 5.1 运行：/usr/bin/lua /var/local/claude/open-app.lua
--
-- 做什么：KOReader 模式下，在 Kindle 原生书架上点一本 AZW3，系统不再启动原生阅读器，而是把"要打开哪本书"交给这个小程序；
--   它把书的路径写进 /tmp/claude-open-req，root 身份的看守（mode-watch.sh）看到后直接启动 KOReader 打开这本书。
--   原生阅读器全程不参与：没有"先闪一下原生页面"，也省掉它开书的那几秒和内存。
--
-- 怎么接上系统的：它是一个按 Kindle 应用管理器（appmgrd）规矩说话的应用，登记名 com.claude.open（登记和"谁来开 AZW3"的切换见 open-assoc.sh）。
--   应用管理器启动它后，通过 load / go / pause / unload 四个属性下指令，值形如 "113:app://com.claude.open/mnt/us/documents/书.azw3?ref=…"；
--   每条指令要回一句"收到"（loadresult / goresult / pauseresult / unloadresult，值形如 "113:0:"）。KOReader 退出、系统切回主页时它会收到 unload，然后退出。
--
-- 保险（书必须打得开，这是第一位的）——下面任何一条不满足，就立刻请应用管理器改用原生阅读器打开同一个地址：
--   · 总开关 /mnt/us/claude/mode-toggle-on 在，而且 /mnt/us/claude/reader-mode 里是 koreader
--   · 这本书是 .azw3，文件存在
--   · 看守进程活着（/tmp/claude-mode-watch.pid 里的进程还在）
--   · 请求写出去 4 秒内被看守取走了（没取走就自己撤回请求，改走原生）
-- 这个程序放在 /var/local/claude/（系统分区）：就算 /mnt/us/claude 整个被删掉，它还在，并且会因为上面第一条不满足而走原生。
-- 它自己是普通权限（应用管理器以 framework 用户启动它），所以不直接启动 KOReader、不碰屏幕。
package.cpath = "/usr/lib/lua/?.so;" .. package.cpath
require("liblipclua")
local ID, AM = "com.claude.open", "com.lab126.appmgrd"
local D = "/mnt/us/claude"
local LOG, REQ = "/tmp/claude-open.log", "/tmp/claude-open-req"
local READER = "app://com.lab126.booklet.reader"

local function read1(path) local f = io.open(path, "r"); if not f then return nil end; local s = f:read("*l"); f:close(); return s end
local function exists(path) local f = io.open(path, "r"); if f then f:close(); return true end; return false end
do      -- 日志只留最近的：超过 20 KB 就清空重记
    local f = io.open(LOG, "r")
    if f then local n = f:seek("end"); f:close(); if n and n > 20000 then f = io.open(LOG, "w"); if f then f:close() end end end
end
local function log(...)
    local f = io.open(LOG, "a")
    if f then f:write(os.date("%m-%d %H:%M:%S "), table.concat({ ... }, " "), "\n"); f:close() end
end

local h, errnum, errmsg = lipc.init(ID)
if not h then log("连不上系统消息总线", tostring(errnum), tostring(errmsg)); os.exit(1) end
local function reply(prop, value)
    local id = tostring(value):match("^(%d+):") or "0"
    h:set_string_property(AM, prop, id .. ":0:")
end
local function watcher_alive()
    local pid = read1("/tmp/claude-mode-watch.pid")
    return pid ~= nil and pid:match("^%d+$") ~= nil and exists("/proc/" .. pid .. "/cmdline")
end
-- 该不该交给 KOReader；不该的话第二个返回值是原因（记日志用）
local function for_koreader(path)
    if not path or not path:match("%.azw3$") then return false, "不是 AZW3" end
    if not exists(path) then return false, "文件不存在" end
    if not exists(D .. "/mode-toggle-on") then return false, "总开关不在" end
    if read1(D .. "/reader-mode") ~= "koreader" then return false, "现在是原生模式" end
    if not watcher_alive() then return false, "看守没在跑" end
    return true
end
local pending       -- 已经把请求交出去、还没被取走时：{ tail = 地址里应用名后面的部分, deadline = 最晚等到什么时候 }
local function to_native(tail, why)
    pending = nil
    log("改用原生阅读器打开（" .. why .. "）")
    h:set_string_property(AM, "start", READER .. tail)
end
local function on_go(value)
    local tail = tostring(value):match("^%d+:app://[^/]+(/.*)$")
    if not tail then log("看不懂的地址，不处理"); return end
    local path = tail:gsub("%?.*$", ""):gsub("%%(%x%x)", function(x) return string.char(tonumber(x, 16)) end)
    local ok, why = for_koreader(path)
    if not ok then return to_native(tail, why) end
    local f = io.open(REQ .. ".tmp", "w")
    if not f then return to_native(tail, "请求写不出去") end
    -- 第三栏是来由：主页点书 = direct；看守替 K 按钮 / 老路转过来时在地址后面带 ?why=native 或 ?why=redirect（进度听谁的，见 kindlesync）
    local why = tail:match("[?&]why=(%a+)") or "direct"
    f:write(os.time(), "\t", path, "\t", why, "\n"); f:close()
    if not os.rename(REQ .. ".tmp", REQ) then return to_native(tail, "请求写不出去") end
    pending = { tail = tail, deadline = os.time() + 4 }
end
local function check_pending()
    if not pending then return end
    if not exists(REQ) then pending = nil; return end                     -- 看守取走了：接下来是它的事
    if os.time() >= pending.deadline then
        -- 没人取。自己把请求删掉——删成功了才改走原生（删不掉说明看守正好在这一刻取走了，那就不要两边都开）
        if os.remove(REQ) then to_native(pending.tail, "4 秒没人取请求") else pending = nil end
    end
end

local keep = {}     -- 属性对象要留着引用，不然会被回收
local function reg(name, fn)
    local p = h:register_string_property(name, "w")
    p.listener = function(_, value)
        log(name, tostring(value))
        local ok, e = pcall(fn, value)
        if not ok then log("出错", tostring(e)) end
    end
    keep[name] = p
end
reg("load", function(v) reply("loadresult", v) end)
reg("go", function(v) reply("goresult", v); on_go(v) end)
reg("pause", function(v) reply("pauseresult", v) end)
reg("unload", function(v) reply("unloadresult", v); pcall(h.close, h); os.exit(0) end)
h:set_string_property(AM, "runresult", "0:" .. ID)
-- run_event_loop(秒数)：在这段时间里收指令、调上面的回调，到点返回（不带参数会立刻返回——真机上试出来的）。
while true do
    lipc.run_event_loop(1)
    local ok, e = pcall(check_pending)
    if not ok then log("出错", tostring(e)); pending = nil end
end
