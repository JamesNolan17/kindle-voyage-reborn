local CreDocument = require("document/credocument")
local Document = require("document/document")
local Cache = require("azwcache")     -- 步骤 611：文件没变就不重新解包
local RenderImage = require("ui/renderimage")
local logger = require("logger")

local AZW3Document = CreDocument:extend{
    provider = "azwreader",
    provider_name = "AZW/KF8 Reader",
}

function AZW3Document:init()
    local original = self.file
    local ok, info, hit = pcall(Cache.extract, original)
    if not ok then
        error("AZW3 extraction failed: " .. tostring(info))
    end
    self._azw_info = info
    self._azw_render_file = info.html_path
    logger.info("AZW/KF8 Reader: rendering", original, "from", self._azw_render_file, hit and "(cached)" or "(extracted)")
    CreDocument.init(self)
end

function AZW3Document:loadDocument(full_document)
    if not self._loaded then
        local only_metadata = full_document == false
        if self._document:loadDocument(self._azw_render_file, only_metadata) then
            self._loaded = true
        end
    end
    return self._loaded
end


function AZW3Document:getToc()
    local source_toc = self._azw_info and self._azw_info.toc
    if not source_toc or #source_toc == 0 then
        return CreDocument.getToc(self)
    end

    -- Resolve the inline KF8 fragment anchors only after CREngine has built its
    -- DOM.  Returning both page and xpointer gives ReaderToc accurate chapter
    -- divisions as well as precise navigation without modifying book content.
    self:loadDocument()
    local toc = {}
    local last_page = 1
    for _, item in ipairs(source_toc) do
        local xp = item.anchor
        local page
        if xp and self:isXPointerInDocument(xp) then
            local ok, resolved = pcall(self.getPageFromXPointer, self, xp)
            if ok and type(resolved) == "number" and resolved > 0 then
                page = resolved
            end
        end

        -- A malformed target should not make KOReader reject the whole ToC.
        -- Keep ordering stable and use the previous valid page as a fallback.
        page = page or last_page
        if page < last_page then page = last_page end
        last_page = page
        toc[#toc + 1] = {
            title = item.title,
            depth = item.depth or 1,
            page = page,
            xpointer = xp,
        }
    end
    return toc
end

function AZW3Document:getDocumentProps()
    local props = CreDocument.getDocumentProps(self) or {}
    local meta = self._azw_info and self._azw_info.metadata or {}
    if meta.title and meta.title ~= "" then props.title = meta.title end
    if meta.author and meta.author ~= "" then props.authors = meta.author; props.author = meta.author end
    if meta.language and meta.language ~= "" then props.language = meta.language end
    if meta.publisher and meta.publisher ~= "" then props.publisher = meta.publisher end
    if meta.description and meta.description ~= "" then props.description = meta.description end
    return props
end

-- ZenOS may hand KOReader a cached metadata table. Fill missing author/title
-- fields from the AZW3 EXTH data even in that path.
function AZW3Document:getProps(cached_doc_metadata)
    local props = Document.getProps(self, cached_doc_metadata) or {}
    local meta = self._azw_info and self._azw_info.metadata or {}
    if (not props.title or props.title == "") and meta.title and meta.title ~= "" then props.title = meta.title end
    if (not props.authors or props.authors == "") and meta.author and meta.author ~= "" then props.authors = meta.author end
    if (not props.author or props.author == "") and meta.author and meta.author ~= "" then props.author = meta.author end
    if (not props.language or props.language == "") and meta.language and meta.language ~= "" then props.language = meta.language end
    if (not props.description or props.description == "") and meta.description and meta.description ~= "" then props.description = meta.description end
    return props
end

-- 步骤 614（Claude 加）：封面墙优先用"为黑白小图增强过的封面"（NAS 生成、同步脚本留在本机 thumb-cache/ 里的那份，和原生主页用的是同一张），
-- 没有就用书里自带的。文件名 = 书文件名按网址规则编码 + ".jpg"。关掉：settings.reader.lua 里 ["azwreader_enhanced_covers"] = false。
local ENH_DIR = "/mnt/us/claude/thumb-cache/"
local function enhanced_cover(file)
    local gs = rawget(_G, "G_reader_settings")
    if gs and gs.isFalse and gs:isFalse("azwreader_enhanced_covers") then return nil end
    local name = type(file) == "string" and file:match("([^/]+)$")
    if not name then return nil end
    local enc = name:gsub("[^A-Za-z0-9%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)
    local p = ENH_DIR .. enc .. ".jpg"
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(p, "mode") == "file" and (lfs.attributes(p, "size") or 0) > 2000 then return p end
    return nil
end
AZW3Document._enhanced_cover = enhanced_cover     -- 给测试用

function AZW3Document:getCoverPageImage()
    local okp, enh = pcall(enhanced_cover, self.file)
    if okp and enh then
        local ok, image = pcall(function() return RenderImage:renderImageFile(enh, false, nil, nil) end)
        if ok and image then return image end
    end
    local cover = self._azw_info and self._azw_info.cover_path
    if cover then
        local ok, image = pcall(function()
            return RenderImage:renderImageFile(cover, false, nil, nil)
        end)
        if ok and image then return image end
        logger.warn("AZW/KF8 Reader: failed to render cover", cover)
    end
    return CreDocument.getCoverPageImage(self)
end

return AZW3Document
