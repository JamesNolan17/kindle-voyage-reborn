-- kindleui：让 KOReader 的阅读界面尽量像 Kindle 原生阅读器。（Claude，kindleui 第一版；只在容器里对着源码写、没在真机上跑过）
--   1. 点屏幕顶部：弹出仿原生的"工具栏层"（kindleui_bar.lua），不再弹 KOReader 自己的菜单
--   2. 平常看书：左下角"位置 #N"、右下角"P%"的仿原生页脚
-- 两个开关（G_reader_settings，默认都是开）：kindleui_toolbar、kindleui_footer。
--
-- 接管的办法（详见 说明.md）：不注册新的触摸区，只在这本书的 ReaderMenu 实例上盖一个同名方法 onTapShowMenu。
-- KOReader 的触摸区处理函数是 function(ges) return self:onTapShowMenu(ges) end（readermenu.lua:110、122），
-- 每次点击现查这个方法，所以先查到我盖上去的；我不接（开关关着、出错）就原样调回 KOReader 的。
-- 插件被删掉 / 加载失败时什么都没盖，原菜单照旧。页脚同理：只在 ReaderFooter 实例上盖 paintTo。
-- 不改 KOReader 的任何文件，不改别的插件，不往磁盘上写任何 KOReader 的设置（除了上面两个开关和飞行模式那一下）。
local Device = require("device")
local Event = require("ui/event")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local Screen = Device.screen

local SYNC_SCRIPT = "/mnt/us/claude/btn-sync.sh"          -- 顶栏"同步"按钮跑的那个脚本
local MODE_FILE = "/mnt/us/claude/reader-mode"            -- 里面是 koreader 或 native
local AGENT_LOG = "/mnt/us/claude/agent.log"
local SEP = " | "                                         -- 底部面板那一行的分隔
local OPEN_NATIVE_FILE = "/tmp/claude-open-native"        -- 点 K 换回原生时留给外面启动脚本的请求："时间\t书的路径"
local FL_CELLS = 24                                       -- 原生亮度条的格数（com.lab126.powerd flIntensity 是 0–24）

local KindleUI = WidgetContainer:extend{
    name = "kindleui",
    is_doc_only = true,          -- 第一版只做阅读页，书架页不加载
}

-- 刷新方式集中在 kindleui_util.lua 的 refreshType(kind) 里决定（夜间模式用带闪的）；万一它出错就用 "ui"
local function refreshType(kind)
    local ok, t = pcall(function()
        local U = require("kindleui_util")
        return U.refreshType(kind)
    end)
    if ok and type(t) == "string" then return t end
    return "ui"
end

local function notify(text)
    local ok, err = pcall(function()
        UIManager:show(Notification:new{ text = text, timeout = 3 })
    end)
    if not ok then logger.warn("KindleUI: notify failed:", err) end
end

-- 出错返回 nil（并记日志），不出错原样返回
local function try(what, f, ...)
    local ok, a, b = pcall(f, ...)
    if ok then return a, b end
    logger.warn("KindleUI:", what, "failed:", a)
    return nil
end

-- ---------------------------------------------------------------- 初始化 / 卸载

function KindleUI:init()
    local ok, err = pcall(self.setup, self)
    if not ok then logger.warn("KindleUI: init failed:", err) end
end

function KindleUI:setup()
    if not (self.ui and self.ui.document) then return end      -- 只在阅读页
    try("hookTopTap", self.hookTopTap, self)
    try("hookFooter", self.hookFooter, self)
    if self.ui.menu and self.ui.menu.registerToMainMenu then
        self.ui.menu:registerToMainMenu(self)
    end
    try("debugWatch", self.debugWatch, self)
    UIManager:scheduleIn(0.3, function() pcall(self.syncNight, self) end)      -- 步骤 631：开书时让夜间模式跟上全局开关
end

-- ---------------------------------------------------------------- 全局夜间模式（步骤 631）
-- 一个开关管两边，状态在 /mnt/us/claude/night-mode（on / off），Kindle 上的 night.sh 管。夜间有两种做法（详见 night.sh）：
--   · 夜间波形表（步骤 640，优先）：内核里的波形表换成黑白对调的，屏幕自己就是黑底白字。KOReader 照常画白底黑字即可，
--     它自己的夜间模式必须关着（那是让驱动反色，叠在一起会反两次）。
--   · 驱动反色（步骤 631，保底）：这时 KOReader 用它自己的夜间模式，和以前一样。
-- 该用哪种由 night.sh 决定并留下记号；这里只负责把 KOReader 自己的设置摆成"现在应该的样子"（U.wantOwnNight）：
--   开书时、从后台回来时、在这里点了月亮之后。
-- 状态文件还没有（这个功能没用过）时什么都不改，KOReader 保持自己原来的设置。
local NIGHT_SH = "/mnt/us/claude/night.sh"
-- kindleui_util 万一加载不了：syncNight 什么都不做；toggleNight 退回"只切 KOReader 自己的夜间模式"（步骤 631 的做法）
function KindleUI:syncNight()
    local ok, want = pcall(function() local U = require("kindleui_util"); return U.wantOwnNight() end)
    if not ok then return end
    if want ~= G_reader_settings:isTrue("night_mode") then
        UIManager:broadcastEvent(Event:new("ToggleNightMode"))
    end
end

function KindleUI:toggleNight()
    local ok, now_on = pcall(function() local U = require("kindleui_util"); return U.nightOn() end)
    if not ok then now_on = G_reader_settings:isTrue("night_mode") end
    -- 以全局开关现在的状态为准取反。night.sh 可能要换波形表：那会整屏归零一次（约 1.5 秒），显存也被它填过，所以回来后整屏重画。
    os.execute("sh " .. NIGHT_SH .. (now_on and " off" or " on") .. " >/dev/null 2>&1")
    if ok then self:syncNight() else UIManager:broadcastEvent(Event:new("ToggleNightMode")) end
    UIManager:setDirty("all", "full")
end

-- ---------------------------------------------------------------- 调试时不计阅读时间（步骤 622）
-- 远程调试的人在书里点来点去不是主人在读。Kindle 那边的 dbg.sh 用 /tmp/claude-debug 这个标记表示"正在调试"
-- （模拟点屏、模拟翻页键、调试用的防屏保脚本会不断碰它；10 分钟没人碰就算结束，秒数可在 /mnt/us/claude/debug-grace 里改）。
-- 这里每 10 秒看一眼：标记新鲜 → 让 KOReader 的阅读统计进入它自己的"暂停"（和锁屏时一样：这段时间不计，翻的页也不记）；
-- 标记不新鲜了 → 恢复。统计插件每次从屏保醒来会自己"恢复"，所以醒来后要马上再看一次。
-- 没有这个标记的机器上，这一段只是每 10 秒查一次文件是否存在，别的什么都不做。
local DBG_MARK, DBG_GRACE_FILE = "/tmp/claude-debug", "/mnt/us/claude/debug-grace"
local function debugFresh()
    local lfs = require("libs/libkoreader-lfs")
    local m = lfs.attributes(DBG_MARK, "modification")
    if not m then return false end
    local grace = 600
    local f = io.open(DBG_GRACE_FILE, "r")
    if f then local n = tonumber((f:read("*l") or ""):match("^%s*(%d+)%s*$")); f:close(); if n and n > 0 and n < 86400 then grace = n end end
    return os.time() - m <= grace
