--[[--
Adds a long-press menu to the image viewer opened from a book, and saves the viewed
image as the book's custom cover, which is what KOReader shows on the sleep screen.
--]]--

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local ImageViewer = require("ui/widget/imageviewer")
local InfoMessage = require("ui/widget/infomessage")
local RenderImage = require("ui/renderimage")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen

-- Set in the book settings when the custom cover comes from us
local COVER_SETTING = "sleepscreencover"

local Picker = {}

local function showMessage(text)
    UIManager:show(InfoMessage:new{ text = text })
end

-- Runs func from a button; the user asked for something, so tell them when it fails.
local function try(func, ...)
    local ok, err = pcall(func, ...)
    if not ok then
        logger.warn("SleepScreenCover:", err)
        pcall(showMessage, _("Sleep screen cover: this did not work.\nThe plugin may need an update for this KOReader version."))
    end
end

function Picker.hasCustomCover(ui)
    return DocSettings:findCustomCoverFile(ui.document.file) ~= nil
end

function Picker.showHelp()
    showMessage(_("1. Long-press an image in the book to open it.\n2. Long-press the opened image.\n3. Choose 'Use as sleep screen cover'."))
end

-- Writes the image to a PNG file, not larger than needed to fill the screen.
local function writeImage(image, path)
    local w, h = image:getWidth(), image:getHeight()
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local scale = math.max(math.max(screen_w, screen_h) / math.max(w, h),
                           math.min(screen_w, screen_h) / math.min(w, h))
    local bb = image
    if scale < 1 then
        bb = RenderImage:scaleBlitBuffer(image, math.ceil(w * scale), math.ceil(h * scale), false)
    end
    local ok, err = pcall(bb.writePNG, bb, path)
    if bb ~= image then
        bb:free()
    end
    if not ok then error(err) end
    local size = lfs.attributes(path, "size")
    if not size or size == 0 then
        error("could not write " .. path)
    end
    return size
end

local function saveCover(ui, image)
    local file = ui.document.file
    local tmp_file = DataStorage:getDataDir() .. "/sleepscreencover.png"
    local ok, err = pcall(function()
        local size = writeImage(image, tmp_file)
        ui.bookinfo:setCustomCoverFromImage(file, tmp_file)
        local cover_file = DocSettings:findCustomCoverFile(file)
        if not cover_file then
            error("custom cover was not saved")
        end
        if lfs.attributes(cover_file, "size") ~= size then
            os.remove(cover_file) -- truncated (disk full?): better have the original cover
            error("custom cover was not fully saved")
        end
    end)
    os.remove(tmp_file)
    if not ok then error(err) end
    ui.doc_settings:makeTrue(COVER_SETTING)
end

-- The cover is saved, but KOReader may be set to show something else when sleeping.
local function checkSleepScreenSettings(ui)
    if G_reader_settings:readSetting("screensaver_type") == "cover"
            and not ui.doc_settings:isTrue("exclude_screensaver") then
        showMessage(_("Sleep screen cover set for this book."))
        return
    end
    UIManager:show(ConfirmBox:new{
        text = _("Cover set, but KOReader is currently not set to show this book's cover on the sleep screen.\n\nShow book covers on the sleep screen?"),
        ok_text = _("Show covers"),
        ok_callback = function()
            G_reader_settings:saveSetting("screensaver_type", "cover")
            ui.doc_settings:delSetting("exclude_screensaver")
        end,
    })
end

local function setCover(ui, viewer)
    local progress = InfoMessage:new{ text = _("Setting sleep screen cover…") }
    UIManager:show(progress)
    UIManager:forceRePaint()
    local ok, err = pcall(saveCover, ui, viewer.image)
    UIManager:close(progress)
    if not ok then error(err) end
    checkSleepScreenSettings(ui)
end

local function restoreCover(ui)
    local cover_file = DocSettings:findCustomCoverFile(ui.document.file)
    if cover_file then
        assert(os.remove(cover_file))
    end
    ui.doc_settings:delSetting(COVER_SETTING)
    ui.doc_settings:getCustomCoverFile(true) -- reset cover file cache
    UIManager:broadcastEvent(Event:new("InvalidateMetadataCache", ui.document.file))
    UIManager:broadcastEvent(Event:new("BookMetadataChanged"))
