--[[--
Updates the plugin from its GitHub releases.

This module should only use long-standing KOReader APIs, and never depend on the rest
of the plugin: it is the way out when a KOReader update breaks the plugin.
--]]--

local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")
local T = ffiUtil.template

local REPO = "KevinCamacho/sleepscreencover.koplugin"
local API_URL = "https://api.github.com/repos/" .. REPO .. "/releases/latest"
local DOWNLOAD_URL = "https://github.com/" .. REPO .. "/releases/download/"
local PLUGIN_DIR_NAME = "sleepscreencover.koplugin"
local ASSET_NAME = PLUGIN_DIR_NAME .. ".zip"
local SETTINGS_KEY = "sleepscreencover"
local CHECK_INTERVAL_S = 24 * 3600
local TASK_TIMEOUT_S = 180

local Updater = {
    plugin_dir = nil,
    running_version = nil,
    is_busy = false,
}

-- Version of the plugin on disk: newer than the running one between an update and a restart.
local function getInstalledVersion()
    local ok, meta = pcall(dofile, Updater.plugin_dir .. "/_meta.lua")
    return ok and type(meta) == "table" and meta.version or "0"
end

function Updater.init(plugin_dir)
    if Updater.plugin_dir then return end -- already done by a previous instance
    Updater.plugin_dir = plugin_dir
    Updater.running_version = getInstalledVersion()
end

function Updater.isNewer(version, other_version)
    local function parse(v)
        local major, minor, patch = v:match("^v?(%d+)%.?(%d*)%.?(%d*)")
        return { tonumber(major) or 0, tonumber(minor) or 0, tonumber(patch) or 0 }
    end
    local a, b = parse(version), parse(other_version)
    for i = 1, 3 do
        if a[i] ~= b[i] then
            return a[i] > b[i]
        end
    end
    return false
end

-- Settings

local function readSettings()
    return G_reader_settings:readSetting(SETTINGS_KEY) or {}
end

local function saveSetting(key, value)
    local settings = readSettings()
    settings[key] = value
    G_reader_settings:saveSetting(SETTINGS_KEY, settings)
end

function Updater.isAutoUpdateEnabled()
    return readSettings().auto_update ~= false
end

function Updater.toggleAutoUpdate()
    saveSetting("auto_update", not Updater.isAutoUpdateEnabled())
end

-- Tasks: these run in a subprocess, so they must not touch the UI or the settings.
-- They throw on failure.

local function httpGet(url)
    local http = require("socket.http")
    local socket = require("socket")
    local socketutil = require("socketutil")
    local chunks = {}
    socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
    local ok, code, headers, status = pcall(function()
        return socket.skip(1, http.request{
            url = url,
            headers = { ["User-Agent"] = PLUGIN_DIR_NAME },
            sink = socketutil.table_sink(chunks),
        })
    end)
    socketutil:reset_timeout()
    if not ok or code ~= 200 then
        error(T("%1: %2", url, tostring(status or code)), 0)
    end
    return table.concat(chunks)
end

