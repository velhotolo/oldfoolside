-- =========================================================================
-- RUNNER.LUA — Dual Runner (LÖVE2D + Async Kotlin Thread)
-- =========================================================================
local runner = {
    kotlinThread = nil,
    isRunningKotlin = false
}

local kotlinChannel = love.thread.getChannel("kotlin_out")

local function isKotlinTab(tab)
    if not tab then return false end
    return tab.mode == "kotlin" or (tab.name and tab.name:match("%.kts?$") ~= nil)
end

-- Validates tabs, saves them, and launches either Kotlin or LÖVE2D
function runner.run(tabs, projectDir, activeTab, Terminal, abyss)
    projectDir = projectDir or "."
    activeTab = activeTab or (tabs and tabs[1])

    -- KOTLIN FLOW
    if isKotlinTab(activeTab) then
        if runner.isRunningKotlin then
            return false, "Kotlin build/run already in progress..."
        end

        local kotlinFiles = {}
        for _, tab in ipairs(tabs) do
            if isKotlinTab(tab) then
                local ok, path = tab:save(projectDir, false)
                if not ok then
                    return false, "Failed to save: " .. tostring(path)
                end
                tab.errorLine = nil
                tab.errorMsg = nil
                if path and path:match("%.kt$") then
                    table.insert(kotlinFiles, path)
                end
            end
        end

        local targetFile = activeTab.filepath or (projectDir .. "/" .. activeTab.name)
        kotlinChannel:clear()

        if Terminal and Terminal.open then
            Terminal.open()
            Terminal.addLine("[F5] Starting Kotlin build...")
        end

        runner.kotlinThread = love.thread.newThread("kotlin_worker.lua")
        runner.kotlinThread:start({
            projectDir = projectDir,
            targetFile = targetFile,
            kotlinFiles = kotlinFiles
        })
        runner.isRunningKotlin = true
        return true, "Compiling Kotlin (" .. activeTab.name .. ")..."
    end

    -- DEFAULT LÖVE2D FLOW (Lua / Luau)
    for _, tab in ipairs(tabs) do
        if not isKotlinTab(tab) then
            tab:checkErrors()
            if tab.errorMsg then
                return false, "Cannot run! Syntax error in " .. tab.name
            end
        end
    end

    for _, tab in ipairs(tabs) do
        local ok, path = tab:save(projectDir)
        if not ok then
            return false, "Failed to save: " .. path
        end
    end

    os.execute("love " .. projectDir .. " &")
    return true, "Running project (" .. projectDir .. ")..."
end

-- Drains background Kotlin worker messages without blocking the IDE UI
function runner.update(tabs, Terminal, abyss)
    if not runner.isRunningKotlin then return end

    while true do
        local msg = kotlinChannel:pop()
        if not msg then break end

        if msg.type == "status" then
            if abyss and abyss.set then abyss.set(msg.text, false) end
        elseif msg.type == "log" then
            if Terminal and Terminal.addLine then Terminal.addLine(msg.text) end
        elseif msg.type == "compile_error" then
            local file, lineNum, errText = msg.text:match("([^\r\n:]+%.kts?):(%d+):%d+:%s*error:%s*([^\r\n]+)")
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
            if abyss and abyss.set then abyss.set("Kotlin compile error! Check Terminal (F3).", true) end
        elseif msg.type == "error" then
            if Terminal and Terminal.addLine then Terminal.addLine("[ERROR] " .. msg.text) end
            if abyss and abyss.set then abyss.set(msg.text, true) end
        elseif msg.type == "done" then
            runner.isRunningKotlin = false
            local lower = msg.text:lower()
            local isErr = (lower:find("fail") ~= nil) or (lower:find("error") ~= nil) or (lower:find("abort") ~= nil)
            if abyss and abyss.set then abyss.set(msg.text, isErr) end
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

return runner
