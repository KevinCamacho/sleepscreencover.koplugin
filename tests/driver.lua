--[[--
Test driver, installed as a plugin in the KOReader under test. Once the book is open, it
runs the scenario, a function given the helpers below, then quits. Gestures are sent as
events, so they go through KOReader's real gesture handling.
--]]--

local Event = require("ui/event")
local Geom = require("ui/geometry")
local ImageViewer = require("ui/widget/imageviewer")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local time = require("ui/time")

local Driver = WidgetContainer:extend{
    name = "zztestdriver",
    is_doc_only = false,
}

local T = {
    case = os.getenv("TEST_CASE"),
    ui = nil,
    x = Screen:getWidth() / 2,
    y = Screen:getHeight() / 2,
}

function T.log(...)
    local t = {}
    for i = 1, select("#", ...) do
        t[i] = tostring((select(i, ...))):gsub("\n", " ")
    end
    print("TEST " .. table.concat(t, " "))
    io.stdout:flush()
end

function T.check(name, condition, ...)
    T.log(condition and "PASS" or "FAIL", name, ...)
end

-- Lets KOReader run for a while
function T.wait(seconds)
    local co = coroutine.running()
    UIManager:scheduleIn(seconds or 0.6, function()
        local ok, err = coroutine.resume(co)
        if not ok then
            T.log("FAIL error in scenario:", err)
            os.exit(3)
        end
    end)
    coroutine.yield()
end

function T.gesture(ges, x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = ges,
        pos = Geom:new{ x = x or T.x, y = y or T.y, w = 0, h = 0 },
        relative = { x = 0, y = 0 },
        time = time.now(),
    }))
end

function T.longPress()
    T.gesture("hold")
    T.wait(0.2)
    T.gesture("hold_release")
    T.wait()
end

-- Not getTopmostVisibleWidget(), as one scenario breaks it
function T.top()
    return UIManager:getNthTopWidget()
end

function T.isViewer(widget)
    return getmetatable(widget) == ImageViewer
end

function T.closeDialogs()
    while T.top() ~= T.ui and T.top().name ~= "ReaderUI" and T.top().name ~= "filemanager" and T.top().name ~= "homescreen" do
        UIManager:close(T.top())
    end
end

function T.closeViewer()
    T.top():onClose()
    T.wait()
end

function T.gotoPage(page)
    T.ui:handleEvent(Event:new("GotoPage", page))
    T.wait()
end

-- Taps a button of the top widget, where its label is actually drawn: other plugins may
-- replace KOReader's buttons with their own, which do not all know their position.
function T.tap(text)
    local function find(widget, depth)
        if type(widget) ~= "table" or depth > 30 then return end
        for i = 1, #widget do
            local found = find(widget[i], depth + 1)
            if found then return found end
        end
        if widget.text == text and widget.paintTo then return widget end
    end
    local label = find(T.top(), 0)
    local x, y
    if label then
        local orig_paintTo = label.paintTo
        label.paintTo = function(this, bb, paint_x, paint_y)
            x, y = paint_x, paint_y
            return orig_paintTo(this, bb, paint_x, paint_y)
        end
        UIManager:setDirty(T.top(), "ui")
        UIManager:forceRePaint()
        label.paintTo = orig_paintTo
    end
    if not x then
        T.log("FAIL no button:", text)
        return
    end
    local size = label:getSize()
    T.gesture("tap", x + size.w / 2, y + size.h / 2)
    T.wait(1)
end

-- Saved in tests/.cache/runs/<case>/shots
function T.screenshot(name)
    UIManager:forceRePaint()
    Screen:shot(os.getenv("TEST_SHOTS") .. "/" .. name .. ".png")
end

-- Shows the sleep screen, and returns the name of the cover on it
function T.getSleepCover()
    local Screensaver = require("ui/screensaver")
    Screensaver:setup()
    Screensaver:show()
    UIManager:forceRePaint()
    -- This is inside a colored square of the test covers
    local color = Screen.bb:getPixel(math.floor(Screen:getWidth() * 0.39), math.floor(Screen:getHeight() * 0.42)):getColorRGB32()
    Screensaver:close()
    T.wait()
    local covers = { main = { 0, 0, 0 }, red = { 200, 30, 30 }, blue = { 30, 30, 200 }, green = { 30, 160, 30 } }
    for name, c in pairs(covers) do
        if math.abs(color.r - c[1]) < 12 and math.abs(color.g - c[2]) < 12 and math.abs(color.b - c[3]) < 12 then
            return name
        end
    end
    return string.format("unknown (%d,%d,%d)", color.r, color.g, color.b)
end

function T.openLibrary()
    local FileManager = require("apps/filemanager/filemanager")
    T.ui:onClose()
    FileManager:showFiles()
    T.wait(2)
    T.ui = FileManager.instance
    T.closeDialogs()
end

-- Texts of menu items
function T.getItemText(item)
    return item.text or item.text_func and item.text_func()
end

function T.findItem(items, text)
    for i, item in ipairs(items) do
        if T.getItemText(item) == text then return item, i end
    end
end

local is_started = false

function Driver:init()
    if is_started or not self.ui.document then return end
    is_started = true
    T.ui = self.ui
    UIManager:scheduleIn(3, function()
        local co = coroutine.create(function()
            T.closeDialogs()
            G_reader_settings:saveSetting("screensaver_type", "cover")
            dofile(os.getenv("TEST_SCENARIO"))(T)
            T.log("DONE")
            UIManager:quit(0)
        end)
        local ok, err = coroutine.resume(co)
        if not ok then
            T.log("FAIL error in scenario:", err)
            os.exit(3)
        end
    end)
end

return Driver
