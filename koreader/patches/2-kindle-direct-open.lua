--[[ KOReader 用户补丁：启动时直接进书，不经过书架页（步骤 622）。放在 koreader/patches/ 下，文件名以 2- 开头 = 界面就绪后、开始显示之前执行。

背景：从 Kindle 原生书架点一本书、换到 KOReader 里打开时，启动脚本（ko-launch.sh）把"时间<TAB>来由<TAB>书的路径"写在 /tmp/kindlesync-open。
以前是 KOReader 先把书架页画出来，kindlesync 插件再去打开那本书——用户会先看到一个还没排好的书架页，再看到"正在打开文件"的横幅，最后才是书。
这个补丁在 KOReader 画任何东西之前读到这个请求，让它这一次"从上次读的那本书启动"，并把"上次读的书"临时说成请求的那一本：
  · 书架页不建、不画；"正在打开文件"的横幅不显示；第一幅画面就是书页。
  · 只影响这一次启动，不改任何保存的设置（start_with、lastfile 都只在内存里顶替一次）。
  · 请求不新鲜（超过两分钟）、书不存在、没有能开它的引擎：什么都不做，留给 kindlesync 插件走老路。
  · 补丁本身出错：KOReader 会记一笔日志并照常从书架页启动（补丁是在 pcall 里跑的）。
停用：删掉这个文件（或改名），下次启动 KOReader 生效。
]]
local REQ = "/tmp/kindlesync-open"
local f = io.open(REQ, "r")
if not f then return end
local line = f:read("*l"); f:close()
local ts, why, path = (line or ""):match("^(%d+)\t(%a+)\t(.+)$")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
if not ts or math.abs(os.time() - tonumber(ts)) > 120 or lfs.attributes(path, "mode") ~= "file" then return end

-- 1. AZW3 的阅读引擎是插件（azwreader）注册的，平时要等书架页或阅读页建起来才注册；这里提前把插件载入，并让它把引擎登记上。
local PluginLoader = require("pluginloader")
-- 调试用：有 /tmp/claude-ko-timing 这个文件时，把每个插件载入花的时间、以及几个关键时刻记进日志（查"启动慢在哪"）。平时不记。
local TIMING = lfs.attributes("/tmp/claude-ko-timing", "mode") == "file"
local time = require("ui/time")
local t_start = time.now()
local function mark(what) if TIMING then logger.info(string.format("kindle-direct-open: +%.2fs %s", time.to_s(time.now() - t_start), what)) end end
local real_dofile = dofile
if TIMING then
    dofile = function(file, ...)      -- 插件加载器用 dofile 载入每个插件的 main.lua
        local t0 = time.now()
        local r = { real_dofile(file, ...) }
        logger.info(string.format("kindle-direct-open:   %.2fs %s", time.to_s(time.now() - t0), tostring(file)))
        return unpack(r)
    end
end
local plugins = PluginLoader:loadPlugins()
dofile = real_dofile
mark("插件都载入了")
for _, p in ipairs(plugins) do
    if p.name == "azwreader" and type(p.init) == "function" then pcall(p.init, p) end
end
local DocumentRegistry = require("document/documentregistry")
if not DocumentRegistry:hasProvider(path) then
    logger.warn("kindle-direct-open: no provider for", path, "- falling back to the file manager")
    return
end

-- 2. 来由（native / redirect）交给 kindlesync：它开书后靠这个决定阅读位置听谁的。请求文件到这里就用完了。
package.loaded["kindlesync.pending"] = package.loaded["kindlesync.pending"] or {}
package.loaded["kindlesync.pending"][path] = { why = why, ts = os.time() }
os.remove(REQ)

-- 3. 启动流程接下来会读两项设置来决定先显示什么：lastfile 和 start_with。各顶替一次。
local left = { lastfile = path, start_with = "last" }
local function restore() rawset(G_reader_settings, "readSetting", nil) end
rawset(G_reader_settings, "readSetting", function(self, key, ...)
    local v = left[key]
    if v ~= nil then
        left[key] = nil
        if next(left) == nil then restore() end
        return v
    end
    local class_read = getmetatable(self).__index.readSetting
    return class_read(self, key, ...)
end)

-- 4. 这一次开书不显示"正在打开文件"的横幅；第一幅画面照常做一次完整刷新（干净，不留上一个画面的残影）。
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local orig_co, orig_do = ReaderUI.showReaderCoroutine, ReaderUI.doShowReader
local function unhook()
    if ReaderUI.showReaderCoroutine ~= orig_co then ReaderUI.showReaderCoroutine = orig_co end
    if ReaderUI.doShowReader ~= orig_do then ReaderUI.doShowReader = orig_do end
end
ReaderUI.showReaderCoroutine = function(self, file, provider, seamless)
    ReaderUI.showReaderCoroutine = orig_co
    if file == path then
        ReaderUI.doShowReader = function(self2, file2, provider2, _)
            ReaderUI.doShowReader = orig_do
            return orig_do(self2, file2, provider2, false)
        end
        mark("开始开书")
        return orig_co(self, file, provider, true)      -- true = 横幅不可见
    end
    return orig_co(self, file, provider, seamless)
end
-- 万一启动流程没走到开书那一步（比如先弹了别的确认框），十秒后把顶替都撤掉，不留尾巴。
UIManager:scheduleIn(10, function() restore(); unhook() end)
logger.info("kindle-direct-open: starting straight into", path, "(" .. why .. ")")
