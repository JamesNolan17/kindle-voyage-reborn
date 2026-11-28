--[[ 退到后台 / 从后台回来（步骤 624，用户："KOReader 每次退出到主页、从主页再切进去会慢，原生会 cache，打开同一本书第二次很快"）。

原来：点"主页 / 后退 / K"就是 KOReader 整个退出，下次进来从头启动（约 8 秒）。
现在（开关 /mnt/us/claude/ko-resident-on 在、而且外面的看守活着时）：KOReader 不退出，只是"藏起来"——
  这里：把设置和阅读位置存盘（包括把位置写回原生）、暂停阅读统计、不再理会触摸和锁屏事件，然后留一个请求 /tmp/claude-ko-hide；
  外面（root 的 ko-resident.sh）：把 KOReader 进程冻结（SIGSTOP，不占 CPU），让原生界面回来。
再点书时，外面把原生界面让出来、留一个请求 /tmp/claude-ko-show（"时间<TAB>来由<TAB>书的路径"）、解冻 KOReader；
  这里（解冻后 0.25 秒内的那次轮询）看到请求：先空转 0.4 秒把冻结期间攒下的触摸 / 锁屏事件丢掉，再恢复输入和事件处理，
  同一本书就重对一次原生的进度、整页重画；换了书（或者这本书的文件被同步换过）就直接切到那本书。最后写 /tmp/claude-ko-shown 告诉外面"回来了"。
外面等不到这句话会把这个 KOReader 杀掉、改成从头启动，所以这里出任何错，最坏结果就是回到原来的慢速路径。

保险：留下"藏起来"的请求后 5 秒还没被外面取走（看守不在了），就恢复原状并照老办法真的退出。
状态放在模块里（不是插件实例上）：换书时插件实例会重建，模块不会。
]]
local Device = require("device")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local HIDE_REQ, SHOW_REQ, SHOWN_ACK = "/tmp/claude-ko-hide", "/tmp/claude-ko-show", "/tmp/claude-ko-shown"
local SWITCH, WATCH_PID = "/mnt/us/claude/ko-resident-on", "/tmp/claude-mode-watch.pid"
-- 藏起来期间不处理的事件（锁屏、唤醒、充电、电源键、USB）：冻结时它们会攒在管道里，解冻那一刻一起涌进来
local POWER_EVENTS = { "Suspend", "Resume", "IntoSS", "OutOfSS", "ExitingSS", "Charging", "NotCharging",
                       "WakeupFromSuspend", "ReadyToSuspend", "PowerPress", "PowerRelease", "UsbPlugIn", "UsbPlugOut" }

local Bg = package.loaded["kindleui.bg.state"] or { hidden = false }
package.loaded["kindleui.bg.state"] = Bg

local function is_file(p) return lfs.attributes(p, "mode") == "file" end
local function read1(p) local f = io.open(p, "r"); if not f then return nil end; local s = f:read("*l"); f:close(); return s end
local function write_atomic(p, text)
    local f = io.open(p .. ".tmp", "w"); if not f then return false end
    local ok = f:write(text); local ok2 = f:close()
    if not (ok and ok2) then pcall(os.remove, p .. ".tmp"); return false end
    return os.rename(p .. ".tmp", p) and true or false
end

-- 这个功能现在能不能用：开关在，看守进程活着
function Bg.available()
    if not is_file(SWITCH) then return false end
    local pid = read1(WATCH_PID)
    return pid ~= nil and pid:match("^%d+$") ~= nil and lfs.attributes("/proc/" .. pid, "mode") == "directory"
end

-- 触摸屏、压感键这些输入设备，KOReader 打开时是"独占"的（所以平时触摸不会漏给下面的原生界面）。
-- 藏起来时必须放手，不然冻结着的 KOReader 还占着触摸屏，原生界面一下都点不动（步骤 624 第一次真机测试就栽在这里）；回来时再占上。
local function grab(on)
    local ffi = require("ffi")
    pcall(ffi.cdef, "int ioctl(int, unsigned long, ...);")
    local EVIOCGRAB = 0x40044590
    for path, fd in pairs(Device.input.opened_devices or {}) do
        local r = ffi.C.ioctl(fd, EVIOCGRAB, ffi.cast("intptr_t", on and 1 or 0))
        if r ~= 0 then logger.warn("KindleUI: EVIOCGRAB", on and 1 or 0, "failed on", path) end
    end
end

local function restore()
    pcall(grab, true)
    local eh = UIManager.event_handlers
    for k, v in pairs(Bg.saved or {}) do eh[k] = v end
    Bg.saved = nil
    pcall(function() Device.input:inhibitInput(false) end)
    pcall(function() if Device.input.resetState then Device.input:resetState() end end)
    Bg.hidden = false
end

local poll
local function schedule_poll() UIManager:scheduleIn(0.25, poll) end

