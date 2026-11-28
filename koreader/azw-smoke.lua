-- 步骤 610：不开界面，直接用 KOReader 的 luajit 调 azwreader 插件的解包函数，把一个文件夹里的 .azw3 逐本解一遍。
-- 用法（在 /mnt/us/koreader 里）：./luajit /tmp/azw-smoke.lua /mnt/us/documents/NAS
require("setupkoenv")
package.path = "plugins/azwreader.koplugin/?.lua;" .. package.path
local lfs = require("libs/libkoreader-lfs")
local Extractor = require("kf8extractor")
local dir = arg[1]
local names = {}
for f in lfs.dir(dir) do if f:match("%.azw3$") then names[#names + 1] = f end end
table.sort(names)
local bad = 0
for _, f in ipairs(names) do
    local t0 = os.time()
    local ok, info = pcall(Extractor.extract, dir .. "/" .. f)
    if ok and info and info.html_path then
        print(string.format("OK  %3ds html=%d toc=%d cover=%s title=%s | %s", os.time() - t0, lfs.attributes(info.html_path, "size") or -1,
            info.toc and #info.toc or -1, info.cover_path and "yes" or "no", tostring(info.metadata and info.metadata.title), f))
    else
        bad = bad + 1; print("BAD " .. f .. " :: " .. tostring(info))
    end
end
print(string.format("SMOKE total=%d bad=%d", #names, bad))
os.exit((bad == 0 and #names > 0) and 0 or 1)
