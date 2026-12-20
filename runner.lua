-- =========================================================================
-- RUNNER.LUA - Multi-language runner (LOVE2D, Kotlin, and Rojo live-sync)
-- =========================================================================
local runner = {
    kotlinThread = nil,
    isRunningKotlin = false,

    rojoThread = nil,
    isRunningRojo = false,
    rojoProjectDir = nil,
    rojoPort = 34872,
    rojoPidFile = "/tmp/oldfool_rojo_" .. tostring(os.time()) .. ".pid",
}

local kotlinChannel = love.thread.getChannel("kotlin_out")
local rojoChannel   = love.thread.getChannel("rojo_out")

local function fileExists(path)
    if not path or path == "" then return false end
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

local function sq(s)
    return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local function isKotlinTab(tab)
    if not tab then return false end
    return tab.mode == "kotlin" or (tab.name and tab.name:match("%.kts?$") ~= nil)
end

local function isLuauTab(tab)
    if not tab then return false end
    return tab.mode == "luau" or (tab.name and tab.name:match("%.luau$") ~= nil)
end

-- Locates the rojo executable even when launched from a desktop menu
local cachedRojoBin = nil
local function findRojoBin()
    if cachedRojoBin and fileExists(cachedRojoBin) then return cachedRojoBin end
    local h = io.popen("command -v rojo 2>/dev/null")
    if h then
        local p = (h:read("*l") or ""):match("^%s*(.-)%s*$")
        h:close()
        if p ~= "" and fileExists(p) then
            cachedRojoBin = p
            return p
        end
    end

    local home = os.getenv("HOME") or ""
    local candidates = {
        home .. "/.rokit/bin/rojo",
        home .. "/.aftman/bin/rojo",
        home .. "/.cargo/bin/rojo",
        home .. "/.local/bin/rojo",
        "/usr/local/bin/rojo",
        "/usr/bin/rojo",
    }
    for _, c in ipairs(candidates) do
        if fileExists(c) then
            cachedRojoBin = c
            return c
        end
    end
    return nil
end

-- Walks up parent directories from a file path to locate default.project.json
function runner.findRojoProjectRoot(filepath)
    if not filepath or filepath == "" then return nil end
    local dir = filepath:match("^(.*)/[^/]+$")
    if not dir then return nil end
    if dir == "" then dir = "/" end

    for _ = 1, 12 do
        if fileExists(dir .. "/default.project.json") then
            return dir
        end
        if dir == "/" then break end
        local parent = dir:match("^(.*)/[^/]+$")
        if not parent or parent == "" then parent = "/" end
        if parent == dir then break end
        dir = parent
    end
    return nil
end

-- Stops any managed rojo serve process cleanly
function runner.stopRojo(Terminal, statusbar)
    local wasRunning = runner.isRunningRojo
    if runner.rojoPidFile and fileExists(runner.rojoPidFile) then
        local f = io.open(runner.rojoPidFile, "r")
        if f then
            local pid = (f:read("*l") or ""):match("^(%d+)")
            f:close()
            if pid then
                os.execute("kill " .. pid .. " 2>/dev/null")
            end
        end
        pcall(os.remove, runner.rojoPidFile)
    end
    runner.isRunningRojo = false
    runner.rojoProjectDir = nil
    if wasRunning then
        if Terminal and Terminal.addLine then Terminal.addLine("[ROJO] Stopped live-sync server.") end
        if statusbar and statusbar.set then statusbar.set("Rojo live-sync stopped.", false) end
        return true, "Rojo live-sync stopped."
    end
    return false, "Rojo is not running."
end

-- Starts rojo serve for a Roblox project root
function runner.startRojo(rojoRoot, Terminal, statusbar)
    local rojoBin = findRojoBin()
    if not rojoBin then
        return false, "Rojo binary not found! Install via rokit/cargo/AUR (see F3 terminal)."
    end

    if runner.isRunningRojo then
        if runner.rojoProjectDir == rojoRoot then
            return true, "Synced to Roblox Studio (Rojo :" .. runner.rojoPort .. ")"
        end
        runner.stopRojo(Terminal, nil)
    end

    rojoChannel:clear()
    runner.rojoPidFile = "/tmp/oldfool_rojo_" .. tostring(os.time()) .. "_" .. tostring(math.random(1000, 9999)) .. ".pid"
    runner.rojoProjectDir = rojoRoot
    runner.isRunningRojo = true

    if Terminal and Terminal.addLine then
        Terminal.addLine("[F5] Starting Rojo in: " .. rojoRoot)
    end

    runner.rojoThread = love.thread.newThread("rojo_worker.lua")
    runner.rojoThread:start({
        rojoBin    = rojoBin,
        projectDir = rojoRoot,
        port       = runner.rojoPort,
        pidFile    = runner.rojoPidFile,
    })

    return true, "Rojo LIVE (127.0.0.1:" .. runner.rojoPort .. ") - Connect in Roblox Studio!"