-- 从后台回来。req = { why, path }
local function show(req)
    local plugin = Bg.plugin
    local ui = plugin and plugin.ui
    restore()
    if not (ui and ui.document) then error("no reader ui to return to", 0) end
    package.loaded["kindlesync.pending"] = package.loaded["kindlesync.pending"] or {}
    package.loaded["kindlesync.pending"][req.path] = { why = req.why, ts = os.time() }
    local a = lfs.attributes(req.path)
    local same = req.path == Bg.file and a and a.modification == Bg.mtime and a.size == Bg.size
    local stats = ui.statistics
    if stats and stats.onReadingResumed then pcall(stats.onReadingResumed, stats) end
    plugin.dbg_paused = false
    if same then
        pcall(plugin.debugCheck, plugin)                 -- 调试的人把它叫回来的：马上再暂停统计
        pcall(plugin.syncFrontlight, plugin)             -- 藏着的时候亮度可能在原生里改过
        pcall(plugin.syncNight, plugin)                  -- 藏着的时候可能在原生那边点过月亮（全局夜间模式，步骤 631）
        local ks = ui.kindlesync
        if ks and ks.onReaderReady then ks.saved_xp = nil; pcall(ks.onReaderReady, ks) end      -- 重对一次原生的进度和划线
        UIManager:setDirty("all", "full")
        logger.info("KindleUI: back from background, same book")
    else
        logger.info("KindleUI: back from background, switching to", req.path)
        ui:switchDocument(req.path, true)                -- true = 不显示"正在打开文件"横幅
        UIManager:scheduleIn(1.5, function() UIManager:setDirty("all", "full") end)
    end
    write_atomic(SHOWN_ACK, tostring(os.time()) .. "\n")
end

poll = function()
    if not Bg.hidden then return end
    if is_file(SHOW_REQ) then
        local line = read1(SHOW_REQ); os.remove(SHOW_REQ)
        local ts, why, path = (line or ""):match("^(%d+)\t(%a+)\t(.+)$")
        -- 先空转 0.4 秒：这期间输入还是屏蔽的、锁屏事件还是不处理的，攒下的旧事件就这样被丢掉
        UIManager:scheduleIn(0.4, function()
            local ok, err = pcall(function()
                if not path or not is_file(path) then error("bad show request: " .. tostring(line), 0) end
                show({ why = why, path = path })
            end)
            if not ok then
                logger.warn("KindleUI: return from background failed:", err)
                pcall(restore)
                UIManager:setDirty("all", "full")        -- 至少把自己画出来；外面等不到"回来了"会杀掉重启
            end
        end)
        return
    end
    -- 请求还在 = 外面没人接。5 秒后放弃：恢复原状，照老办法真的退出
    if is_file(HIDE_REQ) and os.time() - (Bg.hide_ts or 0) >= 5 then
        os.remove(HIDE_REQ)
        logger.warn("KindleUI: nobody picked up the hide request; exiting for real")
        pcall(restore)
        UIManager:broadcastEvent(Event:new("Exit"))
        return
    end
    schedule_poll()
end

-- 藏到后台。成功返回 true（调用方就不要再退出 KOReader 了）；不能用 / 出错返回 false（调用方照老办法退出）
function Bg.hide(plugin)
    if Bg.hidden then return true end
    if not Bg.available() then return false end
    local ui = plugin and plugin.ui
    local doc = ui and ui.document
    if not (doc and doc.file) then return false end
    local ok, err = pcall(function()
        ui:saveSettings()                                -- 位置、设置存盘；kindlesync 在这里把位置写回原生
        local stats = ui.statistics
        if stats then
            if stats.insertDB then pcall(stats.insertDB, stats) end
            if stats.onReadingPaused then pcall(stats.onReadingPaused, stats) end
        end
        local a = lfs.attributes(doc.file)
        Bg.plugin, Bg.file, Bg.mtime, Bg.size = plugin, doc.file, a and a.modification, a and a.size
        local eh, saved = UIManager.event_handlers, {}
        for _, k in ipairs(POWER_EVENTS) do
            if eh[k] then saved[k] = eh[k]; eh[k] = function() end end
        end
        Bg.saved = saved
        Device.input:inhibitInput(true)
        grab(false)
        Bg.hidden, Bg.hide_ts = true, os.time()
        os.remove(SHOW_REQ); os.remove(SHOWN_ACK)
        if not write_atomic(HIDE_REQ, string.format("%d\t%s\n", os.time(), doc.file)) then error("cannot write " .. HIDE_REQ, 0) end
    end)
    if not ok then
        logger.warn("KindleUI: going to background failed:", err)
        pcall(restore)
        return false
    end
    logger.info("KindleUI: going to background")
    schedule_poll()
    return true
end

return Bg
