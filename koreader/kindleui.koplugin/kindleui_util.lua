-- kindleui 的小工具：颜色、字体、图标、文字控件。（Claude，kindleui 第一版）
-- 这里只用 KOReader v2026.07.1 源码里核对过的接口；每个函数出错都由调用方的 pcall 接住。
-- 所有尺寸的基准：原生截图是 1072×1448（Kindle Voyage），别的屏幕按宽度等比缩放。
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local TextWidget = require("ui/widget/textwidget")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Screen = Device.screen

local U = {}

U.BASE_W = 1072
U.C_BLACK = Blitbuffer.COLOR_BLACK
U.C_WHITE = Blitbuffer.COLOR_WHITE
-- 原生的分隔线和"搜索"占位字是 #999999（在主页截图 x5.png 上量的）
U.C_LINE = Blitbuffer.COLOR_GRAY_9 or Blitbuffer.COLOR_DARK_GRAY
U.C_GRAY7 = Blitbuffer.COLOR_GRAY_7 or Blitbuffer.COLOR_DARK_GRAY       -- 原生底部"九宫格"那一半的灰（实测灰度 119 = 0x77）

U.DEFAULT_ICON_DIR = "/mnt/us/claude/ui/kindleui-icons"
-- 系统界面字体可能在的目录（先找到哪个用哪个）
local FONT_DIRS = {
    "/usr/java/lib/fonts/",
    "/var/local/font/mnt/zh-Hans_font/fonts/",
}

local function is_file(path)
    return type(path) == "string" and path ~= "" and lfs.attributes(path, "mode") == "file"
end
U.isFile = is_file

-- ---------------------------------------------------------------- 字体

-- Font:getFace(名字, 字号) 只认两种名字：KOReader 自己 fonts/ 目录下的相对路径，或者"字体列表"里的文件。
-- 系统的 STHeiti 被 KOReader 的字体列表拉黑了（fontlist.lua 的 kindle_fonts_blacklist），所以走第一种：
-- 给一个从 ./fonts 出发、用很多个 ../ 退到根目录的相对路径（退过头也还是根目录）。
local function face_name_for(path)
    if path:sub(1, 1) == "/" then
        return string.rep("../", 16) .. path:sub(2)
    end
    return path
end

local function find_font(setting_key, filenames)
    local custom = G_reader_settings:readSetting(setting_key)
    if is_file(custom) then return custom end
    for _, dir in ipairs(FONT_DIRS) do
        for _, fn in ipairs(filenames) do
            if is_file(dir .. fn) then return dir .. fn end
        end
    end
    return nil
end

local font_names      -- { regular = 名字或 false, bold = 名字或 false }
local function resolve_fonts()
    if font_names then return font_names end
    font_names = { regular = false, bold = false }
    local r = find_font("kindleui_font", { "STHeitiMedium.ttf" })
    local b = find_font("kindleui_font_bold", { "STHeitiBold.ttf" })
    if r then font_names.regular = face_name_for(r) end
    if b then font_names.bold = face_name_for(b) end
    logger.info("KindleUI: fonts:", r or "(KOReader cfont)", b or "(synthesized bold)")
    return font_names
end

-- Font:getFace 收到的字号还要过一遍 Screen:scaleBySize；这里反过来算"要得到 px 个像素该传多少"。
local unit
local function size_for_px(px)
    if not unit then
        local v = Screen:scaleBySize(1000)
        unit = (type(v) == "number" and v > 0) and v / 1000 or 1
    end
    return (px + 0.5) / unit
end

local function get_face(name, px)
    local ok, face = pcall(Font.getFace, Font, name, size_for_px(px))
    if not ok or not face then return nil end
    -- 差了一两个像素（换算的取整方式和预想的不一样）就再校一次
    if type(face.size) == "number" and face.size ~= px then
        local ok2, face2 = pcall(Font.getFace, Font, name, size_for_px(px + (px - face.size)))
        if ok2 and face2 then face = face2 end
    end
    return face
end

local broken_font = {}   -- 取不到的字体名记下来，不再反复试（每试一次 KOReader 都会记一条错误日志）

-- 返回 字体对象, 是否还需要 KOReader 合成粗体
function U.face(px, bold)
    local names = resolve_fonts()
    local name = bold and names.bold or names.regular
    local synth = false
    if bold and not name then
        name = names.regular
        synth = true
    end
    if name and not broken_font[name] then
        local face = get_face(name, px)
        if face then return face, synth end
        broken_font[name] = true
        logger.warn("KindleUI: system font not usable, falling back to KOReader UI font:", name)
    end
    -- 退回 KOReader 的界面字体（cfont = NotoSans，中文走它自带的回退字体）
    local face = get_face("cfont", px)
    if not face then error("KindleUI: no usable font") end
    return face, bold and true or false
end

-- 单行文字控件。opts：bold / color / max_width（超宽自动截断加省略号）
function U.text(str, px, opts)
    opts = opts or {}
    local face, synth = U.face(px, opts.bold)
    return TextWidget:new{
        text = tostring(str or ""),
        face = face,
        bold = synth,
        fgcolor = opts.color or U.C_BLACK,
        padding = 0,                 -- 不要上下留白：这样 getBaseline() 就是"控件顶到基线"的距离，好按基线摆位置
        max_width = opts.max_width,
    }
end

-- ---------------------------------------------------------------- 图标

function U.iconDir()
    local d = G_reader_settings:readSetting("kindleui_icon_dir")
    if type(d) ~= "string" or d == "" then d = U.DEFAULT_ICON_DIR end
    return (d:gsub("/+$", ""))
end

