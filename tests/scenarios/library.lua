-- A cover chosen in a book, then restored from the library
return function(T)
    local DocSettings = require("docsettings")
    local file = T.ui.document.file

    T.gotoPage(2)
    T.longPress()
    T.longPress()
    T.tap("Use as sleep screen cover")
    T.closeDialogs()
    T.openLibrary()
    T.check("in the library", T.ui and not T.ui.document)
    T.check("chosen cover on the sleep screen", T.getSleepCover() == "red")

    local menu_items = {}
    T.ui.sleepscreencover:addToMainMenu(menu_items)
    local restore_item = menu_items.sleepscreencover.sub_item_table[2]
    T.check("names the last book", T.getItemText(restore_item):find("omnibus", 1, true))
    T.check("restore is enabled", restore_item.enabled_func())
    restore_item.callback()
    T.wait()
    T.tap("Restore")
    T.check("custom cover removed", DocSettings:findCustomCoverFile(file) == nil)
    T.check("book setting removed", not DocSettings:open(file):isTrue("sleepscreencover"))
    T.check("restore is disabled", not restore_item.enabled_func())
    T.check("original cover restored", T.getSleepCover() == "main")
end
