-- 仿原生阅读器的"前往"对话框：居中的圆角边框对话框，标题"前往" + ✕，两个页签"目录 | 笔记"。（Claude，kindleui）
-- 写法和 kindleui_bar.lua 一样：全屏的 InputContainer（这样点对话框外面也收得到），自己只画对话框那一块；
-- 所有位置在 build() 里一次算好存成"显示清单"，paintTo 只是照清单画。build() 在显示之前由插件用 pcall 调，
-- 出错由插件退回 KOReader 自己的目录（ShowToc）。所有事件处理都包 pcall，出错调 plugin:gotoFailSafe。
-- 下面的数字都是在 1072×1448 的原生截图 C0.png（目录）/ C1.png（笔记）上量的设备像素，S() 按屏幕宽度等比缩放：
--   外框：x 75–995、y 56–1391，黑边 5，外圆角约 9（顶上九行各缩进 8 6 4 3 2 2 1 1 0）。
--   标题栏 y 61–155："前往" 41 粗、左 111、基线 121；✕ 30×30、中心 (938,108)、笔画 6。下面的线 y 156–159（4）。
--   页签 y 160–243：字 37、基线 213、中心 x 308 / 762；当前页签粗体、下面不画线；另一个页签带 2 像素的侧线和底线（y 242–243）。
--   目录页：固定两行"开始"（基线 313）、"页码或位置 ▶"（基线 431，三角 21×21 在 928–948 × 410–430），
--     之间的细线 y 360–361（x 108–962）；粗线 y 478–481（整宽）；下面是目录，每行 113（字 37、基线 = 行顶 + 65、
--     左 125、数字右对齐到 923），行间细线 2 像素（x 108–940）；一屏 8 行。
--   滚动条：细轨 x 965–966，滑块 x 962–969（8 宽）。
--   笔记页：子页签一行"我的 | 热门 | 公开"（28、基线 294；我的 = 粗，另两个灰），线 y 317–318，"我的"下面有个朝下的小尖角；
--     每条：标题"位置 #N · 章节名" 31 粗、基线 = 条顶 + 41；划线文字 33、行距 36、从条顶 + 66 开始、最多三行、灰底。
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Loc = require("kindleui_loc")
local U = require("kindleui_util")
local Screen = Device.screen

local Goto = InputContainer:extend{
    name = "KindleUIGoto",
    plugin = nil,            -- 必填：kindleui 插件实例
    covers_footer = true,
    tab = "toc",             -- "toc" / "notes"
    toc_first = nil,         -- 目录这一屏第一行是第几条（nil = 还没定：第一次排的时候让当前章节落在第三行）
    note_first = 1,          -- 笔记这一屏第一条
}

-- 划线文字的灰底：原生是 #AA / #BB 交错的抖动，取 #BB（bookmapwidget.lua:257 也用这个常量）
local C_HL = Blitbuffer.COLOR_GRAY_B or Blitbuffer.COLOR_LIGHT_GRAY or U.C_LINE

-- 外框圆角：最上（下）面几行各自往里缩多少（量出来的）；里面白底的四个角同理
local CORNER_OUT = { 8, 6, 4, 3, 2, 2, 1, 1 }
local CORNER_IN = { 4, 2, 1, 1 }

local NOTE_LINES = 3         -- 划线文字最多画几行
local NOTE_PITCH = 209       -- 笔记一条占多高（标题 66 + 三行 108 + 留白 35）
local TOC_PITCH = 113        -- 目录一行多高（含 2 像素的线）

-- ---------------------------------------------------------------- 显示清单（和 kindleui_bar.lua 里的一样）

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

-- 一条斜线：用边长 t 的小方块一步一步挪出来（✕ 和小尖角用）
local function stroke(list, x0, y0, x1, y1, t)
    local n = math.max(math.abs(x1 - x0), math.abs(y1 - y0), 1)
    for i = 0, n do
        local x = x0 + math.floor((x1 - x0) * i / n + 0.5)
        local y = y0 + math.floor((y1 - y0) * i / n + 0.5)
        rect(list, x, y, t, t, U.C_BLACK)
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

