-- 仿原生的 Aa 面板：主题 / 字体 / 布局 / 更多 四个页签。（Claude，kindleui；只在容器里对着源码和截图写，没在真机上跑过）
-- 写法和 kindleui_bar.lua 一样：全屏 InputContainer，只画屏幕下半（y ≥ 579），上面的书页原样留着；
-- build() 把位置一次算好存成显示清单，paintTo 照清单画。所有事件处理都包 pcall，出错调 plugin:aaFailSafe
-- （关掉这个层，换成 KOReader 自己的排版面板 ShowConfigMenu）。
-- 尺寸是在 B0–B3.png（1072×1448）原图上逐像素量的，见 说明.md 的"Aa 面板尺寸表"。
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local U = require("kindleui_util")
local Screen = Device.screen

-- ================================================================ 映射常量表（真机校准时只改这里）
-- 步骤 618：下面四张表都是在真机上量出来的——在原生 Aa 面板里逐档点，截同一页量字高 / 笔画墨量 / 左右边界 / 行距，
-- 再按"原生 6 档 = KOReader 字号 27"这组已逐行对齐的锚点换算。原始数据：操作日志-证据/step618-calibrate/。
-- 原生"大小"1–14 档 → KOReader 字号（事件 SetFontSize，readerfont.lua:203）。
-- 原生各档的字高（像素）：27 30 32 37 42 45 49 54 60 66 74 85 98 112；字号 = 27 × 字高 ÷ 45，取到 0.5。
local SIZE_TABLE = { 16, 18, 19, 22, 25, 27, 29.5, 32.5, 36, 39.5, 44.5, 51, 59, 67 }
-- 原生"粗体"0–5 档 → KOReader 字重 font_base_weight（事件 SetFontBaseWeight，readerfont.lua:221）。
-- 原生各档首行的墨量：0.222 0.246 0.267 0.284 0.301 0.313；按"0 档 = 不加粗、2 档 = 1.75"线性换算（KOReader 这边各档的墨量没有逐档量）。
-- 再用 KOReader 这边逐档实测的墨量校了一遍（以 2 档为 1：原生 0.83 0.92 1 1.06 1.13 1.17；KOReader 字重每加 1 墨量约 +0.15～0.18）。
local BOLD_TABLE = { [0] = 0.8, 1.3, 1.75, 2.15, 2.6, 2.9 }
-- 原生"页边距"窄 / 中 / 宽 → KOReader 左右页边距 { 左, 右 }（事件 SetPageHorizMargins，readertypeset.lua:477）。
-- 原生正文左边界：83 / 154 / 227 像素；KOReader 的一个单位约 1.875 像素，窄 = {45,36}（对齐过），中、宽各加 38、77。
-- KOReader 这边实测后再修正：中 = 左 151→154、右 938→917；宽 = 左 219→227、右 868→866。
local MARGIN_TABLE = { { 45, 36 }, { 85, 85 }, { 126, 114 } }
-- 原生"行间距"小 / 中 / 大 → KOReader 行距百分比（事件 SetLineSpace，readerfont.lua:212）。
-- 原生行距（6 档字号时）：66 / 79 / 92 像素；中 = 139（对齐过），按比例。
local LINE_TABLE = { 115, 139, 161 }
-- 主题预设：size = 大小档位，line / margin = 上面两张表的第几档；粗体不动。
local THEMES = {
    compact  = { size = 4, line = 1, margin = 1 },
    standard = { size = 6, line = 2, margin = 2 },
    large    = { size = 9, line = 3, margin = 1 },
}
-- 屏幕方向（事件 SetRotationMode，readerview.lua:892，参数是 Screen 的旋转模式数字）：
-- 0 = 竖（DEVICE_ROTATED_UPRIGHT），1 = 顺时针横过来（DEVICE_ROTATED_CLOCKWISE）；creoptions.lua:58–96 用的是同一组常量。
local ROT_PORTRAIT, ROT_LANDSCAPE = 0, 1
-- ================================================================

local TABS = { "主题", "字体", "布局", "更多" }
local TAB_CX = { 91, 234, 377, 520 }          -- 四个页签文字的中心
local TAB_X = { 0, 162, 305, 448, 600 }       -- 页签的触摸分界
local PANEL_Y = 579                           -- 面板上边线（4 像素黑线，y 579–582）

