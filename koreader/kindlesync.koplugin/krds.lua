-- 读 Kindle 原生阅读器的记录文件（.azw3f / .azw3r，KRDS 格式）。只读，不写。（Claude，步骤 611；格式和 nas/kindle/tools/krds.py 一致）
-- parse(data) → 记号数组；每个记号 {k = 类型, v = 值}：B 布尔 / I 整数 / L 长整数 / U 字符串或 nil / D / H / F / Y / C / "{" 块名 / "}"
local M = {}

local function be(s, p, n)   -- 大端无符号整数
    local v = 0
    for i = 0, n - 1 do v = v * 256 + s:byte(p + i) end
    return v
end

local function parse_raw(data)
    if #data < 8 or data:sub(1, 8) ~= "\0\0\0\0\0\26\177\38" then return nil, "不是 KRDS 文件" end
    local p, n, out = 9, #data, {}
    local function utf()
        local null = data:byte(p); p = p + 1
        if null ~= 0 then return nil end
        local len = be(data, p, 2); p = p + 2
        local s = data:sub(p, p + len - 1); p = p + len
        return s
    end
    while p <= n do
        local o = p
        local t = data:byte(p); p = p + 1
        if t == 0 then out[#out + 1] = { k = "B", v = data:byte(p) ~= 0 }; p = p + 1
        elseif t == 1 then local v = be(data, p, 4); if v >= 2147483648 then v = v - 4294967296 end; out[#out + 1] = { k = "I", v = v }; p = p + 4
        elseif t == 2 then
            local hi, lo = be(data, p, 4), be(data, p + 4, 4)
            local v = (hi >= 2147483648) and -1 or (hi * 4294967296 + lo)   -- 负数只会是 -1（"没有时间"），不需要精确
            out[#out + 1] = { k = "L", v = v }; p = p + 8
        elseif t == 3 then out[#out + 1] = { k = "U", v = utf() }
        elseif t == 4 then out[#out + 1] = { k = "D" }; p = p + 8
        elseif t == 5 then out[#out + 1] = { k = "H", v = be(data, p, 2) }; p = p + 2
        elseif t == 6 then out[#out + 1] = { k = "F" }; p = p + 4
        elseif t == 7 then out[#out + 1] = { k = "Y", v = data:byte(p) }; p = p + 1
        elseif t == 9 then out[#out + 1] = { k = "C", v = be(data, p, 2) }; p = p + 2
        elseif t == 254 then out[#out + 1] = { k = "{", v = utf() }
        elseif t == 255 then out[#out + 1] = { k = "}" }
        else return nil, "位置 " .. (p - 1) .. " 遇到不认识的类型 " .. tostring(t) end
        out[#out].o, out[#out].n = o, p
        if p > n + 1 then return nil, "文件不完整" end
    end
    return out
end

-- 解析。任何意外（不是 KRDS、截断、不认识的类型、{ } 不配对）都返回 nil, 原因；不抛错。
function M.parse(data)
    if type(data) ~= "string" then return nil, "没有内容" end
    local ok, out, err = pcall(parse_raw, data)
    if not ok then return nil, "文件不完整" end
    if not out then return nil, err end
    local depth = 0
    for _, t in ipairs(out) do
        if t.k == "{" then depth = depth + 1 elseif t.k == "}" then depth = depth - 1 end
        if depth < 0 then return nil, "括号不配对" end
    end
    if depth ~= 0 then return nil, "括号不配对" end
    return out
end

-- 某个名字的块里（只看这一层）的记号：返回数组的数组（同名块可能有多个）
function M.blocks(tokens, name)
    local res, i = {}, 1
    while i <= #tokens do
        local t = tokens[i]
        if t.k == "{" and t.v == name then
            local body, depth = {}, 1
            i = i + 1
            while i <= #tokens and depth > 0 do
                local u = tokens[i]
                if u.k == "{" then depth = depth + 1 elseif u.k == "}" then depth = depth - 1 end
                if depth == 1 and u.k ~= "{" and u.k ~= "}" then body[#body + 1] = u end
                i = i + 1
            end
            res[#res + 1] = body
        else
            i = i + 1
        end
    end
    return res
end

local function read_file(path)
    local f = io.open(path, "rb"); if not f then return nil end
    local d = f:read("*a"); f:close(); return d
end

-- 最后读到的位置：{ pos = 数字, time = 秒 } 或 nil
function M.lpr(azw3f_path)
    local data = read_file(azw3f_path); if not data then return nil end
    local tokens = M.parse(data); if not tokens then return nil end
    local b = M.blocks(tokens, "lpr")[1]; if not b then return nil end
    local pos, ms
    for _, t in ipairs(b) do
        if t.k == "U" and t.v and not pos then pos = tonumber(t.v) end
        if t.k == "L" and not ms then ms = t.v end
    end
    if not pos then return nil end
    return { pos = pos, time = (ms and ms > 0) and math.floor(ms / 1000) or nil }
end

-- 划线和笔记。读不了或解析不了返回 nil, 原因——调用方不能把它当成"原生一条划线都没有"。
-- 成功返回数组 { kind = "highlight"|"note", s = 起, e = 止, time = 秒, text = 笔记文字或 nil }
function M.annotations(azw3r_path)
    local data = read_file(azw3r_path); if not data then return nil, "读不到划线文件" end
    local tokens, perr = M.parse(data); if not tokens then return nil, perr end
    local res = {}
    for _, kind in ipairs({ "highlight", "note" }) do
        for _, b in ipairs(M.blocks(tokens, "annotation.personal." .. kind)) do
            local us, ls = {}, {}
            for _, t in ipairs(b) do
                if t.k == "U" then us[#us + 1] = t.v or false elseif t.k == "L" then ls[#ls + 1] = t.v end
            end
            local s, e = tonumber(us[1] or ""), tonumber(us[2] or "")
            if s and e then
                res[#res + 1] = { kind = kind, s = s, e = e, time = (ls[1] and ls[1] > 0) and math.floor(ls[1] / 1000) or nil,
                    text = (kind == "note" and us[4]) or nil }
            end
        end
    end
    table.sort(res, function(a, b) return a.s < b.s end)
    return res
end

local function enc_u(str) return "\3\0" .. string.char(math.floor(#str / 256), #str % 256) .. str end
local function enc_l(ms)
    local hi, lo = math.floor(ms / 4294967296), ms % 4294967296
    local function b4(v) return string.char(math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256) end
    return "\2" .. b4(hi) .. b4(lo)
end

-- 把记录文件内容里 lpr 块的位置和时间换掉，别的字节一个不动。返回新内容；出任何意外返回 nil, 原因。纯函数，不碰磁盘。
function M.with_lpr(data, pos, time_s)
    local tokens, err = M.parse(data); if not tokens then return nil, err end
    local u, l, depth, inside = nil, nil, 0, false
    for _, t in ipairs(tokens) do
        if t.k == "{" then
            depth = depth + 1
            if depth == 1 and t.v == "lpr" then inside = true end
        elseif t.k == "}" then
            if depth == 1 and inside then break end
            depth = depth - 1
        elseif inside and depth == 1 then
            if t.k == "U" and not u then u = t elseif t.k == "L" and not l then l = t end
        end
    end
    if not (u and l and u.v and tonumber(u.v) and u.n <= l.o) then return nil, "没有可改的 lpr 块" end
    if type(pos) ~= "number" or pos < 0 or pos ~= math.floor(pos) then return nil, "位置不是非负整数" end
    local out = data:sub(1, u.o - 1) .. enc_u(tostring(pos)) .. data:sub(u.n, l.o - 1) .. enc_l(math.floor(time_s) * 1000) .. data:sub(l.n)
    -- 自检：重新解析，除了那两个记号别的都必须一样
    local t2 = M.parse(out); if not t2 or #t2 ~= #tokens then return nil, "改完解析不回来" end
    for i, t in ipairs(tokens) do
        local x = t2[i]
        if x.k ~= t.k then return nil, "改完记号类型变了" end
        if t == u then if x.v ~= tostring(pos) then return nil, "位置没写对" end
        elseif t == l then if x.v ~= math.floor(time_s) * 1000 then return nil, "时间没写对" end
        elseif x.v ~= t.v and not (x.v ~= x.v and t.v ~= t.v) then return nil, "别的记号变了" end
        if t ~= u and t ~= l and data:sub(t.o, t.n - 1) ~= out:sub(x.o, x.n - 1) then return nil, "别的字节变了" end
    end
    return out
end

-- 落盘：KOReader 自己存设置时用的那两个函数（headless 测试环境里也有）；拿不到就算了
local function fsync_file(f) pcall(function() require("ffi/util").fsyncOpenedFile(f) end) end
local function fsync_dir(path) pcall(function() require("ffi/util").fsyncDirectory(path) end) end
local function write_checked(path, data)
    local f = io.open(path, "wb"); if not f then return nil end
    local ok = f:write(data)
    fsync_file(f)
    f:close()
    if not ok or read_file(path) ~= data then return nil end
    return true
end

-- 写回磁盘：先把原文件备份到 backup_path（给了的话），写临时文件、落盘、读回核对，再改名换上。成功返回 true。
-- tmp_path：临时文件放哪（默认在原文件旁边；必须和原文件在同一个分区）。
function M.write_lpr(azw3f_path, pos, time_s, backup_path, tmp_path)
    local data = read_file(azw3f_path); if not data then return nil, "读不到记录文件" end
    local out, err = M.with_lpr(data, pos, time_s); if not out then return nil, err end
    if backup_path and not write_checked(backup_path, data) then return nil, "备份写不了或核对不上" end
    local tmp = tmp_path or (azw3f_path .. ".kstmp")
    if not write_checked(tmp, out) then os.remove(tmp); return nil, "临时文件写不了或核对不上" end
    local ok, rerr = os.rename(tmp, azw3f_path)
    if not ok then os.remove(tmp); return nil, "改名失败：" .. tostring(rerr) end
    fsync_dir(azw3f_path)
    if read_file(azw3f_path) ~= out then return nil, "换上之后读回不一致" end
    return true
end

return M