-- 把一段文字拆成一个个 UTF-8 字符（换行、制表符先换成空格）
local function utf8_chars(s)
    local res = {}
    s = tostring(s or ""):gsub("[\r\n\t]+", " ")
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        res[#res + 1] = ch
    end
    return res
end

function Goto:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.sw, self.sh = sw, sh
    self.k = sw / U.BASE_W
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.list, self.hits, self.widgets = {}, {}, {}
    self.loc_cache, self.note_cache = {}, {}
    self.frame = Geom:new{ x = 0, y = 0, w = sw, h = sh }       -- build() 里换成对话框的外框
    self.ges_events.TapGoto = { GestureRange:new{ ges = "tap", range = self.dimen } }
    self.ges_events.SwipeGoto = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    if Device:hasKeys() then
        local group = Device.input and Device.input.group
        if group and group.Back and group.PgFwd and group.PgBack then
            self.key_events.Close = { { group.Back } }
            self.key_events.KuiGotoNext = { { group.PgFwd } }
            self.key_events.KuiGotoPrev = { { group.PgBack } }
        end
    end
end

function Goto:S(v)
    return math.floor(v * self.k + 0.5)
end

-- 往清单里加一行文字。anchor："left" / "right" / "center"，ax 是对应的横坐标，baseline 是基线的纵坐标。返回 左边缘, 宽度
function Goto:addText(list, owner, str, px, opts, anchor, ax, baseline)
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

-- ---------------------------------------------------------------- 原生位置号

-- 一段正文 → 原生"位置 #N"。办法和 kindleui_loc.lua 的 locate() 慢路一样（那个文件不改，这里只用它公开的
-- rawML() / kindlePos()）：kp.page_snippets(文字) 取每行开头的片段，kp.find_pos(raw, 片段, 预期进度) 在全书原始正文里找
--（kindlesync.koplugin/kindlepos.lua:140、157：返回 原生位置, 出现次数）；只有一处就用，有多处时离预期进度超过 5% 的不敢用。
-- 对不上就按页码比例估（和 kindleui_loc.lua current() 的退路一样）。没有原始正文（不是 AZW3、kindlesync 没装）返回 nil。
-- 返回 位置号, 是否估的
function Goto:nativeLoc(text, page, pages, to_heading)
    local plugin = self.plugin
    local loc = plugin.loc
    if not (loc and plugin.ui and plugin.ui.rolling) then return nil end
    if type(page) ~= "number" or type(pages) ~= "number" or pages < 1 then return nil end
    local raw = Loc.rawML(loc)                 -- = loc:rawML()（写成这样只是为了让检查脚本认得出是 kindleui_loc.lua 的方法）
    if not raw then return nil end
    local kp = Loc.kindlePos(loc)
    if not kp then return nil end
    local shift = kp.SHIFT or 16
    local expected = math.max(0, math.min(1, (page - 1) / pages))
    local pos
    if type(text) == "string" and text ~= "" then
        local snippets = kp.page_snippets(text)
        if type(snippets) == "table" then
            for _, c in ipairs(snippets) do
                local p, n = kp.find_pos(raw, c.text, expected)
                if p and p >= 0 and (n == 1 or math.abs((p + shift) / #raw - expected) < 0.05) then
                    pos = p
                    break
                end
            end
        end
    end
    -- 目录条目：原生显示的是"标题那个标签开头"的位置（步骤 616 在真书上对过 8 个章节，逐个相同），
    -- 而上面找到的是标题后面第一段够长的正文，会大 2–3。往回找最近的一个 <h1>…<h6> 标签（3000 字节以内），用它的位置。
    if pos and to_heading then
        local stop = pos + shift + 1
        local from = math.max(1, stop - 3000)
        local seg = raw:sub(from, stop)
        local last
        for at in string.gmatch(seg, "()<h[1-6][%s>]") do last = at end
        if last then pos = math.max(0, from + last - 2 - shift) end
    end
    local estimated = false
    if not pos then
        pos = math.max(0, math.floor(expected * #raw) - shift)
        estimated = true
    end
    local total = math.floor(#raw / Loc.LOC_BYTES) + 1
    return math.min(total, math.floor(pos / Loc.LOC_BYTES) + 1), estimated
end

-- 目录条目开头那一页的文字：从条目的 xpointer 到下一页开头（credocument.lua:888 getPageXPointer、
-- :977 getTextFromXPointers；第三个参数不给 = 不画选区）。取不到返回 nil
function Goto:tocText(it, pages)
    local plugin = self.plugin
    local doc = plugin.ui.document
    if not (it.xpointer and doc.getPageXPointer and doc.getTextFromXPointers) then return nil end
    if type(it.page) == "number" and it.page < pages then
        local nxt = doc:getPageXPointer(it.page + 1)
        if nxt then
            local t = doc:getTextFromXPointers(it.xpointer, nxt)
            if type(t) == "string" and t ~= "" then return t end
        end
    end
    if doc.getTextFromXPointer then
        local t = doc:getTextFromXPointer(it.xpointer)
        if type(t) == "string" and t ~= "" then return t end
    end
    return nil
end

-- 第 i 条目录右边显示的数字（只给这一屏看得见的条目算，算过的记着）
function Goto:tocNumber(i, it, pages)
    local c = self.loc_cache[i]
    if c ~= nil then return c end
    local label
    local ok, n = pcall(function()
        local okt, text = pcall(self.tocText, self, it, pages)
        return (self:nativeLoc(okt and text or nil, it.page, pages, true))
    end)
    if ok and type(n) == "number" then
        label = tostring(n)
    else
        if not ok then logger.warn("KindleUI: goto: toc location failed:", n) end
        label = type(it.page) == "number" and tostring(it.page) or ""     -- 换不出来：KOReader 页码
    end
    self.loc_cache[i] = label
    return label
end

-- ---------------------------------------------------------------- 排版

function Goto:build()
    free_list(self.widgets)
    local list, hits, own = {}, {}, {}
    self.list, self.hits, self.widgets = list, hits, own
    self.scroll = nil
    local sw, sh = self.sw, self.sh
    local function S(v) return self:S(v) end
    local u = math.max(1, S(1))

    -- 外框（屏幕比 1072×1448 更扁时把高度压到屏幕里）
    local fx, fy, fw = S(75), S(56), S(996) - S(75)
    local fh = math.min(S(1392) - S(56), sh - fy - S(20))
    local bt = math.max(2, S(5))
    self.frame = Geom:new{ x = fx, y = fy, w = fw, h = fh }
    local n_out = #CORNER_OUT
    for i, d in ipairs(CORNER_OUT) do                  -- 黑边：上下各几行缩进的，中间一整块
        rect(list, fx + S(d), fy + (i - 1) * u, fw - 2 * S(d), u, U.C_BLACK)
        rect(list, fx + S(d), fy + fh - i * u, fw - 2 * S(d), u, U.C_BLACK)
    end
    rect(list, fx, fy + n_out * u, fw, fh - 2 * n_out * u, U.C_BLACK)
    local ix, iy, iw, ih = fx + bt, fy + bt, fw - 2 * bt, fh - 2 * bt
    local n_in = #CORNER_IN
    for i, d in ipairs(CORNER_IN) do                   -- 白底
        rect(list, ix + S(d), iy + (i - 1) * u, iw - 2 * S(d), u, U.C_WHITE)
        rect(list, ix + S(d), iy + ih - i * u, iw - 2 * S(d), u, U.C_WHITE)
    end
    rect(list, ix, iy + n_in * u, iw, ih - 2 * n_in * u, U.C_WHITE)
    self.inner = { x = ix, y = iy, w = iw, h = ih }

    -- 标题栏
    self:addText(list, own, "前往", 41, { bold = true }, "left", S(111), S(121))
    local pen = math.max(2, S(6))
    stroke(list, S(923), S(93), S(923) + S(24), S(93) + S(24), pen)
    stroke(list, S(923) + S(24), S(93), S(923), S(93) + S(24), pen)
    hit(hits, S(860), iy, ix + iw - S(860), S(156) - iy, "close")
    rect(list, ix, S(156), iw, math.max(1, S(4)), U.C_BLACK)

    -- 两个页签：当前的粗体、下面敞开；另一个带侧线和底线
    local ty, tb = S(160), S(244)
    local line = math.max(1, S(2))
    local notes = self.tab == "notes"
    self:addText(list, own, "目录", 37, { bold = not notes }, "center", S(308), S(213))
    self:addText(list, own, "笔记", 37, { bold = notes }, "center", S(762), S(213))
    if notes then
        rect(list, S(535), ty, line, tb - ty, U.C_BLACK)
        rect(list, ix, tb - line, S(537) - ix, line, U.C_BLACK)
    else
        rect(list, S(533), ty, line, tb - ty, U.C_BLACK)
        rect(list, S(533), tb - line, ix + iw - S(533), line, U.C_BLACK)
    end
    hit(hits, ix, ty, S(535) - ix, tb - ty, "tab", "toc")
    hit(hits, S(535), ty, ix + iw - S(535), tb - ty, "tab", "notes")

    if notes then
        self:buildNotes(list, hits, own)
    else
        self:buildToc(list, hits, own)
    end
end

-- 右侧滚动条：细轨 + 滑块（first = 这一屏第一条，rows = 一屏几条，total = 一共几条）；并登记上半 / 下半的点击区
function Goto:addScrollbar(list, hits, top, bottom, first, rows, total)
    local function S(v) return self:S(v) end
    local h = bottom - top
    if h <= 0 then return end
    rect(list, S(965), top, math.max(1, S(2)), h, U.C_BLACK)
    if total > rows and total > 0 then
        local th = math.max(S(40), math.floor(h * rows / total + 0.5))
        local ty = top + math.floor((h - th) * (first - 1) / math.max(1, total - rows) + 0.5)
        rect(list, S(962), ty, math.max(2, S(8)), th, U.C_BLACK)
    end
    local b = self.inner
    local sx = S(941)
    local half = math.floor(h / 2)
    hit(hits, sx, top, b.x + b.w - sx, half, "page", -1)
    hit(hits, sx, top + half, b.x + b.w - sx, h - half, "page", 1)
    self.scroll = { rows = rows, total = total }
end

function Goto:buildToc(list, hits, own)
    local plugin = self.plugin
    local ui = plugin.ui
    local function S(v) return self:S(v) end
    local b = self.inner
    local line = math.max(1, S(2))
    local bottom = b.y + b.h

    -- 固定的两行
    self:addText(list, own, "开始", 37, nil, "left", S(125), S(313))
    hit(hits, b.x, S(244), b.w, S(361) - S(244), "begin")
    rect(list, S(108), S(360), S(963) - S(108), line, U.C_BLACK)
    self:addText(list, own, "页码或位置", 37, nil, "left", S(125), S(431))
    local tx, tyy, tn = S(928), S(410), S(21)                  -- ▶：一行一行画出来的实心三角
    local mid = math.floor(tn / 2)
    for i = 0, tn - 1 do
        local w = math.floor((mid - math.abs(i - mid)) * tn / math.max(1, mid) + 0.5)
        rect(list, tx, tyy + i, math.max(1, w), 1, U.C_BLACK)
    end
    hit(hits, b.x, S(362), b.w, S(478) - S(362), "pageno")
    rect(list, b.x, S(478), b.w, math.max(1, S(4)), U.C_BLACK)

    -- 目录（readertoc.lua:159 fillToc → self.toc：每条有 title / page / depth / xpointer）
    local top = S(482)
    local pitch = S(TOC_PITCH)
    local rows = math.max(1, math.floor((bottom - top) / pitch))
    ui.toc:fillToc()
    local toc = ui.toc.toc
    if type(toc) ~= "table" then toc = {} end
    local total = #toc
    local okp, pos = pcall(plugin.position, plugin)          -- 顺带保证 plugin.loc 已经建好
    if not okp then pos = nil end
    local page = pos and pos.page or ui:getCurrentPage()
    local doc = ui.document
    local pages = pos and pos.pages or doc:getPageCount()
    local cur
    if total > 0 and type(page) == "number" then
        cur = ui.toc:getTocIndexByPage(page)                    -- readertoc.lua:382：当前页所在的那一条
    end
    local max_first = math.max(1, total - rows + 1)
    if not self.toc_first then
        self.toc_first = (cur or 1) - 2                         -- 第一次：当前章节落在第三行（和原生截图一样）
    end
    self.toc_first = math.max(1, math.min(max_first, self.toc_first))
    local first = self.toc_first
    self.toc_items = toc
    for r = 1, rows do
        local i = first + r - 1
        local it = toc[i]
        if not it then break end
        local y = top + (r - 1) * pitch
        local bold = (i == cur)
        local num = self:tocNumber(i, it, pages)
        local nleft = S(923)
        if num ~= "" then
            nleft = self:addText(list, own, num, 37, { bold = bold }, "right", S(923), y + S(65))
        end
        local depth = type(it.depth) == "number" and it.depth or 1
        local left = S(125) + math.max(0, math.min(4, depth - 1)) * S(36)
        self:addText(list, own, it.title or "", 37, { bold = bold, max_width = math.max(S(100), nleft - S(30) - left) },
            "left", left, y + S(65))
        if r < rows and toc[i + 1] then
            rect(list, S(108), y + pitch - line, S(941) - S(108), line, U.C_BLACK)
        end
        hit(hits, b.x, y, S(941) - b.x, pitch, "toc", i)
    end
    self:addScrollbar(list, hits, top, bottom, first, rows, total)
end

-- 把划线文字排成最多 NOTE_LINES 行：按"汉字一个字宽、其余半个字宽"估每行放得下多少字（不量每个字，省事也够用），
-- 最后一行把剩下的全给 TextWidget，放不下它自己截断加省略号。返回每行的字符串
local function wrap_lines(text, px, max_w, max_lines)
    local chars = utf8_chars(text)
    local lines, i, n = {}, 1, #chars
    while i <= n and #lines < max_lines do
        if #lines == max_lines - 1 then
            local j = math.min(n, i + 80)                       -- 最后一行：最多再给 80 个字，让控件自己截
            lines[#lines + 1] = table.concat(chars, "", i, j) .. (j < n and "…" or "")
            break
        end
        local w, j = 0, i
        while j <= n do
            local cw = #chars[j] > 1 and px or px * 0.55
            if w + cw > max_w then break end
            w = w + cw
            j = j + 1
        end
        if j == i then j = i + 1 end
        lines[#lines + 1] = table.concat(chars, "", i, j - 1)
        i = j
    end
    return lines
end

-- 第 i 条标注的标题："位置 #N · 章节名"（换不出位置号时"第 P 页 · 章节名"）
function Goto:noteHeader(i, it, pages)
    local c = self.note_cache[i]
    if c then return c end
    local plugin = self.plugin
    local ui = plugin.ui
    local page = it.pageno
    if type(it.page) == "number" then
        page = it.page
    elseif type(it.page) == "string" and ui.rolling then
        local okp, p = pcall(function() local doc = ui.document; return doc:getPageFromXPointer(it.page) end)   -- credocument.lua:900
        if okp and type(p) == "number" then page = p end
    end
    local head
    if type(page) == "number" then
        local ok, n = pcall(function() return (self:nativeLoc(it.text, page, pages)) end)
        if ok and type(n) == "number" then
            head = string.format("位置 #%d", n)
        else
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
    head = head or ""
    self.note_cache[i] = head
    return head
end

function Goto:buildNotes(list, hits, own)
    local plugin = self.plugin
    local ui = plugin.ui
    local function S(v) return self:S(v) end
    local b = self.inner
    local line = math.max(1, S(2))
    local bottom = b.y + b.h

    -- 子页签：只有"我的"可用，另两个画成灰的、不可点
    self:addText(list, own, "我的", 28, { bold = true }, "left", S(123), S(294))
    rect(list, S(202), S(270), math.max(1, S(3)), S(27), U.C_BLACK)
    self:addText(list, own, "热门", 28, { color = U.C_LINE }, "left", S(230), S(294))
    rect(list, S(308), S(270), math.max(1, S(3)), S(27), U.C_BLACK)
    self:addText(list, own, "公开", 28, { color = U.C_LINE }, "left", S(336), S(294))
    rect(list, b.x, S(317), b.w, line, U.C_BLACK)
    rect(list, S(110), S(317), S(150) - S(110), line, U.C_WHITE)            -- 线在"我的"下面断开，画一个朝下的小尖角
    local pen = math.max(1, S(3))
    stroke(list, S(107), S(317), S(127), S(337), pen)
    stroke(list, S(150), S(317), S(130), S(337), pen)

    -- 标注（readerannotation.lua:66–83：datetime / drawer / text / note / chapter / pageno / page / pos0 / pos1；
    -- 已经按在书里的先后排好。没有 drawer 的是页书签）
    local top = S(339)
    local pitch = S(NOTE_PITCH)
    local rows = math.max(1, math.floor((bottom - top) / pitch))
    local items = ui.annotation and ui.annotation.annotations
    if type(items) ~= "table" then items = {} end
    local total = #items
    self.note_items = items
    local max_first = math.max(1, total - rows + 1)
    -- 第一次打开笔记页：像原生那样停在"当前位置之前最近的一条"（它排在第一行，哪怕下面不满一屏）
    if not self.note_anchored then
        self.note_anchored = true
        local okc, curpage = pcall(function() return ui:getCurrentPage() end)
        if okc and type(curpage) == "number" then
            local at
            for i = 1, total do
                local it = items[i]
                local pn = type(it) == "table" and it.pageno or nil
                if type(pn) == "number" and pn <= curpage then at = i end
            end
            if at then self.note_first = at end
        end
    end
    self.note_first = math.max(1, math.min(math.max(1, total), self.note_first or 1))
    local first = self.note_first
    local okp, pos = pcall(plugin.position, plugin)
    if not okp then pos = nil end
    local doc = ui.document
    local pages = pos and pos.pages or doc:getPageCount()
    local max_w = S(913) - S(123)
    if total == 0 then
        self:addText(list, own, "这本书还没有笔记或标注", 33, { color = U.C_LINE }, "left", S(123), top + S(71))
    end
    for r = 1, rows do
        local i = first + r - 1
        local it = items[i]
        if not it then break end
        local y = top + (r - 1) * pitch
        self:addText(list, own, self:noteHeader(i, it, pages), 31, { bold = true, max_width = max_w }, "left", S(123), y + S(41))
        local text = it.text
        local marked = it.drawer ~= nil
        if type(text) ~= "string" or text == "" then
            text, marked = "（书签）", false
        end
        local lines = wrap_lines(text, S(33), max_w, NOTE_LINES)
        local has_note = type(it.note) == "string" and it.note ~= ""
        if has_note and #lines == NOTE_LINES then                          -- 有笔记：让出最后一行给它
            lines[NOTE_LINES] = nil
            lines[NOTE_LINES - 1] = lines[NOTE_LINES - 1] .. "…"
        end
        local ly = y + S(66)
        local lh = S(36)
        for _, l in ipairs(lines) do
            local tw = U.text(l, 33, { max_width = max_w })
            own[#own + 1] = tw
            if marked then
                rect(list, S(122), ly, tw:getSize().w + S(2), lh, C_HL)
            end
            list[#list + 1] = { widget = tw, x = S(123), y = ly + S(30) - tw:getBaseline() }
            ly = ly + lh
        end
        if has_note then
            local nc = utf8_chars(it.note)
            local note = table.concat(nc, "", 1, math.min(80, #nc))
            self:addText(list, own, "笔记：" .. note, 33, { max_width = max_w }, "left", S(123), ly + S(30))
        end
        if r < rows and items[i + 1] then
            rect(list, S(108), y + pitch - line, S(941) - S(108), line, U.C_LINE)
        end
        hit(hits, b.x, y, S(941) - b.x, pitch, "note", i)
    end
    self:addScrollbar(list, hits, top, bottom, first, rows, total)
end

-- ---------------------------------------------------------------- 画、刷新

function Goto:paintAll(bb, x, y)
    paint_list(bb, x, y, self.list)
end

function Goto:paintTo(bb, x, y)
    local ok, err = pcall(self.paintAll, self, bb, x or 0, y or 0)
    if not ok then
        self.plugin:gotoFailSafe("paint", err, self)
    end
end

-- 重排并只刷新对话框那一块（翻一屏、换页签之后）
function Goto:rebuild()
    self:build()
    local r = self.frame
    UIManager:setDirty(self, U.refreshType("panel"), Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h })
end

-- 翻一屏：dir = 1 往后、-1 往前；到头了就不动
function Goto:turn(dir)
    local r = self.scroll
    if not r or r.total <= r.rows then return end
    local key = self.tab == "notes" and "note_first" or "toc_first"
    local max_first = math.max(1, r.total - r.rows + 1)
    local cur = self[key] or 1
    local want = math.max(1, math.min(max_first, cur + dir * r.rows))
    if want == cur then return end
    self[key] = want
    self:rebuild()
end

-- ---------------------------------------------------------------- 动作

-- 关掉我自己。正常走插件的 closeGoto；插件记的不是我或者它没关成，就直接从 UIManager 里关，
-- 保证这个全屏层任何情况下都关得掉（不然它会一直吃掉所有点击）。
function Goto:closeSelf()
    local plugin = self.plugin
    if plugin and plugin.goto_dlg == self then
        local ok, err = pcall(plugin.closeGoto, plugin)
        if not ok then logger.warn("KindleUI: closeGoto failed:", err) end
    end
    if UIManager:isWidgetShown(self) then
        UIManager:close(self, U.refreshType("close"))
    end
end

-- 跳到第 i 条目录。和 KOReader 自己的目录点一条时做的一样（readertoc.lua:984–990）：
-- 先把当前位置压进返回栈（readerlink.lua:791），有 xpointer 发 GotoXPointer(xp, xp)（readerrolling.lua:772，
-- 第二个参数 = 在那一行旁边画个小标记），没有就发 GotoPage(page)（readerrolling.lua:756）。
function Goto:jumpToc(i)
    local it = self.toc_items and self.toc_items[i]
    if not it then return end
    local plugin = self.plugin
    local link = plugin.ui.link
    self:closeSelf()
    if link then link:addCurrentLocationToStack() end
    if it.xpointer then
        plugin:sendToReader(Event:new("GotoXPointer", it.xpointer, it.xpointer))
    elseif it.page then
        plugin:sendToReader(Event:new("GotoPage", it.page))
    end
end

-- 跳到第 i 条标注。和 ReaderBookmark:gotoBookmark（readerbookmark.lua:505）一样：
-- 分页文档（PDF）发 GotoPage(页码)；可重排的文档发 GotoXPointer(it.page, 标记位置)——it.page 就是划线开头的 xpointer。
function Goto:jumpNote(i)
    local it = self.note_items and self.note_items[i]
    if not (it and it.page) then return end
    local plugin = self.plugin
    local ui = plugin.ui
    local link = ui.link
    self:closeSelf()
    if link then link:addCurrentLocationToStack() end
    if ui.paging or type(it.page) == "number" then
        plugin:sendToReader(Event:new("GotoPage", it.page))
    else
        local marker = type(it.pos0) == "string" and it.pos0 or it.page
        plugin:sendToReader(Event:new("GotoXPointer", it.page, marker))
    end
end

function Goto:doHit(h)
    local plugin = self.plugin
    local a = h.action
    if a == "close" then
        self:closeSelf()
    elseif a == "tab" then
        if h.arg ~= self.tab then
            self.tab = h.arg
            self:rebuild()
        end
    elseif a == "page" then
        self:turn(h.arg)
    elseif a == "begin" then                       -- 全书开头：readergoto.lua:200 onGoToBeginning（它自己会压返回栈）
        self:closeSelf()
        plugin:sendToReader(Event:new("GoToBeginning"))
    elseif a == "pageno" then                      -- KOReader 自己的"跳到页码"输入框：readergoto.lua:33 onShowGotoDialog
        self:closeSelf()
        plugin:sendToReader(Event:new("ShowGotoDialog"))
    elseif a == "toc" then
        self:jumpToc(h.arg)
    elseif a == "note" then
        self:jumpNote(h.arg)
    end
end

-- 这个点是不是落在对话框里
function Goto:inFrame(gpos)
    local r = self.frame
    return gpos.x >= r.x and gpos.x < r.x + r.w and gpos.y >= r.y and gpos.y < r.y + r.h
end

function Goto:onTapGoto(_, ges)
    local ok, err = pcall(function()
        local gpos = ges.pos
        local h = hit_test(self.hits, gpos.x, gpos.y)
        if h then
            self:doHit(h)
        elseif not self:inFrame(gpos) then
            self:closeSelf()                       -- 点对话框外面：关闭
        end
    end)
    if not ok then
        self.plugin:gotoFailSafe("tap", err, self)
    end
    return true
end

-- 上下滑翻一屏（swipe 事件：pos = 起点，direction = north / south / …，gesturedetector.lua:927–939）；
-- 从对话框外面起滑 = 关闭（和工具栏层一样）
function Goto:onSwipeGoto(_, ges)
    local ok, err = pcall(function()
        if not self:inFrame(ges.pos) then
            self:closeSelf()
            return
        end
        local d = ges.direction
        if d == "north" then
            self:turn(1)
        elseif d == "south" then
            self:turn(-1)
        end
    end)
    if not ok then
        self.plugin:gotoFailSafe("swipe", err, self)
    end
    return true
end

-- 返回键（有的话）
function Goto:onClose()
    self:closeSelf()
    return true
end

-- 翻页键（有的话）：翻一屏
function Goto:onKuiGotoNext()
    local ok, err = pcall(self.turn, self, 1)
    if not ok then self.plugin:gotoFailSafe("key", err, self) end
    return true
end

function Goto:onKuiGotoPrev()
    local ok, err = pcall(self.turn, self, -1)
    if not ok then self.plugin:gotoFailSafe("key", err, self) end
    return true
end

-- UIManager:close 时发来；可能来两次，所以做成重复调用无害。不返回 true（别拦住事件）
function Goto:onCloseWidget()
    free_list(self.widgets)
    self.widgets, self.list, self.hits = {}, {}, {}
    self.toc_items, self.note_items, self.scroll = nil, nil, nil
    local plugin = self.plugin
    if plugin and plugin.goto_dlg == self then
        plugin.goto_dlg = nil
    end
    logger.dbg("KindleUI: goto dialog closed")
end

return Goto