local function fetchRelease()
    local data = require("json").decode(httpGet(API_URL))
    local release = { version = data.tag_name:gsub("^v", "") }
    for _, asset in ipairs(data.assets) do
        if asset.name == ASSET_NAME then
            release.url = asset.browser_download_url
            release.sha256 = type(asset.digest) == "string" and asset.digest:match("^sha256:(%x+)$") or nil
        end
    end
    if not release.url or release.url:sub(1, #DOWNLOAD_URL) ~= DOWNLOAD_URL then
        error("no usable download in release " .. release.version, 0)
    end
    return release
end

-- Extracts and checks the new version next to the plugin, leaving the latter untouched.
local function stage(zip_path, staging_dir, version)
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(zip_path) then
        error("cannot open the downloaded file", 0)
    end
    assert(lfs.mkdir(staging_dir))
    -- List first: extracting while iterating is not supported by all versions
    local names = {}
    for entry in arc:iterate() do
        if entry.mode == "file" then
            -- The plugin is a flat folder: anything else is unexpected, and not extracted
            local dir, name = entry.path:match("^([^/]+)/([%w_][%w_%-%.]*)$")
            if dir == PLUGIN_DIR_NAME then
                table.insert(names, name)
            end
        end
    end
    for _, name in ipairs(names) do
        local content = arc:extractToMemory(PLUGIN_DIR_NAME .. "/" .. name)
        if not content then
            error("cannot extract " .. name, 0)
        end
        local path = staging_dir .. "/" .. name
        local file = assert(io.open(path, "wb"))
        local ok, err = file:write(content)
        file:close()
        if not ok or lfs.attributes(path, "size") ~= #content then
            error(T("cannot write %1: %2", name, tostring(err)), 0)
        end
        if name:match("%.lua$") then
            assert(loadfile(path)) -- syntax check
        end
    end
    arc:close()
    assert(lfs.attributes(staging_dir .. "/main.lua", "mode") == "file", "main.lua is missing")
    local meta = dofile(staging_dir .. "/_meta.lua")
    if meta.version ~= version then
        error(T("expected version %1, got %2", version, tostring(meta.version)), 0)
    end
end

local function removeDir(dir)
    if lfs.attributes(dir, "mode") == "directory" then
        ffiUtil.purgeDir(dir)
    end
end

local function installRelease(release)
    local plugin_dir = Updater.plugin_dir
    -- KOReader only loads folders ending with .koplugin, so it will ignore these
    local staging_dir, old_dir = plugin_dir .. ".new", plugin_dir .. ".old"
    local zip_path = plugin_dir .. ".zip"
    removeDir(staging_dir)
    local ok, err = pcall(function()
        local content = httpGet(release.url)
        if release.sha256 and require("ffi/sha2").sha256(content) ~= release.sha256 then
            error("the downloaded file is corrupted", 0)
        end
        local file = assert(io.open(zip_path, "wb"))
        file:write(content)
        file:close()
        stage(zip_path, staging_dir, release.version)
        removeDir(old_dir)
        assert(os.rename(plugin_dir, old_dir))
        local renamed, rename_err = os.rename(staging_dir, plugin_dir)
        if not renamed then
            os.rename(old_dir, plugin_dir)
            error(rename_err, 0)
        end
        removeDir(old_dir)
    end)
    os.remove(zip_path)
    removeDir(staging_dir)
    if not ok then error(err, 0) end
    return true
end

-- Runs task(arg) without blocking the UI, then callback(result) or callback(nil, error).
local function runTask(task, arg, callback)
    local buffer = require("string.buffer")
    local function run()
        local ok, result = pcall(task, arg)
        return ok and { result = result } or { err = tostring(result) }
    end
    local function finish(ret)
        Updater.is_busy = false
        if ret.err then
            logger.warn("SleepScreenCover: update:", ret.err)
        end
        local ok, err = pcall(callback, ret.result, ret.err)
        if not ok then
            logger.warn("SleepScreenCover:", err)
        end
    end
    Updater.is_busy = true
    local pid, read_fd
    if jit.os ~= "OSX" then -- macOS does not allow using the network in a forked process
        pid, read_fd = ffiUtil.runInSubProcess(function(_, write_fd)
            ffiUtil.writeToFD(write_fd, buffer.encode(run()), true)
        end, true)
    end
    if not pid then
        UIManager:scheduleIn(0.1, function() finish(run()) end)
        return
    end
    local deadline = os.time() + TASK_TIMEOUT_S
    local function reap()
        if not ffiUtil.isSubProcessDone(pid) then
            UIManager:scheduleIn(1, reap)
        end
    end
    local function poll()
        local ok, err = pcall(function()
            local is_done = ffiUtil.isSubProcessDone(pid)
            if is_done or ffiUtil.getNonBlockingReadSize(read_fd) ~= 0 then
                local data = ffiUtil.readAllFromFD(read_fd) -- closes it
                if not is_done then reap() end
                local decoded, ret = pcall(buffer.decode, data)
                finish(decoded and type(ret) == "table" and ret or { err = "no answer from subprocess" })
            elseif os.time() > deadline then
                ffiUtil.terminateSubProcess(pid)
                ffiUtil.readAllFromFD(read_fd)
                reap()
                finish{ err = "timeout" }
            else
                UIManager:scheduleIn(1, poll)
            end
        end)
        if not ok then
            Updater.is_busy = false
            logger.warn("SleepScreenCover:", err)
        end
    end
    UIManager:scheduleIn(1, poll)
end

-- UI

function Updater.isRestartNeeded()
    return Updater.isNewer(getInstalledVersion(), Updater.running_version)
end

function Updater.getMenuText()
    if Updater.isRestartNeeded() then
        return T(_("Restart KOReader to use version %1"), getInstalledVersion())
    end
    return T(_("Check for updates (version %1)"), Updater.running_version)
end

local function showMessage(text, timeout)
    local InfoMessage = require("ui/widget/infomessage")
    local message = InfoMessage:new{ text = text, timeout = timeout }
    UIManager:show(message)
    return message
end

local function askForRestart(version)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = T(_("Sleep screen cover %1 is installed.\n\nRestart KOReader now to use it?"), version),
        ok_text = _("Restart"),
        cancel_text = _("Later"),
        ok_callback = function()
            UIManager:broadcastEvent(require("ui/event"):new("Restart"))
        end,
    })
