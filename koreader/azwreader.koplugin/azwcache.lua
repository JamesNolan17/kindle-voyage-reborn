-- 步骤 611（Claude 加的，不是原插件的一部分）：解包结果的缓存。
-- 原插件每次打开书（包括封面墙取封面）都把整本 AZW3 重新解一遍（每本 1–5 秒）。这里记下"哪个文件、多大、什么时候改的 → 解到了哪里、
-- 书名作者目录是什么"，文件没变就直接用上次解好的；文件变了（同步换了新版）就重新解，并删掉这本书上一次的缓存目录。
local DataStorage = require("datastorage")
local Extractor = require("kf8extractor")
local dump = require("dump")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local md5 = require("ffi/sha2").md5

local M = {}
M.VERSION = 2          -- 解包代码（kf8extractor.lua）一改就加一：旧索引全部作废、重新解

local function cache_root() return DataStorage:getDataDir() .. "/cache/azwreader" end
local function index_path(original) return cache_root() .. "/idx_" .. md5(original) .. ".lua" end
local function is_file(p) return p and lfs.attributes(p, "mode") == "file" end
local function dir_of(html_path) return html_path and html_path:match("^(.*)/book%.html$") end

local function read_index(idx)
    if not is_file(idx) then return nil end
    local ok, rec = pcall(dofile, idx)
    if ok and type(rec) == "table" and type(rec.info) == "table" then return rec end
    return nil
end

-- 返回 info, 是否命中缓存
function M.extract(original)
    local attr = lfs.attributes(original)
    local idx = index_path(original)
    local rec = read_index(idx)
    if attr and rec and rec.ver == M.VERSION and rec.size == attr.size and rec.mtime == attr.modification
        and is_file(rec.info.html_path) and (not rec.info.cover_path or is_file(rec.info.cover_path))
        and is_file((dir_of(rec.info.html_path) or "") .. "/raw.ml") then
        return rec.info, true
    end
    local info = Extractor.extract(original)
    if attr and info and info.html_path then
        local old_dir, new_dir = rec and dir_of(rec.info.html_path), dir_of(info.html_path)
        -- 只删形如 …/cache/azwreader/v0101_xxxxxxxx_123456 的旧目录，而且不能是刚解出来的这个
        if old_dir and old_dir ~= new_dir and old_dir:sub(1, #cache_root() + 1) == cache_root() .. "/" and old_dir:match("/cache/azwreader/v%w+_%x+_%d+$") and lfs.attributes(old_dir, "mode") == "directory" then
            local ok, err = pcall(function() require("ffi/util").purgeDir(old_dir) end)
            logger.info("AZW/KF8 Reader: removed stale cache", old_dir, ok and "" or tostring(err))
        end
        local f = io.open(idx .. ".tmp", "w")
        if f then
            f:write("return ", dump({ ver = M.VERSION, file = original, size = attr.size, mtime = attr.modification, info = info }), "\n")
            f:close()
            os.rename(idx .. ".tmp", idx)
        end
    end
    return info, false
end

return M