-- KOReader 里的字体名 → 原生界面显示的名字（步骤 616）
local FONT_NAMES = { ["LXGW WenKai"] = "霞鹜文楷" }

local Aa = InputContainer:extend{
    name = "KindleUIAa",
    plugin = nil,            -- 必填：kindleui 插件实例
    covers_footer = true,    -- 我盖着页脚（readerfooter.lua shouldBeRepainted）
    tab = 2,                 -- 打开时落在"字体"页（最常用）
}

-- ---------------------------------------------------------------- 显示清单（和 kindleui_bar.lua 里的同名小函数一样）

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

-- 一条斜线：边长 t 的小方块一步一步挪（对勾、> 用）
local function stroke(list, x0, y0, x1, y1, t, color)
    local n = math.max(math.abs(x1 - x0), math.abs(y1 - y0), 1)
    for i = 0, n do
        local x = x0 + math.floor((x1 - x0) * i / n + 0.5)
        local y = y0 + math.floor((y1 - y0) * i / n + 0.5)
        rect(list, x, y, t, t, color or U.C_BLACK)
    end
end

-- 带边框的白底方框（边 t），四个角各缺 c 像素（原生是小圆角，这里用缺角近似）
local function frame(list, x, y, w, h, t, color, c)
    rect(list, x, y, w, h, color)
    rect(list, x + t, y + t, w - 2 * t, h - 2 * t, U.C_WHITE)
    c = c or 0
    if c > 0 then
        rect(list, x, y, c, c, U.C_WHITE)
        rect(list, x + w - c, y, c, c, U.C_WHITE)
        rect(list, x, y + h - c, c, c, U.C_WHITE)
        rect(list, x + w - c, y + h - c, c, c, U.C_WHITE)
    end
end

-- 两头是半圆的实心长条（开关用）：一行一个矩形，按圆弧缩进
local function pill(list, x, y, w, h, color)
    local r = h / 2
    for dy = 0, h - 1 do
        local v = r - dy - 0.5
        local inset = math.floor(r - math.sqrt(math.max(0, r * r - v * v)) + 0.5)
        rect(list, x + inset, y + dy, w - 2 * inset, 1, color)
    end
end

-- 在表 tbl 的 first..last 里找离 v 最近的下标；v 不是数返回 nil
local function nearest(tbl, first, last, v)
    if type(v) ~= "number" then return nil end
    local best, bd
    for i = first, last do
        local d = math.abs(tbl[i] - v)
        if not best or d < bd then best, bd = i, d end
    end
    return best
end

-- KOReader 的这几个排版事件处理完会在屏幕顶上弹一条提示（"字号已设为…"之类，readerfont.lua:208 等处的 Notification:notify）。
-- 原生没有这种提示，面板上的格子已经说明了档位，所以发事件的这一下把它静音（只在这一次调用期间，出不出错都恢复）。
local function quietly(fn)
    local okn, N = pcall(require, "ui/widget/notification")
    if not (okn and type(N) == "table" and type(N.notify) == "function") then return fn() end
    local saved = N.notify
    N.notify = function() end
    local ok, err = pcall(fn)
    N.notify = saved
    if not ok then error(err, 0) end
end

local function notify(text)
    pcall(function() UIManager:show(Notification:new{ text = text, timeout = 2 }) end)
end

-- ---------------------------------------------------------------- 初始化

function Aa:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.sw, self.sh = sw, sh
    self.k = sw / U.BASE_W
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.list, self.hits, self.widgets = {}, {}, {}
    self.panel_y = self:S(PANEL_Y)
    self.ges_events.TapAa = { GestureRange:new{ ges = "tap", range = self.dimen } }
    self.ges_events.SwipeAa = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    if Device:hasKeys() then
        local group = Device.input and Device.input.group
        if group and group.Back then
            self.key_events.Close = { { group.Back } }
        end
    end
end

function Aa:S(v)
    return math.floor(v * self.k + 0.5)
end

function Aa:addText(list, owner, str, px, opts, anchor, ax, baseline)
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

-- ---------------------------------------------------------------- 读现在的排版设置 → 原生档位

