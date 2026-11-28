-- 把"原生阅读器的位置"换成一小段正文文字（好拿去 KOReader 里全文查找）。纯函数，不依赖界面。（Claude，步骤 611）
-- 原生位置 = 全书原始正文（rawML）里的字节偏移 − 16（步骤 593 在 11 条划线上核对过）。
local M = {}
M.SHIFT = 16
M.MIN_CHARS, M.MAX_CHARS, M.MAX_CAND = 8, 18, 8

local function utf8_len_at(s, i)   -- i 处那个字符占几个字节；i 不是字符开头返回 nil
    local c = s:byte(i); if not c then return nil end
    if c < 0x80 then return 1 elseif c < 0xC0 then return nil elseif c < 0xE0 then return 2 elseif c < 0xF0 then return 3 else return 4 end
end

-- 从一段文字开头取最多 max 个字符；遇到换行、制表、& 或连续空格就停。返回 片段, 字符数
local function head_chars(s, max)
    local i, n = 1, 0
    while i <= #s and n < max do
        local c = s:byte(i)
        if c == 10 or c == 13 or c == 9 or c == 38 or c == 60 or c == 62 then break end   -- \n \r \t & < >
        if c == 32 and s:byte(i + 1) == 32 then break end
        local l = utf8_len_at(s, i); if not l or i + l - 1 > #s then break end
        i = i + l; n = n + 1
    end
    return s:sub(1, i - 1), n
end

-- raw：全书原始正文；pos：原生位置。返回候选数组 { {text = 片段, off = 它在 raw 里的字节偏移(从 0 数), exact = 是否正好从 pos 开始} … }
function M.snippets(raw, pos)
    local res = {}
    local p = pos + M.SHIFT + 1            -- Lua 下标从 1 数
    if p < 1 then p = 1 end
    if p > #raw then return res end
    -- 落在标签里面？往回找最近的 < 或 >
    local i, inside = p - 1, false
    while i >= 1 and p - i < 4000 do
        local c = raw:byte(i)
        if c == 62 then break elseif c == 60 then inside = true; break end
        i = i - 1
    end
    local first = true
    if inside then local gt = raw:find(">", p, true); if not gt then return res end; p = gt + 1; first = false end
    while raw:byte(p) and raw:byte(p) >= 0x80 and raw:byte(p) < 0xC0 do p = p + 1; first = false end   -- 不在字符开头：往后挪
    local guard = 0
    while p <= #raw and #res < M.MAX_CAND and guard < 400 do
        guard = guard + 1
        local lt = raw:find("<", p, true) or (#raw + 1)
        if lt > p then
            local run = raw:sub(p, lt - 1)
            local lead = run:match("^[%s]*") or ""
            local body = run:sub(#lead + 1)
            local text, n = head_chars(body, M.MAX_CHARS)
            if n >= M.MIN_CHARS then
                res[#res + 1] = { text = text, off = p - 1 + #lead, exact = first and #lead == 0 }
            end
        end
        first = false
        local gt = raw:find(">", lt, true); if not gt then break end
        -- 跳过 <style> / <script> / <title> 里的内容
        local tag = raw:sub(lt + 1, math.min(gt, lt + 8)):lower()
        local skip = tag:match("^(style)") or tag:match("^(script)") or tag:match("^(title)") or tag:match("^(head)")
        if skip then
            local close = raw:find("</" .. skip, gt, true)
            if close then gt = raw:find(">", close, true) or gt end
        end
        p = gt + 1
    end
    return res
end

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " " }
local function utf8_char(n)
    if n < 0x80 then return string.char(n)
    elseif n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64)
    elseif n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
    else return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64, 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64) end
end

-- 去掉所有空白（比较两边文字时用：排版引擎会折叠空白）
function M.squeeze(s)
    return (s:gsub("\194\160", ""):gsub("\227\128\128", ""):gsub("%s+", ""))
end

