-- 仿原生阅读器的"工具栏层"：状态栏 + 两行工具栏 + 底部面板；点"设置"后换成 状态栏 + 快捷面板。（Claude，kindleui）
-- 做法：全屏的 InputContainer，自己只画顶部和底部两块，中间不画（书页留在屏幕上）。
-- 所有位置在 build() 里一次算好，存成"显示清单"（矩形和控件各带绝对坐标）；paintTo 只是照清单画。
-- build() 在显示之前由插件用 pcall 调：字体、图标有问题会在那时暴露，然后退回 KOReader 原菜单。
-- 下面的数字都是在 1072×1448 的原生截图上量的设备像素（见 说明.md 的尺寸表），S() 按屏幕宽度等比缩放。
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local U = require("kindleui_util")
local Screen = Device.screen

local Bar = InputContainer:extend{
    name = "KindleUIBar",
    plugin = nil,            -- 必填：kindleui 插件实例
    covers_footer = true,    -- 告诉 KOReader 的页脚：我盖着你，别单独重画（readerfooter.lua shouldBeRepainted）
    covers_header = true,
    panel_open = false,
}

-- 第一行的五个按钮。cx = 图标和文字的中心（量的是文字的中心）；bounds 是相邻两个中心的中点，当作触摸分界。
local BUTTONS = {
    { id = "home",     label = "主页",     cx = 74,  icon = "home",     fallback = "home" },
    { id = "back",     label = "后退",     cx = 204, icon = "back",     fallback = "chevron.left" },
    { id = "settings", label = "设置",     cx = 340, icon = "settings", fallback = "appbar.settings" },
    { id = "sync",     label = "同步",     cx = 486, icon = "sync",     fallback = "cre.render.reload" },
    { id = "koreader", label = "KOReader", cx = 613, icon = "koreader", glyph = "K" },   -- 自带图标里没有 K：用字母画
}
local BOUNDS = { 0, 139, 272, 413, 550, 693 }

-- ---------------------------------------------------------------- 显示清单