-- 返回 { size = 1–14, bold = 0–5, margin = 1–3, line = 1–3, font = 字体名, landscape = 是否横屏 }
-- configurable 就是 KOReader 排版面板读写的那张表（document.lua 的 self.configurable；字号、字重、行距的事件处理函数
-- 自己会写回它，readerfont.lua:205 / 214 / 222；页边距的不会，见 setMargin）。
function Aa:readState()
    local plugin = self.plugin
    local ui = plugin.ui
    local doc = ui.document
    local conf = doc.configurable
    local st = {}
    st.size = nearest(SIZE_TABLE, 1, #SIZE_TABLE, conf.font_size) or 6
    st.bold = nearest(BOLD_TABLE, 0, 5, conf.font_base_weight) or 2
    st.line = nearest(LINE_TABLE, 1, #LINE_TABLE, conf.line_spacing) or 2
    local hm = conf.h_page_margins
    local left = type(hm) == "table" and hm[1] or nil
    local best, bd
    for i = 1, #MARGIN_TABLE do
        local d = type(left) == "number" and math.abs(MARGIN_TABLE[i][1] - left) or nil
        if d and (not best or d < bd) then best, bd = i, d end
    end
    st.margin = best or 1
    -- 当前字体名：ReaderFont 的 font_face（readerfont.lua:23、163；菜单里"字体：xxx"显示的就是它）
    local font = ui.font
    st.font = font and type(font.font_face) == "string" and font.font_face or ""
    st.font = FONT_NAMES[st.font] or st.font          -- 原生显示的是字体的中文名
    local okr, rot = pcall(function() return Screen:getRotationMode() end)
    st.landscape = okr and type(rot) == "number" and rot % 2 == 1 or false
    return st
end

-- ---------------------------------------------------------------- 排版

function Aa:build()
    free_list(self.widgets)
    local list, hits, own = {}, {}, {}
    self.list, self.hits, self.widgets = list, hits, own
    local st = self:readState()
    self.st = st
    local sw, sh = self.sw, self.sh
    local function S(v) return self:S(v) end
    local y0 = self.panel_y

    rect(list, 0, y0, sw, sh - y0, U.C_WHITE)
    rect(list, 0, y0, sw, math.max(1, S(4)), U.C_BLACK)                 -- 上边线 y 579–582
    rect(list, 0, S(688), sw, math.max(1, S(3)), U.C_BLACK)             -- 页签下的线 y 688–690
    for i, label in ipairs(TABS) do
        local cur = i == self.tab
        self:addText(list, own, label, 34, { bold = cur }, "center", S(TAB_CX[i]), S(645))
        if cur then                                                     -- 当前页签的粗下划线：宽 101、y 678–690
            rect(list, S(TAB_CX[i] - 50), S(678), S(101), S(13), U.C_BLACK)
        end
        hit(hits, S(TAB_X[i]), S(583), S(TAB_X[i + 1]) - S(TAB_X[i]), S(688) - S(583), "tab", i)
    end

    if self.tab == 1 then
        self:buildThemes(list, hits, own)
    elseif self.tab == 2 then
        self:buildFont(list, hits, own, st)
    elseif self.tab == 3 then
        self:buildLayout(list, hits, own, st)
    else
        self:buildMore(list, hits, own)
    end
end

-- 一个 ">"：尖在右边，墨迹框左上角 (x, y)，宽 20、高 29
function Aa:chevron(list, x, y)
    local pen = math.max(2, self:S(4))
    stroke(list, x, y, x + self:S(15), y + self:S(13), pen)
    stroke(list, x + self:S(15), y + self:S(13), x, y + self:S(26), pen)
end

-- "粗体" / "大小"那样的一行：标签、−、n 格、+，当前档位数字画在最后一个亮格上方。
-- dy = 相对"粗体"那一行的纵向偏移（"大小"行 = +168）；x0 = 第一格左边 414；cw / pitch = 格宽 / 格距。
function Aa:levelRow(list, hits, own, label, dy, n, cw, pitch, lit, prefix)
    local function S(v) return self:S(v) end
    local t2, t3 = math.max(1, S(2)), math.max(1, S(3))
    self:addText(list, own, label, 34, nil, "left", S(62), S(950 + dy))
    rect(list, S(339), S(939 + dy), S(33), t3, U.C_BLACK)                -- −：x 339–371，3 像素粗
    rect(list, S(946), S(939 + dy), S(33), t3, U.C_BLACK)                -- +：中心 (962, 940)
    rect(list, S(961), S(924 + dy), t3, S(33), U.C_BLACK)
    local cy, ch = S(933 + dy), S(14)
    for i = 1, n do
        local x = S(414 + (i - 1) * pitch)
        rect(list, x, cy, S(cw), ch, U.C_BLACK)
        if i > lit then
            rect(list, x + t2, cy + t2, S(cw) - 2 * t2, ch - 2 * t2, U.C_WHITE)
        end
        -- 每格的点击区：横向一个格距，纵向整行
        local hx = S(414 + (i - 1) * pitch - (pitch - cw) / 2)
        hit(hits, hx, S(875 + dy), S(pitch), S(130), prefix .. "_set", i)
    end
    if lit >= 1 then
        self:addText(list, own, tostring(lit), 27, nil, "center", S(414 + (lit - 1) * pitch + cw / 2), S(925 + dy))
    end
    hit(hits, S(270), S(875 + dy), S(404) - S(270), S(130), prefix .. "_step", -1)
    hit(hits, S(918), S(875 + dy), self.sw - S(918), S(130), prefix .. "_step", 1)
end

-- "字体"页（B1.png）
function Aa:buildFont(list, hits, own, st)
    local function S(v) return self:S(v) end
    local line = math.max(1, S(2))
    self:addText(list, own, "字体", 34, nil, "left", S(63), S(793))
    self:addText(list, own, st.font, 37, { max_width = S(560) }, "right", S(933), S(796))
    self:chevron(list, S(971), S(768))
    hit(hits, 0, S(700), self.sw, S(856) - S(700), "font_menu")
    rect(list, S(62), S(856), S(947), line, U.C_BLACK)                   -- 分隔线 x 62–1008
    self:levelRow(list, hits, own, "粗体", 0, 5, 92, 100, st.bold, "bold")
    rect(list, S(62), S(1024), S(947), line, U.C_BLACK)
    self:levelRow(list, hits, own, "大小", 168, 14, 28, 36, st.size, "size")
end

-- 一个"带横线的方框"图标：框 (x, y, w, h)，selected = 粗边 6 否则 2；ys = 各条横线的 y（相对框顶），
-- lx / lw = 横线的左边（相对框左）和长度，lt = 线粗
function Aa:linesIcon(list, x, y, w, h, selected, color, ys, lx, lw, lt)
    local function S(v) return self:S(v) end
    local t = selected and math.max(2, S(6)) or math.max(1, S(2))
    frame(list, S(x), S(y), S(w), S(h), t, color, selected and math.max(1, S(2)) or math.max(1, S(1)))
    for _, ly in ipairs(ys) do
        rect(list, S(x + lx), S(y + ly), S(lw), math.max(1, S(lt or 2)), color)
    end
end

-- "布局"页（B2.png）
function Aa:buildLayout(list, hits, own, st)
    local function S(v) return self:S(v) end
    local K, G = U.C_BLACK, U.C_LINE
    -- 方向：竖 88×118、横 118×88
    self:addText(list, own, "方向", 34, nil, "left", S(57), S(760))
    self:linesIcon(list, 56, 806, 88, 118, not st.landscape, K, { 19, 35, 52, 68, 84, 100 }, 18, 52)
    self:linesIcon(list, 172, 806, 118, 88, st.landscape, K, { 18, 30, 43, 55, 68 }, 19, 82)
    hit(hits, S(40), S(790), S(118), S(150), "rotate", ROT_PORTRAIT)
    hit(hits, S(158), S(790), S(150), S(150), "rotate", ROT_LANDSCAPE)
    -- 页边距：三个 140×79，横线越来越短（120 / 97 / 64）
    self:addText(list, own, "页边距", 34, nil, "left", S(479), S(760))
    local mlines = { 18, 28, 39, 50, 61 }
    local mspan = { { 10, 120 }, { 22, 97 }, { 39, 64 } }
    for i = 1, 3 do
        local x = 477 + (i - 1) * 168
        self:linesIcon(list, x, 806, 140, 79, st.margin == i, K, mlines, mspan[i][1], mspan[i][2])
        hit(hits, S(x - 14), S(790), S(168), S(120), "margin", i)
    end
    -- 对齐：原生这本书里是"不可用"，画成灰色、不可点
    self:addText(list, own, "对齐", 34, { color = G }, "left", S(57), S(1026))
    self:addText(list, own, "不可用", 30, { color = G }, "left", S(60), S(1062))
    self:linesIcon(list, 56, 1106, 140, 79, true, G, { 23, 34, 45, 56 }, 22, 97)
    self:linesIcon(list, 224, 1106, 140, 79, false, G, { 23, 34, 45, 56 }, 22, 80)
    -- 行间距：三个 140×79，横线越来越疏
    self:addText(list, own, "行间距", 34, nil, "left", S(479), S(1026))
    local llines = { { 23, 34, 45, 56 }, { 18, 32, 46, 61 }, { 21, 39, 59 } }
    for i = 1, 3 do
        local x = 477 + (i - 1) * 168
        self:linesIcon(list, x, 1072, 140, 79, st.line == i, K, llines[i], 22, 97)
        hit(hits, S(x - 14), S(1056), S(168), S(120), "line", i)
    end
end

-- "主题"页（B0.png）
function Aa:buildThemes(list, hits, own)
    local function S(v) return self:S(v) end
    local K = U.C_BLACK
    local t4 = math.max(2, S(4))
    -- 自定义（= 当前设置，带对勾）：77×77 的框里一个 A，左上角一个对勾
    frame(list, S(82), S(757), S(77), S(77), t4, K, math.max(1, S(2)))
    rect(list, S(66), S(741), S(48), S(34), U.C_WHITE)                   -- 对勾下面先擦掉框的左上角
    self:addText(list, own, "A", 44, nil, "center", S(121), S(811))
    local pen = math.max(2, S(5))
    stroke(list, S(68), S(756), S(84), S(770), pen)
    stroke(list, S(84), S(770), S(110), S(742), pen)
    self:addText(list, own, "自定义", 36, { bold = true }, "left", S(185), S(785))
    self:addText(list, own, "当前主题", 31, nil, "left", S(185), S(817))
    -- 紧凑 / 标准 / 大：77×77 的框里几条横线（越来越粗、越来越疏）
    local defs = {
        { id = "compact",  label = "紧凑", x = 552, y = 757, tx = 653, ys = { 16, 25, 34, 43, 52, 61 }, lt = 2 },
        { id = "standard", label = "标准", x = 82,  y = 917, tx = 181, ys = { 20, 32, 45, 57 },         lt = 2 },
        { id = "large",    label = "大",   x = 552, y = 917, tx = 653, ys = { 20, 38, 55 },             lt = 5 },
    }
    for _, d in ipairs(defs) do
        frame(list, S(d.x), S(d.y), S(77), S(77), t4, K, math.max(1, S(2)))
        for _, ly in ipairs(d.ys) do
            rect(list, S(d.x + 14), S(d.y + ly), S(49), math.max(1, S(d.lt)), K)
        end
        self:addText(list, own, d.label, 34, nil, "left", S(d.tx), S(d.y + 44))
        hit(hits, S(d.x - 30), S(d.y - 30), S(450), S(140), "theme", d.id)
    end
    hit(hits, S(40), S(727), S(450), S(140), "theme", "custom")
    -- "保存当前设置"（框 x 53–1016、y 1203–1297，边 2）和"管理主题"：只画，点了提示暂不支持
    frame(list, S(53), S(1203), S(964), S(95), math.max(1, S(2)), K)
    self:addText(list, own, "保存当前设置", 34, nil, "center", S(535), S(1260))
    hit(hits, S(53), S(1195), S(964), S(110), "unsupported")
    rect(list, S(53), S(1331), S(964), math.max(1, S(4)), K)
    self:addText(list, own, "管理主题", 34, nil, "left", S(54), S(1400))
    self:chevron(list, S(968), S(1374))
    hit(hits, 0, S(1340), self.sw, self.sh - S(1340), "unsupported")
end

-- 开关（105×56 的长条）：on = 黑底、白色圆钮在右；off = 白底黑边、圆钮在左
function Aa:switch(list, x, y, on)
    local function S(v) return self:S(v) end
    local w, h = S(105), S(56)
    pill(list, x, y, w, h, U.C_BLACK)
    if on then
        pill(list, x + w - S(52), y + S(4), S(48), S(48), U.C_WHITE)
    else
        local t = math.max(1, S(2))
        pill(list, x + t, y + t, w - 2 * t, h - 2 * t, U.C_WHITE)
        pill(list, x, y, h, h, U.C_BLACK)
        pill(list, x + S(4), y + S(4), h - 2 * S(4), h - 2 * S(4), U.C_WHITE)
    end
end

-- "更多"页（B3.png）：四行都只是照样子画，点了提示"暂不支持"（"阅读时显示时钟"没接页脚，见 说明.md）
function Aa:buildMore(list, hits, own)
    local function S(v) return self:S(v) end
    local K = U.C_BLACK
    local line = math.max(1, S(2))
    self:addText(list, own, "阅读进度", 34, nil, "left", S(64), S(795))
    self:addText(list, own, "书中位置", 32, nil, "right", S(868), S(795))
    self:chevron(list, S(897), S(769))
    rect(list, S(62), S(880), S(884), line, K)
    self:addText(list, own, "阅读时显示时钟", 34, nil, "left", S(64), S(986))
    self:switch(list, S(839), S(948), false)
    rect(list, S(62), S(1071), S(884), line, K)
    self:addText(list, own, "图书提及", 34, nil, "left", S(64), S(1160))
    self:addText(list, own, "识别本书提及的其他图书书名", 30, nil, "left", S(63), S(1195))
    self:switch(list, S(839), S(1139), true)
    rect(list, S(62), S(1262), S(884), line, K)
    self:addText(list, own, "关于本书", 34, nil, "left", S(64), S(1352))
    self:addText(list, own, "首次打开图书时显示相应图书信息。", 30, nil, "left", S(63), S(1386))
    self:switch(list, S(839), S(1330), true)
    -- 右侧滚动条（静态的样子）：上箭头灰、粗段 x 1013–1018 y 803–1068、细线到 1334、下箭头黑
    for i = 0, 12 do
        rect(list, S(1015 - i), S(739 + i), S(2 * i + 2), math.max(1, S(1)), U.C_LINE)
        rect(list, S(1003 + i), S(1382 + i), S(26 - 2 * i), math.max(1, S(1)), K)
    end
    rect(list, S(1013), S(803), S(6), S(266), K)
    rect(list, S(1015), S(803), line, S(532), K)
    hit(hits, 0, S(692), S(990), self.sh - S(692), "unsupported")
end

-- ---------------------------------------------------------------- 动作

-- 设左右页边距。SetPageHorizMargins 的参数是 { 左, 右 }（readertypeset.lua:477–480：它取 h_margins[1] / [2]，
-- 上下边距保持不变，再发 SetPageMargins 重排）。这个处理函数不写 configurable，而 KOReader 的排版面板是先写
-- configurable 再发事件的（configdialog.lua:1012–1018），所以这里也先写，保证关书时存下来、面板再打开时读得到。
function Aa:setMargin(i)
    local m = MARGIN_TABLE[i]
    if not m then return end
    local plugin = self.plugin
    local doc = plugin.ui.document
    doc.configurable.h_page_margins = { m[1], m[2] }
    quietly(function() plugin:sendToReader(Event:new("SetPageHorizMargins", { m[1], m[2] })) end)
end

function Aa:setSize(level)
    level = math.max(1, math.min(#SIZE_TABLE, level))
    quietly(function() self.plugin:sendToReader(Event:new("SetFontSize", SIZE_TABLE[level])) end)
end

function Aa:setBold(level)
    level = math.max(0, math.min(5, level))
    quietly(function() self.plugin:sendToReader(Event:new("SetFontBaseWeight", BOLD_TABLE[level])) end)
end

function Aa:setLine(i)
    if LINE_TABLE[i] then
        quietly(function() self.plugin:sendToReader(Event:new("SetLineSpace", LINE_TABLE[i])) end)
    end
end

-- 重排之后：重新读一遍档位、重排面板、把面板这一块标成要重画。
-- 书页由 KOReader 自己重画（UpdatePos）；UIManager 重画某一层时会连它上面的层一起画，所以面板不会被书页盖掉，
-- 这里再明说一次面板区域的刷新方式（夜间模式带闪）。
function Aa:refresh()
    self:build()
    UIManager:setDirty(self, U.refreshType("panel"),
        Geom:new{ x = 0, y = self.panel_y, w = self.sw, h = self.sh - self.panel_y })
end

function Aa:act(action, arg)
    local st = self.st or {}
    if action == "tab" then
        if arg ~= self.tab then
            self.tab = arg
            self:refresh()
        end
        return
    elseif action == "unsupported" then
        notify("暂不支持")
        return
    elseif action == "font_menu" then
        -- readerfont.lua 里没有"直接弹出字体列表"的入口（字体列表 face_table 只通过主菜单项 change_font 的
        -- sub_item_table_func 给出，:340–351），所以收起面板、打开 KOReader 菜单里"字体"所在的那一页（图标 appbar.typeset）
        self:closeSelf()
        self.plugin:openStockMenu("appbar.typeset")
        return
    elseif action == "rotate" then
        local cur = st.landscape and ROT_LANDSCAPE or ROT_PORTRAIT
        if arg ~= cur then
            self:closeSelf()                 -- 屏幕转过来以后面板的尺寸全变了：先收起，转完由用户再点 Aa
            self.plugin:sendToReader(Event:new("SetRotationMode", arg))
        end
        return
    end
    if action == "size_step" then
        self:setSize((st.size or 6) + arg)
    elseif action == "size_set" then
        self:setSize(arg)
    elseif action == "bold_step" then
        self:setBold((st.bold or 2) + arg)
    elseif action == "bold_set" then
        self:setBold(arg)
    elseif action == "margin" then
        if arg ~= st.margin then self:setMargin(arg) end
    elseif action == "line" then
        if arg ~= st.line then self:setLine(arg) end
    elseif action == "theme" then
        local t = THEMES[arg]
        if not t then return end             -- "自定义" = 当前设置：不用动
        self:setSize(t.size)
        self:setLine(t.line)
        self:setMargin(t.margin)
    else
        return
    end
    self:refresh()
end

-- ---------------------------------------------------------------- 画、点、关

function Aa:paintAll(bb, x, y)
    paint_list(bb, x, y, self.list)
end

function Aa:paintTo(bb, x, y)
    local ok, err = pcall(self.paintAll, self, bb, x or 0, y or 0)
    if not ok then
        self.plugin:aaFailSafe("paint", err, self)
    end
end

-- 返回 命中的按钮（或 nil）, 是否落在面板里
function Aa:locateTap(gpos)
    local px, py = gpos.x, gpos.y
    for _, h in ipairs(self.hits) do
        if px >= h.x and px < h.x + h.w and py >= h.y and py < h.y + h.h then
            return h, true
        end
    end
    return nil, py >= self.panel_y
end

-- 关掉我自己：先走插件的 closeAa；它记的不是我或者没关成，就直接从 UIManager 里关（保证这个全屏层一定关得掉）
function Aa:closeSelf()
    local plugin = self.plugin
    if plugin and plugin.aa == self then
        local ok, err = pcall(plugin.closeAa, plugin)
        if not ok then logger.warn("KindleUI: closeAa failed:", err) end
    end
    if UIManager:isWidgetShown(self) then
        UIManager:close(self, U.refreshType("close"))
    end
end

function Aa:onTapAa(_, ges)
    local ok, err = pcall(function()
        local h, inside = self:locateTap(ges.pos)
        if h then
            self:act(h.action, h.arg)
        elseif not inside then
            self:closeSelf()                -- 点上面的书页：收起
        end
    end)
    if not ok then
        self.plugin:aaFailSafe("tap", err, self)
    end
    return true
end

-- 滑动：从书页那一半起滑 = 收起；在面板里滑不做事（也不让它翻页）
function Aa:onSwipeAa(_, ges)
    local ok, err = pcall(function()
        local _, inside = self:locateTap(ges.pos)
        if not inside then self:closeSelf() end
    end)
    if not ok then
        self.plugin:aaFailSafe("swipe", err, self)
    end
    return true
end

function Aa:onClose()
    self:closeSelf()
    return true
end

-- UIManager:close 时发来；可能来两次，重复调用无害。不返回 true
function Aa:onCloseWidget()
    free_list(self.widgets)
    self.widgets, self.list, self.hits = {}, {}, {}
    self.st = nil
    local plugin = self.plugin
    if plugin and plugin.aa == self then
        plugin.aa = nil
    end
    logger.dbg("KindleUI: Aa panel closed")
end

return Aa
