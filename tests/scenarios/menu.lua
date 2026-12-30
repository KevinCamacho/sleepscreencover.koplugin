-- Our settings must be easy to find: on the first page of Settings > Screen > Sleep screen
return function(T)
    if T.case == "menu_library" then T.openLibrary() end
    T.ui.menu:onShowMenu()
    T.wait()
    local touch_menu = T.ui.menu.menu_container[1]
    for i, tab in ipairs(touch_menu.tab_item_table) do
        if T.findItem(tab, "Screen") then
            touch_menu:switchMenuTab(i)
            T.wait(0.3)
            break
        end
    end
    for __, text in ipairs{ "Screen", "Sleep screen", "Sleep screen cover" } do
        local item, index = T.findItem(touch_menu.item_table, text)
        T.check(text .. " is on the first page", item and index <= touch_menu.perpage)
        if not item then return end
        touch_menu:onMenuSelect(item)
        T.wait(0.3)
    end
    T.screenshot("menu")
    T.check("four entries", #touch_menu.item_table == 4)
end
