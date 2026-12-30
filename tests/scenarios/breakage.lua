-- Whatever breaks, KOReader must keep working: images open, the menu opens, and the sleep
-- screen shows a cover. See run_case in run.sh for the cases that are not handled here.
return function(T)
    local UIManager = require("ui/uimanager")
    -- Cases where choosing a cover is not affected
    local works = T.case == "break_menu_gone" or T.case == "break_updater"

    if T.case == "break_api_error" then
        T.ui.bookinfo.setCustomCoverFromImage = function() error("simulated") end
    elseif T.case == "break_uimanager" then
        UIManager.getTopmostVisibleWidget = function() error("simulated") end
    end

    T.gotoPage(2)
    T.longPress()
    local viewer = T.top()
    T.check("image opens", T.isViewer(viewer))
    local image = viewer.image
    if T.case == "break_viewer" then viewer.image = nil end
    T.longPress()
    if T.top() ~= viewer then
        T.tap("Use as sleep screen cover")
        T.check("tells the outcome", (T.top().text or ""):find(works and "cover set" or "did not work", 1, true))
        UIManager:close(T.top())
    else
        T.check("no menu", not works)
    end
    viewer.image = image
    T.closeViewer()
    T.check("sleep screen", T.getSleepCover() == (works and "red" or "main"))

    -- The updater is the way out, so it must stay available
    local menu_items = {}
    T.ui.sleepscreencover:addToMainMenu(menu_items)
    local has_updater = false
    for __, item in ipairs(menu_items.sleepscreencover.sub_item_table) do
        has_updater = has_updater or T.getItemText(item):find("Update now", 1, true) ~= nil
    end
    T.check("updater", has_updater == (T.case ~= "break_updater"))

    T.ui.menu:onShowMenu()
    T.wait()
    T.check("menu opens", T.ui.menu.menu_container ~= nil)
end
