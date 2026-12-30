-- Updates, with a fake server: only a sane release may replace the plugin
return function(T)
    local Updater = require("sleepscreencover_updater")
    local http = require("socket.http")
    local json = require("json")
    local lfs = require("libs/libkoreader-lfs")
    local sha256 = require("ffi/sha2").sha256
    local plugin_dir = Updater.plugin_dir
    local prefix = "sleepscreencover.koplugin/"
    local download_url = "https://github.com/KevinCamacho/sleepscreencover.koplugin/releases/download/v99/"

    require("ui/network/manager").runWhenOnline = function(__, callback) callback() end
    jit.os = "Linux" -- have the updater use a subprocess, as on devices

    local function getVersion()
        return dofile(plugin_dir .. "/_meta.lua").version
    end
    local current = getVersion()

    local function meta(version)
        return string.format("return { version = %q }", version)
    end

    local function zip(files)
        local path = os.getenv("KO_HOME") .. "/release.zip"
        local writer = require("ffi/archiver").Writer:new{}
        writer:open(path, "zip")
        for name, content in pairs(files) do
            writer:addFileFromMemory(name, content)
        end
        writer:close()
        local file = io.open(path, "rb")
        local data = file:read("*a")
        file:close()
        return data
    end

    local function serve(version, data, options)
        options = options or {}
        http.request = function(request)
            if request.url:find("^https://api%.github%.com/") then
                request.sink(json.encode{
                    tag_name = "v" .. version,
                    assets = { {
                        name = "sleepscreencover.koplugin.zip",
                        browser_download_url = options.url or download_url .. "sleepscreencover.koplugin.zip",
                        digest = "sha256:" .. (options.sha256 or sha256(data)),
                    } },
                })
            else
                request.sink(data)
            end
            request.sink(nil)
            return 1, 200, {}, "HTTP/1.1 200 OK"
        end
    end

    local function isClean()
        return lfs.attributes(plugin_dir .. "/main.lua") and not lfs.attributes(plugin_dir .. ".new")
           and not lfs.attributes(plugin_dir .. ".old") and not lfs.attributes(plugin_dir .. ".zip")
    end

    local function updateNow(name, expected_version, expected_text)
        Updater.updateNow()
        for __ = 1, 10 do
            T.wait(1)
            if not Updater.is_busy then break end
        end
        local text = T.top().text or ""
        T.check(name, getVersion() == expected_version and isClean() and text:find(expected_text, 1, true), text)
        T.closeDialogs()
    end

    serve(current, "")
    updateNow("up to date", current, "up to date")
    local good = { [prefix .. "main.lua"] = "return {}", [prefix .. "_meta.lua"] = meta("99.0.0") }
    serve("99.0.0", zip(good), { sha256 = "00" })
    updateNow("bad checksum", current, "corrupted")
    serve("99.0.0", "not a zip")
    updateNow("not a zip", current, "Could not install")
    serve("99.0.0", zip{ [prefix .. "main.lua"] = "return {{", [prefix .. "_meta.lua"] = meta("99.0.0") })
    updateNow("syntax error", current, "Could not install")
    serve("99.0.0", zip{ [prefix .. "_meta.lua"] = meta("99.0.0") })
    updateNow("missing main.lua", current, "main.lua is missing")
    serve("99.0.0", zip{ [prefix .. "main.lua"] = "return {}", [prefix .. "_meta.lua"] = meta("98.0.0") })
    updateNow("wrong version", current, "expected version")
    serve("99.0.0", zip(good), { url = "https://example.com/sleepscreencover.koplugin.zip" })
    updateNow("download from elsewhere", current, "no usable download")
    http.request = function() return nil, "host not found" end
    updateNow("offline", current, "host not found")
    http.request = function() os.exit(1) end
    updateNow("subprocess dies", current, "no answer")
    serve("99.0.0", zip(good))
    updateNow("good release", "99.0.0", "is installed")

    local function autoUpdate()
        Updater.autoUpdate()
        local has_started = Updater.is_busy
        for __ = 1, 10 do
            T.wait(1)
            if not Updater.is_busy then break end
        end
        return has_started
    end

    serve("99.1.0", zip{
        [prefix .. "main.lua"] = "return {}",
        [prefix .. "_meta.lua"] = meta("99.1.0"),
        [prefix .. "../evil.lua"] = "return {}",
        ["other/evil.lua"] = "return {}",
    })
    G_reader_settings:saveSetting("sleepscreencover", { auto_update = false })
    T.check("automatic: does nothing when disabled", not autoUpdate())
    G_reader_settings:saveSetting("sleepscreencover", { last_check = os.time() - 3600 })
    T.check("automatic: at most once a day", not autoUpdate())
    G_reader_settings:saveSetting("sleepscreencover", { last_check = os.time() - 25 * 3600 })
    T.check("automatic: installs", autoUpdate() and getVersion() == "99.1.0" and isClean(), getVersion())
    T.check("nothing written outside of the plugin", not lfs.attributes("plugins/evil.lua") and not lfs.attributes("other"))
    T.check("asks for a restart", Updater.getMenuText():find("Restart", 1, true))
end
