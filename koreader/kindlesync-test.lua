-- 步骤 611：kindlesync 插件两个基础模块的真机测试（不开界面）。用法（在 /mnt/us/koreader 里）：./luajit /tmp/kindlesync-test.lua /mnt/us/documents/NAS
require("setupkoenv")
package.path = "plugins/azwreader.koplugin/?.lua;plugins/kindlesync.koplugin/?.lua;" .. package.path
local lfs = require("libs/libkoreader-lfs")
local Cache = require("azwcache")
local Krds = require("krds")
local KP = require("kindlepos")
local dir = arg[1]
local pass, fail = 0, 0
local function check(name, cond, extra) if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. " " .. tostring(extra or "")) end end
-- 一、kindlepos 的合成用例。原生位置 pos 对应 raw 的第 pos+16 个字节（从 0 数）
local pad = string.rep("x", 16)
local function snip(body, pos) return KP.snippets(pad .. body, pos) end
local r = snip("<p>一二三四五六七八九十甲乙丙丁戊己庚辛壬癸子丑</p>", 3)
check("正好在文字开头", r[1] and r[1].text == "一二三四五六七八九十甲乙丙丁戊己庚辛" and r[1].exact and r[1].off == 19, r[1] and r[1].text)
r = snip("<p>一二三四五六七八九十甲乙丙丁</p>", 3 + 6)
check("在文字中间", r[1] and r[1].text == "三四五六七八九十甲乙丙丁" and r[1].exact, r[1] and r[1].text)
r = snip("<p class=\"a\">一二三四五六七八九十</p>", 5)
check("落在标签里 → 标签后的文字，不算 exact", r[1] and r[1].text == "一二三四五六七八九十" and not r[1].exact, r[1] and r[1].text)
r = snip("<p>短</p><p>这一段足够长可以拿来查找了</p>", 3)
check("太短的一段跳过", r[1] and r[1].text == "这一段足够长可以拿来查找了" and not r[1].exact, r[1] and r[1].text)
r = snip("<p>一二三四五六七八九&amp;十甲乙丙丁戊己庚辛</p>", 3)
check("遇到 & 截断", r[1] and r[1].text == "一二三四五六七八九", r[1] and r[1].text)
r = snip("<p>一二三四<i>五六七八九十甲乙丙丁</i></p>", 3)
check("不跨标签", r[1] and r[1].text == "五六七八九十甲乙丙丁", r[1] and r[1].text)
r = snip("<style>p { margin: 0; padding: 0 }</style><p>正文在样式后面一二三四</p>", 0)
check("跳过 style", r[1] and r[1].text == "正文在样式后面一二三四", r[1] and r[1].text)
r = snip("<p>一二三四五六七八九十</p>", 3 + 1)
check("落在一个汉字中间 → 往后挪到字开头", r[1] and r[1].text == "二三四五六七八九十" and not r[1].exact, r[1] and r[1].text)
r = snip("<p>\n   前面有空白的一段文字一二三</p>", 3)
check("跳过开头空白", r[1] and r[1].text == "前面有空白的一段文字一二三" and not r[1].exact, r[1] and r[1].text)
check("超出范围", #KP.snippets("abc", 100) == 0)
check("全是标签", #snip("<p></p><div></div>", 0) == 0)
-- 一（续）、plain / tail_snippets / squeeze
local body = "<p>一二三四五六七八九十</p><p>甲乙<b>丙丁</b>戊己 &amp; 庚辛&#x4E00;&#19968;</p>"
check("plain 跨段去标签", KP.plain(pad .. body, 3 + 6, 3 + 30 + 4 + 3 + 6) == "三四五六七八九十甲乙", KP.plain(pad .. body, 3 + 6, 3 + 30 + 4 + 3 + 6))
check("plain 还原实体", KP.plain(pad .. body, 37, #body):find("戊己 & 庚辛一一", 1, true) ~= nil, KP.plain(pad .. body, 37, #body))
check("plain 头尾落在标签里", KP.plain(pad .. body, 1, 3 + 30 + 2) == "一二三四五六七八九十", KP.plain(pad .. body, 1, 3 + 30 + 2))
check("squeeze", KP.squeeze(" 一 二\n三\t四\227\128\128五") == "一二三四五")
local t = KP.tail_snippets(pad .. "<p>一二三四五六七八九十</p>", 3 + 15)
check("tail 在文字中间结束", t[1] and t[1].text == "一二三四五", t[1] and t[1].text)
t = KP.tail_snippets(pad .. "<p>一二三四五六七八九十</p><p>甲乙丙丁</p>", 3 + 30 + 4)
check("tail 正好在段尾（落在标签后）→ 退到上一段文字", t[1] and t[1].text == "一二三四五六七八九十", t[1] and t[1].text)
t = KP.tail_snippets(pad .. "<p>一二三四五六七八九十甲乙丙丁戊己庚辛壬癸子丑寅卯</p>", 3 + 72)
check("tail 最多 18 个字", t[1] and t[1].chars == 18 and t[1].text == "七八九十甲乙丙丁戊己庚辛壬癸子丑寅卯", t[1] and t[1].text)
t = KP.tail_snippets(pad .. "<p>一二 三四五六</p>", 3 + 19)
check("tail 遇到空格停", t[1] and t[1].text == "三四五六", t[1] and t[1].text)
t = KP.tail_snippets(pad .. "<p>一二三四<i>五</i></p>", 3 + 12 + 3 + 3)
check("tail 片段太短就再往前找", t[1] and t[1].text == "一二三四", t[1] and t[1].text)
-- 一（再续）、反方向：find_pos / page_snippets
local rawx = pad .. "<p>一二三四五六七八九十</p><p>重复的一句话重复的一句话</p><p>中间隔开很多字" .. string.rep("字", 300) .. "</p><p>重复的一句话重复的一句话</p>"
local pp, nn = KP.find_pos(rawx, "一二三四五六七八", 0)
check("find_pos 唯一", pp == 3 and nn == 1, tostring(pp) .. "," .. tostring(nn))
pp, nn = KP.find_pos(rawx, "重复的一句话重复的", 0.99)
check("find_pos 多处取离预期近的", nn == 2 and pp > 900, tostring(pp) .. "," .. tostring(nn))
check("find_pos 找不到", KP.find_pos(rawx, "没有这句话", 0.5) == nil)
local ps = KP.page_snippets("短\n  这是足够长的一行文字可以用来查找定位\n第二行也足够长可以拿来用一二三")
check("page_snippets 跳过短行", ps[1] and ps[1].text == "这是足够长的一行文字可以用来查找定位" and ps[1].line == 2 and ps[2] and ps[2].line == 3, ps[1] and ps[1].text)
check("page_snippets 空", #KP.page_snippets("") == 0 and #KP.page_snippets(nil) == 0)
-- 二、krds 的坏输入
check("不是 KRDS", Krds.parse("hello world!") == nil)
check("截断的 KRDS 不崩", pcall(Krds.parse, "\0\0\0\0\0\26\177\38\254\0\0\5ab"))
check("不存在的文件：lpr 是 nil，annotations 也是 nil（不能是空表）", Krds.lpr("/tmp/没有.azw3f") == nil and Krds.annotations("/tmp/没有.azw3r") == nil)
do
    local sig = "\0\0\0\0\0\26\177\38"
    check("整数被截断：返回 nil 不抛错", Krds.parse(sig .. "\1\0\0") == nil)
    check("长整数被截断", Krds.parse(sig .. "\2\0\0\0") == nil)
    check("字符串长度被截断", Krds.parse(sig .. "\3\0\0") == nil)
    check("多一个 }", Krds.parse(sig .. "\255") == nil)
    check("少一个 }", Krds.parse(sig .. "\254\0\0\1a\1\0\0\0\5") == nil)
    check("配对的块能解析", Krds.parse(sig .. "\254\0\0\1a\1\0\0\0\5\255") ~= nil)
    check("不认识的类型码", Krds.parse(sig .. "\8") == nil)
    check("不是字符串", Krds.parse(nil) == nil)
    lfs.mkdir("/tmp/kstest2")
    for name, content in pairs({ empty = "", junk = "这不是 KRDS 文件", cut = sig .. "\254\0\0\29annotation.personal.highlight\3\0\0\3" .. "123" }) do
        local pth = "/tmp/kstest2/" .. name .. ".azw3r"; local fh = io.open(pth, "wb"); fh:write(content); fh:close()
        check("坏的划线文件（" .. name .. "）→ annotations 返回 nil", Krds.annotations(pth) == nil)
        os.remove(pth)
    end
    lfs.rmdir("/tmp/kstest2")
end
-- 二（续）、改写 lpr：只在内存里改，逐字节核对；再对一个临时副本真的写一次
local function slurp(pth) local fh = io.open(pth, "rb"); if not fh then return nil end; local d = fh:read("*a"); fh:close(); return d end
do
    local any
    for f in lfs.dir(dir) do
        local sdr = dir .. "/" .. f
        if f:match("%.sdr$") and lfs.attributes(sdr, "mode") == "directory" then
            for n in lfs.dir(sdr) do if n:match("%.azw3f$") then any = any or (sdr .. "/" .. n) end end
        end
    end
    check("找到一份真的 azw3f 做样本", any ~= nil)
    for f in lfs.dir(dir) do                      -- 每一份真的 azw3f：内存里改写、自检、读回（不碰磁盘）
        local sdr = dir .. "/" .. f
        if f:match("%.sdr$") and lfs.attributes(sdr, "mode") == "directory" then
            for n in lfs.dir(sdr) do
                if n:match("%.azw3f$") then
                    local d0 = slurp(sdr .. "/" .. n); local o = Krds.with_lpr(d0, 4321, 1795800000)
                    check("with_lpr 样本 " .. f, o ~= nil and #Krds.parse(o) == #Krds.parse(d0))
                end
            end
        end
    end
    if any then
        local data = slurp(any); local old = Krds.lpr(any)
        for _, newpos in ipairs({ 0, 7, 123456, 99999999 }) do
            local out, err = Krds.with_lpr(data, newpos, 1795800000)
            check("with_lpr " .. newpos, out ~= nil, err)
            if out then
                local tk = Krds.parse(out); local b = Krds.blocks(tk, "lpr")[1]; local u, l
                for _, t in ipairs(b) do if t.k == "U" then u = t.v elseif t.k == "L" then l = t.v end end
                check("with_lpr 读回 " .. newpos, u == tostring(newpos) and l == 1795800000 * 1000, tostring(u) .. " " .. tostring(l))
                check("with_lpr 长度只差位置字符串 " .. newpos, #out - #data == #tostring(newpos) - #tostring(old.pos))
                -- 接口只收"秒"，原文件里的时间带毫秒；所以拿"原文件也按秒重写一遍"的结果来比：除了时间的毫秒部分，必须逐字节相同
                local back, norm = Krds.with_lpr(out, old.pos, old.time), Krds.with_lpr(data, old.pos, old.time)
                check("with_lpr 改回去和原文件逐字节相同 " .. newpos, back ~= nil and back == norm and #back == #data)
            end
        end
        check("with_lpr 拒绝负数", Krds.with_lpr(data, -5, 1) == nil)
        check("with_lpr 拒绝小数", Krds.with_lpr(data, 1.5, 1) == nil)
        check("with_lpr 拒绝坏文件", Krds.with_lpr("garbage", 5, 1) == nil)
        check("with_lpr 拒绝没有 lpr 的文件", Krds.with_lpr("\0\0\0\0\0\26\177\38\254\0\0\3abc\255", 5, 1) == nil)
        lfs.mkdir("/tmp/kstest"); local cp = "/tmp/kstest/x.azw3f"; local fh = io.open(cp, "wb"); fh:write(data); fh:close()
        local okw, errw = Krds.write_lpr(cp, 4242, 1795800001, "/tmp/kstest/x.bak")
        check("write_lpr 成功", okw == true, errw)
        check("write_lpr 备份和原文件相同", slurp("/tmp/kstest/x.bak") == data)
        local got = Krds.lpr(cp); check("write_lpr 读回", got and got.pos == 4242 and got.time == 1795800001)
        check("write_lpr 没留临时文件", lfs.attributes(cp .. ".kstmp") == nil)
        check("样本原文件没被碰", slurp(any) == data)
        -- 在用户分区（FAT、中文目录名）上真的写一次：副本放在 koreader 目录下，不碰任何书的记录
        local fat = "/mnt/us/koreader/cache/kstest-fat"; lfs.mkdir(fat); lfs.mkdir(fat .. "/中文 目录.sdr")
        local cp2 = fat .. "/中文 目录.sdr/样本a0fa.azw3f"; fh = io.open(cp2, "wb"); fh:write(data); fh:close()
        local okf, errf = Krds.write_lpr(cp2, 31415, 1795800002, fat .. "/样本.bak.azw3f", fat .. "/样本.kstmp")
        check("write_lpr 在 FAT 分区上成功（覆盖已有文件）", okf == true, errf)
        local gotf = Krds.lpr(cp2); check("FAT 上读回", gotf and gotf.pos == 31415)
        check("FAT 上没留临时文件", lfs.attributes(fat .. "/样本.kstmp") == nil and lfs.attributes(cp2 .. ".kstmp") == nil)
        check("FAT 上备份是原件", slurp(fat .. "/样本.bak.azw3f") == data)
        local okb = Krds.write_lpr(cp2, 27182, 1795800003, "/没有这个目录/x.bak", fat .. "/样本.kstmp")
        check("备份写不了 → 不写，原文件不动", okb == nil and Krds.lpr(cp2).pos == 31415)
        os.remove(cp2); os.remove(fat .. "/样本.bak.azw3f"); lfs.rmdir(fat .. "/中文 目录.sdr"); lfs.rmdir(fat)
        os.remove(cp); os.remove("/tmp/kstest/x.bak"); lfs.rmdir("/tmp/kstest")
    end
end
-- 三、真书：每本有记录的书，读位置和划线，换成文字
local names = {}
for f in lfs.dir(dir) do if f:match("%.azw3$") then names[#names + 1] = f end end
table.sort(names)
local with_lpr, total_hl, exact_hl = 0, 0, 0
for _, f in ipairs(names) do
    local base = f:gsub("%.azw3$", ""); local sdr = dir .. "/" .. base .. ".sdr"
    local ff, fr
    if lfs.attributes(sdr, "mode") == "directory" then
        for n in lfs.dir(sdr) do if n:match("%.azw3f$") then ff = sdr .. "/" .. n elseif n:match("%.azw3r$") then fr = sdr .. "/" .. n end end
    end
    if ff then
        local lpr = Krds.lpr(ff)
        local ann = fr and Krds.annotations(fr) or {}
        local ok, info = pcall(Cache.extract, dir .. "/" .. f)
        local rawf = ok and io.open(info.html_path:gsub("book%.html$", "raw.ml"), "rb")
        local raw = rawf and rawf:read("*a"); if rawf then rawf:close() end
        check("有 raw.ml " .. f, raw and #raw > 1000)
        if lpr and raw then
            with_lpr = with_lpr + 1
            local c = KP.snippets(raw, lpr.pos)
            check("位置能换成文字 " .. f, #c > 0)
            print(string.format("LPR %s pos=%d (%.1f%%) time=%s → %s「%s」", base, lpr.pos, 100 * lpr.pos / #raw, os.date("%m-%d %H:%M", lpr.time or 0), (c[1] and c[1].exact) and "" or "(近似)", c[1] and c[1].text or "?"))
        end
        for _, a in ipairs(ann) do
            if a.kind == "highlight" and raw then
                total_hl = total_hl + 1
                local c = KP.snippets(raw, a.s)
                if c[1] and c[1].exact then exact_hl = exact_hl + 1 end
                if c[1] and c[1].exact then
                    local back, hits = KP.find_pos(raw, c[1].text, a.s / #raw)
                    check("往返：划线开头 → 片段 → 找回同一个位置 " .. a.s, back == a.s, tostring(back) .. " hits=" .. tostring(hits))
                end
                local want = KP.squeeze(KP.plain(raw, a.s, a.e)); local tl = KP.tail_snippets(raw, a.e)[1]
                check("划线有文字 " .. a.s, #want > 0)
                check("划线结尾片段和文字对得上 " .. a.s, tl and (want:sub(-#tl.text) == tl.text or tl.text:sub(-#want) == want), tl and (tl.text .. " | " .. want:sub(-40)))
                if base:match("撒哈拉") then print(string.format("  HL %d-%d %s「%s」", a.s, a.e, (c[1] and c[1].exact) and "" or "(近似)", c[1] and c[1].text or "?")) end
            end
        end
        if #ann > 0 then print(string.format("ANN %s 划线/笔记 %d 条", base, #ann)) end
    end
end
print(string.format("有阅读位置的书 %d 本；划线 %d 条，其中开头正好落在文字上的 %d 条", with_lpr, total_hl, exact_hl))
check("至少一本有阅读位置", with_lpr >= 1)
print(string.format("SYNCTEST pass=%d fail=%d", pass, fail))
os.exit(fail == 0 and 0 or 1)