end

function KindleUI:debugCheck()
    local stats = self.ui and self.ui.statistics
    if not (stats and stats.onReadingPaused and stats.onReadingResumed) then return end
    local fresh = debugFresh()
    if fresh and not stats._reading_paused_ts then
        stats:onReadingPaused(); self.dbg_paused = true
        logger.info("KindleUI: debug marker fresh, reading statistics paused")
    elseif not fresh and self.dbg_paused then
        self.dbg_paused = false
        stats:onReadingResumed()
        logger.info("KindleUI: debug marker gone, reading statistics resumed")
    end
end

function KindleUI:debugWatch()
    if self.dbg_task then return end
    self.dbg_task = function()
        if not self.dbg_task then return end
        local ok, err = pcall(self.debugCheck, self)
        if not ok then logger.warn("KindleUI: debugCheck failed:", err) end
        UIManager:scheduleIn(10, self.dbg_task)
    end
    UIManager:scheduleIn(1, self.dbg_task)
end

function KindleUI:debugUnwatch()
    if self.dbg_task then UIManager:unschedule(self.dbg_task); self.dbg_task = nil end
end

function KindleUI:toolbarEnabled()
    return not self.broken and G_reader_settings:nilOrTrue("kindleui_toolbar")
end

function KindleUI:footerEnabled()
    return not self.footer_broken and G_reader_settings:nilOrTrue("kindleui_footer")
end

-- 在 ReaderMenu 实例上盖 onTapShowMenu。实例上已经有同名字段（不该发生）就不动。
function KindleUI:hookTopTap()
    local menu = self.ui.menu
    if not menu or type(menu.onTapShowMenu) ~= "function" then return end
    if rawget(menu, "onTapShowMenu") ~= nil then return end
    local orig = menu.onTapShowMenu            -- 类上的原方法（readermenu.lua:489）
    local plugin = self
    menu.onTapShowMenu = function(m, ges)
        local ok, handled = pcall(plugin.handleTopTap, plugin, ges)
        if ok and handled then return true end
        if not ok then
            logger.warn("KindleUI: top tap failed, using the stock menu:", handled)
            plugin.broken = true               -- 这本书里不再尝试，直到在菜单里重新打开开关
        end
        return orig(m, ges)
    end
    self.hooked_menu = menu
end

-- 在 ReaderFooter 实例上盖 paintTo（先让原页脚照常画，再在它的位置上盖我的），
-- 另外登记一个视图模块：KOReader 的页脚关着的时候由它来画。
function KindleUI:hookFooter()
    local view = self.view or self.ui.view
    if not view then return end
    local plugin = self
    local footer = view.footer
    if footer and type(footer.paintTo) == "function" and rawget(footer, "paintTo") == nil then
        local orig = footer.paintTo
        footer.paintTo = function(ftr, bb, x, y)
            orig(ftr, bb, x, y)
            if plugin:footerEnabled() then
                plugin:safePaintFooter(bb, x or 0, y or 0, true)
            end
        end
        self.hooked_footer = footer
    end
    if type(view.registerViewModule) == "function" then
        view:registerViewModule("kindleui_footer", {
            paintTo = function(_, bb, x, y)
                if view.footer_visible or not plugin:footerEnabled() then return end
                plugin:safePaintFooter(bb, x or 0, y or 0, false)
            end,
        })
        self.hooked_view = view
    end
end

function KindleUI:unhook()
    if self.hooked_menu then
        self.hooked_menu.onTapShowMenu = nil       -- 拿掉实例上的字段，类上的原方法就又露出来了
        self.hooked_menu = nil
    end
    if self.hooked_footer then
        self.hooked_footer.paintTo = nil
        self.hooked_footer = nil
    end
    if self.hooked_view then
        if type(self.hooked_view.view_modules) == "table" then
            self.hooked_view.view_modules["kindleui_footer"] = nil
        end
        self.hooked_view = nil
    end
end

function KindleUI:cleanup()
    self:debugUnwatch()
    self:closeBar()
    pcall(self.closeAa, self)
    pcall(self.closeGoto, self)
    pcall(self.closeLayer, self, "more")
    pcall(self.closeLayer, self, "bm_pop")
    self:unhook()
    if self.ft_left then pcall(self.ft_left.free, self.ft_left) end
    if self.ft_right then pcall(self.ft_right.free, self.ft_right) end
    self.ft_left, self.ft_right = nil, nil
    self.loc = nil
end

-- 步骤 617：从屏保醒来后整页重画一遍。
-- 这台 Kindle 进屏保时，锁屏图是外面的常驻脚本直接画到屏幕上的；KOReader 自己的屏保设成了"什么都不画"
-- （screensaver_type = disable、screensaver_show_message = false——否则它会把"书页 + 一个提示框"画在锁屏图上面，看起来像死机）。
-- 但这样一来 KOReader 醒来时以为屏幕没被动过，不重画，屏幕上就还是锁屏图。这里接住"Resume"补画：马上一次，3 秒后再一次保险。
function KindleUI:onResume()
    UIManager:scheduleIn(0.6, function() UIManager:setDirty("all", "full") end)
    UIManager:scheduleIn(3, function() UIManager:setDirty("all", "ui") end)
    -- 步骤 622：统计插件醒来时会自己恢复计时；如果这次是调试的人把屏幕点亮的，马上再把它暂停（见 debugCheck）
    UIManager:scheduleIn(0.3, function() pcall(self.debugCheck, self) end)
    UIManager:scheduleIn(4, function() pcall(self.debugCheck, self) end)
end

-- 步骤 623（用户："我现在不充电了，怎么它还显示我在充电"）：工具栏的状态栏原来只在呼出那一刻读一次电池状态，
-- 开着的时候插上 / 拔掉电源，图标不会变。KOReader 在插拔时会广播 Charging / NotCharging（还有 UsbPlugIn / UsbPlugOut），
-- 这里接住，工具栏开着就把状态栏那一行重读重画：半秒后一次，3 秒后再一次（系统报"是否在充电"有时慢半拍）。
function KindleUI:refreshStatusSoon()
    local function go()
        local bar = self.bar
        if not (bar and bar.refreshStatus) then return end
        local ok, err = pcall(bar.refreshStatus, bar)
        if not ok then logger.warn("KindleUI: refreshStatus failed:", err) end
    end
    UIManager:scheduleIn(0.5, go)
    UIManager:scheduleIn(3, go)
end
function KindleUI:onCharging() self:refreshStatusSoon() end
function KindleUI:onNotCharging() self:refreshStatusSoon() end
function KindleUI:onUsbPlugIn() self:refreshStatusSoon() end
function KindleUI:onUsbPlugOut() self:refreshStatusSoon() end

