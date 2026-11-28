-- 把 KOReader 的当前页换成原生阅读器的"位置 #N"。（Claude，kindleui 第一版）
-- 依据（kindlesync 插件、步骤 593 / 611）：原生位置 = 全书原始正文（raw.ml）里的字节偏移 − 16；
-- 原生界面上的"位置 #N" = 原生位置 ÷ 150 取整 + 1；总位置数 ≈ 原始正文长度 ÷ 150 + 1。
-- 只有 azwreader 插件打开的 AZW3 才有 raw.ml；别的书、或者 kindlesync 插件没装时，只给页码。
-- 这里的函数都可能出错（文档接口、文件），调用方一律用 pcall 包着。
local logger = require("logger")

local M = {}
M.__index = M

M.LOC_BYTES = 150
M.WINDOW = 32768        -- 快路：在上次对上的位置前后这么多字节里找

function M.new(ui)
    return setmetatable({ ui = ui }, M)
end

-- 全书原始正文；试过一次没有就记 false，不再读盘
function M:rawML()
    if self.raw ~= nil then return self.raw or nil end
    self.raw = false
    local doc = self.ui and self.ui.document
    local info = doc and doc._azw_info
    local html = info and info.html_path
    local dir = type(html) == "string" and html:match("^(.*)/book%.html$")
    if not dir then return nil end
    local f = io.open(dir .. "/raw.ml", "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    if type(data) == "string" and #data > 0 then self.raw = data end
    return self.raw or nil
end

-- kindlesync 插件里的 kindlepos 模块（KOReader 把所有启用的插件目录都加进了 package.path；
-- 但那是在所有插件的 main.lua 执行完之后，所以只能用到的时候再 require）
function M:kindlePos()
    if self.kp == nil then
        local ok, kp = pcall(require, "kindlepos")
        if ok and type(kp) == "table" and type(kp.page_snippets) == "function" and type(kp.find_pos) == "function" then
            self.kp = kp
        else
            self.kp = false
            logger.info("KindleUI: kindlepos not available, footer shows page numbers")
        end
    end
    return self.kp or nil
end

-- 当前这一页的文字（和 kindlesync 写回原生位置时的取法一样；不画选区，所以不用清选区）
function M:pageText(page, pages)
    local doc = self.ui.document
    if not (doc.getXPointer and doc.getPageXPointer and doc.getTextFromXPointers) then return nil end
    local top = doc:getXPointer()
    if not top then return nil end
    local text
    if page < pages then
        local nxt = doc:getPageXPointer(page + 1)
        if nxt then
            local t = doc:getTextFromXPointers(top, nxt)
            if type(t) == "string" and t ~= "" then text = t end
        end
    end
    if not text and doc.getTextFromXPointer then
        local t = doc:getTextFromXPointer(top)
        if type(t) == "string" and t ~= "" then text = t end
    end
    return text
end

-- 在 center 前后 window 字节里找 text，返回离 center 最近的那一处（Lua 下标），找不到返回 nil
local function nearest(raw, text, center, window)
    local from = math.max(1, math.floor(center - window))
    local limit = center + window
    local best, best_d
    local n = 0
    while n < 50 do
        local a = raw:find(text, from, true)
        if not a or a > limit then break end
        local d = math.abs(a - center)
        if not best or d < best_d then best, best_d = a, d end
        from = a + 1
        n = n + 1
    end
    return best
end

-- 返回这一页某一行开头在 raw 里的 Lua 下标（从 1 数），对不上返回 nil
function M:locate(raw, kp, page, pages)
    local text = self:pageText(page, pages)
    if not text then return nil end
    local snippets = kp.page_snippets(text)
    if type(snippets) ~= "table" or #snippets == 0 then return nil end
    local per_page = #raw / pages
    -- 快路：刚对上过附近的页，就只在那附近找（翻一页只扫几千字节）
    if self.last_idx and self.last_pages == pages and math.abs(page - self.last_page) <= 3 then
        local center = self.last_idx + (page - self.last_page) * per_page
        local window = math.max(M.WINDOW, per_page * 6)
        for _, c in ipairs(snippets) do
            local a = nearest(raw, c.text, center, window)
            if a then return a end
        end
    end
    -- 慢路：全书找。规则和 kindlesync 一样：只有一处就用；有多处时离预期进度超过 5% 的不敢用
    local shift = kp.SHIFT or 16
    local expected = (page - 1) / pages
    for _, c in ipairs(snippets) do
        local p, n = kp.find_pos(raw, c.text, expected)
        if p and p >= 0 and (n == 1 or math.abs((p + shift) / #raw - expected) < 0.05) then
            return p + shift + 1
        end
    end
    return nil
end

-- 当前页的位置信息：{ page, pages, loc, total, pct, estimated }；loc / total 拿不到时是 nil。
-- 同一页只算一次（翻页、重排之后才重算）。
function M:current()
    local ui = self.ui
    local doc = ui and ui.document
    if not doc then return nil end
    local page, pages = ui:getCurrentPage(), doc:getPageCount()
    if type(page) ~= "number" or type(pages) ~= "number" or pages < 1 then return nil end
    if self.c_page == page and self.c_pages == pages and self.c_res then return self.c_res end

    local res = { page = page, pages = pages }
    res.pct = math.max(0, math.min(100, math.floor(page / pages * 100 + 0.5)))
    local raw = ui.rolling and self:rawML()
    local kp = raw and self:kindlePos()
    if raw and kp then
        local shift = kp.SHIFT or 16
        local ok, idx = pcall(self.locate, self, raw, kp, page, pages)
        if not ok then
            logger.warn("KindleUI: locate failed:", idx)
            idx = nil
        end
        if idx then
            self.last_idx, self.last_page, self.last_pages = idx, page, pages
        else
            -- 这一页对不上（整页是图、文字太短）：按上次对上的位置推算，没有就按页码比例估
            if self.last_idx and self.last_pages == pages then
                idx = self.last_idx + (page - self.last_page) * (#raw / pages)
            else
                idx = (page - 1) / pages * #raw + 1
            end
            idx = math.max(1, math.min(#raw, math.floor(idx)))
            res.estimated = true
        end
        local pos = math.max(0, idx - 1 - shift)
        res.total = math.floor(#raw / M.LOC_BYTES) + 1
        res.loc = math.min(res.total, math.floor(pos / M.LOC_BYTES) + 1)
        -- 原生的百分比：截图里 位置 9/2099 显示 1%，所以是向上取整（只有这一个样本，见说明）
        -- 四舍五入、最少 1%：和原生对过四个点（#9/2099→1%，#1505/4307→35%，#1996/4307→46%，#2001/4773→42%）；原来用的向上取整会多 1
        res.pct = math.max(1, math.min(100, math.floor(res.loc / res.total * 100 + 0.5)))
    end
    self.c_page, self.c_pages, self.c_res = page, pages, res
    return res
end

function M:reset()
    self.c_page, self.c_pages, self.c_res = nil, nil, nil
end

return M
