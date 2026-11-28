-- 仿原生阅读器的两个小界面，放在同一个类里，用 kind 区分：（Claude，kindleui；只在容器里对着源码和截图写，还没在真机上跑过）
--   kind = "menu"      工具栏右上角 ⋮ 的下拉菜单（工具栏层留在下面，我盖在它上面）
--   kind = "bookmark"  书签小窗（右上角书签形状的图标 + 带尖角的小框）
-- 写法和 kindleui_goto.lua 一样：全屏的 InputContainer（这样点外面也收得到），自己只画那一小块；
-- 位置在 build() 里一次算好存成"显示清单"，paintTo 照清单画。build() 在显示之前由插件用 pcall 调，
-- 建不出来由插件退回原来的行为（⋮ → KOReader 菜单；书签 → 直接加 / 去书签）。事件处理全部包 pcall，出错调插件的退路。
-- 下面的数字都是在 1072×1448 的原生截图上量的设备像素，S() 按屏幕宽度等比缩放。
--
-- ⋮ 菜单（A4.png）：
--   外框 x 662–1057、y 172–1092，边线 2 像素、颜色 #525252；里面白底，直角。
--   八行，每行 111 高，第一行从 y 174 开始；第三行和第四行之间有一条 1 像素的线（y 507，#ADADAD，贴着左右边线）。
--   字 37 常规体、左 700、基线 = 行顶 + 63（237 / 348 / 459 / 571 / 682 / 793 / 904 / 1015）；灰色项 #9C（用 #999）。
--   最后一行下面留白 28。
-- 书签小窗（R0.png，"当前页还没有书签"的样子；"已有书签"没有截图，是照常理画的）：
--   书签图标：x 981–1031、y 0–58 的空心飘带（两条竖边各 4 宽，底下一个朝上的尖口，尖在 (1006, 44)）。
--   小框：外框 x 674–1057、y 108–227，黑边 5，圆角（最外五行各缩进 5 4 2 1 1）；
--     尖角：顶点 (1010, 87)，到 y 107 时左边到 991、右边到 1029；左边的斜线 3 宽，右边的 6 宽，中间是白的、把上边线断开。
--   "位置 #2008"：33 常规体、左 721、基线 166；章节名：20、左 723、基线 188。
--   ⊕：实心黑圆，直径 39，圆心 (990, 167)；白色十字，臂长 21、粗 5。
--   已有的书签列表（原生截图里没有，是我加的）：每行 72 高，一行字"位置 #N · 章节名" 26。
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Goto = require("kindleui_goto")
local U = require("kindleui_util")
local Screen = Device.screen

local More = InputContainer:extend{
    name = "KindleUIMore",
    plugin = nil,            -- 必填：kindleui 插件实例
    kind = "menu",           -- "menu" / "bookmark"
    covers_footer = true,    -- 我在最上面时别让 KOReader 的页脚单独重画（菜单下面是工具栏层的底部面板）
}

local C_FRAME = Blitbuffer.COLOR_GRAY_5 or U.C_BLACK      -- 菜单边线 #525252
local C_SEP = Blitbuffer.COLOR_GRAY or U.C_LINE           -- 菜单里那条细线 #ADADAD（COLOR_GRAY = #AA）

-- 菜单的八行。off = 灰色、不可点
local MENU = {
    { id = "store",    label = "从 Kindle 商店选购", off = true },      -- 这台设备没有商店
    { id = "vocab",    label = "生词本" },
    { id = "settings", label = "设置" },
    { id = "notes",    label = "笔记" },
    { id = "about",    label = "关于本书" },
    { id = "xray",     label = "X-Ray", off = true },
    { id = "furthest", label = "同步至最远阅读页" },
    { id = "share",    label = "分享", off = true },
}
local MENU_PITCH = 111
local MENU_SEP_AFTER = 3     -- 第几行后面有那条细线