function KindleUI:onCloseDocument()
    local ok, err = pcall(self.cleanup, self)
    if not ok then logger.warn("KindleUI: cleanup failed:", err) end
end

-- 在插件管理里停用这个插件时 KOReader 会调（pluginloader.lua stopPluginInstance）
function KindleUI:stopPlugin()
    local ok, err = pcall(self.cleanup, self)
    if not ok then logger.warn("KindleUI: stopPlugin failed:", err) end
end

-- ---------------------------------------------------------------- 工具栏层的开和关

-- 返回 true = 这一下我接了；false = 交回 KOReader 的原菜单
function KindleUI:handleTopTap(ges)
    if not self:toolbarEnabled() then return false end
    local menu = self.ui.menu
    if menu and menu.activation_menu == "swipe" then return false end    -- 用户设成"只用下滑呼出菜单"：点顶部本来就不出菜单
    local bar = self.bar
    if bar then
        if UIManager:isWidgetShown(bar) then return true end      -- 已经弹着（uimanager.lua:803，只看窗口栈里有没有它）
        -- 状态不同步：我记着有工具栏层，但它已经不在 UIManager 的窗口栈里了。清掉（顺手释放它的控件），重新弹一个
        logger.warn("KindleUI: stale bar reference, dropping it")
        self.bar = nil
        pcall(bar.onCloseWidget, bar)
    end
    local Bar = require("kindleui_bar")
    bar = Bar:new{ plugin = self }
    local ok, err = pcall(bar.build, bar)
    if not ok then
        pcall(bar.onCloseWidget, bar)             -- 把已经建出来的控件释放掉
        error(err, 0)
    end
    self.bar = bar
    UIManager:show(bar, refreshType("open"))        -- 平常 "ui"；夜间模式 "flashui"（整屏闪一下）
    return true
end

function KindleUI:closeBar()
    if self.more then pcall(self.closeLayer, self, "more") end      -- 盖在工具栏上面的 ⋮ 菜单（有的话）跟着一起关
    local bar = self.bar
    if not bar then return end
    self.bar = nil
    -- 必须明说刷新方式：不说的话，紧接着弹出的小东西（提示条、书签折角）只刷它自己那一小块，
    -- 屏幕上工具栏的残影就留着了。平常整屏 "ui" 不闪，夜间模式整屏 "full"（闪）；
    -- 后面要是马上弹出整屏界面，两次刷新会被 UIManager 合并成一次。
    UIManager:close(bar, refreshType("close"))
end

-- 工具栏层自己出了错（画、点）：收起来，这本书里不再接管，并立刻换成 KOReader 的原菜单
-- bar：出错的那个层。它要是不是我记着的那个（状态不同步），单独把它关掉，免得一个关不掉的全屏层留在屏幕上
function KindleUI:failSafe(where, err, bar)
    logger.warn("KindleUI:", where, "failed, falling back to the stock menu:", err)
    if bar and bar ~= self.bar then
        UIManager:nextTick(function()
            pcall(function()
                if UIManager:isWidgetShown(bar) then UIManager:close(bar, refreshType("close")) end
            end)
        end)
    end
    if self.broken then return end
    self.broken = true
    local plugin = self
    UIManager:nextTick(function()
        pcall(plugin.closeBar, plugin)
        local menu = plugin.ui and plugin.ui.menu
        if menu and plugin.ui.document then
            pcall(menu.onPressMenu, menu)
        end
    end)
end

function KindleUI:sendToReader(event)
    if self.ui then return self.ui:handleEvent(event) end
end

-- ---------------------------------------------------------------- 状态：位置、章节、电量、无线

function KindleUI:position()
    if not self.loc then
        local Loc = require("kindleui_loc")
        self.loc = Loc.new(self.ui)
    end
    return self.loc:current()
end

local function time_text()
    local t = os.date("*t")
    local h = t.hour % 12
    if h == 0 then h = 12 end
    return string.format("%s%d:%02d", t.hour < 12 and "上午" or "下午", h, t.min)
end

local function minutes_text(m)
    if m < 60 then return string.format("%d分", m) end
    return string.format("%d小时%d分", math.floor(m / 60), m % 60)
end

-- "本章还剩"多少分钟：用阅读统计插件的每页平均用时（和 KOReader 页脚的算法一样，readerfooter.lua:329）。拿不到返回 nil
function KindleUI:chapterMinutesLeft(page)
    local stats = self.ui.statistics
    if not (stats and type(stats.settings) == "table" and stats.settings.is_enabled) then return nil end
    local avg = stats.avg_time
    if type(avg) ~= "number" or avg ~= avg or avg <= 0 then return nil end
    local left = self.ui.toc:getChapterPagesLeft(page, true) or self.ui.document:getTotalPagesLeft(page)
    if type(left) ~= "number" then return nil end
    return math.max(1, math.ceil(left * avg / 60))
end

-- 无线是不是开着：true / false；问不出来返回 nil。先问系统属性（1 = 无线开，0 = 飞行模式），问不到再看 KOReader 的判断。
function KindleUI:wirelessEnabled()
    if self.wireless_hint ~= nil and self.wireless_hint_until and os.time() <= self.wireless_hint_until then
        return self.wireless_hint          -- 刚切换完的头几秒：系统那边可能还没改过来，先按刚才的操作显示
    end
    local v = try("lipc wirelessEnable", function()
        local haslipc, lipc = pcall(require, "liblipclua")
        if not haslipc or type(lipc) ~= "table" then return nil end
        local handle = lipc.init("com.github.koreader.kindleui")
        if not handle then return nil end
        local okv, val = pcall(function() return handle:get_int_property("com.lab126.cmd", "wirelessEnable") end)
        pcall(function() handle:close() end)
        if okv and type(val) == "number" then return val end
        return nil
    end)
    if type(v) == "number" then return v ~= 0 end
    local on = try("NetworkMgr isWifiOn", function()
        local NetworkMgr = require("ui/network/manager")
        return NetworkMgr:isWifiOn() and 1 or 0
    end)
    if on ~= nil then return on == 1 end
    return nil
end

-- 开 / 关飞行模式。只走 KOReader 自己的 Kindle 接口（device/kindle/device.lua 的 kindleEnableWifi：
-- 它只设 com.lab126.wifid enable 和 com.lab126.cmd wirelessEnable，不碰 disableInterfaces）。
--   开飞行模式 = NetworkMgr:disableWifi(nil, true)   （不弹任何界面；true = 记下"是用户关的"，KOReader 以后不会自己再打开）
--   关飞行模式 = NetworkMgr:restoreWifiAsync()       （在 Kindle 上就是把上面两个属性设回 1；不扫描、不弹选网络的界面）
function KindleUI:toggleFlight()
    local enabled = self:wirelessEnabled()
    if enabled == nil then enabled = true end
    local NetworkMgr = require("ui/network/manager")
    if enabled then
        NetworkMgr:disableWifi(nil, true)
        notify("飞行模式已打开")
    else
        NetworkMgr:restoreWifiAsync()
        notify("飞行模式已关闭")
    end
    self.wireless_hint, self.wireless_hint_until = not enabled, os.time() + 3
    if self.bar then self.bar:refreshPanel("flight") end
    local plugin = self
    UIManager:scheduleIn(4, function()           -- 过几秒按系统的真实状态再显示一次（这一次不闪）
        plugin.wireless_hint = nil
        if plugin.bar then pcall(plugin.bar.refreshPanel, plugin.bar, "recheck") end
    end)