local function rect(list, x, y, w, h, color)
    if w > 0 and h > 0 then
        list[#list + 1] = { x = x, y = y, w = w, h = h, color = color }
    end
end

local function hit(list, x, y, w, h, action, arg)
    list[#list + 1] = { x = x, y = y, w = w, h = h, action = action, arg = arg }
end

local function paint_list(bb, x, y, list)
    for _, it in ipairs(list) do
        if it.widget then
            it.widget:paintTo(bb, x + it.x, y + it.y)
        else
            bb:paintRect(x + it.x, y + it.y, it.w, it.h, it.color)
        end
    end
end

local function free_list(list)
    for _, w in ipairs(list) do
        if w.free then pcall(w.free, w) end
    end
end

function Bar:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.sw, self.sh = sw, sh
    self.k = sw / U.BASE_W
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.status, self.status_widgets = {}, {}
    self.main, self.hits, self.widgets = {}, {}, {}
    self.panel, self.panel_hits, self.panel_widgets = {}, {}, {}
    self.panel_dyn = {}
    self.top_h, self.bottom_y = 0, sh
    self.panel_y, self.panel_h = 0, 0
    self.ges_events.TapBar = { GestureRange:new{ ges = "tap", range = self.dimen } }
    self.ges_events.SwipeBar = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    -- 在亮度条上按住滑动（原生可以）：pan = 手指还按着、在移动；pan_release = 慢慢滑完抬手；滑得快抬手时来的是 swipe
    self.ges_events.PanBar = { GestureRange:new{ ges = "pan", range = self.dimen } }
    self.ges_events.PanReleaseBar = { GestureRange:new{ ges = "pan_release", range = self.dimen } }
    -- 先按住不动一会儿再滑：来的是 hold_pan（就是改了名字的 pan 事件，gesturedetector.lua:1352–1356），抬手是 hold_release
    self.ges_events.HoldPanBar = { GestureRange:new{ ges = "hold_pan", range = self.dimen } }
    self.ges_events.HoldReleaseBar = { GestureRange:new{ ges = "hold_release", range = self.dimen } }
    if Device:hasKeys() then
        local group = Device.input and Device.input.group
        if group and group.Back and group.PgFwd and group.PgBack then
            self.key_events.Close = { { group.Back } }
            self.key_events.KuiNextPage = { { group.PgFwd } }
            self.key_events.KuiPrevPage = { { group.PgBack } }
        end
    end
end

function Bar:S(v)
    return math.floor(v * self.k + 0.5)
end

-- 往清单里加一行文字。anchor："left" / "right" / "center"，ax 是对应的横坐标，baseline 是基线的纵坐标。返回 左边缘, 宽度
function Bar:addText(list, owner, str, px, opts, anchor, ax, baseline)
    local tw = U.text(str, px, opts)
    owner[#owner + 1] = tw
    local w = tw:getSize().w
    local left = ax
    if anchor == "right" then
        left = ax - w
    elseif anchor == "center" then
        left = ax - math.floor(w / 2)
    end
    list[#list + 1] = { widget = tw, x = left, y = baseline - tw:getBaseline() }
    return left, w
end

-- 往清单里加一个图标，中心在 (cx, cy)
function Bar:addIcon(list, owner, icon, cx, cy)
    owner[#owner + 1] = icon
    local sz = icon:getSize()
    list[#list + 1] = { widget = icon, x = cx - math.floor(sz.w / 2), y = cy - math.floor(sz.h / 2) }
end

-- 空心 / 实心方框（边框 t）
local function box(list, x, y, w, h, t, filled)
    rect(list, x, y, w, h, U.C_BLACK)
    if not filled then
        rect(list, x + t, y + t, w - 2 * t, h - 2 * t, U.C_WHITE)
    end
end

-- 电池（原生的样子：机身 48×26、边框 3、里面离边框 2 的电量条、右边 5×10 的小头）
function Bar:addBattery(list, x, y, level, charging)
    local S = function(v) return math.max(1, self:S(v)) end
    local bw, bh, t, gap = S(48), S(26), S(3), S(2)
    rect(list, x, y, bw, bh, U.C_BLACK)
    rect(list, x + t, y + t, bw - 2 * t, bh - 2 * t, U.C_WHITE)
    if charging then
        -- 充电中（步骤 619）：原生是"空的电池外框里一道闪电"，不画电量条。没有原生素材时用几段小横条拼一道折线。
        local pts = { { 9, 15 }, { 14, 12 }, { 19, 9 }, { 23, 12 }, { 27, 14 }, { 32, 11 }, { 37, 8 } }
        for _, pt in ipairs(pts) do rect(list, x + S(pt[1]), y + S(pt[2]), S(6), S(3), U.C_BLACK) end
    else
        local full = bw - 2 * (t + gap)
        local fw = math.floor(full * math.max(0, math.min(100, level)) / 100 + 0.5)
        rect(list, x + t + gap, y + t + gap, fw, bh - 2 * (t + gap), U.C_BLACK)
    end
    rect(list, x + bw, y + S(8), S(5), S(10), U.C_BLACK)
end

-- 一个圆点（横竖两块矩形叠成缺角的方块，8 像素大小时看起来就是圆点）
local function dot(list, x, y, d)
    local c = math.max(1, math.floor(d / 4))
    rect(list, x + c, y, d - 2 * c, d, U.C_BLACK)
    rect(list, x, y + c, d, d - 2 * c, U.C_BLACK)
end

-- ---------------------------------------------------------------- 主画面

-- 状态栏（书名、Wi-Fi / 飞行模式、电量、时间）单独一份清单：工具栏和快捷面板两种状态下都画它，
-- 飞行模式切换后也只重排它。下面那条线不在这里（工具栏时在 y=56，快捷面板时在 y=52，各画各的）。
function Bar:buildStatus(st)
    free_list(self.status_widgets)
    local list, own = {}, {}
    self.status, self.status_widgets = list, own
    local sw = self.sw
    local function S(v) return self:S(v) end
    rect(list, 0, 0, sw, S(56), U.C_WHITE)

    -- 从右往左排——时间、(26)、电池、(4)、电量百分比、(26)、Wi-Fi；左边是书名
    local right = S(1024)
    right = self:addText(list, own, st.time or "", 29, nil, "right", right, S(38)) - S(26)
    if st.battery then
        local bx = right - S(53)
        -- 用户目录里有电池图标就用它（充电时先找 battery_charging）；没有就自己画一个带电量条的
        local bicon = st.charging and U.icon("battery_charging", S(53), S(26), S(90), S(60)) or nil       -- 原生素材 53×56，按 1:1 画
        if not bicon and not st.charging then bicon = U.icon("battery", S(53), S(26), S(90), S(60)) end
        if bicon then
            self:addIcon(list, own, bicon, bx + math.floor(S(53) / 2), S(28))
        else
            self:addBattery(list, bx, S(15), st.battery, st.charging)
        end
        right = self:addText(list, own, tostring(st.battery) .. "%", 24, nil, "right", bx - S(4), S(36)) - S(26)
    end
    local wicon
    if st.wireless == true then
        wicon = U.icon("wifi", S(39), S(29), S(90), S(60), "wifi.open.100", S(40))      -- 原生素材 40×56，按 1:1 画
    elseif st.wireless == false then
        wicon = U.icon("airplane", S(39), S(29), S(90), S(60))       -- 飞行模式的小飞机（原生素材 49×56，按 1:1 画）：只有用户目录里有才画
    end
    if wicon then
        self:addIcon(list, own, wicon, right - math.floor(S(39) / 2), S(27))
        right = right - S(39) - S(26)
    end
    self:addText(list, own, st.title or "", 29, { max_width = math.max(S(100), right - S(47)) }, "left", S(47), S(38))
end

function Bar:build()
    local plugin = self.plugin
    local st = plugin:collectState()
    local sw, sh = self.sw, self.sh
    local function S(v) return self:S(v) end
    local line = math.max(1, S(2))
    self:buildStatus(st)
    local main, hits, own = {}, {}, {}
    self.main, self.hits, self.widgets = main, hits, own
    self.top_h = S(274)
    self.bottom_y = sh - S(275)

    -- 状态栏以下的顶部白底（线 2 + 第一行 104 + 线 2 + 第二行 108 + 线 2），状态栏那 56 在 buildStatus 里
    rect(main, 0, S(56), sw, self.top_h - S(56), U.C_WHITE)
    rect(main, 0, S(56), sw, line, U.C_LINE)

    -- 第一行：五个按钮 | 搜索框 | ⋮
    local y1, h1 = S(58), S(104)
    for i, b in ipairs(BUTTONS) do
        local cx = S(b.cx)
        local icon = U.icon(b.icon, S(42), S(42), S(110), S(64), b.fallback, S(48))
        if icon then
            self:addIcon(main, own, icon, cx, S(99))
        elseif b.glyph then
            self:addText(main, own, b.glyph, 47, nil, "center", cx, S(117))
        end
        self:addText(main, own, b.label, 21, { bold = true }, "center", cx, S(142))
        hit(hits, S(BOUNDS[i]), y1, S(BOUNDS[i + 1]) - S(BOUNDS[i]), h1, b.id)
    end
    rect(main, S(693), y1, line, h1, U.C_LINE)
    local sicon = U.icon("search", S(54), S(54), S(110), S(110), "appbar.search", S(60))   -- 原生素材 104×104（四周带白边），按 1:1 画
    if sicon then self:addIcon(main, own, sicon, S(747), S(110)) end
    self:addText(main, own, "搜索", 30, { color = U.C_LINE }, "left", S(800), S(120))
    hit(hits, S(695), y1, S(959) - S(695), h1, "search")
    rect(main, S(959), y1, line, h1, U.C_LINE)
    -- 步骤 631：最右边原来是"三个点"，换成月亮 = 全局夜间模式开关（原生顶栏同一位置也换了，见 Kindle 上的 topbar.lua）。
    -- 空心 = 关，实心 = 开。素材 night_on / night_off 找不到时退回原来的三个点（点了仍是夜间开关）。
    local nicon = U.icon(st.night and "night_on" or "night_off", S(50), S(50), S(60), S(60))
    if nicon then
        self:addIcon(main, own, nicon, S(1016), S(110))
    else
        dot(main, S(1011), S(94), S(8))
        dot(main, S(1011), S(106), S(8))
        dot(main, S(1011), S(118), S(8))
    end
    hit(hits, S(961), y1, sw - S(961), h1, "night")      -- 步骤 631：这一格现在是夜间模式开关（原来是 ⋮ 菜单）
    rect(main, 0, S(162), sw, line, U.C_LINE)

    -- 第二行：Aa ……… 前往  书签
    local y2, h2 = S(164), S(108)
    self:addText(main, own, "Aa", 56, nil, "left", S(50), S(235))
    hit(hits, 0, y2, S(220), h2, "aa")
    self:addText(main, own, "前往", 31, nil, "left", S(824), S(229))
    hit(hits, S(770), y2, S(915) - S(770), h2, "goto")
    local bicon
    if st.bookmarked then
        bicon = U.icon("bookmark_on", S(33), S(47), S(100), S(100), "bookmark", S(56), true)   -- 退回：自带书签图标反相
    else
        bicon = U.icon("bookmark", S(33), S(47), S(100), S(100), "bookmark", S(56))
    end
    if bicon then self:addIcon(main, own, bicon, S(970), S(217)) end
    hit(hits, S(915), y2, sw - S(915), h2, "bookmark")
    rect(main, 0, S(272), sw, line, U.C_LINE)

    -- 底部面板：线、章节名、"位置 #N/总数 | 本章还剩：X分 | P%"，最下面是两个并排的小方框（步骤 624 补上）
    local by = self.bottom_y
    rect(main, 0, by, sw, sh - by, U.C_WHITE)
    rect(main, 0, by, sw, line, U.C_LINE)
    local cx = math.floor(sw / 2)
    if st.chapter and st.chapter ~= "" then
        self:addText(main, own, st.chapter, 37, { max_width = sw - S(96) }, "center", cx, sh - S(200))
    end
    if st.info and st.info ~= "" then
        self:addText(main, own, st.info, 29, { max_width = sw - S(96) }, "center", cx, sh - S(149))
    end
    -- 最下面两个并排的小方框（原生的"翻页预览"入口：左 = 单页预览，右 = 九宫格缩略图）。照原生截图逐像素量的（1072×1448）：
    --   整体 x 398–673、y 1364–1419（276×56），边 4 像素，四角各缺 2 像素；左半黑框，右半灰框（灰度 0x77），中缝 = 2 像素黑 + 2 像素灰。
    --   左图标（黑）：三条竖块 x 449–454 / 458–475 / 479–484，y 1379–1404。右图标（灰）：3×3 个 8×8 的小方块，起点 (591,1379)，间隔 1。
    -- 点左半 → 动作 pageflip，点右半 → pagegrid（点击区比方框上下左右各大 20 像素）。
    local G7 = U.C_GRAY7
    local y0, bh = sh - S(84), S(56)
    local x0, xm, x1 = S(398), S(536), S(674)
    rect(main, xm, y0, x1 - xm, bh, G7)
    rect(main, xm + S(2), y0 + S(4), x1 - xm - S(6), bh - S(8), U.C_WHITE)
    rect(main, x0, y0, xm - x0, bh, U.C_BLACK)
    rect(main, x0 + S(4), y0 + S(4), xm - x0 - S(6), bh - S(8), U.C_WHITE)
    for _, c in ipairs({ { x0, y0 }, { x1 - S(2), y0 }, { x0, y0 + bh - S(1) }, { x1 - S(2), y0 + bh - S(1) } }) do
        rect(main, c[1], c[2], S(2), S(1), U.C_WHITE)                    -- 四个角
    end
    local iy = sh - S(69)
    rect(main, S(449), iy, S(6), S(26), U.C_BLACK); rect(main, S(458), iy, S(18), S(26), U.C_BLACK); rect(main, S(479), iy, S(6), S(26), U.C_BLACK)
    for i = 0, 2 do for j = 0, 2 do rect(main, S(591) + i * S(9), iy + j * S(9), S(8), S(8), G7) end end
    hit(hits, x0 - S(20), y0 - S(20), xm - x0 + S(20), bh + S(40), "pageflip")
    hit(hits, xm, y0 - S(20), x1 - xm + S(20), bh + S(40), "pagegrid")
end

-- ---------------------------------------------------------------- 快捷面板（点"设置"后）
-- 照原生截图 C.png（1072×1448）逐像素量的：
--   外框灰线：上 y 52–53、下 y 508–509、左右各 2 像素；里面白底，盖住两行工具栏。面板开着时不画底部面板（原生也是：下面是书页原样）。
--   第一排（y 54–269，横向三等分做点击区）：86×86 的图标中心 (168|533|898, 152)，文字 21 像素常规体、基线 230。
--   分隔线 y 270（1 像素）。第二排："亮度" 24 粗、"自动调整亮度" 24 常规、方框 56×55（边 4，上边 3）、
--   亮度条 24 格（每格 28×14、边 3、间距 34，第一格 x 128，y 422–435），两头的太阳 56×56，中心 (48|1023, 428)。

-- 一条斜线：用边长 t 的小方块一步一步挪出来（对勾用）
local function stroke(list, x0, y0, x1, y1, t)
    local n = math.max(math.abs(x1 - x0), math.abs(y1 - y0), 1)
    for i = 0, n do
        local x = x0 + math.floor((x1 - x0) * i / n + 0.5)
        local y = y0 + math.floor((y1 - y0) * i / n + 0.5)
        rect(list, x, y, t, t, U.C_BLACK)
    end
end

function Bar:buildPanel()
    free_list(self.panel_widgets)
    local p, hits, own = {}, {}, {}
    self.panel, self.panel_hits, self.panel_widgets = p, hits, own
    self.panel_dyn = {}
    self.auto_box = nil
    self.fl_row = nil
    local ps = self.plugin:panelState()
    self.ps = ps
    local sw = self.sw
    local function S(v) return self:S(v) end
    local line = math.max(1, S(2))
    local fl = ps.fl
    local y0 = S(52)
    local y_end = fl and S(510) or S(272)          -- 没有前光的机器只有第一排
    self.panel_y, self.panel_h = y0, y_end - y0
    rect(p, 0, y0, sw, y_end - y0, U.C_LINE)        -- 外框
    rect(p, line, y0 + line, sw - 2 * line, y_end - y0 - 2 * line, U.C_WHITE)

    -- 第一排：图标在上、文字在下。原生素材（qs_*.png，86×86，1:1 画）找不到时退回原来的画法：
    -- 用户目录里的 airplane / sync / settings 或自带图标；飞行模式的开 / 关这时写在文字里。
    local flight_on = ps.flight == true
    local defs = {
        { id = "flight",       label = "飞行模式",        cx = 168, tx = 169,
          icon = flight_on and "qs_airplane_mode_on" or "qs_airplane_mode_off", old = "airplane" },
        { id = "sync",         label = "同步您的 Kindle", cx = 533, tx = 534,
          icon = "qs_sync_default", old = "sync", fallback = "cre.render.reload" },
        { id = "all_settings", label = "全部设置",        cx = 898, tx = 898,
          icon = "qs_settings_default", old = "settings", fallback = "appbar.settings" },
    }
    local row_y = y0 + line
    local row_h = S(270) - row_y
    local third = math.floor(sw / 3)
    for i, d in ipairs(defs) do
        local icon, native = U.icon(d.icon, S(68), S(68), S(100), S(100))
        if not icon then
            icon = U.icon(d.old, S(56), S(56), S(120), S(70), d.fallback, S(56))
        end
        local label = d.label
        if d.id == "flight" and not native then
            if ps.flight == true then label = "飞行模式：开" elseif ps.flight == false then label = "飞行模式：关" end
        end
        if icon then
            self:addIcon(p, own, icon, S(d.cx), S(152))
            self:addText(p, own, label, 21, nil, "center", S(d.tx), S(230))
        else
            self:addText(p, own, label, 21, nil, "center", S(d.tx), S(170))
        end
        local x = (i - 1) * third
        hit(hits, x, row_y, i == 3 and sw - x or third, row_h, d.id)
    end
    if not fl then return end

    rect(p, 0, S(270), sw, math.max(1, S(1)), U.C_LINE)

    -- 第二排上半："亮度" …… "自动调整亮度" [方框]。点文字或方框都算点方框。
    self:addText(p, own, "亮度", 24, { bold = true }, "left", S(39), S(350))
    self:addText(p, own, "自动调整亮度", 24, nil, "right", S(952), S(353))
    local bx, by, bw, bh = S(984), S(314), S(56), S(55)
    local bt, btop = math.max(1, S(4)), math.max(1, S(3))
    rect(p, bx, by, bw, bh, U.C_BLACK)
    rect(p, bx + bt, by + btop, bw - 2 * bt, bh - btop - bt, U.C_WHITE)
    local c1 = math.max(1, S(1))                    -- 原生的方框四个角各缺一个像素
    rect(p, bx, by, c1, c1, U.C_WHITE)
    rect(p, bx + bw - c1, by, c1, c1, U.C_WHITE)
    rect(p, bx, by + bh - c1, c1, c1, U.C_WHITE)
    rect(p, bx + bw - c1, by + bh - c1, c1, c1, U.C_WHITE)
    self.auto_box = { x = bx, y = by, w = bw, h = bh }
    hit(hits, S(790), S(290), sw - S(790), S(385) - S(290), "fl_auto")

    -- 第二排下半：小太阳（减一档） | 24 格 | 大太阳（加一档）。素材找不到就画 − 和 +。
    local t4, arm = math.max(2, S(4)), S(14)
    local lo = U.icon("brightness_low", S(36), S(36), S(100), S(100))
    if lo then
        self:addIcon(p, own, lo, S(48), S(428))
    else
        rect(p, S(48) - arm, S(428) - math.floor(t4 / 2), 2 * arm, t4, U.C_BLACK)
    end
    local hi = U.icon("brightness_high", S(56), S(56), S(100), S(100))
    if hi then
        self:addIcon(p, own, hi, S(1023), S(428))
    else
        rect(p, S(1023) - arm, S(428) - math.floor(t4 / 2), 2 * arm, t4, U.C_BLACK)
        rect(p, S(1023) - math.floor(t4 / 2), S(428) - arm, t4, 2 * arm, U.C_BLACK)
    end
    local hy, hh = S(385), S(480) - S(385)
    hit(hits, 0, hy, S(122), hh, "fl_minus")
    hit(hits, S(944), hy, sw - S(944), hh, "fl_plus")
    for i = 1, fl.cells do                           -- 每格的点击区：横向一个间距宽，纵向放宽到整行
        local hx = S(125 + (i - 1) * 34)
        hit(hits, hx, hy, S(125 + i * 34) - hx, hh, "fl_set", i)
    end
    -- 滑动用：亮度条这一行的纵向范围、能起滑的横向范围（两个太阳之间，略放宽）、第一格的左边界、格数
    self.fl_row = { y = hy, h = hh, x_min = S(100), x_max = S(960), x0 = S(125), cells = fl.cells }
    self:buildPanelDyn()
end

-- 面板里会变的部分（亮度格、方框里的对勾）：全是矩形，不建控件，重排很便宜。
-- 格子：黑框 28×14、边 3；点亮的 = 实心黑。fl.lit = 点亮几格（由插件按这台机器的档位范围换算）。
function Bar:buildPanelDyn()
    local d = {}
    self.panel_dyn = d
    local ps = self.ps
    local fl = ps and ps.fl
    if not fl then return end
    local function S(v) return self:S(v) end
    local t = math.max(1, S(3))
    local cw, ch, cy = S(28), S(14), S(422)
    for i = 1, fl.cells do
        local x = S(128 + (i - 1) * 34)
        rect(d, x, cy, cw, ch, U.C_BLACK)
        if i > fl.lit then
            rect(d, x + t, cy + t, cw - 2 * t, ch - 2 * t, U.C_WHITE)
        end
    end
    local b = self.auto_box
    if ps.auto == true and b then                    -- 对勾：短的一笔往右下，长的一笔往右上
        local pen = math.max(2, S(5))
        stroke(d, b.x + S(10), b.y + S(26), b.x + S(20), b.y + S(36), pen)
        stroke(d, b.x + S(20), b.y + S(36), b.x + S(42), b.y + S(14), pen)
    end
end

-- 开 / 收快捷面板。两个方向都整叠重画（"all" = 书页，然后是我）：
-- 打开时底部面板要消失、露出书页；收起时面板盖过的书页要恢复。
function Bar:togglePanel()
    if self.panel_open then
        self.panel_open = false
    else
        self:buildPanel()
        self.panel_open = true
    end
    UIManager:setDirty("all", U.refreshType("panel"))       -- 平常 "ui"；夜间模式 "flashui"
end

-- 飞行模式变了：重排状态栏（Wi-Fi ↔ 小飞机）和面板（图标换成 on / off 那张），只刷新状态栏 + 第一排。
-- kind："flight" = 刚切换完（夜间模式下带闪）；"recheck" = 几秒后按真实状态再画一次（不闪）
function Bar:refreshPanel(kind)
    if not self.panel_open then return end
    self:buildStatus(self.plugin:collectState())
    self:buildPanel()
    UIManager:setDirty(self, U.refreshType(kind or "flight"), Geom:new{ x = 0, y = 0, w = self.sw, h = self:S(270) })
end

-- 状态栏里的东西变了（插上 / 拔掉电源、电量）：只重排最上面那一行并刷新它。工具栏开着就行，面板开没开都一样。
function Bar:refreshStatus()
    self:buildStatus(self.plugin:collectState())
    UIManager:setDirty(self, U.refreshType("status"), Geom:new{ x = 0, y = 0, w = self.sw, h = self:S(64) })
end

-- 亮度变了：只重排格子，刷新亮度条那一整行（y 385–480、整个屏宽：24 格连同两头的太阳）。
-- fl 是插件新读到的前光状态（nil = 没读到，保持原样）
function Bar:refreshBrightness(fl)
    if not (self.panel_open and self.ps) then return end
    if fl then self.ps.fl = fl end
    self:buildPanelDyn()
    local y = self:S(385)
    UIManager:setDirty(self, U.refreshType("brightness"), Geom:new{ x = 0, y = y, w = self.sw, h = self:S(480) - y })
end

-- "自动调整亮度"变了：auto = true / false / nil（读不到），只刷新方框
function Bar:refreshAuto(auto)
    if not (self.panel_open and self.ps) then return end
    self.ps.auto = auto
    self:buildPanelDyn()
    local b = self.auto_box
    if b then
        UIManager:setDirty(self, U.refreshType("auto"), Geom:new{ x = b.x, y = b.y, w = b.w, h = b.h })
    end
end

-- ---------------------------------------------------------------- 画、点、关

function Bar:paintAll(bb, x, y)
    paint_list(bb, x, y, self.status)
    if self.panel_open then                 -- 面板开着：只有状态栏 + 面板，两行工具栏和底部面板都不画
        paint_list(bb, x, y, self.panel)
        paint_list(bb, x, y, self.panel_dyn)
    else
        paint_list(bb, x, y, self.main)
    end
end

function Bar:paintTo(bb, x, y)
    local ok, err = pcall(self.paintAll, self, bb, x or 0, y or 0)
    if not ok then
        self.plugin:failSafe("paint", err, self)
    end
end

local function hit_test(list, px, py)
    for _, h in ipairs(list) do
        if px >= h.x and px < h.x + h.w and py >= h.y and py < h.y + h.h then
            return h
        end
    end
    return nil
end

-- 返回 命中的按钮（或 nil）, 是否落在我画的区域里
function Bar:locateTap(gpos)
    local px, py = gpos.x, gpos.y
    if self.panel_open then                 -- 面板开着：状态栏和面板算"里面"，面板以下（书页）都算"外面"
        local h = hit_test(self.panel_hits, px, py)
        if h then return h, true end
        return nil, py < self.panel_y + self.panel_h
    end
    local h = hit_test(self.hits, px, py)
    if h then return h, true end
    return nil, (py < self.top_h or py >= self.bottom_y)
end

-- 关掉我自己。正常走插件的 closeBar；插件记的不是我（状态不同步）或者它没关成，就直接从 UIManager 里关，
-- 保证这个全屏层任何情况下都关得掉（不然它会一直吃掉所有点击）。
function Bar:closeSelf()
    local plugin = self.plugin
    if plugin and plugin.bar == self then
        local ok, err = pcall(plugin.closeBar, plugin)
        if not ok then logger.warn("KindleUI: closeBar failed:", err) end
    end
    if UIManager:isWidgetShown(self) then
        UIManager:close(self, U.refreshType("close"))
    end
end

function Bar:onTapBar(_, ges)
    self.pan_from, self.pan_cell = nil, nil
    local ok, err = pcall(function()
        local h, inside = self:locateTap(ges.pos)
        if h then
            self.plugin:doAction(h.action, h.arg)
        elseif not inside then
            self:closeSelf()                -- 点别处：收起
        end
    end)
    if not ok then
        self.plugin:failSafe("tap", err, self)
    end
    return true
end

function Bar:onSwipeBar(_, ges)
    local ok, err = pcall(function()
        -- 在亮度条上滑得快：抬手时来的是 swipe（pos = 起点，end_pos = 抬手的地方，gesturedetector.lua:927–939），按抬手的位置定亮度
        if self:inBrightnessRow(ges.pos) then
            if ges.end_pos then self:slideBrightness(ges.end_pos.x) end
            self.pan_from, self.pan_cell = nil, nil
            return
        end
        local _, inside = self:locateTap(ges.pos)
        if not inside then self:closeSelf() end
    end)
    if not ok then
        self.plugin:failSafe("swipe", err, self)
    end
    return true
end

-- ---------------------------------------------------------------- 在亮度条上滑动

-- 这个点是不是落在亮度条那一行里（面板开着、有前光才算）
function Bar:inBrightnessRow(gpos)
    local r = self.fl_row
    if not (self.panel_open and r and gpos) then return false end
    return gpos.y >= r.y and gpos.y < r.y + r.h and gpos.x >= r.x_min and gpos.x < r.x_max
end

-- 手指现在的横坐标对应第几格就设成几档（第一格左边 = 0 档）；和上一次是同一格就不再设
function Bar:slideBrightness(px)
    local r = self.fl_row
    if not r or type(px) ~= "number" then return end
    local step = self:S(34)
    local cell = 0
    if px >= r.x0 and step > 0 then
        cell = math.min(r.cells, math.floor((px - r.x0) / step) + 1)
    end
    if cell == self.pan_cell then return end
    self.pan_cell = cell
    self.plugin:doAction("fl_set", cell)
end

-- pan 事件（gesturedetector.lua:969–991）：start_pos = 按下的地方，pos = 手指现在的地方。
-- 只认"从亮度条那一行起滑"的；手指中途滑出这一行也继续跟着横坐标走（和原生一样）。
-- 出错只记日志并不再处理滑动（点格子、点太阳不受影响），不算工具栏层坏了。
function Bar:onPanBar(_, ges)
    if self.pan_broken then return true end
    local ok, err = pcall(function()
        local sp = ges.start_pos
        if not (sp and ges.pos and self:inBrightnessRow(sp)) then return end
        local from = sp.x * 100000 + sp.y            -- 换了起点 = 新的一次滑动：忘掉上一次停在哪一格
        if self.pan_from ~= from then
            self.pan_from, self.pan_cell = from, nil
        end
        self:slideBrightness(ges.pos.x)
    end)
    if not ok then
        self.pan_broken = true
        logger.warn("KindleUI: brightness pan failed:", err)
    end
    return true
end

-- 慢慢滑完抬手（pan_release 只带抬手的位置，gesturedetector.lua:1180–1184）：按抬手的位置收尾
function Bar:onPanReleaseBar(_, ges)
    if self.pan_broken then return true end
    local ok, err = pcall(function()
        if self.pan_from and ges.pos then self:slideBrightness(ges.pos.x) end
    end)
    self.pan_from, self.pan_cell = nil, nil
    if not ok then
        self.pan_broken = true
        logger.warn("KindleUI: brightness pan release failed:", err)
    end
    return true
end

-- 返回键（有的话）
function Bar:onClose()
    self:closeSelf()
    return true
end

-- 翻页键：收起工具栏并照常翻页（事件名见 readerrolling.lua 的 GotoViewRel）
function Bar:onKuiNextPage()
    self:closeSelf()
    self.plugin:sendToReader(Event:new("GotoViewRel", 1))
    return true
end

function Bar:onKuiPrevPage()
    self:closeSelf()
    self.plugin:sendToReader(Event:new("GotoViewRel", -1))
    return true
end

-- 按住一会儿再滑：和上面两个一样处理
function Bar:onHoldPanBar(arg, ges)
    return self:onPanBar(arg, ges)
end

function Bar:onHoldReleaseBar(arg, ges)
    return self:onPanReleaseBar(arg, ges)
end

-- UIManager:close 时发来；可能来两次，所以做成重复调用无害。不返回 true（别拦住事件）
function Bar:onCloseWidget()
    free_list(self.status_widgets)
    free_list(self.widgets)
    free_list(self.panel_widgets)
    self.status_widgets, self.widgets, self.panel_widgets = {}, {}, {}
    self.status, self.main, self.panel, self.panel_dyn = {}, {}, {}, {}
    self.hits, self.panel_hits = {}, {}
    self.ps, self.auto_box, self.fl_row = nil, nil, nil
    local plugin = self.plugin
    if plugin and plugin.bar == self then
        plugin.bar = nil
    end
    logger.dbg("KindleUI: bar closed")
end

return Bar