end

-- Opens or initializes a Roblox Rojo project folder via zenity/kdialog [F6]
function runner.initOrPickRojoProject(openFileFn, Terminal, statusbar)
    local pickerCmd = 'if command -v zenity >/dev/null 2>&1; then zenity --file-selection --directory --title="Select Roblox Rojo Project Folder" 2>/dev/null; elif command -v kdialog >/dev/null 2>&1; then kdialog --getexistingdirectory "$HOME" 2>/dev/null; fi'
    local h = io.popen(pickerCmd)
    local dir = h and (h:read("*l") or ""):match("^%s*(.-)%s*$") or ""
    if h then h:close() end
    if dir == "" then return false, "Cancelled folder selection." end

    -- Initialize Rojo project structure if default.project.json does not exist yet
    if not fileExists(dir .. "/default.project.json") then
        local rojoBin = findRojoBin()
        if rojoBin then
            local initH = io.popen("cd " .. sq(dir) .. " && " .. sq(rojoBin) .. " init 2>&1")
            local out = initH and initH:read("*a") or ""
            if initH then initH:close() end
            if Terminal and Terminal.addLine and out ~= "" then
                Terminal.addLine("[ROJO INIT] " .. out:gsub("%s+$", ""))
            end
        end

        -- Fallback scaffold if rojo init didn't run or failed
        if not fileExists(dir .. "/default.project.json") then
            os.execute("mkdir -p " .. sq(dir .. "/src/server") .. " " .. sq(dir .. "/src/client") .. " " .. sq(dir .. "/src/shared"))
            local pj = io.open(dir .. "/default.project.json", "w")
            if pj then
                pj:write([[{
  "name": "roblox-project",
  "tree": {
    "$className": "DataModel",
    "ServerScriptService": {
      "Server": {
        "$path": "src/server"
      }
    },
    "StarterPlayer": {
      "StarterPlayerScripts": {
        "Client": {
          "$path": "src/client"
        }
      }
    },
    "ReplicatedStorage": {
      "Shared": {
        "$path": "src/shared"
      }
    }
  }
}
]])
                pj:close()
            end
            local sf = io.open(dir .. "/src/server/init.server.luau", "w")
            if sf then
                sf:write("-- Server script synced automatically via Rojo\nprint(\"Hello from Old Fool's IDE -> Roblox Studio!\")\n")
                sf:close()
            end
        end
    end

    -- Auto-open a script from the project so Ctrl+S / F5 work right away
    local openCandidates = {
        dir .. "/src/server/init.server.luau",
        dir .. "/src/server/init.server.lua",
        dir .. "/src/client/init.client.luau",
        dir .. "/src/client/init.client.lua",
        dir .. "/src/shared/init.luau",
        dir .. "/src/shared/Hello.luau",
    }
    local openedAny = false
    for _, cand in ipairs(openCandidates) do
        if fileExists(cand) and openFileFn then
            openFileFn(cand)
            openedAny = true
            break
        end
    end
    if not openedAny and openFileFn then
        local findH = io.popen("find " .. sq(dir) .. " -maxdepth 4 -type f \\( -name '*.luau' -o -name '*.lua' \\) 2>/dev/null | head -n 1")
        local firstFile = findH and (findH:read("*l") or ""):match("^%s*(.-)%s*$") or ""
        if findH then findH:close() end
        if firstFile ~= "" then openFileFn(firstFile) end
    end

    local ok, msg = runner.startRojo(dir, Terminal, statusbar)
    if Terminal and Terminal.open and not ok then Terminal.open(dir) end
    return ok, msg
end

