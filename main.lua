--[[--
Lets the user pick any image inside a book as the sleep screen cover for that book.

Everything that depends on KOReader internals lives in sleepscreencover_picker and is
only ever called through pcall: if a KOReader update breaks it, KOReader keeps its own
behaviour, and the updater (kept independent from the picker) can still fetch a fix.

@module koplugin.SleepScreenCover
--]]--

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")

local function tryRequire(name)
    local ok, module = pcall(require, name)
    if ok then return module end
    logger.warn("SleepScreenCover: cannot load", name, module)
end

local Picker = tryRequire("sleepscreencover_picker")
local Updater = tryRequire("sleepscreencover_updater")

local SleepScreenCover = WidgetContainer:extend{
    name = "sleepscreencover",
    is_doc_only = false,
    settings_key = "sleepscreencover", -- lets the plugin manager delete our settings
}

-- Returns a function that never throws: errors are logged, and fallback is returned.
local function guard(func, fallback)
    return function(...)
        local ok, ret = pcall(func, ...)
        if ok then return ret end
        logger.warn("SleepScreenCover:", ret)
        return fallback
    end
end

function SleepScreenCover:init()
    if Updater then
        guard(Updater.init)(self.path)
    end
    self.ui.menu:registerToMainMenu(self)
    if Picker then
        self.picker_active = guard(Picker.attach, false)(self.ui)
    end
end

function SleepScreenCover:onNetworkConnected()
    if Updater then
        Updater.autoUpdate()
    end
end

function SleepScreenCover:addToMainMenu(menu_items)
    local sub_item_table = {}
    if self.picker_active then
        table.insert(sub_item_table, {
            text = _("How to choose a cover"),
            keep_menu_open = true,
            callback = guard(function() Picker.showHelp() end),
        })
        table.insert(sub_item_table, {
            text_func = guard(function() return Picker.getRestoreText(self.ui) end, _("Restore original cover")),
            enabled_func = guard(function() return Picker.hasCustomCover(self.ui) end, false),
            callback = guard(function() Picker.confirmRestore(self.ui) end),
            separator = true,
        })
    else
        table.insert(sub_item_table, {
            text = _("Not compatible with this KOReader version"),
            enabled = false,
            separator = true,
        })
    end
    if Updater then
        table.insert(sub_item_table, {
            text_func = guard(function() return Updater.getMenuText() end, _("Update now")),
            keep_menu_open = true,
            callback = guard(function() Updater.updateNow() end),
        })
        table.insert(sub_item_table, {
            text = _("Install updates automatically"),
            checked_func = guard(function() return Updater.isAutoUpdateEnabled() end, false),
            callback = guard(function() Updater.toggleAutoUpdate() end),
        })
    end
    local menu_item = {
        text = _("Sleep screen cover"),
        sub_item_table = sub_item_table,
    }
    -- Go into KOReader's own Sleep screen menu. We don't use a sorting_hint, as KOReader can't
    -- build its menu if the hinted one is gone: without it, we'd just be in the first tab.
    local sleep_screen_menu = menu_items.screensaver and menu_items.screensaver.sub_item_table
    if type(sleep_screen_menu) == "table" and #sleep_screen_menu > 0 then
        sleep_screen_menu[#sleep_screen_menu].separator = true
        table.insert(sleep_screen_menu, menu_item)
    else
        menu_items.sleepscreencover = menu_item
    end
end

return SleepScreenCover
