-- 步骤 614：把 KOReader 的正文排版参数（字号、行距、左右上下边距、字重）写进总设置和每本书自己的记录里，让版面和原生阅读器一致。
-- KOReader 必须没在运行。用法（在 /mnt/us/koreader 里）：./luajit typo.lua 字号 行距% 左 右 上 下 字重
-- 每个被改的文件先留一份 .pre-typo（只在第一次留）。只改这几个键，别的原样写回（用 KOReader 自己的序列化函数、键排序）。
require("setupkoenv")
local dump = require("dump")
local lfs = require("libs/libkoreader-lfs")
local size, spacing, ml, mr, mt, mb, weight = tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3]), tonumber(arg[4]), tonumber(arg[5]), tonumber(arg[6]), tonumber(arg[7])
assert(size and spacing and ml and mr and mt and mb and weight, "参数不全")
local function patch(path, prefix)
    local f = assert(io.open(path, "r")); local text = f:read("*a"); f:close()
    local head = text:match("^(.-)return%s*{") or ""
    local t = assert(dofile(path)); assert(type(t) == "table")
    t[prefix .. "font_size"] = size; t[prefix .. "line_spacing"] = spacing
    t[prefix .. "h_page_margins"] = { ml, mr }; t[prefix .. "t_page_margin"] = mt; t[prefix .. "b_page_margin"] = mb
    t[prefix .. "sync_t_b_page_margins"] = 0; t[prefix .. "font_base_weight"] = weight
    local out = head .. "return " .. dump(t, nil, true) .. "\n"
    assert(loadstring(out), "生成的内容读不回来")
    if lfs.attributes(path .. ".pre-typo", "mode") ~= "file" then local b = assert(io.open(path .. ".pre-typo", "w")); b:write(text); b:close() end
    local tmp = path .. ".typo.tmp"; f = assert(io.open(tmp, "w")); f:write(out); f:close()
    assert(os.rename(tmp, path)); print("改了 " .. path)
end
patch("settings.reader.lua", "copt_")
local dir = "/mnt/us/documents/NAS"
for name in lfs.dir(dir) do
    local p = dir .. "/" .. name .. "/metadata.azw3.lua"
    if name:match("%.sdr$") and lfs.attributes(p, "mode") == "file" then patch(p, "copt_") end
end