-- 书签小窗外框的圆角：最上（下）面几行各自往里缩多少；里面白底的角同理
local CORNER_OUT = { 5, 4, 2, 1, 1 }
local CORNER_IN = { 2, 1 }
local BM_MAX = 5             -- 下面最多列几条已有的书签
local BM_HEAD = 115          -- 小框里"当前页"那一块的高度（含上边线，不含下边线）
local BM_ROW = 72            -- 列表每行多高

-- ---------------------------------------------------------------- 显示清单（和 kindleui_goto.lua 里的一样）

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

local function hit_test(list, px, py)
    for _, h in ipairs(list) do
        if px >= h.x and px < h.x + h.w and py >= h.y and py < h.y + h.h then
            return h
        end
    end
    return nil
end

function More:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.sw, self.sh = sw, sh
    self.k = sw / U.BASE_W
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.list, self.hits, self.widgets = {}, {}, {}
    self.field = self.kind == "bookmark" and "bm_pop" or "more"      -- 插件把我记在哪个字段里
    self.frame = Geom:new{ x = 0, y = 0, w = sw, h = sh }            -- build() 里换成小框的外框
    self.refresh_region = nil                                        -- build() 里定：弹出时只刷新这一块
    self.ges_events.TapMore = { GestureRange:new{ ges = "tap", range = self.dimen } }
    self.ges_events.SwipeMore = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    if Device:hasKeys() then
        local group = Device.input and Device.input.group
        if group and group.Back and group.PgFwd and group.PgBack then
            self.key_events.Close = { { group.Back } }
            self.key_events.KuiMoreNext = { { group.PgFwd } }
            self.key_events.KuiMorePrev = { { group.PgBack } }
        end
    end
end

function More:S(v)
    return math.floor(v * self.k + 0.5)
end