end

-- 读 / 写 com.lab126.powerd 的一个整数属性（value 给了就先写再读回来）。返回读到的数；没有 lipc、没有这个属性、出错都返回 nil。
-- 句柄优先用 KOReader 前光模块已经开着的那个（device/kindle/powerd.lua:18 的 lipc_handle，它自己也是这样读写 flIntensity），
-- 没有就临时开一个、用完关掉（和上面读 wirelessEnable 一样）。
local function powerd_int(name, value)
    local powerd = Device:getPowerDevice()
    local handle = powerd and powerd.lipc_handle
    local own = false
    if not handle then
        local haslipc, lipc = pcall(require, "liblipclua")
        if not haslipc or type(lipc) ~= "table" then return nil end
        handle = lipc.init("com.github.koreader.kindleui")
        if not handle then return nil end
        own = true
    end
    local ok, val = pcall(function()
        if value ~= nil then
            handle:set_int_property("com.lab126.powerd", name, value)
        end
        return handle:get_int_property("com.lab126.powerd", name)
    end)
    if own then pcall(function() handle:close() end) end
    if not ok then
        logger.warn("KindleUI: lipc com.lab126.powerd", name, "failed:", val)
        return nil
    end
    if type(val) == "number" then return val end
    return nil
end

-- 前光：{ min, max, cur, cells, lit, synth, direct, base, off, hw }；没有前光返回 nil。
--   min / max / cur 是 KOReader 自己的档位（powerd.fl_min / fl_max / frontlightIntensity()，KOReader 认为关着灯时 cur = 0）；
--   cells = 亮度条的格数（24），lit = 该点亮几格。
-- 第三版起完全照原生的语义（device/kindle/powerd.lua:9、21–25、80–112、125–153 核对过）：
--   * Voyage 这类"lipc 的 0 档并不是真关"的机器（canTurnFrontlightOff = no）：KOReader 把 fl_max 加成 25，
--     它的档位 1–25 = 原生 flIntensity 的 0–24（setIntensityHW 里减一再写），档位 0 是它自己加的"真关"（往 sysfs 写 0）。
--     原生界面没有"真关"这个状态，所以这里：synth = true，base = min + 1（原生 n 档 = KOReader 档位 base + n），
--     面板只在原生 0–24 档之间走，永远不设 KOReader 的档位 0。
--   * 点亮格数 lit = 现在的 com.lab126.powerd flIntensity（每次现读 lipc：开着"自动调整亮度"时系统会自己改它，
--     KOReader 缓存的档位不一定跟得上）；hw = 读到的数。读不到才退回"KOReader 档位 − 1"。
--   * off = KOReader 这时处在"真关"（档位 0，或者用它自己的开关把灯关了）而且 lipc 也读不出亮度：
--     显示 0 格；大太阳 → 原生 0 档（KOReader 档位 1）；小太阳不动。
--   * fl_max − fl_min 正好 24 的机器（能真关灯的 Kindle）：一格一档，base = min，0 档就是关灯。
--   * 其余（不是 Kindle）：24 格线性映射到 fl_min..fl_max，和以前一样。
function KindleUI:frontlight()
    if not Device:hasFrontlight() then return nil end
    local powerd = Device:getPowerDevice()
    local min, max = powerd.fl_min, powerd.fl_max
    if type(min) ~= "number" or type(max) ~= "number" or max <= min then return nil end
    local cur = powerd:frontlightIntensity()
    if type(cur) ~= "number" then return nil end
    local span = max - min
    local synth = false
    if span == FL_CELLS + 1 and Device.canTurnFrontlightOff and not Device:canTurnFrontlightOff() then
        synth = true
    end
    local fl = { min = min, max = max, cur = cur, cells = FL_CELLS, synth = synth }
    local lit
    if synth or span == FL_CELLS then
        fl.direct = true                                   -- 一格一档
        fl.base = synth and (min + 1) or min
        local hw
        if Device:isKindle() then hw = try("lipc flIntensity", powerd_int, "flIntensity") end
        if type(hw) == "number" and hw >= 0 and hw <= FL_CELLS then
            fl.hw = hw
            lit = hw
        else
            lit = cur - fl.base
        end
        if synth and cur <= min and (fl.hw == nil or fl.hw == 0) then
            fl.off = true
            lit = 0
        end
    else
        lit = math.floor((cur - min) * FL_CELLS / span + 0.5)
    end
    fl.lit = math.max(0, math.min(FL_CELLS, lit))
    return fl
end

-- 点亮度条第 i 格（1–24）该设成 KOReader 的哪一档（只给"线性映射"的机器用；一格一档的机器走 brightnessTarget 里的 base + n）
function KindleUI:levelForCell(fl, i)
    i = math.max(1, math.min(fl.cells, i))
    local span = fl.max - fl.min
    return fl.min + math.max(1, math.floor(i * span / fl.cells + 0.5))
end

-- 这一下该把 KOReader 的档位设成多少；返回 nil = 不用动。
--   action："fl_minus"（小太阳）/ "fl_plus"（大太阳）/ "fl_set"（点或滑到第 arg 格；arg = 0 表示滑到了第一格左边）
-- 一格一档的机器按"格数 = 原生档位"算：小太阳减 1、最低到 0 档；大太阳加 1、最高 24；
-- Voyage 上 0 档 = KOReader 档位 1，所以算出来的档位永远 ≥ 1，不会进它的合成档 0。
function KindleUI:brightnessTarget(fl, action, arg)
    if fl.direct then
        local n
        if action == "fl_minus" then
            if fl.off then return nil end                  -- 灯真关着：小太阳不该把灯点亮
            n = fl.lit - 1
        elseif action == "fl_plus" then
            n = fl.off and 0 or (fl.lit + 1)
        elseif type(arg) == "number" then
            n = arg
        else
            return nil
        end
        n = math.max(0, math.min(fl.cells, n))
        return fl.base + n
    end
    if action == "fl_minus" then return fl.cur - 1 end
    if action == "fl_plus" then return fl.cur + 1 end
    if type(arg) == "number" then
        if arg < 1 then return nil end
        return self:levelForCell(fl, arg)
    end
    return nil
end

