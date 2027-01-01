-- =========================================================================
-- RUNNER.LUA - Multi-language runner (LOVE2D, Kotlin, C#/MonoGame, and Rojo live-sync)
-- =========================================================================
local jobs = require("jobs")
local sq = jobs.quote

local runner = {
    kotlinThread = nil,
    kotlinPidFile = nil,
    isRunningKotlin = false,

    gameJob = nil, -- LOVE project started with F5

    rojoJob = nil,
    isRunningRojo = false,
    rojoProjectDir = nil,
    rojoPort = 34872,
}

local kotlinChannel = nil -- a new one per build, so old messages never mix in

local function fileExists(path)
    if not path or path == "" then return false end
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

local function isKotlinTab(tab)
    if not tab then return false end
    return tab.mode == "kotlin" or (tab.name and tab.name:match("%.kts?$") ~= nil)
end


local function isCSharpTab(tab)
    if not tab then return false end
    return tab.mode == "csharp" or (tab.name and tab.name:match("%.cs$") ~= nil)
end

local cachedDotnetBin = nil
local function findDotnetBin()
    if cachedDotnetBin and fileExists(cachedDotnetBin) then return cachedDotnetBin end
    local h = io.popen("command -v dotnet 2>/dev/null")
    if h then
        local p = (h:read("*l") or ""):match("^%s*(.-)%s*$")
        h:close()
        if p ~= "" and fileExists(p) then
            cachedDotnetBin = p
            return p
        end
    end
    local home = os.getenv("HOME") or ""
    for _, c in ipairs({
        home .. "/.dotnet/dotnet",
        "/usr/bin/dotnet",
        "/usr/local/bin/dotnet",
        "/usr/share/dotnet/dotnet",
        "/opt/dotnet/dotnet",
    }) do
        if fileExists(c) then
            cachedDotnetBin = c
            return c
        end
    end
    return nil
end

local function hasCsprojInDir(dir)
    if not dir or dir == "" then return false end
    local h = io.popen("ls -1 " .. sq(dir) .. "/*.csproj 2>/dev/null")
    if not h then return false end
    local first = h:read("*l")
    h:close()
    return first ~= nil and first ~= ""
end

local function findCsprojDir(startDir)
    if not startDir or startDir == "" then return nil end
    local dir = startDir:gsub("[/\\]+$", "")
    if dir == "" then dir = "/" end
    for _ = 1, 12 do
        if hasCsprojInDir(dir) then return dir end
        if dir == "/" then break end
        local parent = dir:match("^(.*)/[^/]+$")
        if not parent or parent == "" then parent = "/" end
        if parent == dir then break end
        dir = parent
    end
    return nil
end

local function markCSharpError(line, tabs, Terminal, statusbar)
    local file, row, msg = line:match("([^%s:\"'%(%)%[%]]+%.cs)%((%d+),%d+%):%s*error%s+([^\r\n]+)")
    if not file then return false end
    row = tonumber(row)
    msg = msg:gsub("%s*%[[^%]]+%.csproj%]%s*$", "")
    local idx = Terminal.findTab(tabs, file)
    local tab = idx and tabs[idx]
    if not tab then
        local baseName = file:match("([^/\\]+)$") or file
        for _, t in ipairs(tabs) do
            if t.name == baseName then tab = t; break end
        end
    end
    if tab then
        tab.errorLine = row
        tab.errorMsg = "[C# ERROR] Line " .. row .. ": " .. msg
    end
    statusbar.set((file:match("([^/\\]+)$") or file) .. ":" .. row .. ": " .. msg, true)
    return true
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
function runner.stopRojo(Terminal)
    if not runner.isRunningRojo then return false, "Rojo is not running." end
    jobs.stop(runner.rojoJob)
    runner.rojoJob = nil
    runner.isRunningRojo = false
    runner.rojoProjectDir = nil
    if Terminal then Terminal.addLine("[ROJO] Stopped live-sync server.") end
    return true, "Rojo live-sync stopped."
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
        runner.stopRojo(Terminal)
    end

    runner.rojoProjectDir = rojoRoot
    runner.isRunningRojo = true
    Terminal.addLine("=== ROJO LIVE-SYNC (" .. rojoRoot .. ") ===")

    local job
    job = jobs.start({
        cwd = rojoRoot,
        cmd = sq(rojoBin) .. " serve " .. sq(rojoRoot) .. " --address 127.0.0.1 --port " .. runner.rojoPort,
        onLine = function(line)
            if line == "" then return end
            Terminal.addLine("[rojo] " .. line)
            local low = line:lower()
            if low:find("error") or low:find("failed") or low:find("address already in use") then
                statusbar.set("Rojo: " .. line, true)
            end
        end,
        onDone = function(code, stopped)
            if runner.rojoJob ~= job then return end -- replaced by a newer server
            runner.rojoJob = nil
            runner.isRunningRojo = false
            runner.rojoProjectDir = nil
            if not stopped then
                statusbar.set("Rojo closed (exit code " .. code .. "). Check Terminal (F3).", code ~= 0)
            end
        end,
    })
    runner.rojoJob = job

    return true, "Rojo LIVE (127.0.0.1:" .. runner.rojoPort .. ") - Connect in Roblox Studio!"
end

local NO_DIALOG = "__NO_DIALOG__"

-- Opens the system file dialog without freezing the window
function runner.pickPath(kind, title, statusbar, onPick)
    if runner.dialogOpen then return end
    runner.dialogOpen = true
    local zenity = "zenity --file-selection " .. (kind == "dir" and "--directory " or "") .. "--title=" .. sq(title)
    local kdialog = "kdialog " .. (kind == "dir" and "--getexistingdirectory" or "--getopenfilename") .. ' "$HOME"'
    local picked
    jobs.start({
        cmd = "if command -v zenity >/dev/null 2>&1; then " .. zenity .. " 2>/dev/null; " ..
            "elif command -v kdialog >/dev/null 2>&1; then " .. kdialog .. " 2>/dev/null; " ..
            "else echo " .. NO_DIALOG .. "; fi",
        onLine = function(line) if line ~= "" then picked = line end end,
        onDone = function()
            runner.dialogOpen = false
            if picked == NO_DIALOG then
                statusbar.set("Install zenity or kdialog for file dialogs, or drag the file here", true)
            elseif picked then
                onPick(picked)
            else
                statusbar.set("Cancelled")
            end
        end,
    })
end

-- Marks the line of a runtime error in its tab, if that file is open.
-- Accepts "Error: main.lua:3: msg" (LOVE) and "lua: /path/main.lua:3: msg"
local function markRuntimeError(line, tabs, Terminal, statusbar)
    local rest = line:match("^Error:%s+(.*)") or line:match("^%S*lua[%w%.%-]*:%s+(.*)")
    if not rest then return false end
    local file, row, msg = Terminal.parseLocation(rest)
    if not file then return false end
    local tab = tabs[Terminal.findTab(tabs, file) or 0]
    if tab then
        tab.errorLine = row
        tab.errorMsg = "[RUNTIME ERROR] Line " .. row .. ": " .. msg
    end
    statusbar.set((file:match("([^/\\]+)$") or file) .. ":" .. row .. ": " .. msg, true)
    return true
end

-- Stops whatever F5/F7 started; used by Shift+F5
function runner.stopAny(Terminal)
    if runner.gameJob and runner.gameJob.running then
        jobs.stop(runner.gameJob)
        return true, "Program stopped."
    end
    if runner.isRunningKotlin then
        jobs.killGroup(runner.kotlinPidFile)
        return true, "Stopping Kotlin..."
    end
    if Terminal.stop() then return true, "Command stopped." end
    if runner.isRunningRojo then return runner.stopRojo(Terminal) end
    return false, "Nothing is running."
end

function runner.shutdown()
    if runner.isRunningKotlin then jobs.killGroup(runner.kotlinPidFile) end
    jobs.stopAll()
end

-- Opens or initializes a Roblox Rojo project folder via zenity/kdialog [F6]
function runner.initOrPickRojoProject(openFileFn, Terminal, statusbar)
    runner.pickPath("dir", "Select Roblox Rojo Project Folder", statusbar, function(dir)
        local ok, msg = runner.openRojoProject(dir, openFileFn, Terminal, statusbar)
        statusbar.set(msg, not ok)
    end)
end

function runner.openRojoProject(dir, openFileFn, Terminal, statusbar)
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

        kotlinChannel = love.thread.newChannel()
        runner.kotlinPidFile = os.tmpname()

        if Terminal and Terminal.open then
            Terminal.open(ktDir, false)
            Terminal.addLine("[F5] Starting Kotlin build...")
        end

        runner.kotlinThread = love.thread.newThread("kotlin_worker.lua")
        runner.kotlinThread:start({
            projectDir = ktDir,
            targetFile = targetFile,
            kotlinFiles = kotlinFiles,
            channel = kotlinChannel,
            pidFile = runner.kotlinPidFile,
            setsid = jobs.hasProgram("setsid")
        })
        runner.isRunningKotlin = true
        return true, "Compiling Kotlin (" .. activeTab.name .. ")..."
    end


    -- 1b. C# / MONOGAME FLOW (dotnet run in nearest .csproj folder)
    if isCSharpTab(activeTab) then
        local dotnetBin = findDotnetBin()
        if not dotnetBin then
            return false, "'dotnet' SDK not found! Install .NET SDK to build/run C# & MonoGame."
        end

        local okActive, activePath = activeTab:save(projectDir, false)
        if not okActive then
            return false, "Failed to save: " .. tostring(activePath)
        end
        activeTab.errorLine = nil
        activeTab.errorMsg = nil

        local fileDir = (activePath or activeTab.filepath or ""):match("^(.*)[/\\][^/\\]+$") or projectDir
        local csprojDir = findCsprojDir(fileDir) or findCsprojDir(projectDir)
        if not csprojDir then
            if Terminal and Terminal.open then
                Terminal.open(fileDir, false)
                Terminal.addLine("[C#] No .csproj found in " .. fileDir .. " (or parent folders).")
                Terminal.addLine("[C#] Tip: create a MonoGame project with: dotnet new mgdesktopgl")
            end
            return false, "No .csproj found! Create one in Terminal (F3): dotnet new mgdesktopgl"
        end

        -- Save any other modified C# tabs inside this project
        for _, tab in ipairs(tabs) do
            if isCSharpTab(tab) and tab ~= activeTab then
                if tab.filepath and tab.filepath:sub(1, #csprojDir + 1) == csprojDir .. "/" and tab:isModified() then
                    local ok, err = tab:save(csprojDir, false)
                    if not ok then return false, "Failed to save: " .. tostring(err) end
                end
                tab.errorLine = nil
                tab.errorMsg = nil
            end
        end

        if runner.gameJob then jobs.stop(runner.gameJob) end
        Terminal.setWorkingDir(csprojDir)
        Terminal.open(csprojDir, false)
        Terminal.addLine("=== DOTNET RUN (" .. csprojDir .. ") ===")

        local marked = false
        runner.gameJob = jobs.start({
            cwd = csprojDir,
            cmd = (jobs.hasProgram("stdbuf") and "stdbuf -oL -eL " or "") .. sq(dotnetBin) .. " run",
            onLine = function(line)
                Terminal.addLine(line)
                if not marked and markCSharpError(line, tabs, Terminal, statusbar) then
                    marked = true
                end
            end,
            onDone = function(code, stopped)
                if code == 127 then
                    statusbar.set("'dotnet' was not found in PATH.", true)
                elseif not stopped and not marked then
                    statusbar.set("dotnet run finished (exit code " .. code .. ")", code ~= 0)
                end
            end,
        })
        return true, "Building & running C# / MonoGame (" .. csprojDir .. ")..."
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
    local targetDir = projectDir
    if activeTab.filepath then
        targetDir = activeTab.filepath:match("^(.*)[/\\][^/\\]+$") or projectDir
    end

    -- Only tabs that belong to this project matter: same folder, below it, or new
    local projectTabs = {}
    for _, tab in ipairs(tabs) do
        if not isKotlinTab(tab) and not isLuauTab(tab) and not isCSharpTab(tab)
            and (not tab.filepath or tab.filepath:sub(1, #targetDir + 1) == targetDir .. "/") then
            table.insert(projectTabs, tab)
        end
    end
    for _, tab in ipairs(projectTabs) do
        tab:checkErrors()
        if tab.errorMsg then
            return false, "Cannot run! Syntax error in " .. tab.name
        end
    end
    for _, tab in ipairs(projectTabs) do
        if tab:isModified() or not tab.filepath then
            local ok, err = tab:save(targetDir)
            if not ok then return false, "Failed to save: " .. tostring(err) end
        end
    end

    -- conf.lua, or any use of love.* in this tab or in the folder's main.lua
    local function usesLove(text) return text ~= nil and text:match("%f[%w_]love%.[a-zA-Z_]+") ~= nil end
    local isLoveProject = fileExists(targetDir .. "/conf.lua") or usesLove(table.concat(activeTab.lines, "\n"))
    local mainFile = io.open(targetDir .. "/main.lua", "r")
    if mainFile then
        isLoveProject = isLoveProject or usesLove(mainFile:read("*a"))
        mainFile:close()
    end

    if not isLoveProject then
        return runner.runLuaInTerminal(activeTab, projectDir, Terminal, statusbar, tabs)
    end
    if not mainFile then
        return false, "LOVE needs a main.lua in " .. targetDir
    end

    if runner.gameJob then jobs.stop(runner.gameJob) end -- F5 again restarts it
    Terminal.setWorkingDir(targetDir)
    Terminal.addLine("=== LOVE: " .. targetDir .. " ===")
    local marked = false
    runner.gameJob = jobs.start({
        cwd = targetDir,
        cmd = (jobs.hasProgram("stdbuf") and "stdbuf -oL -eL " or "") .. "love " .. sq(targetDir),
        onLine = function(line)
            Terminal.addLine(line)
            if not marked and markRuntimeError(line, tabs, Terminal, statusbar) then
                marked = true
                Terminal.open(targetDir, false)
            end
        end,
        onDone = function(code, stopped)
            if code == 127 then
                statusbar.set("'love' was not found. Is LOVE installed and in the PATH?", true)
            elseif not stopped and not marked then
                statusbar.set("LOVE closed (exit code " .. code .. ")", code ~= 0)
            end
        end,
    })
    return true, "Running LOVE2D project (" .. targetDir .. ")..."
end

local luaBin = nil
local function findLuaBin()
    if not luaBin then
        for _, name in ipairs({ "lua", "luajit", "lua5.4", "lua5.3", "lua5.1" }) do
            if jobs.hasProgram(name) then luaBin = name; break end
        end
    end
    return luaBin
end

-- Executes the active .lua file directly inside the integrated Terminal [F7]
function runner.runLuaInTerminal(activeTab, projectDir, Terminal, statusbar, tabs)
    if not activeTab then return false, "No active tab." end
    if isKotlinTab(activeTab) or isLuauTab(activeTab) or isCSharpTab(activeTab) then
        return false, "Active tab is not a Lua (.lua) file."
    end
    if Terminal.isRunning() then
        return false, "Something is still running in the terminal. Shift+F5 stops it."
    end

    activeTab:checkErrors()
    if activeTab.errorMsg then
        return false, "Syntax error in " .. activeTab.name
    end

    local bin = findLuaBin()
    if not bin then return false, "No Lua interpreter found (lua or luajit)" end

    local ok, path = activeTab:save(projectDir or ".", false)
    if not ok then
        return false, "Failed to save: " .. tostring(path)
    end

    local scriptDir = Terminal.getDirFromFilepath(path) or projectDir
    local fileName = path:match("([^/\\]+)$")
    Terminal.open(scriptDir, false)
    -- Line buffering makes print() show up while the script is still running
    local cmd = (jobs.hasProgram("stdbuf") and "stdbuf -oL " or "") .. bin .. " " .. sq("./" .. fileName)
    local marked = false
    Terminal.execute(cmd, {
        label = "=== LUA RUN: " .. activeTab.name .. " ===",
        onLine = function(line)
            marked = markRuntimeError(line, tabs or { activeTab }, Terminal, statusbar) or marked
        end,
        onDone = function(code, stopped)
            if not stopped and not marked then
                statusbar.set(activeTab.name .. " finished (exit code " .. code .. ")", code ~= 0)
            end
        end,
    })
    return true, "Running " .. activeTab.name .. " in Terminal [F3]"
end

-- Drains background messages without blocking the IDE UI
function runner.update(tabs, Terminal, statusbar)
    jobs.update()

    if runner.isRunningKotlin then
        local alive = runner.kotlinThread:isRunning() -- read before draining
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

        if not alive then
            os.remove(runner.kotlinPidFile)
            local threadErr = runner.kotlinThread:getError()
            if threadErr and Terminal and Terminal.addLine then
                Terminal.addLine("[THREAD ERROR] " .. tostring(threadErr))
            end
            runner.isRunningKotlin = false
        end
    end
end


-- ============================================================================
-- C# / MONOGAME EXTRA COMMANDS (F8 Build, Shift+F8 Clean, F9 MGCB Editor)
-- ============================================================================
local function resolveCSharpProject(tabs, projectDir, activeTab, Terminal, saveFirst)
    local dotnetBin = findDotnetBin()
    if not dotnetBin then
        return nil, nil, "'dotnet' SDK not found! Install .NET SDK to build/run C# & MonoGame."
    end

    local startDir = projectDir
    if activeTab then
        if saveFirst and isCSharpTab(activeTab) then
            local okActive, activePath = activeTab:save(projectDir, false)
            if not okActive then
                return nil, nil, "Failed to save: " .. tostring(activePath)
            end
            activeTab.errorLine = nil
            activeTab.errorMsg = nil
            startDir = (activePath or activeTab.filepath or ""):match("^(.*)[/\\][^/\\]+$") or projectDir
        elseif activeTab.filepath then
            startDir = activeTab.filepath:match("^(.*)[/\\][^/\\]+$") or projectDir
        end
    end

    local csprojDir = findCsprojDir(startDir) or findCsprojDir(projectDir)
    if not csprojDir then
        if Terminal and Terminal.open then
            Terminal.open(startDir, false)
            Terminal.addLine("[C#] No .csproj found in " .. startDir .. " (or parent folders).")
            Terminal.addLine("[C#] Tip: create a MonoGame project with: dotnet new mgdesktopgl")
        end
        return nil, nil, "No .csproj found! Create one in Terminal (F3): dotnet new mgdesktopgl"
    end

    if saveFirst and tabs then
        for _, tab in ipairs(tabs) do
            if isCSharpTab(tab) and tab ~= activeTab then
                if tab.filepath and tab.filepath:sub(1, #csprojDir + 1) == csprojDir .. "/" and tab:isModified() then
                    local ok, err = tab:save(csprojDir, false)
                    if not ok then return nil, nil, "Failed to save: " .. tostring(err) end
                end
                tab.errorLine = nil
                tab.errorMsg = nil
            end
        end
    end

    return dotnetBin, csprojDir, nil
end

function runner.buildCSharp(tabs, projectDir, activeTab, Terminal, statusbar, isClean)
    local dotnetBin, csprojDir, err = resolveCSharpProject(tabs, projectDir, activeTab, Terminal, not isClean)
    if not dotnetBin then return false, err end

    local subcmd = isClean and "clean" or "build"
    if runner.gameJob then jobs.stop(runner.gameJob) end
    Terminal.setWorkingDir(csprojDir)
    Terminal.open(csprojDir, false)
    Terminal.addLine("=== DOTNET " .. subcmd:upper() .. " (" .. csprojDir .. ") ===")

    local marked = false
    runner.gameJob = jobs.start({
        cwd = csprojDir,
        cmd = (jobs.hasProgram("stdbuf") and "stdbuf -oL -eL " or "") .. sq(dotnetBin) .. " " .. subcmd,
        onLine = function(line)
            Terminal.addLine(line)
            if not isClean and not marked and markCSharpError(line, tabs, Terminal, statusbar) then
                marked = true
            end
        end,
        onDone = function(code, stopped)
            if code == 127 then
                statusbar.set("'dotnet' was not found in PATH.", true)
            elseif not stopped and not marked then
                if code == 0 then
                    statusbar.set("dotnet " .. subcmd .. " succeeded!", false)
                else
                    statusbar.set("dotnet " .. subcmd .. " failed (exit code " .. code .. ")", true)
                end
            end
        end,
    })
    return true, "Running dotnet " .. subcmd .. " (" .. csprojDir .. ")..."
end

function runner.openMgcbEditor(projectDir, activeTab, Terminal, statusbar)
    local dotnetBin, csprojDir, err = resolveCSharpProject(nil, projectDir, activeTab, Terminal, false)
    if not dotnetBin then return false, err end

    -- Locate Content/Content.mgcb or any .mgcb inside the project
    local mgcbPath = csprojDir .. "/Content/Content.mgcb"
    if not fileExists(mgcbPath) then
        local h = io.popen("find " .. sq(csprojDir) .. " -maxdepth 3 -name '*.mgcb' 2>/dev/null | head -n 1")
        if h then
            local found = (h:read("*l") or ""):gsub("%s+$", "")
            h:close()
            if found ~= "" then mgcbPath = found else mgcbPath = nil end
        else
            mgcbPath = nil
        end
    end

    Terminal.setWorkingDir(csprojDir)
    Terminal.open(csprojDir, false)
    Terminal.addLine("=== MONOGAME MGCB CONTENT EDITOR (" .. csprojDir .. ") ===")

    local arg = mgcbPath and (" " .. sq(mgcbPath)) or ""
    local launchCmd = sq(dotnetBin) .. " mgcb-editor" .. arg .. " || mgcb-editor" .. arg
    jobs.start({
        cwd = csprojDir,
        cmd = launchCmd,
        onLine = function(line) Terminal.addLine(line) end,
        onDone = function(code, stopped)
            if not stopped and code ~= 0 then
                Terminal.addLine("[MGCB] Tip: run 'dotnet tool restore' in " .. csprojDir .. " if mgcb-editor is not installed.")
                statusbar.set("mgcb-editor exited (code " .. code .. ") — check Terminal (F3)", true)
            end
        end,
    })
    return true, "Launching MonoGame MGCB Editor..."
end

return runner
