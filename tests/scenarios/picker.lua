-- Choosing and restoring covers, in a book
return function(T)
    local DocSettings = require("docsettings")
    local file = T.ui.document.file

    T.check("picker is active", T.ui.sleepscreencover and T.ui.sleepscreencover.picker_active)
    T.check("original cover", T.getSleepCover() == "main")

    for page, cover in pairs{ [2] = "red", [3] = "blue", [4] = "green" } do
        T.gotoPage(page)
        T.longPress()
        T.check(cover .. ": viewer opens, without our menu", T.isViewer(T.top()))
        T.gesture("hold")
        T.wait(0.2)
        T.check(cover .. ": menu shows while the finger is down", not T.isViewer(T.top()))
        T.gesture("hold_release", T.x, T.y + 3)
        T.wait()
        T.check(cover .. ": menu stays once the finger is lifted", not T.isViewer(T.top()))
        T.screenshot("menu_" .. cover)
        T.tap("Use as sleep screen cover")
        T.check(cover .. ": confirmed", T.top().text == "Sleep screen cover set for this book.")
        T.closeDialogs()
        local shown = T.getSleepCover()
        T.check(cover .. ": on the sleep screen", shown == cover, shown)
    end

    T.gotoPage(2)
    T.longPress()
    T.gesture("pan", T.x + 100)
    T.wait(0.1)
    T.gesture("pan_release", T.x + 100)
    T.wait()
    T.check("dragging does not open the menu", T.isViewer(T.top()))

    T.longPress()
    T.tap("Restore original cover")
    T.tap("Restore")
    T.check("custom cover removed", DocSettings:findCustomCoverFile(file) == nil)
    T.closeViewer()
    T.check("original cover restored", T.getSleepCover() == "main")

    T.gotoPage(5)
    T.longPress()
    T.check("long-press on text is not affected", not T.isViewer(T.top()))
    T.closeDialogs()

    -- A custom cover that is not ours, and a sleep screen that does not show covers
    T.gotoPage(2)
    T.longPress()
    DocSettings:flushCustomCover(file, "resources/koreader.png")
    G_reader_settings:saveSetting("screensaver_type", "disable")
    T.longPress()
    T.tap("Use as sleep screen cover")
    T.check("asks before replacing", T.top().ok_text == "Replace")
    T.tap("Replace")
    T.check("offers to show covers", T.top().ok_text == "Show covers")
    T.tap("Show covers")
    T.check("covers enabled", G_reader_settings:readSetting("screensaver_type") == "cover")
    T.closeViewer()
    T.check("replaced", T.getSleepCover() == "red")
end