-- 把 KOReader 缓存的档位对齐到硬件。KOReader 只在启动时读一次硬件（device/generic/powerd.lua:31–32：
-- fl_intensity = frontlightIntensityHW()，然后 _decideFrontlightState()），之后假定只有它自己会改亮度（:129 的注释）；
-- 没有现成的"重新读硬件"的方法，所以这里照它启动时那两行再做一遍。为什么要做：自动调整亮度改过 flIntensity 之后，
-- 缓存是旧的，而 setIntensity 在"要设的 == 缓存的"时什么都不做（:218）——不对齐的话，点某一格可能没反应。
-- 只在 Kindle 上、硬件读出来灯是亮着的（> fl_min）时才对齐：灯真关着时不动，免得冲掉 KOReader 记着的"开灯时恢复到几档"。
-- frontlightIntensityHW 在 Voyage 上已经做了加一的换算（kindle/powerd.lua:80–112）。
function KindleUI:syncFrontlight()
    if not (Device:hasFrontlight() and Device:isKindle()) then return end
    local powerd = Device:getPowerDevice()
    if not powerd.lipc_handle then return end              -- 没有 lipc 时它读的是 sysfs 的原始值，档位对不上，不碰
    local hw = powerd:frontlightIntensityHW()
    if type(hw) ~= "number" or hw <= powerd.fl_min then return end
    hw = powerd:normalizeIntensity(hw)
    if hw == powerd.fl_intensity and powerd:isFrontlightOn() then return end
    logger.dbg("KindleUI: frontlight cache", powerd.fl_intensity, "→ hardware", hw)
    powerd.fl_intensity = hw
    powerd:_decideFrontlightState()
    powerd:updateResumeFrontlightState()                   -- 和 SetFlIntensity 事件的收尾一样（devicelistener.lua:123）
end

-- 设亮度：发 KOReader 自己的 SetFlIntensity 事件（devicelistener.lua:116；≤0 = 关灯，否则 powerd:setIntensity，
-- 它会同时更新 KOReader 自己缓存的档位）。level 和缓存一样时 powerd 自己会跳过。
function KindleUI:setBrightness(level)
    local fl = self:frontlight()
    if not fl then return end
    level = math.max(fl.min, math.min(fl.max, level))
    if fl.synth and level <= fl.min then level = fl.min + 1 end     -- 保险：Voyage 上永远不进合成档 0
    self.ui:handleEvent(Event:new("SetFlIntensity", level))
end

-- 自动调整亮度（com.lab126.powerd flAuto，0 / 1）：true / false；读不到（这台设备没有）返回 nil
function KindleUI:autoBrightness()
    local v = try("lipc flAuto", powerd_int, "flAuto")
    if type(v) == "number" then return v ~= 0 end
    return nil
end

function KindleUI:toggleAutoBrightness()
    local cur = self:autoBrightness()
    if cur == nil then
        notify("这台设备不支持自动调整亮度")
        return
    end
    local want = cur and 0 or 1
    local v = try("lipc set flAuto", powerd_int, "flAuto", want)
    if v ~= want then
        notify("没能切换自动调整亮度")
    end
    if self.bar then self.bar:refreshAuto(self:autoBrightness()) end
end

-- 快捷面板要的状态
function KindleUI:panelState()
    local ps = {}
    local enabled = self:wirelessEnabled()
    if enabled ~= nil then ps.flight = not enabled end
    try("syncFrontlight", self.syncFrontlight, self)        -- 打开面板时：自动亮度改过的话，先把 KOReader 的缓存对齐到硬件
    ps.fl = try("frontlight", self.frontlight, self)
    if ps.fl then ps.auto = self:autoBrightness() end       -- true / false / nil（读不到：方框画成空的）
    return ps
end

