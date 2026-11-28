-- 步骤 611：解包缓存（azwcache.lua）的真机测试，不开界面。用法（在 /mnt/us/koreader 里）：./luajit /tmp/azw-cache-test.lua /mnt/us/documents/NAS
require("setupkoenv")
package.path = "plugins/azwreader.koplugin/?.lua;" .. package.path
local lfs = require("libs/libkoreader-lfs")
local Cache = require("azwcache")
local md5 = require("ffi/sha2").md5
local dir = arg[1]
local pass, fail = 0, 0
local function check(name, cond, extra) if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. " " .. tostring(extra or "")) end end
local function exists(p, mode) return lfs.attributes(p, "mode") == (mode or "file") end
local function copy(a, b) local f = assert(io.open(a, "rb")); local d = f:read("*a"); f:close(); f = assert(io.open(b, "wb")); f:write(d); f:close() end
local names = {}
for f in lfs.dir(dir) do if f:match("%.azw3$") then names[#names + 1] = f end end
table.sort(names)
-- 1. 第一遍：建索引（已有索引的算命中也行）；第二遍必须全部命中，结果和第一遍一样
local first = {}
local t0 = os.time()
for _, f in ipairs(names) do
    local ok, info = pcall(Cache.extract, dir .. "/" .. f)
    check("第一遍 " .. f, ok and info and exists(info.html_path), info)
    first[f] = ok and info or {}
end
local t1 = os.time()
for _, f in ipairs(names) do
    local ok, info, hit = pcall(Cache.extract, dir .. "/" .. f)
    local a = first[f]
    check("第二遍命中 " .. f, ok and hit == true)
    check("第二遍一致 " .. f, ok and info.html_path == a.html_path and info.cover_path == a.cover_path and #(info.toc or {}) == #(a.toc or {})
        and (info.metadata or {}).title == (a.metadata or {}).title and ((info.toc or {})[1] or {}).anchor == ((a.toc or {})[1] or {}).anchor)
end
local t2 = os.time()
print(string.format("第一遍 %d 秒，第二遍 %d 秒，%d 本", t1 - t0, t2 - t1, #names))
check("第二遍总共不超过 3 秒", t2 - t1 <= 3, t2 - t1)
-- 2. 同一个路径上的文件换了内容：要重新解，旧目录删掉；被连带删掉缓存的那本真书下次打开能自己重建
local A, B = dir .. "/" .. names[#names - 1], dir .. "/" .. names[#names]
lfs.mkdir("/tmp/azwtest"); local T = "/tmp/azwtest/t.azw3"
copy(A, T); local ia, hit_a = Cache.extract(T)
check("临时文件第一次不命中", hit_a == false); local dir_a = ia.html_path:match("^(.*)/book%.html$")
copy(B, T); local ib, hit_b = Cache.extract(T)
local dir_b = ib.html_path:match("^(.*)/book%.html$")
check("换内容后不命中", hit_b == false); check("换内容后是另一个目录", dir_a ~= dir_b)
check("旧目录删掉了", not exists(dir_a, "directory"), dir_a); check("新目录在", exists(ib.html_path))
local _, hit_b2 = Cache.extract(T); check("没再变就命中", hit_b2 == true)
local ia2, hit_a2 = Cache.extract(A); check("真书 A 的缓存被连带删了 → 自己重建", hit_a2 == false and exists(ia2.html_path))
local _, hit_a3 = Cache.extract(A); check("真书 A 重建后命中", hit_a3 == true)
-- 3. 索引文件坏了：不崩，重新解并写回好的索引
local idx = "./cache/azwreader/idx_" .. md5(T) .. ".lua"
check("索引文件在", exists(idx), idx)
local f = io.open(idx, "w"); f:write("这不是 lua {{{"); f:close()
local ok3, i3, hit3 = pcall(Cache.extract, T); check("坏索引不崩", ok3 and hit3 == false and exists(i3.html_path))
local _, hit4 = Cache.extract(T); check("坏索引被改好", hit4 == true)
os.remove(idx); os.remove(T); lfs.rmdir("/tmp/azwtest")
-- 4. 不存在的文件：报错但不留垃圾
local ok5 = pcall(Cache.extract, "/tmp/没有这个文件.azw3"); check("不存在的文件报错", ok5 == false)
print(string.format("CACHETEST pass=%d fail=%d", pass, fail))
os.exit(fail == 0 and 0 or 1)