-- Validates tabs, saves them, and launches Kotlin, Roblox/Rojo, or LOVE2D
function runner.run(tabs, projectDir, activeTab, Terminal, statusbar)
    projectDir = projectDir or "."
    activeTab = activeTab or (tabs and tabs[1])

    -- 1. KOTLIN FLOW
    if isKotlinTab(activeTab) then
        if runner.isRunningKotlin then
            return false, "Kotlin build/run already in progress..."
        end

        local okActive, activePath = activeTab:save(projectDir, false)
        if not okActive then
            return false, "Failed to save: " .. tostring(activePath)
        end
        activeTab.errorLine = nil
        activeTab.errorMsg = nil

        local targetFile = activePath or activeTab.filepath or (projectDir .. "/" .. activeTab.name)
        local ktDir = targetFile:match("^(.*)[/\\][^/\\]+$") or projectDir

        local kotlinFiles = {}
        for _, tab in ipairs(tabs) do
            if isKotlinTab(tab) then
                local ok, path = tab:save(ktDir, false)
                if not ok then
                    return false, "Failed to save: " .. tostring(path)
                end
                tab.errorLine = nil
                tab.errorMsg = nil
                local tabDir = path and (path:match("^(.*)[/\\][^/\\]+$") or ktDir) or ktDir
                if path and path:match("%.kt$") and tabDir == ktDir then
                    table.insert(kotlinFiles, path)
                end
            end
        end

        kotlinChannel:clear()

        if Terminal and Terminal.open then
            Terminal.open(ktDir)
            Terminal.addLine("[F5] Starting Kotlin build...")
        end

        runner.kotlinThread = love.thread.newThread("kotlin_worker.lua")
        runner.kotlinThread:start({
            projectDir = ktDir,
            targetFile = targetFile,
            kotlinFiles = kotlinFiles
        })
        runner.isRunningKotlin = true
        return true, "Compiling Kotlin (" .. activeTab.name .. ")..."
    end

    -- 2. ROBLOX / ROJO LIVE-SYNC FLOW (.luau tabs or any file inside a Rojo project)
    local rojoRoot = activeTab and runner.findRojoProjectRoot(activeTab.filepath) or nil
    if isLuauTab(activeTab) or rojoRoot then
        for _, tab in ipairs(tabs) do
            if isLuauTab(tab) then
                tab:checkErrors()
                if tab.errorMsg then
                    return false, "Luau error in " .. tab.name .. " - fix before syncing!"
                end
            end
        end

        -- Save all modified tabs that belong to disk paths
        local savedCount = 0
        for _, tab in ipairs(tabs) do
            if tab.filepath and tab.save then
                local ok, path = tab:save(nil, false)
                if not ok then
                    return false, "Failed to save: " .. tostring(path)
                end
                savedCount = savedCount + 1
            end
        end

        if not rojoRoot then
            rojoRoot = runner.rojoProjectDir or runner.findRojoProjectRoot(projectDir .. "/dummy")
        end
        if not rojoRoot then
            return false, "No default.project.json found! Press F6 to open/create a Roblox Rojo project."
        end

        return runner.startRojo(rojoRoot, Terminal, statusbar)
    end

    -- 3. LUA FLOW (Auto-detect standalone .lua script vs LOVE2D project)
    for _, tab in ipairs(tabs) do
        if not isKotlinTab(tab) and not isLuauTab(tab) then
            tab:checkErrors()
            if tab.errorMsg then
                return false, "Cannot run! Syntax error in " .. tab.name
            end
        end
    end

    local savedTarget = nil
    for _, tab in ipairs(tabs) do
        local ok, path = tab:save(projectDir)
        if not ok then
            return false, "Failed to save: " .. tostring(path)
        end
        if tab == activeTab then savedTarget = path end
    end

    local targetFile = savedTarget or (activeTab and activeTab.filepath) or (projectDir .. "/" .. (activeTab and activeTab.name or "main.lua"))
    local targetDir = targetFile:match("^(.*)[/\\][^/\\]+$") or projectDir
    local codeText = (activeTab and activeTab.lines) and table.concat(activeTab.lines, "\n") or ""
    local isLoveProject = fileExists(targetDir .. "/conf.lua") or (codeText:match("love%.[a-zA-Z_]+") ~= nil)

    if not isLoveProject then
        return runner.runLuaInTerminal(activeTab, projectDir, Terminal, statusbar)
    end

    os.execute("love " .. sq(targetDir) .. " &")
    return true, "Running LOVE2D project (" .. targetDir .. ")..."
end