-- 工具栏层要的全部状态。每一项单独容错：哪项拿不到就空着，不影响别的。
function KindleUI:collectState()
    local ui = self.ui
    local st = { time = time_text() }
    st.title = try("title", function() return ui.doc_props and ui.doc_props.display_title end) or ""
    local cap, charging = try("battery", function()
        if not Device:hasBattery() then return nil end
        local powerd = Device:getPowerDevice()
        return powerd:getCapacity(), powerd:isCharging()
    end)
    if type(cap) == "number" then
        st.battery, st.charging = math.floor(cap + 0.5), charging and true or false
    end
    st.wireless = self:wirelessEnabled()
    st.night = try("night mode", function() local U = require("kindleui_util"); return U.nightOn() end) and true or false          -- 月亮图标跟全局开关走（用夜间波形表时 KOReader 自己的设置是关的）
    st.bookmarked = try("bookmark state", function() return ui.bookmark:isPageBookmarked() end) and true or false
    local pos = try("position", self.position, self)
    st.chapter = ""
    local parts = {}
    if pos then
        st.chapter = try("chapter title", function() return ui.toc:getTocTitleByPage(pos.page) end) or ""
        if pos.loc then
            parts[#parts + 1] = string.format("位置 #%d/%d", pos.loc, pos.total)
        else
            parts[#parts + 1] = string.format("第 %d/%d 页", pos.page, pos.pages)
        end
        local minutes = try("chapter time", self.chapterMinutesLeft, self, pos.page)
        if minutes then parts[#parts + 1] = "本章还剩：" .. minutes_text(minutes) end
        parts[#parts + 1] = string.format("%d%%", pos.pct)
    end
    st.info = table.concat(parts, SEP)
    return st
end

-- ---------------------------------------------------------------- 按钮的动作

function KindleUI:exitKOReader()
    -- 步骤 624：能藏到后台就藏（下次进来快），不能藏才真的退出。见 kindleui_bg.lua。
    -- KOReader 自己菜单里的"退出"不走这里，仍然是真的退出。
    local okb, hidden = pcall(function() return require("kindleui_bg").hide(self) end)
    if okb and hidden then return end
    if not okb then logger.warn("KindleUI: background module failed:", hidden) end
    -- 和菜单里"退出"那一项完全一样（frontend/ui/elements/common_exit_menu_table.lua:18）
    UIManager:broadcastEvent(Event:new("Exit"))
end

function KindleUI:runSync()
    local f = io.open(SYNC_SCRIPT, "r")
    if not f then
        notify("找不到同步脚本")
        return
    end
    f:close()
    -- 脱离出去后台跑（脚本自己会多活几秒）；设备上别的脚本也是这个写法
    os.execute("( setsid /bin/sh " .. SYNC_SCRIPT .. " >/dev/null 2>&1 </dev/null & )")
    notify("正在同步…")
end

-- K 按钮：在 KOReader 里它的意思是"换回原生阅读器"——把模式写成 native，留下"接着打开这本书"的请求，然后退出 KOReader
function KindleUI:switchToNative()
    local tmp = MODE_FILE .. ".tmp"
    local f, err = io.open(tmp, "w")
    if not f then
        logger.warn("KindleUI: cannot write", tmp, err)
        notify("写不了阅读模式文件，没有切换")
        return
    end
    -- 写和关都要看返回值（盘满、只读时 io.open 能成功，错在这两步）：没写成就不改名、不退出 KOReader
    local wok, werr = f:write("native\n")
    local cok, cerr = f:close()
    if not wok or not cok then
        logger.warn("KindleUI: cannot write", tmp, werr or cerr)
        pcall(os.remove, tmp)
        notify("写不了阅读模式文件，没有切换")
        return
    end
    local ok, rerr = os.rename(tmp, MODE_FILE)
    if not ok then
        logger.warn("KindleUI: cannot rename", tmp, rerr)
        notify("写不了阅读模式文件，没有切换")
        return
    end
    local log = io.open(AGENT_LOG, "a")
    if log then
        log:write(os.date("%Y-%m-%d %H:%M:%S"), " 阅读模式 → native（在 KOReader 里点了 K）\n")
        log:close()
    end
    self:writeOpenNativeRequest()
    self:exitKOReader()
end

-- 给外面的启动脚本留一个请求：KOReader 退出后让原生阅读器接着打开这本书。
-- 文件 /tmp/claude-open-native，一行 "<os.time()>\t<这本书的完整路径>\n"；先写 .tmp 再改名。
-- 写不成只记日志，不影响后面的退出（那样就只是换回原生、不自动开书）。
function KindleUI:writeOpenNativeRequest()
    local ok, err = pcall(function()
        local path = self.ui and self.ui.document and self.ui.document.file
        if type(path) ~= "string" or path == "" then error("no document path", 0) end
        if path:find("[\t\r\n]") then error("document path contains a tab or newline", 0) end
        local tmp = OPEN_NATIVE_FILE .. ".tmp"
        local f, oerr = io.open(tmp, "w")
        if not f then error(oerr or "cannot open", 0) end
        local wok, werr = f:write(string.format("%d\t%s\n", os.time(), path))
        local cok, cerr = f:close()
        if not wok or not cok then
            pcall(os.remove, tmp)
            error(werr or cerr or "write failed", 0)
        end
        local rok, rerr = os.rename(tmp, OPEN_NATIVE_FILE)
        if not rok then
            pcall(os.remove, tmp)
            error(rerr or "rename failed", 0)
        end
    end)
    if not ok then logger.warn("KindleUI: cannot write", OPEN_NATIVE_FILE, err) end
end

-- 后退：有"返回上一位置"可退就退（readerlink.lua:989），否则关书回 KOReader 书架（readerui.lua:929）
function KindleUI:goBack()
    local link = self.ui.link
    if link and type(link.location_stack) == "table" and #link.location_stack > 0 then
        if link:onGoBackLink() then return end
    end
    -- 步骤 614：KOReader 模式下书是从原生书架点进来的，"后退"就该回到原生书架（和原生阅读器里点后退一样），
    -- 而不是落到 KOReader 自己的书架；别的情况（模式文件读不到、是 native）照旧回 KOReader 书架。
    local okm, mode = pcall(function()
        local f = io.open(MODE_FILE, "r"); if not f then return nil end
        local m = f:read("*l"); f:close(); return m
    end)
    if okm and mode == "koreader" then return self:exitKOReader() end
    self.ui:onHome()
end

-- 打开 KOReader 自己的菜单。tab_icon 给了就直接翻到那个图标的标签页（"所有设置"用齿轮那一页）
function KindleUI:openStockMenu(tab_icon)
    local menu = self.ui.menu
    if tab_icon then
        if menu.tab_item_table == nil then menu:setUpdateItemTable() end
        for i, tab in ipairs(menu.tab_item_table or {}) do
            if type(tab) == "table" and tab.icon == tab_icon then
                return menu:onShowMenu(i)
            end
        end
    end
    return menu:onPressMenu()          -- 和按菜单键一样（readermenu.lua:498），不经过我盖的那个方法
end

-- Aa：打开 KOReader 的底部排版面板，并让它落在"字体 / 字号"那一页。
-- ReaderConfig（self.ui.config，readerui.lua:253）打开面板时用 self.last_panel_index 决定显示第几页（readerconfig.lua:141），
-- 关面板时把最后停在的页记回去（:171）。页的顺序就是 self.options 这张表的顺序（EPUB 等是 creoptions.lua：
-- 旋转、裁边、页面、字号、对比度、齿轮；带 font_size 的是第 4 组）。这里不写死 4，现找"哪一组里有 font_size"；
-- 找不到（PDF 这类没有字号页的文档）就不动，照 KOReader 记着的页打开。
function KindleUI:openFontPanel()
    local config = self.ui.config
    try("font panel index", function()
        if not config or type(config.options) ~= "table" then return end
        for i, group in ipairs(config.options) do
            if type(group) == "table" and type(group.options) == "table" then
                for _, opt in ipairs(group.options) do
                    if type(opt) == "table" and opt.name == "font_size" then
                        config.last_panel_index = i
                        return
                    end
                end
            end
        end
    end)
    self.ui:handleEvent(Event:new("ShowConfigMenu"))
end

-- ---------------------------------------------------------------- 仿原生的 Aa 面板 / "前往"对话框
-- 两个都是独立的全屏层（kindleui_aa.lua、kindleui_goto.lua），打开前工具栏层已经收起（doAction 里先 closeBar）。
-- 开关 kindleui_native_aa / kindleui_native_goto（默认开）；关着、这本书里出过错、或者建不出来，
-- 就用 KOReader 自己的界面：Aa → 排版面板（ShowConfigMenu），前往 → 目录（ShowToc）。

-- 关掉一个全屏层（记在 self[field] 里的那个）
function KindleUI:closeLayer(field)
    local w = self[field]
    if not w then return end
    self[field] = nil
    UIManager:close(w, refreshType("close"))
end

function KindleUI:closeAa()
    self:closeLayer("aa")
end

function KindleUI:closeGoto()
    self:closeLayer("goto_dlg")
end

-- 建一个层并显示。建不出来（字体、接口有问题）返回 false，调用方退回 KOReader 的界面
--   opts：建这个层时额外给它的字段（"前往"落在哪个页签、kindleui_more.lua 是菜单还是书签小窗）；
--   kind：弹出时的刷新种类（kindleui_util.lua 的 refreshType；不给 = "open"）。
--   层自己有 refresh_region（小界面）就只刷新那一块，没有（全屏层）就整屏（uimanager.lua:156 的第三个参数）。
function KindleUI:showLayer(field, modname, opts, kind)
    local old_layer = self[field]
    if old_layer then
        if UIManager:isWidgetShown(old_layer) then return true end
        self[field] = nil
        pcall(old_layer.onCloseWidget, old_layer)
    end
    local region
    local ok, shown = pcall(function()
        local Layer = require(modname)
        local args = { plugin = self }
        if type(opts) == "table" then
            for key, v in pairs(opts) do args[key] = v end
        end
        local layer = Layer:new(args)
        local okb, err = pcall(layer.build, layer)
        if not okb then
            pcall(layer.onCloseWidget, layer)     -- 把已经建出来的控件释放掉
            error(err, 0)
        end
        region = layer.refresh_region
        return layer
    end)
    if not ok or not shown then
        logger.warn("KindleUI:", modname, "build failed, using the stock UI:", shown)
        return false
    end
    self[field] = shown
    UIManager:show(shown, refreshType(kind or "open"), region)
    return true
end

-- 层自己出了错（画、点）：关掉它，这本书里不再用它，并立刻换成 KOReader 自己的对应界面。
-- layer 不是我记着的那个（状态不同步）也照样把它关掉，免得一个关不掉的全屏层留在屏幕上。
function KindleUI:layerFailSafe(field, broken_key, where, err, layer, fallback)
    logger.warn("KindleUI:", field, where, "failed, falling back to the stock UI:", err)
    local first = not self[broken_key]
    self[broken_key] = true
    local plugin = self
    UIManager:nextTick(function()
        pcall(function()
            if layer and UIManager:isWidgetShown(layer) then UIManager:close(layer, refreshType("close")) end
        end)
        pcall(plugin.closeLayer, plugin, field)
        if first and plugin.ui and plugin.ui.document then
            pcall(fallback, plugin)
        end
    end)
end

function KindleUI:openAa()
    -- 只有可重排的文档（EPUB / AZW3 这类，self.ui.rolling）才有字号、字重这些设置；PDF 等照旧用 KOReader 的面板
    if self.aa_broken or not G_reader_settings:nilOrTrue("kindleui_native_aa")
        or not (self.ui.rolling and self.ui.document and type(self.ui.document.configurable) == "table") then
        return self:openFontPanel()
    end
    if not self:showLayer("aa", "kindleui_aa") then
        self.aa_broken = true
        return self:openFontPanel()
    end
end

function KindleUI:aaFailSafe(where, err, layer)
    self:layerFailSafe("aa", "aa_broken", where, err, layer, self.openFontPanel)
end

function KindleUI:openStockToc()
    self.ui:handleEvent(Event:new("ShowToc"))
end

-- tab：可选，"notes" = 直接落在"笔记"页签（⋮ 菜单的"笔记"用；kindleui_goto.lua 的页签状态就是它的 tab 字段，"toc" / "notes"）
function KindleUI:openGoto(tab)
    if self.goto_broken or not G_reader_settings:nilOrTrue("kindleui_native_goto") then
        return self:openStockToc()
    end
    local opts = nil
    if tab == "notes" then opts = { tab = "notes" } end
    if not self:showLayer("goto_dlg", "kindleui_goto", opts) then
        self.goto_broken = true
        return self:openStockToc()
    end
end

function KindleUI:gotoFailSafe(where, err, layer)
    self:layerFailSafe("goto_dlg", "goto_broken", where, err, layer, self.openStockToc)
end

-- ---------------------------------------------------------------- 仿原生的 ⋮ 下拉菜单 / 书签小窗（kindleui_more.lua）
-- 开关 kindleui_native_more / kindleui_native_bookmark（默认开）。关着、这本书里出过错、或者建不出来，就是原来的行为：
-- ⋮ → 收起工具栏、打开 KOReader 自己的菜单；书签 → 点一下直接加 / 去书签。

-- ⋮：弹出下拉菜单，工具栏层留着（菜单盖在它上面；doAction 里 more 不先收工具栏）
function KindleUI:openMore()
    if not self.more_broken and G_reader_settings:nilOrTrue("kindleui_native_more") then
        if self:showLayer("more", "kindleui_more", { kind = "menu" }, "panel") then return end
        self.more_broken = true
    end
    return self:moreFallback()
end

function KindleUI:moreFallback()
    self:closeBar()
    return self:openStockMenu()
end

function KindleUI:moreFailSafe(where, err, layer)
    self:layerFailSafe("more", "more_broken", where, err, layer, self.moreFallback)
end

-- "同步至最远阅读页"：这台设备上"最远阅读页"的来源是原生阅读器记的位置，由 kindlesync 插件的 syncFromNative() 去比对
--（kindlesync.koplugin/main.lua:211；它平常只在打开书时跑一次）。KOReader 把每个插件实例按名字挂在 ReaderUI 上
--（readerui.lua:474 registerModule(plugin_module.name, …)，名字 = 目录名去掉 .koplugin），所以是 self.ui.kindlesync。
-- 看过它的实现，书开着的时候再调一次要注意三件事：
--   1. 它不一定跳：原生的位置没变、或者按时间 KOReader 读得更晚，就不跳，反而可能把 KOReader 现在的位置写给原生（写回开着时）；
--      真跳了它自己会压返回栈，并提示"已接上原生阅读器读到的位置"。
--   2. 它一开头就把自己的 ref_xp（"开书时在哪一页"，关书时用来判断"这次有没有翻过页"，main.lua:214、411–416）改成现在这一页。
--      要是它这次没跳，这个改动会让"之后没再翻页就关书"被当成"没读过"、不把进度写回原生。所以没跳时把 ref_xp 放回去
--     （只动内存里这一个字段，不改 kindlesync 的文件）。
--   3. 它只对 AZW3 有意义（它自己的 onReaderReady 也只在 .azw3 上跑），别的书直接说暂不支持。
function KindleUI:syncFurthest()
    local ks = self.ui.kindlesync
    local doc = self.ui.document
    local path = doc and doc.file
    if not (type(ks) == "table" and type(ks.syncFromNative) == "function"
            and type(path) == "string" and path:match("%.azw3$")) then
        notify("同步至最远阅读页：暂不支持")
        return
    end
    local old_ref = ks.ref_xp
    local before = try("xpointer", function() return doc:getXPointer() end)
    local ok, err = pcall(ks.syncFromNative, ks)
    local after = try("xpointer", function() return doc:getXPointer() end)
    if old_ref ~= nil and before ~= nil and after == before then
        ks.ref_xp = old_ref
    end
    if not ok then
        logger.warn("KindleUI: kindlesync syncFromNative failed:", err)
        notify("没能和原生阅读器比对位置（详情见 KOReader 日志）")
        return
    end
    notify("已和原生阅读器的位置比对")
end

-- ⋮ 菜单里点了一项（菜单和工具栏这时已经收起）。出错只提示一下。
function KindleUI:doMoreAction(id)
    local ok, err = pcall(function()
        if id == "vocab" then                      -- KOReader 的生词本插件在这台设备上是停用的
            notify("生词本：暂不支持")
        elseif id == "settings" then
            self:openStockMenu()
        elseif id == "notes" then
            self:openGoto("notes")
        elseif id == "about" then                  -- 书籍信息：filemanagerbookinfo.lua:412 onShowBookInfo（readerui.lua:446 登记成 bookinfo 模块）
            self.ui:handleEvent(Event:new("ShowBookInfo"))
        elseif id == "furthest" then
            self:syncFurthest()
        end
    end)
    if not ok then
        logger.warn("KindleUI: menu item", id, "failed:", err)
        notify("这一项出错了（详情见 KOReader 日志）")
    end
end

-- 给当前页加 / 去书签（readerbookmark.lua:370 onToggleBookmark：它自己会更新右上角的折角并刷新）
function KindleUI:toggleBookmark()
    self.ui:handleEvent(Event:new("ToggleBookmark"))
end

-- 书签图标：弹出小窗（工具栏这时已经收起）
function KindleUI:openBookmark()
    if self.bm_broken or not G_reader_settings:nilOrTrue("kindleui_native_bookmark") then
        return self:toggleBookmark()
    end
    if not self:showLayer("bm_pop", "kindleui_more", { kind = "bookmark" }, "panel") then
        self.bm_broken = true
        return self:toggleBookmark()
    end
end

-- 小窗弹出之后才出的错：不替用户加 / 去书签（那时已经说不清他想点什么），只说一声；这本书里之后点书签图标就是直接加 / 去
function KindleUI:bookmarkFallback()
    notify("书签小窗出错了：这本书里改回点一下直接加 / 去书签")
end

function KindleUI:bookmarkFailSafe(where, err, layer)
    self:layerFailSafe("bm_pop", "bm_broken", where, err, layer, self.bookmarkFallback)
end

local ACTIONS = {
    home         = function(self) self:exitKOReader() end,
    back         = function(self) self:goBack() end,
    sync         = function(self) self:runSync() end,
    koreader     = function(self) self:switchToNative() end,
    search       = function(self) self.ui:handleEvent(Event:new("ShowFulltextSearchInput")) end,
    more         = function(self) self:openMore() end,
    all_settings = function(self) self:openStockMenu("appbar.settings") end,
    aa           = function(self) self:openAa() end,
    ["goto"]     = function(self) self:openGoto() end,
    bookmark     = function(self) self:openBookmark() end,
    -- 步骤 624：底部两个小方框。原生是"翻页预览"的两种视图；这里接到 KOReader 自己对应的功能上：
    --   左 = 带进度条和章节跳转的快速翻页面板；右 = 页面缩略图一览（九宫格，可以滑动、点一页跳过去）。
    night        = function(self) self:toggleNight() end,
    pageflip     = function(self) self.ui.gotopage:onShowSkimtoDialog() end,
    pagegrid     = function(self) self.ui.thumbnail:onShowPageBrowser() end,
}
-- 这些动作不先收工具栏（⋮ 的下拉菜单弹出时工具栏还在；要退回 KOReader 菜单时 openMore 自己会收）
local KEEP_BAR = { more = true }

-- 工具栏层点到按钮时调。动作本身出错只提示一下，不算工具栏层坏了。
function KindleUI:doAction(action, arg)
    local ok, err = pcall(function()
        local bar = self.bar
        if action == "settings" then            -- 开 / 收快捷面板，工具栏留着
            if bar then bar:togglePanel() end
            return
        elseif action == "flight" then
            self:toggleFlight()
            return
        elseif action == "fl_minus" or action == "fl_plus" or action == "fl_set" then
            -- 小太阳 = 原生档位减一（最低 0 档，不关灯）；大太阳 = 加一；点 / 滑到第 i 格 = 原生的 i 档。改完只重画亮度条。
            -- 先把 KOReader 的缓存对齐到硬件（面板开着的这段时间里自动亮度也可能改过），再按现读的档位算。
            try("syncFrontlight", self.syncFrontlight, self)
            local fl = self:frontlight()
            if fl then
                local level = self:brightnessTarget(fl, action, arg)
                if level then self:setBrightness(level) end
            end
            if bar then bar:refreshBrightness(self:frontlight()) end
            return
        elseif action == "fl_auto" then
            self:toggleAutoBrightness()
            return
        end
        local fn = ACTIONS[action]
        if not fn then return end
        if not KEEP_BAR[action] then
            self:closeBar()                     -- 其余动作都先收起工具栏
        end
        fn(self)
    end)
    if not ok then
        logger.warn("KindleUI: action", action, "failed:", err)
        notify("这个按钮出错了（详情见 KOReader 日志）")
    end
end

-- ---------------------------------------------------------------- 仿原生页脚

-- stock_visible：KOReader 自己的页脚这时是不是显示着（是的话它刚画完，我先用白底把它盖掉）
function KindleUI:paintFooter(bb, x, y, stock_visible)
    local U = require("kindleui_util")
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local k = sw / U.BASE_W
    local function S(v) return math.floor(v * k + 0.5) end
    if stock_visible then
        local view = self.view or self.ui.view
        local fh = view.footer:getHeight()
        if type(fh) == "number" and fh > 0 then
            bb:paintRect(x, y + sh - fh, sw, fh, U.C_WHITE)
        end
    end
    local pos = self:position()
    if not pos then return end
    local left = pos.loc and string.format("位置 #%d", pos.loc) or string.format("第 %d 页", pos.page)
    local right = string.format("%d%%", pos.pct)
    if not self.ft_left then
        self.ft_left = U.text(left, 25, { bold = true })
        self.ft_right = U.text(right, 25, { bold = true })
    else
        self.ft_left:setText(left)
        self.ft_right:setText(right)
    end
    -- 原生：字的基线离屏幕底 21，左边从 57 开始，右边到离右边缘 57 为止（n4.png 上量的）
    local baseline = y + sh - S(21)
    self.ft_left:paintTo(bb, x + S(56), baseline - self.ft_left:getBaseline())
    local rw = self.ft_right:getSize().w
    self.ft_right:paintTo(bb, x + sw - S(57) - rw, baseline - self.ft_right:getBaseline())
end

function KindleUI:safePaintFooter(bb, x, y, stock_visible)
    local ok, err = pcall(self.paintFooter, self, bb, x, y, stock_visible)
    if not ok then
        self.footer_broken = true          -- 这本书里退回 KOReader 的页脚，直到在菜单里重新打开开关
        logger.warn("KindleUI: footer failed, back to the stock footer:", err)
    end
end

-- ---------------------------------------------------------------- KOReader 菜单里的两个开关（在"更多工具"最后）

function KindleUI:addToMainMenu(menu_items)
    menu_items.kindleui = {
        text = "Kindle 界面",
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = "点屏幕顶部弹出仿原生工具栏",
                checked_func = function() return G_reader_settings:nilOrTrue("kindleui_toolbar") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kindleui_toolbar")
                    self.broken = nil
                end,
            },
            {
                text = "Aa 用仿原生面板（关 = KOReader 排版面板）",
                checked_func = function() return G_reader_settings:nilOrTrue("kindleui_native_aa") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kindleui_native_aa")
                    self.aa_broken = nil
                end,
            },
            {
                text = "“前往”用仿原生对话框（关 = KOReader 目录）",
                checked_func = function() return G_reader_settings:nilOrTrue("kindleui_native_goto") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kindleui_native_goto")
                    self.goto_broken = nil
                end,
            },
            {
                text = "⋮ 用仿原生下拉菜单（关 = 直接开 KOReader 菜单）",
                checked_func = function() return G_reader_settings:nilOrTrue("kindleui_native_more") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kindleui_native_more")
                    self.more_broken = nil
                end,
            },
            {
                text = "书签图标弹出仿原生小窗（关 = 点一下直接加 / 去书签）",
                checked_func = function() return G_reader_settings:nilOrTrue("kindleui_native_bookmark") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kindleui_native_bookmark")
                    self.bm_broken = nil
                end,
            },
            {
                text = "仿原生页脚（位置 / 百分比）",
                checked_func = function() return G_reader_settings:nilOrTrue("kindleui_footer") end,
                callback = function()
                    G_reader_settings:flipNilOrTrue("kindleui_footer")
                    self.footer_broken = nil
                    if self.loc then self.loc:reset() end
                    UIManager:setDirty("all", "ui")       -- 这是在 KOReader 的菜单里点的，照 KOReader 菜单的惯例，不走 refreshType
                end,
            },
        },
    }
end

return KindleUI
