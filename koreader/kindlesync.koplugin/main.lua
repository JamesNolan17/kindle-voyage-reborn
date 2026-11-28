-- Kindle 原生阅读器 → KOReader 的进度接续（Claude，步骤 611）。
-- 在 KOReader 里打开一本 AZW3 时：读原生阅读器给这本书记的"最后读到的位置"（<书名>.sdr/*.azw3f，只读），
-- 如果原生那边在 KOReader 上次读这本书之后又往下读过，就跳到那个位置（跳之前把当前位置压进"返回上一位置"的栈，可以退回去）。
-- 只读原生的文件，从不写它们。对位办法：把原生位置换成一小段正文（kindlepos.lua），在 KOReader 的文档里全文查找。
local Event = require("ui/event")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local KindlePos = require("kindlepos")
local Krds = require("krds")

local KindleSync = WidgetContainer:extend{
    name = "kindlesync",
    is_doc_only = false,       -- 书架页也要加载：下面注册的排序方式是给书架用的
}
KindleSync.VERSION = 1     -- 对位算法变了就加一：之前没对上的划线会重试
local OPEN_REQ = "/tmp/kindlesync-open"     -- 启动脚本留的"直接打开这本书"的请求（见 KindleSync:init）
-- 路径 → { why = 来由, ts = 时间 }；书架页的实例写，阅读页的实例读。放在 package.loaded 里：KOReader 从书架切到阅读页时
-- 可能把插件的 main.lua 重新执行一遍，模块里的局部变量会是新的，这个表不会。
package.loaded["kindlesync.pending"] = package.loaded["kindlesync.pending"] or {}
local Pending = package.loaded["kindlesync.pending"]

local function sidecar_files(book)
    local dir, base = book:match("^(.*)/([^/]+)%.azw3$")
    if not dir then return nil end
    local sdr = dir .. "/" .. base .. ".sdr"
    if lfs.attributes(sdr, "mode") ~= "directory" then return nil end
    local f, r, ft, rt = nil, nil, -1, -1         -- 万一有多份，取修改时间最新的
    for name in lfs.dir(sdr) do
        if name:sub(1, #base) == base then
            local full = sdr .. "/" .. name
            local m = lfs.attributes(full, "modification") or 0
            if name:match("%.azw3f$") and m > ft then f, ft = full, m
            elseif name:match("%.azw3r$") and m > rt then r, rt = full, m end
        end
    end
    return f, r
end

-- 书架的排序方式"最近阅读（含原生阅读器）"：哪边最近读过都算。KOReader 打开书时会更新书文件的访问时间；
-- 原生阅读器不会，所以再看一眼原生记录文件（*.azw3f）的修改时间，取两者里晚的那个。
-- 设置里选了它（collate = "kindle_recent"）而这个插件没加载时，KOReader 会自己退回按名字排。
do
    local BookList = require("ui/widget/booklist")
    local datetime = require("datetime")
    local function recent(item)
        if item.kindle_recent then return item.kindle_recent end
        local t = item.attr and item.attr.access or 0
        local path = item.path or item.file
        if path and path:match("%.azw3$") then
            local ok, azw3f = pcall(sidecar_files, path)
            local n = ok and azw3f and lfs.attributes(azw3f, "modification")
            if n and n > t then t = n end
        end
        item.kindle_recent = t
        return t
    end
    BookList.collates.kindle_recent = {
        text = "最近阅读（含原生阅读器）",
        menu_order = 31,
        can_collate_mixed = true,
        item_func = function(item) item.kindle_recent = nil; recent(item) end,
        init_sort_func = function()
            return function(a, b) return recent(a) > recent(b) end
        end,
        mandatory_func = function(item) return datetime.secondsToDateTime(recent(item)) end,
    }
end

local function read_file(path)
    local f = io.open(path, "rb"); if not f then return nil end
    local d = f:read("*a"); f:close(); return d
end

function KindleSync:rawML()
    local info = self.ui.document and self.ui.document._azw_info
    local dir = info and info.html_path and info.html_path:match("^(.*)/book%.html$")
    return dir and read_file(dir .. "/raw.ml")
end

-- 在文档里找一段文字；有多处时挑离"预期进度"最近的。返回 xpointer 或 nil
function KindleSync:locate(text, expected)
    local doc = self.ui.document
    local ok, res = pcall(doc.findAllText, doc, text, false, 0, 40, false)
    if not ok or type(res) ~= "table" or #res == 0 then return nil end
    if #res >= 40 then return nil end           -- 到了查找上限：真正的那一处可能没被找到，这个片段不敢用
    local height = doc.info and doc.info.doc_height or 0
    local best, best_d
    for _, item in ipairs(res) do
        local xp = item.start
        if xp then
            local d = 0
            if height > 0 then
                local okp, y = pcall(doc.getPosFromXPointer, doc, xp)
                d = (okp and y) and math.abs(y / height - expected) or 1
            end
            if not best or d < best_d then best, best_d = xp, d end
        end
    end
    return best, #res
end

-- 文档里某段文字的全部出现处（最多 40 处），按离"预期进度"由近到远排
function KindleSync:matches(text, expected)
    local doc = self.ui.document
    local ok, res = pcall(doc.findAllText, doc, text, false, 0, 40, false)
    if not ok or type(res) ~= "table" then return {} end
    local height = doc.info and doc.info.doc_height or 0
    local out = {}
    for _, item in ipairs(res) do
        if item.start and item["end"] then
            local okp, y = pcall(doc.getPosFromXPointer, doc, item.start)
            out[#out + 1] = { s = item.start, e = item["end"], d = (okp and y and height > 0) and math.abs(y / height - expected) or 1 }
        end
    end
    table.sort(out, function(x, y) return x.d < y.d end)
    return out, #res >= 40
end

-- 把原生阅读器里的划线显示到 KOReader 里。原生的划线是准；带 kindle 标记的条目由这里增删，KOReader 里自己划的不碰。
-- 每条都要求"KOReader 里这段范围的文字 == 原生那段的文字"（去掉空白后逐字相同）才加，对不上的记进 failed、不再重试。
-- 原生的划线文件读不了 / 解析不了时直接报错返回（调用方不删任何东西、也不记"已处理"）——不能把"读不了"当成"原生把划线全删了"。
function KindleSync:matchHighlight(raw, a, tail_cache)
    local doc = self.ui.document
    local want = KindlePos.squeeze(KindlePos.plain(raw, a.s, a.e))
    local head = KindlePos.snippets(raw, a.s)[1]
    if not (head and head.exact and want ~= "") then return nil end
    local expected = a.s / #raw
    local heads, hcap = self:matches(head.text, expected)
    if hcap then return nil end
    local tails = {}
    for _, tail in ipairs(KindlePos.tail_snippets(raw, a.e)) do          -- 结尾片段的查找结果和开头无关：每个片段只查一次
        local key = tail.text .. "|" .. math.floor(expected * 50)
        local m = tail_cache[key]
        if m == nil then
            local list, cap = self:matches(tail.text, expected)
            m = cap and false or list
            tail_cache[key] = m
        end
        if m then tails[#tails + 1] = m end
    end
    for _, h in ipairs(heads) do
        for _, list in ipairs(tails) do
            for _, t in ipairs(list) do
                local okc, order = pcall(doc.compareXPointers, doc, h.s, t.e)
                if okc and order and order > 0 then
                    local okt, got = pcall(doc.getTextFromXPointers, doc, h.s, t.e)
                    if okt and got and KindlePos.squeeze(got) == want then return h.s, t.e, got end
                end
            end
        end
    end
    return nil
end

function KindleSync:importHighlights(raw, azw3r, st)
    local ann = self.ui.annotation
    if not ann or not ann.annotations then return 0, 0, 0 end
    local list, why = Krds.annotations(azw3r)
    if not list then error("原生划线文件读不了：" .. tostring(why)) end
    local native, have = {}, {}
    for _, it in ipairs(ann.annotations) do if it.kindle then have[it.kindle] = true end end
    st.failed = (st.failed_ver == KindleSync.VERSION) and st.failed or {}
    st.failed_ver = KindleSync.VERSION
    local added, failed, removed = 0, 0, 0
    local tail_cache = {}
    local t0 = os.time()
    for _, a in ipairs(list) do
        if a.kind == "highlight" then
            local key = a.s .. "-" .. a.e
            native[key] = true
            if not have[key] and not st.failed[key] then
                local ok, pos0, pos1, text = pcall(self.matchHighlight, self, raw, a, tail_cache)      -- 一条出错不连累别的
                if ok and pos0 then
                    local item = {
                        page = pos0, pos0 = pos0, pos1 = pos1, text = text, drawer = "lighten",
                        datetime = a.time and os.date("%Y-%m-%d %H:%M:%S", a.time) or nil,
                        chapter = self.ui.toc and self.ui.toc:getTocTitleByPage(pos0) or nil,
                        kindle = key,
                    }
                    local index = ann:addItem(item)
                    self.ui:handleEvent(Event:new("AnnotationsModified", { item, nb_highlights_added = 1, index_modified = index }))
                    added = added + 1
                else
                    st.failed[key] = true; failed = failed + 1
                    logger.warn("KindleSync: highlight", key, ok and "not matched" or ("error: " .. tostring(pos0)))
                end
            end
        end
    end
    for i = #ann.annotations, 1, -1 do            -- 原生那边删掉的划线，这边也拿掉
        local it = ann.annotations[i]
        if it.kindle and not native[it.kindle] then
            if it.note and it.note ~= "" then
                it.kindle = nil                   -- 你在这条上写过笔记：不删，只是从此当成你在 KOReader 里自己划的
            else
                table.remove(ann.annotations, i)
                self.ui:handleEvent(Event:new("AnnotationsModified", { it, nb_highlights_added = -1, index_modified = -i }))
                removed = removed + 1
            end
        end
    end
    pcall(self.ui.document.clearSelection, self.ui.document)
    if added > 0 or removed > 0 then UIManager:setDirty(self.view and self.view.dialog or "all", "partial") end
    logger.info("KindleSync: highlights took", os.time() - t0, "s")
    return added, failed, removed
end

function KindleSync:syncFromNative()
    local doc = self.ui.document
    if not doc or not doc.file then return end
    self.ref_xp = doc:getXPointer()
    local azw3f, azw3r = sidecar_files(doc.file)
    if azw3r then
        local st = self.ui.doc_settings:readSetting("kindlesync") or {}
        local sig = tostring(lfs.attributes(azw3r, "modification")) .. ":" .. tostring(lfs.attributes(azw3r, "size"))
        if st.hl_sig ~= sig or st.failed_ver ~= KindleSync.VERSION then      -- 原生的划线文件变过才重新对
            local raw = self:rawML()
            if raw then
                local ok, added, failed, removed = pcall(self.importHighlights, self, raw, azw3r, st)
                if ok then
                    st.hl_sig = sig
                    self.ui.doc_settings:saveSetting("kindlesync", st)
                    logger.info("KindleSync: highlights added", added, "failed", failed, "removed", removed)
                else
                    logger.warn("KindleSync: importHighlights failed:", added)
                end
            end
        end
    end
    local req = Pending[doc.file]; Pending[doc.file] = nil
    if req and os.time() - req.ts > 180 then req = nil end
    if not azw3f then return end
    local lpr = Krds.lpr(azw3f)
    if not lpr then return end
    local st = self.ui.doc_settings:readSetting("kindlesync") or {}
    local ntime = lpr.time or lfs.attributes(azw3f, "modification") or 0
    local function save() self.ui.doc_settings:saveSetting("kindlesync", st) end
    -- 把 KOReader 现在的位置写给原生（写回开着才写）。只在已经判断出"原生落后于 KOReader"的地方调用。
    local function catch_up(tag)
        if not self:writeBackEnabled(doc.file) then return end
        local okp, done, why = pcall(self.pushToNative, self, st)
        if okp and done then logger.info("KindleSync: caught up native with KOReader position", tag)
        else logger.warn("KindleSync: catch-up not written:", okp and why or done) end
    end
    if st.native_missing == lpr.pos then return end                       -- 这个位置上次就没找到，原生没动就不再白找
    -- "原生现在的位置"和"我们上次写给它的位置"差不到一百个字节：两边是对齐的（原生只是把它挪到了自己的分页点上）
    local in_sync = st.written_pos ~= nil and math.abs(lpr.pos - st.written_pos) <= 96
    if in_sync or st.native_pos == lpr.pos then                            -- 原生从我们上次看过之后没往别处读
        st.native_pos, st.native_time = lpr.pos, ntime
        if in_sync then
            st.written_pos = lpr.pos
        elseif st.ko_time then
            catch_up("native did not move")                                -- 原生没动、位置又和 KOReader 不一样：是 KOReader 这边读了没写回去，补写
        end
        save()
        return
    end
    local why = req and req.why
    -- 平常从 KOReader 书架打开：按时间，KOReader 读得更晚就不跳，把 KOReader 的位置写给原生
    if why ~= "native" and why ~= "redirect" and st.ko_time and ntime <= st.ko_time then
        st.native_pos, st.native_time = lpr.pos, ntime
        catch_up("koreader newer")
        save()
        return
    end
    local raw = self:rawML()
    if not raw then logger.warn("KindleSync: no raw.ml for", doc.file); return end
    local xp, how
    for _, c in ipairs(KindlePos.snippets(raw, lpr.pos)) do
        local found, hits = self:locate(c.text, c.off / #raw)
        if found then xp, how = found, string.format("%s hits=%d off=%d", c.exact and "exact" or "near", hits, c.off); break end
    end
    pcall(doc.clearSelection, doc)
    if not xp then
        logger.warn("KindleSync: native position", lpr.pos, "not found in", doc.file)
        st.native_missing = lpr.pos               -- 记下来：原生位置不变的话下次不再白找
        save()
        return
    end
    -- 从原生书架"过手"过来的：原生刚写的时间不可信。KOReader 自己读过这本书、而且原生的位置不比 KOReader 现在的位置靠后 → 不跳，反过来把 KOReader 的位置补写给原生
    if why == "redirect" and st.ko_time then
        local okc, order = pcall(doc.compareXPointers, doc, self.ref_xp, xp)     -- 1 = 原生的位置在 KOReader 当前位置之后
        if not (okc and order and order > 0) then
            st.native_pos, st.native_time = lpr.pos, ntime
            logger.info("KindleSync: native", lpr.pos, "is not ahead of KOReader; staying (redirect)")
            catch_up("redirect")
            save()
            return
        end
    end
    logger.info("KindleSync: native", lpr.pos, "->", xp, how, why or "")
    if self.ui.link and self.ui.link.addCurrentLocationToStack then self.ui.link:addCurrentLocationToStack() end
    self.ui:handleEvent(Event:new("GotoXPointer", xp, xp))
    st.native_pos, st.native_time, st.written_pos = lpr.pos, ntime, lpr.pos       -- 跳过去之后两边是对齐的
    save()
    self.ref_xp = doc:getXPointer()
    UIManager:show(Notification:new{ text = "已接上原生阅读器读到的位置", timeout = 3 })
end

-- 步骤 612：阅读模式的"直接打开这本书"。启动脚本（ko-launch.sh）把"时间<TAB>来由<TAB>路径"写在 /tmp/kindlesync-open 里；
-- KOReader 起来、书架就绪后读它（读完就删），两分钟内的请求才算数，然后像在书架上点了那本书一样打开它。
-- 来由记在 Pending 里（书架页和阅读页是插件的两个实例，所以放在模块级），开书后 syncFromNative 用它决定听谁的：
--   native   = 用户正在原生里看这本书时点了 K：原生的位置说了算
--   redirect = KOReader 模式下在原生书架上点了书：原生只是过了一下手，它刚写下的时间不可信，这时"谁读得更靠后听谁的"
function KindleSync:init()
    -- 只在书架页做。注意：插件是在书架建好文件列表之前初始化的，这里不能拿 file_chooser 来判断；看书时 self.ui.document 有值
    if not self.ui or self.ui.document or not self.ui.openFile then return end
    local f = io.open(OPEN_REQ, "r")
    if not f then return end
    local line = f:read("*l"); f:close()
    os.remove(OPEN_REQ)
    local ts, why, path = (line or ""):match("^(%d+)\t(%a+)\t(.+)$")
    if not ts or math.abs(os.time() - tonumber(ts)) > 120 then return end
    if lfs.attributes(path, "mode") ~= "file" then return end
    Pending[path] = { why = why, ts = os.time() }
    local ui = self.ui
    UIManager:scheduleIn(0.5, function()
        local ok, err = pcall(ui.openFile, ui, path)
        if ok then logger.info("KindleSync: opened on request", why, path) else logger.warn("KindleSync: open request failed:", err) end
    end)
end

function KindleSync:onReaderReady()
    local doc = self.ui.document
    if not doc or not doc.file or not doc.file:match("%.azw3$") then return end
    self.active = true
    UIManager:scheduleIn(0.3, function()
        if not self.active or self.ui.document ~= doc then return end
        local ok, err = pcall(self.syncFromNative, self)
        if not ok then logger.warn("KindleSync: failed:", err) end
    end)
end

-- 反方向（KOReader → 原生）：把 KOReader 现在这一页换成原生位置，写进原生记录文件的"最后读到的位置"。
-- 步骤 612 起默认开（用户 2026-11-28："读书进度的同步…尽可能把这两个系统的共存做到最佳"；当晚他在 KOReader 读到 47% 后回原生，原生还停在 46%）。
-- 关掉：KOReader 退出状态下，在 settings.reader.lua 里加一行 ["kindlesync_writeback"] = false。
-- 只在原生已经给这本书建过记录文件时才写（不新建文件）；写之前备份到 koreader/kindlesync-backup/；原生的划线文件（azw3r）从不写。
function KindleSync:writeBackEnabled(file)
    return G_reader_settings:nilOrTrue("kindlesync_writeback")
end

function KindleSync:pushToNative(st)
    local doc = self.ui.document
    local azw3f = sidecar_files(doc.file)
    if not azw3f then return false, "原生还没有这本书的记录文件" end
    local raw = self:rawML()
    if not raw then return false, "没有 raw.ml" end
    local page, pages = self.ui:getCurrentPage(), doc:getPageCount()
    local top = doc:getXPointer()
    local text
    if page and pages and page < pages then
        local okx, nxt = pcall(doc.getPageXPointer, doc, page + 1)
        if okx and nxt then
            local okt, t = pcall(doc.getTextFromXPointers, doc, top, nxt)
            if okt and type(t) == "string" then text = t end
        end
    end
    if not text then
        local okt, t = pcall(doc.getTextFromXPointer, doc, top)
        if okt and type(t) == "string" then text = t end
    end
    pcall(doc.clearSelection, doc)
    if not text then return false, "取不到这一页的文字" end
    local expected = (page and pages and pages > 0) and (page - 1) / pages or 0
    local pos, how
    for _, c in ipairs(KindlePos.page_snippets(text)) do
        local p, n = KindlePos.find_pos(raw, c.text, expected)
        -- 只有一处就用；有多处时，离预期进度超过 5% 的不敢用
        if p and p >= 0 and (n == 1 or math.abs((p + KindlePos.SHIFT) / #raw - expected) < 0.05) then
            pos, how = p, string.format("line=%d hits=%d", c.line, n); break
        end
    end
    if not pos then return false, "这一页的文字在原始正文里找不到" end
    local util = require("util")
    local DataStorage = require("datastorage")
    -- 备份放在 koreader/kindlesync-backup/（不放 cache 里："清除缓存"会删 cache）。
    -- 每本书：第一次写之前的原件存成 <书名>.orig.azw3f，永不清理；之后每次写之前再存一份带时间的，只留最近 5 份。
    local bdir = DataStorage:getDataDir() .. "/kindlesync-backup"
    util.makePath(bdir)
    local base = doc.file:match("([^/]+)%.azw3$") or "book"
    local orig = string.format("%s/%s.orig.azw3f", bdir, base)
    if lfs.attributes(orig, "mode") ~= "file" then
        local src = io.open(azw3f, "rb"); local d = src and src:read("*a"); if src then src:close() end
        local dst = d and io.open(orig, "wb")
        if not dst then return false, "原件备份写不了" end
        dst:write(d); dst:close()
    end
    local stamp = os.date("%Y%m%d-%H%M%S")
    local ok, err = Krds.write_lpr(azw3f, pos, os.time(), string.format("%s/%s.%s.azw3f", bdir, base, stamp),
        string.format("%s/%s.kstmp", bdir, base))
    if not ok then return false, err end
    local mine = {}
    for name in lfs.dir(bdir) do
        if #name == #base + 1 + 15 + 6 and name:sub(1, #base + 1) == base .. "." and name:match("%.%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%.azw3f$") then mine[#mine + 1] = name end
    end
    table.sort(mine)
    for k = 1, #mine - 5 do os.remove(bdir .. "/" .. mine[k]) end
    st.native_pos, st.native_time = pos, lfs.attributes(azw3f, "modification") or os.time()
    st.written_pos, st.native_missing, st.written_time = pos, nil, os.time()
    logger.info("KindleSync: wrote native lpr", pos, how, "page", page, "/", pages)
    return true
end

-- 这次在 KOReader 里确实翻过页，就记下时间（下次用来判断哪边读得更晚），并按开关把位置写回原生。
-- 两个时机都挂：KOReader 关书时有两种顺序——"先通知关书、关掉文档、再保存设置"（平常退出走这条，真机上验证过）
-- 和"先保存设置、再通知关书"；休眠和定时保存只触发"保存设置"。哪个先到、文档还开着，就在哪个里做；做过的位置不重复做。
function KindleSync:finish()
    if not self.active or not self.ref_xp then return end
    local doc = self.ui.document
    if not doc then return end
    local ok, cur = pcall(doc.getXPointer, doc)
    local last = self.saved_xp or self.ref_xp          -- 存过一次之后就和上次存的比；否则翻回开书那一页时会漏掉
    if not ok or not cur or cur == last then return end
    local st = self.ui.doc_settings:readSetting("kindlesync") or {}
    st.ko_time = os.time()
    if self:writeBackEnabled(doc.file) then
        local okp, done, why = pcall(self.pushToNative, self, st)
        if not okp then logger.warn("KindleSync: pushToNative crashed:", done)
        elseif not done then logger.warn("KindleSync: not written to native:", why) end
    end
    self.ui.doc_settings:saveSetting("kindlesync", st)
    self.saved_xp = cur
end

function KindleSync:onSaveSettings()
    local ok, err = pcall(self.finish, self)
    if not ok then logger.warn("KindleSync: finish failed:", err) end
end

function KindleSync:onCloseDocument()
    local ok, err = pcall(self.finish, self)
    if not ok then logger.warn("KindleSync: finish failed:", err) end
    self.active = false
end

return KindleSync