-- 原生位置 s..e（含头不含尾）之间的纯文字：去标签、还原实体
function M.plain(raw, s, e)
    local a, b = s + M.SHIFT + 1, e + M.SHIFT
    if a < 1 then a = 1 end
    if b > #raw then b = #raw end
    if b < a then return "" end
    local t = raw:sub(a, b)
    if t:find("^[^<]*>") then t = t:gsub("^[^<]*>", "", 1) end        -- 开头落在标签里
    t = t:gsub("<[^>]*$", "")                                          -- 结尾落在标签里
    t = t:gsub("<[^>]*>", "")
    t = t:gsub("&#x(%x+);", function(h) return utf8_char(tonumber(h, 16)) end)
    t = t:gsub("&#(%d+);", function(d) return utf8_char(tonumber(d)) end)
    t = t:gsub("&(%a+);", function(n) return ENT[n] or ("&" .. n .. ";") end)
    return t
end

-- 以原生位置 e 结尾的那一小段文字（同一个文字节点里，最多 MAX_CHARS 个字符），拿去定位划线的结尾。
-- 返回数组（从最贴近 e 的开始）：{ text = 片段, chars = 字符数 }
function M.tail_snippets(raw, e)
    local res = {}
    local p = e + M.SHIFT            -- 片段最后一个字节的 Lua 下标
    if p > #raw then p = #raw end
    local first, guard = true, 0
    while p >= 1 and #res < 4 and guard < 200 do
        guard = guard + 1
        -- p 落在标签里？往回找到这个标签的 <，退到它前面
        local i, inside = p, false
        while i >= 1 and p - i < 4000 do
            local c = raw:byte(i)
            if c == 62 then break elseif c == 60 then inside = true; break end
            i = i - 1
        end
        if inside then p = i - 1; first = false
        else
            -- 这个文字节点从哪里开始：往回找最近的 >
            local gt = p
            while gt >= 1 and raw:byte(gt) ~= 62 do gt = gt - 1 end
            local run = raw:sub(gt + 1, p)
            -- 从后往前取字符，遇到空白、& 或 ; 就停
            local chars, j = {}, #run
            while j >= 1 and #chars < M.MAX_CHARS do
                local k = j
                while k > 1 and run:byte(k) >= 0x80 and run:byte(k) < 0xC0 do k = k - 1 end
                local ch = run:sub(k, j)
                local c = ch:byte(1)
                if #ch == 1 and (c == 32 or c == 10 or c == 13 or c == 9 or c == 38 or c == 59) then break end
                if utf8_len_at(run, k) ~= #ch then break end           -- 半个字符（e 落在字中间）
                table.insert(chars, 1, ch); j = k - 1
            end
            if #chars >= 3 then res[#res + 1] = { text = table.concat(chars), chars = #chars } end
            first = false
            p = gt - 1
            if gt < 1 then break end
        end
    end
    return res
end

-- 反方向：一段正文 → 原生位置。在 raw 里找这段文字的所有出现处，挑离"预期进度"（0–1）最近的。返回 位置, 出现次数
function M.find_pos(raw, text, expected)
    if not text or #text == 0 then return nil, 0 end
    local best, best_d, n, from = nil, nil, 0, 1
    while true do
        local a = raw:find(text, from, true)
        if not a then break end
        n = n + 1
        local d = math.abs((a - 1) / #raw - (expected or 0))
        if not best or d < best_d then best, best_d = a, d end
        from = a + 1
        if n >= 200 then break end
    end
    if not best then return nil, 0 end
    return best - 1 - M.SHIFT, n
end

-- 一页的文字 → 几个可以拿去找的片段（每行开头取最多 MAX_CHARS 个字，太短的行跳过）。返回数组 { text, line }
function M.page_snippets(page_text)
    local res, line = {}, 0
    for l in (page_text or ""):gmatch("[^\r\n]+") do
        line = line + 1
        local lead = l:match("^[ \t]*") or ""
        local text, n = head_chars(l:sub(#lead + 1), M.MAX_CHARS)
        if n >= M.MIN_CHARS then res[#res + 1] = { text = text, line = line } end
        if #res >= 5 then break end
    end
    return res
end

return M