local ICON_EXTS = { ".png", ".svg" }
function U.userIconPath(name)
    local dir = U.iconDir()
    for _, ext in ipairs(ICON_EXTS) do
        local p = dir .. "/" .. name .. ext
        if is_file(p) then return p end
    end
    return nil
end

-- 用户目录里的图标。is_icon = true：夜间模式下不再反相一次（跟着界面一起黑白颠倒），带透明底的会先铺到白底上。
-- PNG 默认按原始像素 1:1 画（从这台设备的系统包里提出来的素材本来就是这块屏幕的尺寸，四周带透明留白也没关系）；
-- 只有比"最大框"还大（多半是别的分辨率的素材）才等比缩进量到的"墨迹框"。SVG 没有固定像素，直接按墨迹框等比渲染。
local function user_icon(path, ink_w, ink_h, max_w, max_h)
    if path:sub(-4):lower() ~= ".svg" then
        local iw = ImageWidget:new{ file = path, is_icon = true, alpha = false }
        local sz = iw:getSize()
        if sz.w <= max_w and sz.h <= max_h then return iw end
        iw:free()
    end
    local iw = ImageWidget:new{
        file = path, width = ink_w, height = ink_h, scale_factor = 0,   -- 0 = 等比缩到框里
        is_icon = true, alpha = false,
    }
    iw:getSize()        -- 现在就渲染一次：文件坏了在这里就报错，不留到画屏幕的时候
    return iw
end

-- 取一个图标控件（有 getSize / paintTo / free）。先找用户目录里的 <name>.png / .svg，
-- 没有或坏了就用 KOReader 自带的 fallback（resources/icons/mdlight/<fallback>.svg，画成 fallback_size 见方）。
-- 都没有返回 nil（调用方自己画个替代的）。invert：自带图标反相（"已加书签"的退回样子）。
-- ink_w / ink_h：在原生截图上量到的图标墨迹大小；max_w / max_h：这个位置最多容得下多大。
function U.icon(name, ink_w, ink_h, max_w, max_h, fallback, fallback_size, invert)
    local path = U.userIconPath(name)
    if path then
        local ok, iw = pcall(user_icon, path, ink_w, ink_h, max_w, max_h)
        if ok and iw then return iw, true end
        logger.warn("KindleUI: bad icon file, using fallback:", path, iw)
    end
    if fallback then
        local ok, iw = pcall(function()
            local w = IconWidget:new{
                icon = fallback, width = fallback_size, height = fallback_size,
                invert = invert and true or nil,
            }
            w:getSize()
            return w
        end)
        if ok and iw then return iw, false end
        logger.warn("KindleUI: builtin icon failed:", fallback, iw)
    end
    return nil, false
end

-- 这一下该用哪种刷新（集中在这里决定，别处不写夜间模式的判断）。kind：
--   "open"       工具栏层弹出
--   "close"      工具栏层收起（露出书页）
--   "panel"      快捷面板开 / 合
--   "flight"     飞行模式切换后重画状态栏 + 面板第一排
--   "recheck"    飞行模式切换几秒后按真实状态再画一次（内容多半没变，不闪）
--   "brightness" 亮度条那一条     "auto" 自动调整亮度的方框
-- 平常（非夜间）全部是不闪的 "ui"，和以前一样。
-- ---------------------------------------------------------------- 全局夜间模式的两个事实（步骤 631 / 640）
-- 全局开关：/mnt/us/claude/night-mode（on / off），Kindle 上的 night.sh 管。这个文件还没有（功能没用过）时，以 KOReader 自己的设置为准。
-- 夜间波形表：/tmp/claude-wf-night 在 = 内核里的波形表已经换成"黑白对调"的那张，屏幕自己就是黑底白字；
--   这时 KOReader 自己的夜间模式必须关着（它是让驱动反色，叠在一起会反两次、变回白底）。
local NIGHT_FILE, NIGHT_TABLE_MARK = "/mnt/us/claude/night-mode", "/tmp/claude-wf-night"
function U.nightTable()
    local f = io.open(NIGHT_TABLE_MARK, "r")
    if f then f:close(); return true end
    return false
end
function U.nightOn()
    local f = io.open(NIGHT_FILE, "r")
    if f then
        local v = f:read("*l"); f:close()
        if v == "on" then return true elseif v == "off" then return false end
    end
    local ok, v = pcall(function() return G_reader_settings:isTrue("night_mode") end)
    return (ok and v) and true or false
end
-- KOReader 自己的夜间设置现在应该是什么：用着夜间波形表 → 关；否则跟全局开关走
function U.wantOwnNight()
    if U.nightTable() then return false end
    return U.nightOn()
end

-- 夜间模式下不闪的刷新残影很重，按 uimanager.lua:476–505 各类型的含义改用带闪的：
--   弹出、面板开合、飞行模式重画 → "flashui"（"like ui, but flashing … when showing a UI element for the first time,
--     or when closing one, to avoid ghosting"）；
--   收起 → "full"（"high-fidelity flashing refresh"，整屏、露出的是书页；不带区域的 "full" 还会把翻页的残影计数清零）。
--   亮度条、方框是小块、连续点，仍用 "ui"。
-- 注意：KOReader 的"避免界面闪烁"（avoid_flashing_ui）开着时 "flashui" 会被 UIManager 降回 "ui"（uimanager.lua:1141），"full" 不受影响。
-- 步骤 640：屏幕"看起来是不是夜间"不再等于 KOReader 自己的夜间设置——用夜间波形表时 KOReader 的设置是关的，屏上却是黑底。
-- 所以这里问 U.nightOn()（全局开关）。
function U.refreshType(kind)
    if not U.nightOn() then return "ui" end
    if kind == "close" then return "full" end
    if kind == "open" or kind == "panel" or kind == "flight" then return "flashui" end
    return "ui"
end

return U
