-- Updates from the real latest release. run.sh sets the installed version to 0.0.1.
return function(T)
    local Updater = require("sleepscreencover_updater")
    local function getVersion()
        return dofile(Updater.plugin_dir .. "/_meta.lua").version
    end
    T.check("starts from 0.0.1", getVersion() == "0.0.1")
    G_reader_settings:saveSetting("sleepscreencover", {})
    T.ui:handleEvent(require("ui/event"):new("NetworkConnected"))
    for __ = 1, 30 do
        T.wait(1)
        if not Updater.is_busy then break end
    end
    T.check("updated", Updater.isNewer(getVersion(), "0.0.1"), getVersion())
end