end

function Picker.confirmRestore(ui)
    UIManager:show(ConfirmBox:new{
        text = _("Restore the original cover of this book?"),
        ok_text = _("Restore"),
        ok_callback = function()
            try(restoreCover, ui)
        end,
    })
end

local function showDialog(ui, viewer)
    local has_custom_cover = Picker.hasCustomCover(ui)
    local dialog
    dialog = ButtonDialog:new{
        buttons = {
            {{
                text = _("Use as sleep screen cover"),
                callback = function()
                    UIManager:close(dialog)
                    if has_custom_cover and not ui.doc_settings:isTrue(COVER_SETTING) then
                        UIManager:show(ConfirmBox:new{
                            text = _("This book already has a custom cover, set outside of this plugin.\n\nReplace it?"),
                            ok_text = _("Replace"),
                            ok_callback = function()
                                try(setCover, ui, viewer)
                            end,
                        })
                    else
                        try(setCover, ui, viewer)
                    end
                end,
            }},
            {{
                text = _("Restore original cover"),
                enabled = has_custom_cover,
                callback = function()
                    UIManager:close(dialog)
                    try(Picker.confirmRestore, ui)
                end,
            }},
            {{
                text = _("Cancel"),
                callback = function()
                    UIManager:close(dialog)
                end,
            }},
        },
    }
    UIManager:show(dialog)
end

local function isLongPress(viewer, start_pos, end_pos)
    -- Long-press and drag pans the image, which does nothing (so, we can
    -- tolerate a less steady finger) when the image is not zoomed in.
    local threshold = Screen:scaleBySize(viewer.scale_factor == 0 and 20 or 5)
    return math.abs(end_pos.x - start_pos.x) < threshold
       and math.abs(end_pos.y - start_pos.y) < threshold
end

-- Only this viewer instance is modified, and its own handlers are always called.
local function attachToViewer(ui, viewer)
    local orig_onHold, orig_onHoldRelease = viewer.onHold, viewer.onHoldRelease
    if type(orig_onHold) ~= "function" or type(orig_onHoldRelease) ~= "function" then return end
    -- When the viewer opens, the finger is still down from the long-press on the page: having
    -- no start_pos has us ignore its release.
    local start_pos
    viewer.onHold = function(this, arg, ges, ...)
        start_pos = ges and ges.pos and { x = ges.pos.x, y = ges.pos.y }
        return orig_onHold(this, arg, ges, ...)
    end
    viewer.onHoldRelease = function(this, arg, ges, ...)
        local ret = orig_onHoldRelease(this, arg, ges, ...)
        local ok, err = pcall(function()
            if start_pos and isLongPress(this, start_pos, ges.pos) then
                showDialog(ui, this)
            end
        end)
        start_pos = nil
        if not ok then
            logger.warn("SleepScreenCover:", err)
        end
        return ret
    end
end

--- Hooks into the reader. Returns true if this KOReader has all that we need.
function Picker.attach(ui)
    local highlight = ui.highlight
    if not (highlight and type(highlight.onHold) == "function"
            and ui.bookinfo and type(ui.bookinfo.setCustomCoverFromImage) == "function"
            and type(DocSettings.findCustomCoverFile) == "function"
            and type(UIManager.getTopmostVisibleWidget) == "function") then
        logger.warn("SleepScreenCover: this KOReader version is not supported")
        return false
    end
    local orig_onHold = highlight.onHold
    highlight.onHold = function(...)
        local ret = orig_onHold(...)
        local ok, err = pcall(function()
            local widget = UIManager:getTopmostVisibleWidget()
            if widget and getmetatable(widget) == ImageViewer and not rawget(widget, "onHoldRelease") then
                attachToViewer(ui, widget)
            end
        end)
        if not ok then
            logger.warn("SleepScreenCover:", err)
        end
        return ret
    end
    return true
end

return Picker