end

local function installNow(release)
    local message = showMessage(_("Downloading update…"))
    runTask(installRelease, release, function(installed, err)
        UIManager:close(message)
        if installed then
            askForRestart(release.version)
        else
            showMessage(T(_("Could not install the update:\n%1"), err))
        end
    end)
end

--- Checks for updates at the user's request.
function Updater.checkNow()
    if Updater.isRestartNeeded() then
        askForRestart(getInstalledVersion())
        return
    end
    if Updater.is_busy then return end
    require("ui/network/manager"):runWhenOnline(function()
        if Updater.is_busy then return end
        local message = showMessage(_("Checking for updates…"))
        runTask(fetchRelease, nil, function(release, err)
            UIManager:close(message)
            if not release then
                showMessage(T(_("Could not check for updates:\n%1"), err))
                return
            end
            saveSetting("last_check", os.time())
            if not Updater.isNewer(release.version, getInstalledVersion()) then
                showMessage(_("Sleep screen cover is up to date."), 3)
                return
            end
            local ConfirmBox = require("ui/widget/confirmbox")
            UIManager:show(ConfirmBox:new{
                text = T(_("Sleep screen cover %1 is available (you have %2)."), release.version, getInstalledVersion()),
                ok_text = _("Install"),
                ok_callback = function() installNow(release) end,
            })
        end)
    end)
end

--- Silently checks for and installs updates, at most once a day. Never turns Wi-Fi on.
function Updater.autoUpdate()
    if Updater.is_busy or not Updater.isAutoUpdateEnabled() then return end
    local elapsed = os.time() - (readSettings().last_check or 0)
    if elapsed >= 0 and elapsed < CHECK_INTERVAL_S then return end -- (negative if the clock was changed)
    runTask(fetchRelease, nil, function(release)
        if not release then return end -- try again on next connection
        saveSetting("last_check", os.time())
        if not Updater.isNewer(release.version, getInstalledVersion()) then return end
        runTask(installRelease, release, function(installed)
            if not installed then return end
            local Notification = require("ui/widget/notification")
            UIManager:show(Notification:new{
                text = T(_("Sleep screen cover %1 installed: restart KOReader to use it"), release.version),
            })
        end)
    end)
end

return Updater