-- Executes the active .lua file directly inside the integrated Terminal [F7]
function runner.runLuaInTerminal(activeTab, projectDir, Terminal, statusbar)
    if not activeTab then return false, "No active tab." end
    if isKotlinTab(activeTab) or isLuauTab(activeTab) then
        return false, "Active tab is not a Lua (.lua) file."
    end

    activeTab:checkErrors()
    if activeTab.errorMsg then
        return false, "Syntax error in " .. activeTab.name
    end

    local ok, path = activeTab:save(projectDir or ".", false)
    if not ok then
        return false, "Failed to save: " .. tostring(path)
    end

    local luaBin = "lua"
    local h = io.popen("command -v lua 2>/dev/null || command -v luajit 2>/dev/null || command -v lua5.4 2>/dev/null || command -v lua5.1 2>/dev/null")
    if h then
        local found = (h:read("*l") or ""):match("^%s*(.-)%s*$")
        h:close()
        if found ~= "" then luaBin = found end
    end

    if Terminal and Terminal.open then
        local scriptDir = Terminal.getDirFromFilepath and Terminal.getDirFromFilepath(path) or projectDir
        Terminal.open(scriptDir)
        Terminal.addLine("=== LUA RUN: " .. (activeTab.name or path) .. " ===")
        Terminal.execute(string.format('"%s" "%s"', luaBin, path))
    end
    return true, "Executed " .. (activeTab.name or "script.lua") .. " in Terminal [F3]"
end

-- Drains background Kotlin and Rojo worker messages without blocking the IDE UI
function runner.update(tabs, Terminal, statusbar)
    if runner.isRunningKotlin then
        while true do
            local msg = kotlinChannel:pop()
            if not msg then break end

            if msg.type == "status" then
                if statusbar and statusbar.set then statusbar.set(msg.text, false) end
            elseif msg.type == "log" then
                if Terminal and Terminal.addLine then Terminal.addLine(msg.text) end
            elseif msg.type == "compile_error" then
                local file, lineNum, errText = msg.text:match("([^\r\n:]+%.kts?):(%d+):%d+:%s*error:%s*([^\r\n]+)")
                if not file then
                    file, lineNum, errText = msg.text:match("e:%s*file://[^\r\n]*[/\\]([^/\\\r\n:]+%.kts?):(%d+):%d+%s*([^\r\n]+)")
                end
                if file and lineNum then
                    local baseName = file:match("([^/\\]+)$") or file
                    for _, tab in ipairs(tabs) do
                        if tab.name == baseName then
                            tab.errorLine = tonumber(lineNum)
                            tab.errorMsg = "[KOTLIN ERROR] Line " .. lineNum .. ": " .. errText
                            break
                        end
                    end
                end
                if statusbar and statusbar.set then statusbar.set("Kotlin compile error! Check Terminal (F3).", true) end
            elseif msg.type == "error" then
                if Terminal and Terminal.addLine then Terminal.addLine("[ERROR] " .. msg.text) end
                if statusbar and statusbar.set then statusbar.set(msg.text, true) end
            elseif msg.type == "done" then
                runner.isRunningKotlin = false
                local lower = msg.text:lower()
                local isErr = (lower:find("fail") ~= nil) or (lower:find("error") ~= nil) or (lower:find("abort") ~= nil)
                if statusbar and statusbar.set then statusbar.set(msg.text, isErr) end
            end
        end

        if runner.kotlinThread and not runner.kotlinThread:isRunning() then
            local threadErr = runner.kotlinThread:getError()
            if threadErr and Terminal and Terminal.addLine then
                Terminal.addLine("[THREAD ERROR] " .. tostring(threadErr))
            end
            runner.isRunningKotlin = false
        end
    end

    -- Drain Rojo Live-Sync messages
    if runner.isRunningRojo or rojoChannel:getCount() > 0 then
        while true do
            local msg = rojoChannel:pop()
            if not msg then break end

            if msg.type == "status" then
                if statusbar and statusbar.set then statusbar.set(msg.text, false) end
            elseif msg.type == "log" then
                if Terminal and Terminal.addLine then Terminal.addLine(msg.text) end
            elseif msg.type == "error" then
                if Terminal and Terminal.addLine then Terminal.addLine("[ROJO ERROR] " .. msg.text) end
                if statusbar and statusbar.set then statusbar.set("Rojo: " .. msg.text, true) end
            elseif msg.type == "done" then
                runner.isRunningRojo = false
                runner.rojoProjectDir = nil
                if statusbar and statusbar.set then statusbar.set(msg.text, false) end
            end
        end

        if runner.rojoThread and not runner.rojoThread:isRunning() then
            local threadErr = runner.rojoThread:getError()
            if threadErr and Terminal and Terminal.addLine then
                Terminal.addLine("[ROJO THREAD ERROR] " .. tostring(threadErr))
            end
            runner.isRunningRojo = false
        end
    end
end

return runner