-- 往清单里加一行文字（左对齐，baseline 是基线的纵坐标）。返回宽度
function More:addText(list, owner, str, px, opts, left, baseline)
    local tw = U.text(str, px, opts)
    owner[#owner + 1] = tw
    list[#list + 1] = { widget = tw, x = left, y = baseline - tw:getBaseline() }
    return tw:getSize().w
end

function More:build()
    free_list(self.widgets)
    local list, hits, own = {}, {}, {}
    self.list, self.hits, self.widgets = list, hits, own
    self.bm_items = nil
    if self.kind == "bookmark" then
        self:buildBookmark(list, hits, own)
    else
        self:buildMenu(list, hits, own)
    end
end

-- ---------------------------------------------------------------- ⋮ 菜单

function More:buildMenu(list, hits, own)
    local sh = self.sh
    local function S(v) return self:S(v) end
    local fx, fy, fw = S(662), S(172), S(1058) - S(662)
    local bt = math.max(1, S(2))
    local sep = math.max(1, S(1))
    local pad = S(28)
    -- 屏幕比 1072×1448 更扁时把行高压一压，保证整个菜单在屏幕里
    local pitch = math.min(S(MENU_PITCH), math.floor((sh - fy - 2 * bt - sep - pad - S(20)) / #MENU))
    if pitch < S(50) then error("screen too short for the menu", 0) end
    local fh = 2 * bt + #MENU * pitch + sep + pad
    self.frame = Geom:new{ x = fx, y = fy, w = fw, h = fh }
    self.refresh_region = Geom:new{ x = fx, y = fy, w = fw, h = fh }
    rect(list, fx, fy, fw, fh, C_FRAME)
    rect(list, fx + bt, fy + bt, fw - 2 * bt, fh - 2 * bt, U.C_WHITE)
    local left = S(700)
    local max_w = math.max(S(100), fx + fw - bt - S(20) - left)
    for i, d in ipairs(MENU) do
        local top = fy + bt + (i - 1) * pitch
        if i > MENU_SEP_AFTER then top = top + sep end
        local color = d.off and U.C_LINE or U.C_BLACK
        self:addText(list, own, d.label, 37, { max_width = max_w, color = color }, left, top + math.floor(pitch * 63 / MENU_PITCH + 0.5))
        if not d.off then
            hit(hits, fx, top, fw, pitch, "menu", d.id)
        end
    end
    rect(list, fx + bt, fy + bt + MENU_SEP_AFTER * pitch, fw - 2 * bt, sep, C_SEP)
end

-- ---------------------------------------------------------------- 书签小窗

-- 一条标注所在的页码（数字）。分页文档的 page 本来就是数字；可重排文档的 page 是 xpointer（credocument.lua:900 换成页码）
function More:itemPage(it)
    local plugin = self.plugin
    local ui = plugin.ui
    if type(it.page) == "number" then return it.page end
    if type(it.page) == "string" and ui.rolling then
        local okp, p = pcall(function() local doc = ui.document; return doc:getPageFromXPointer(it.page) end)
        if okp and type(p) == "number" then return p end
    end
    if type(it.pageno) == "number" then return it.pageno end
    return nil
end

-- 列表里一条书签的那行字："位置 #N · 章节名"（换不出位置号时"第 P 页 · 章节名"）。
-- 位置号借用"前往"对话框里现成的换算（kindleui_goto.lua 的 tocText / nativeLoc：它们只用到 self.plugin，
-- 所以给一个只带 plugin 的小表当 self；算法本身和页脚用的 kindleui_loc.lua 是同一套片段匹配）。
function More:bookmarkLabel(it, page, pages)
    local plugin = self.plugin
    local ui = plugin.ui
    local head
    if type(page) == "number" then
        local ok, n = pcall(function()
            local helper = { plugin = plugin }
            local okt, text = pcall(Goto.tocText, helper, { xpointer = type(it.page) == "string" and it.page or nil, page = page }, pages)
            return (Goto.nativeLoc(helper, okt and text or nil, page, pages))
        end)
        if ok and type(n) == "number" then
            head = string.format("位置 #%d", n)
        else
            if not ok then logger.warn("KindleUI: bookmark location failed:", n) end
            head = string.format("第 %d 页", page)
        end
    end
    local chapter = it.chapter
    if (type(chapter) ~= "string" or chapter == "") and type(page) == "number" then
        local okc, t = pcall(function() return ui.toc:getTocTitleByPage(page) end)
        if okc and type(t) == "string" then chapter = t end
    end
    if type(chapter) == "string" and chapter ~= "" then
        head = head and (head .. " · " .. chapter) or chapter
    end
    return head or "书签"
end

-- 这本书已有的页书签（标注里没有 drawer 的那些，readerannotation.lua:66–83、readerbookmark.lua:384–408），
-- 不算当前页的那一条（它已经显示在最上面），按书里的先后取前 BM_MAX 条。返回 { { it = 标注, page = 页码 }, … }
function More:otherBookmarks(cur_page)
    local plugin = self.plugin
    local ui = plugin.ui
    local res = {}
    local items = ui.annotation and ui.annotation.annotations
    if type(items) ~= "table" then return res end
    for _, it in ipairs(items) do
        if type(it) == "table" and it.drawer == nil and it.page ~= nil then
            local page = self:itemPage(it)
            if not (type(page) == "number" and page == cur_page) then
                res[#res + 1] = { it = it, page = page }
                if #res >= BM_MAX then break end
            end
        end
    end
    return res
end

-- 书签形状的图标（空心 / 实心）：全是矩形
function More:addRibbon(list, filled)
    local function S(v) return self:S(v) end
    local x0, x1, bot = S(981), S(1032), S(59)
    local cx = S(1006)
    local notch = S(45)                       -- 尖口从这一行开始
    if filled then
        rect(list, x0, 0, x1 - x0, bot, U.C_BLACK)
        local rows = bot - notch
        for i = 1, rows do                    -- 底下挖一个朝上的白三角
            local half = math.floor(i * S(21) / math.max(1, rows))
            rect(list, cx - half, notch + i - 1, 2 * half + 1, 1, U.C_WHITE)
        end
        return
    end
    local t = math.max(1, S(4))
    rect(list, x0, 0, x1 - x0, notch, U.C_WHITE)
    rect(list, x0, 0, t, bot, U.C_BLACK)
    rect(list, x1 - t, 0, t, bot, U.C_BLACK)
    local rows = bot - notch
    local run = math.max(2, S(9))             -- 斜线每一行的宽度
    for i = 0, rows - 1 do                    -- 两条斜线：从中间的尖往两边的下角去，每行往外挪 1.75（量的），出了竖边就截掉
        local off = math.floor(i * S(7) / 4 + 0.5)
        local lx = cx - S(6) - off
        local lx0 = math.max(x0, lx)
        rect(list, lx0, notch + i, lx + run - lx0, 1, U.C_BLACK)
        local rx = cx - S(2) + off
        rect(list, rx, notch + i, math.min(x1, rx + run) - rx, 1, U.C_BLACK)
    end
end

-- ⊕ / ⊖：实心黑圆 + 白色的十字（minus = 只画一横）
function More:addRound(list, cx, cy, minus)
    local function S(v) return self:S(v) end
    local rr = math.floor(S(39) / 2)
    for dy = -rr, rr do
        local half = math.floor(math.sqrt((rr + 0.5) * (rr + 0.5) - dy * dy))
        rect(list, cx - half, cy + dy, 2 * half + 1, 1, U.C_BLACK)
    end
    local arm, t = math.floor(S(21) / 2), math.max(1, S(5))
    local th = math.floor(t / 2)
    rect(list, cx - arm, cy - th, 2 * arm + 1, t, U.C_WHITE)
    if not minus then
        rect(list, cx - th, cy - arm, t, 2 * arm + 1, U.C_WHITE)
    end
end

function More:buildBookmark(list, hits, own)
    local plugin = self.plugin
    local ui = plugin.ui
    local sw, sh = self.sw, self.sh
    local function S(v) return self:S(v) end
    local u = math.max(1, S(1))

    -- 当前页：有没有书签（readerbookmark.lua:423）、位置号（和页脚是同一个数：plugin:position()）、章节名
    local okm, marked = pcall(function() return ui.bookmark:isPageBookmarked() end)
    marked = okm and marked and true or false
    self.marked = marked
    local okp, pos = pcall(plugin.position, plugin)
    if not okp then pos = nil end
    local doc = ui.document
    local page = pos and pos.page or ui:getCurrentPage()
    local pages = pos and pos.pages or doc:getPageCount()
    local head
    if pos and pos.loc then
        head = string.format("位置 #%d", pos.loc)
    elseif type(page) == "number" then
        head = string.format("第 %d 页", page)
    else
        head = "当前页"
    end
    local chapter = ""
    if type(page) == "number" then
        local okc, t = pcall(function() return ui.toc:getTocTitleByPage(page) end)
        if okc and type(t) == "string" then chapter = t end
    end

    local others = {}
    local oko, res = pcall(self.otherBookmarks, self, page)
    if oko and type(res) == "table" then
        others = res
    else
        logger.warn("KindleUI: bookmark list failed:", res)
    end

    self:addRibbon(list, marked)

    -- 小框
    local bx, by, bw = S(674), S(108), S(1058) - S(674)
    local bt = math.max(2, S(5))
    local head_h, row_h = S(BM_HEAD), S(BM_ROW)
    local n = #others
    while n > 0 and by + head_h + n * row_h + bt > sh - S(20) do n = n - 1 end     -- 屏幕太扁就少列几条
    local bh = head_h + n * row_h + bt
    self.frame = Geom:new{ x = bx, y = by, w = bw, h = bh }
    self.refresh_region = Geom:new{ x = bx, y = 0, w = sw - bx, h = by + bh }      -- 小框 + 上面的图标和尖角
    local n_out = #CORNER_OUT
    for i, d in ipairs(CORNER_OUT) do
        rect(list, bx + S(d), by + (i - 1) * u, bw - 2 * S(d), u, U.C_BLACK)
        rect(list, bx + S(d), by + bh - i * u, bw - 2 * S(d), u, U.C_BLACK)
    end
    rect(list, bx, by + n_out * u, bw, bh - 2 * n_out * u, U.C_BLACK)
    local ix, iy, iw, ih = bx + bt, by + bt, bw - 2 * bt, bh - 2 * bt
    local n_in = #CORNER_IN
    for i, d in ipairs(CORNER_IN) do
        rect(list, ix + S(d), iy + (i - 1) * u, iw - 2 * S(d), u, U.C_WHITE)
        rect(list, ix + S(d), iy + ih - i * u, iw - 2 * S(d), u, U.C_WHITE)
    end
    rect(list, ix, iy + n_in * u, iw, ih - 2 * n_in * u, U.C_WHITE)

    -- 尖角：一行一行画（黑的一段，中间挖白）；y 87–112，最下面几行把上边线断开
    for row = 87, 112 do
        local l = 1009 - math.floor(18 * (row - 88) / 19 + 0.5)
        local r = 1011 + math.floor(14 * (row - 88) / 15 + 0.5)
        if row == 87 then l, r = 1010, 1010 end
        local y, h = S(row), math.max(1, S(row + 1) - S(row))
        rect(list, S(l), y, S(r + 1) - S(l), h, U.C_BLACK)
        rect(list, S(l + 3), y, S(r - 5) - S(l + 3), h, U.C_WHITE)
    end

    -- 当前页那一块：位置号、章节名、⊕（已有书签时是 ⊖）
    local text_w = math.max(S(100), S(955) - S(721))
    self:addText(list, own, head, 33, { max_width = text_w }, S(721), by + S(58))
    if chapter ~= "" then
        self:addText(list, own, chapter, 20, { max_width = text_w }, S(723), by + S(80))
    end
    self:addRound(list, S(990), by + S(59), marked)
    hit(hits, S(940), by, bx + bw - S(940), head_h, "toggle")

    -- 已有的书签
    self.bm_items = {}
    if n > 0 then
        rect(list, ix, by + head_h - math.max(1, S(2)), iw, math.max(1, S(2)), U.C_BLACK)
    end
    for i = 1, n do
        local c = others[i]
        local top = by + head_h + (i - 1) * row_h
        local label = self:bookmarkLabel(c.it, c.page, pages)
        self:addText(list, own, label, 26, { max_width = math.max(S(100), iw - 2 * S(42)) }, S(721), top + S(46))
        if i < n then
            rect(list, S(700), top + row_h - u, bx + bw - bt - S(21) - S(700), u, U.C_LINE)
        end
        self.bm_items[i] = c.it
        hit(hits, bx, top, bw, row_h, "jump", i)
    end
end

-- ---------------------------------------------------------------- 画、关

function More:paintAll(bb, x, y)
    paint_list(bb, x, y, self.list)
end

function More:fail(where, err)
    local plugin = self.plugin
    if self.kind == "bookmark" then
        plugin:bookmarkFailSafe(where, err, self)
    else
        plugin:moreFailSafe(where, err, self)
    end
end

function More:paintTo(bb, x, y)
    local ok, err = pcall(self.paintAll, self, bb, x or 0, y or 0)
    if not ok then
        self:fail("paint", err)
    end
end

-- 关掉我自己。正常走插件的 closeLayer；插件记的不是我或者它没关成，就直接从 UIManager 里关，
-- 保证这个全屏层任何情况下都关得掉（不然它会一直吃掉所有点击）。
-- 菜单：下面的工具栏层也一起收起（原生点菜单外面、点菜单项之后，工具栏都不留）。
function More:closeSelf()
    local plugin = self.plugin
    if plugin and plugin[self.field] == self then
        local ok, err = pcall(plugin.closeLayer, plugin, self.field)
        if not ok then logger.warn("KindleUI: closeLayer failed:", err) end
    end
    if UIManager:isWidgetShown(self) then
        UIManager:close(self, U.refreshType("close"))
    end
    if self.kind ~= "bookmark" and plugin and plugin.bar then
        local ok, err = pcall(plugin.closeBar, plugin)
        if not ok then logger.warn("KindleUI: closeBar failed:", err) end
    end
end

-- ---------------------------------------------------------------- 动作

-- 跳到列表里第 i 条书签。和 KOReader 书签列表点一条时一样：先把当前位置压进返回栈（readerlink.lua:791），
-- 再 ReaderBookmark:gotoBookmark（readerbookmark.lua:505：分页文档发 GotoPage，可重排文档发 GotoXPointer）。
function More:jumpBookmark(i)
    local it = self.bm_items and self.bm_items[i]
    if not (it and it.page) then return end
    local plugin = self.plugin
    local ui = plugin.ui
    local link = ui.link
    self:closeSelf()
    if link then link:addCurrentLocationToStack() end
    ui.bookmark:gotoBookmark(it.page)
end

function More:doHit(h)
    local plugin = self.plugin
    local a = h.action
    if a == "menu" then
        self:closeSelf()                           -- 先收起菜单和工具栏，再做事
        plugin:doMoreAction(h.arg)
    elseif a == "toggle" then                      -- ⊕ / ⊖：给当前页加 / 去书签（和原来点书签图标做的一样）
        self:closeSelf()
        plugin:toggleBookmark()
    elseif a == "jump" then
        self:jumpBookmark(h.arg)
    end
end

-- 这个点是不是落在小框里
function More:inFrame(gpos)
    local r = self.frame
    return gpos.x >= r.x and gpos.x < r.x + r.w and gpos.y >= r.y and gpos.y < r.y + r.h
end

function More:onTapMore(_, ges)
    local ok, err = pcall(function()
        local gpos = ges.pos
        local h = hit_test(self.hits, gpos.x, gpos.y)
        if h then
            self:doHit(h)
        elseif not self:inFrame(gpos) then
            self:closeSelf()                       -- 点外面：关闭（框里的灰色项、空白处：不动）
        end
    end)
    if not ok then
        self:fail("tap", err)
    end
    return true
end

-- 滑动：从小框外面起滑 = 关闭（和工具栏层一样）；框里面的不理
function More:onSwipeMore(_, ges)
    local ok, err = pcall(function()
        if not self:inFrame(ges.pos) then
            self:closeSelf()
        end
    end)
    if not ok then
        self:fail("swipe", err)
    end
    return true
end

-- 返回键（有的话）
function More:onClose()
    local ok, err = pcall(self.closeSelf, self)
    if not ok then self:fail("key", err) end
    return true
end

-- 翻页键（有的话）：关掉并照常翻页（和工具栏层一样）
function More:onKuiMoreNext()
    local ok, err = pcall(function()
        self:closeSelf()
        self.plugin:sendToReader(Event:new("GotoViewRel", 1))
    end)
    if not ok then self:fail("key", err) end
    return true
end

function More:onKuiMorePrev()
    local ok, err = pcall(function()
        self:closeSelf()
        self.plugin:sendToReader(Event:new("GotoViewRel", -1))
    end)
    if not ok then self:fail("key", err) end
    return true
end

-- UIManager:close 时发来；可能来两次，所以做成重复调用无害。不返回 true（别拦住事件）
function More:onCloseWidget()
    free_list(self.widgets)
    self.widgets, self.list, self.hits = {}, {}, {}
    self.bm_items = nil
    local plugin = self.plugin
    if plugin and self.field and plugin[self.field] == self then
        plugin[self.field] = nil
    end
    logger.dbg("KindleUI: more layer closed", self.kind)
end

return More
