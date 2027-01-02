-- =========================================================================
-- MAIN.LUA
-- =========================================================================
local tab_class         = require("tab")
local syntax            = require("syntax")
local help              = require("help")
local tabbar            = require("tabbar")
local statusbar         = require("statusbar")
local autocomplete      = require("autocomplete")
local dictionary        = require("dictionary")
local runner            = require("runner")
local search            = require("search")
local utf8              = require("utf8")
local Terminal          = require("terminal")
local drafts            = require("drafts")
local mods              = require("mods")

local tabs              = {}
local activeTabIdx      = 1
local splitScreen       = false
local activePane        = 1
local rightTabIdx       = 2
local codeFont          = nil -- monospaced: columns line up in the code and terminal
local uiFont            = nil
local isSelecting       = false
local pendingCloseIdx   = nil
local autosaveTimer     = 0
local AUTOSAVE_INTERVAL = 30
local swallowText       = false
local lastEscape        = -10
local quitAnyway        = false

local TOP_Y             = 45 -- first text line
local BOTTOM_H          = 34 -- status bar
local ESC_QUIT_TIME     = 2

-- -------------------------------------------------------------------------
-- Defensive string and buffer utilities
-- -------------------------------------------------------------------------

local function safeSub(str, i, j)
    return string.sub(tostring(str or ""), i or 1, j)
end

local function safeOffset(str, n, i)
    local ok, res = pcall(utf8.offset, tostring(str or ""), n, i)
    return (ok and res) or nil
end

local function safeWidth(font, text)
    if not font then return 0 end
    local ok, w = pcall(font.getWidth, font, tostring(text or ""))
    return (ok and w) or 0
end

local function sanitizeTab(tab)
    if not tab then return end
    if not tab.lines or type(tab.lines) ~= "table" or #tab.lines == 0 then
        tab.lines = { "" }
    end
    tab.cy = math.max(1, math.min(tab.cy or 1, #tab.lines))
    tab.lines[tab.cy] = tab.lines[tab.cy] or ""
    tab.cx = math.max(1, math.min(tab.cx or 1, #tab.lines[tab.cy] + 1))
    tab.scrollY = math.max(0, tab.scrollY or 0)
end

-- Loads the first font file that exists; falls back to the one built into LOVE
local function loadFont(size, ...)
    for _, path in ipairs({ ... }) do
        if love.filesystem.getInfo(path) then
            local ok, font = pcall(love.graphics.newFont, path, size)
            if ok and font then return font end
        end
    end
    return love.graphics.newFont(size)
end

-- -------------------------------------------------------------------------
-- TAB MANAGEMENT & BUFFER HELPERS
-- -------------------------------------------------------------------------

local function getActiveTab()
    if #tabs == 0 then
        table.insert(tabs, tab_class:new("untitled.lua", { "" }))
        activeTabIdx = 1
        rightTabIdx = 1
    end

    activeTabIdx = math.max(1, math.min(activeTabIdx or 1, #tabs))
    rightTabIdx  = math.max(1, math.min(rightTabIdx or 1, #tabs))

    local tab    = (splitScreen and activePane == 2) and tabs[rightTabIdx] or tabs[activeTabIdx]
    tab          = tab or tabs[1]
    sanitizeTab(tab)
    return tab
end

-- Saves modified files in place. Tabs without a file go to the drafts folder
-- instead of appearing in the project. Returns the names that failed.
local function autosaveAll()
    local saved, failed = 0, {}
    for _, tab in ipairs(tabs) do
        if tab.filepath and tab:isModified() then
            if tab:save(nil, false) then
                saved = saved + 1
            else
                failed[#failed + 1] = tab.name
            end
        end
    end
    if drafts.save(tabs) == false then failed[#failed + 1] = "drafts" end

    if #failed > 0 then
        statusbar.set("Could not save: " .. table.concat(failed, ", "), true)
    elseif saved > 0 and statusbar and statusbar.set then
        if runner and runner.isRunningRojo then
            statusbar.set("Auto-synced " .. saved .. " file(s) to Roblox Studio (Rojo)")
        else
            statusbar.set("Auto-saved " .. saved .. " file(s)")
        end
    end
    return failed
end

-- Returns the resolved directory of a tab's saved file, or nil if unsaved
local function getSavedFileDir(tab)
    if not tab or not tab.filepath or tab.filepath == "" then
        return nil
    end
    if Terminal and Terminal.getDirFromFilepath then
        return Terminal.getDirFromFilepath(tab.filepath)
    end
    return nil
end

-- Gutter grows with the number of digits. Returns its width and where text starts
local function gutterMetrics(tab)
    local digits = math.max(3, #tostring(#tab.lines))
    local gutterW = math.max(50, safeWidth(codeFont, ("0"):rep(digits)) + 14)
    return gutterW, gutterW + 10
end

-- Left edge and width of a pane
local function paneRect(pane)
    local w = love.graphics.getWidth()
    if not splitScreen then return 0, w end
    local halfW = math.floor(w / 2)
    if pane == 2 then return halfW, w - halfW end
    return 0, halfW
end

-- Screen x of column 1 for the active tab
local function activeTextX(tab)
    local _, textX = gutterMetrics(tab)
    return (paneRect(activePane)) + textX - tab.scrollX
end

-- Puts a tab in the pane being used
local function showTab(idx)
    if splitScreen and activePane == 2 then
        rightTabIdx = idx
    else
        activeTabIdx = idx
    end
    autocomplete.close()
end

local function shownTabIdx()
    return (splitScreen and activePane == 2) and rightTabIdx or activeTabIdx
end

-- Keeps the cursor within the visible viewport with a lookahead margin so
-- the editor scrolls before the cursor reaches the bottom or top edge
local function ensureCursorVisible(tab)
    if not tab then return end
    sanitizeTab(tab)

    local lineH = (codeFont and codeFont:getHeight() or 16) + 4
    local winH = love.graphics.getHeight() - Terminal.getCoveredHeight()
    local visibleLines = math.max(1, math.floor((winH - TOP_Y - BOTTOM_H) / lineH))
    local scrollMargin = math.min(3, math.floor((visibleLines - 1) / 2))

    local topThreshold = tab.scrollY + scrollMargin
    local bottomThreshold = tab.scrollY + visibleLines - scrollMargin

    if (tab.cy - 1) < topThreshold then
        tab.scrollY = math.max(0, (tab.cy - 1) - scrollMargin)
    elseif tab.cy > bottomThreshold then
        tab.scrollY = math.max(0, tab.cy - (visibleLines - scrollMargin))
    end

    -- Sideways: lines wider than the pane
    local _, paneW = paneRect(activePane)
    local _, textX = gutterMetrics(tab)
    local viewW = math.max(40, paneW - textX - 20)
    local cursorX = safeWidth(codeFont, safeSub(tab.lines[tab.cy], 1, tab.cx - 1))
    if cursorX < tab.scrollX then
        tab.scrollX = math.max(0, cursorX - math.min(80, viewW / 4))
    elseif cursorX > tab.scrollX + viewW then
        tab.scrollX = cursorX - viewW + math.min(80, viewW / 4)
    end
end

local function splitLines(content)
    local lines = {}
    content = tostring(content or ""):gsub("\r\n", "\n")
    for line in (content .. "\n"):gmatch("(.-)\n") do
        table.insert(lines, line)
    end
    if #lines == 0 then lines = { "" } end
    return lines
end

local function openFile(filepath)
    if not filepath or filepath == "" then return end

    -- Always work with the full path: "main.lua" and "/home/me/main.lua" are one file
    local dir = Terminal.getDirFromFilepath(filepath)
    if dir then filepath = dir:gsub("/$", "") .. "/" .. filepath:match("([^/\\]*)$") end

    for i, tab in ipairs(tabs) do
        if tab.filepath == filepath then
            showTab(i)
            if statusbar and statusbar.set then statusbar.set("Already open: " .. tab.name) end
            return
        end
    end

    local file, err = io.open(filepath, "r")
    if not file then
        if statusbar and statusbar.set then statusbar.set("Failed to open: " .. tostring(err), true) end
        return
    end

    local content = file:read("*a")
    file:close()
    if not content then -- folders open fine on Linux, but cannot be read
        statusbar.set("Not a file: " .. filepath, true)
        return
    end
    if not utf8.len(content) then
        if statusbar and statusbar.set then statusbar.set("Not a UTF-8 file: " .. filepath, true) end
        return
    end

    local name = filepath:match("([^/\\]+)$") or filepath
    local newTab = tab_class:new(name, splitLines(content), filepath)
    if content:find("\r\n", 1, true) then newTab.eol = "\r\n" end

    table.insert(tabs, newTab)
    showTab(#tabs)

    if Terminal and not Terminal.isOpen then
        local dir = getSavedFileDir(newTab)
        if dir then Terminal.setWorkingDir(dir) end
    end
    if statusbar and statusbar.set then statusbar.set("Opened: " .. name) end
end

-- Opens the file of an error line clicked in the terminal and goes to that line
local function goToLocation(file, row)
    local found, fullPath = Terminal.findTab(tabs, file)
    if found then
        showTab(found)
    else
        local before = #tabs
        openFile(fullPath)
        if #tabs == before then return end -- could not open it
    end
    local tab = getActiveTab()
    tab:clearSelection()
    tab.cy, tab.cx = math.min(row, #tab.lines), 1
    ensureCursorVisible(tab)
    Terminal.focused = false
end

function love.filedropped(file)
    if file and file.getFilename then
        openFile(file:getFilename())
    end
end

local function closeTab(idxToClose, force)
    if #tabs <= 1 then
        if statusbar and statusbar.set then statusbar.set("Cannot close the last tab!", true) end
        return
    end

    local targetTab = tabs[idxToClose]
    if not targetTab then return end

    if not force and targetTab.isModified and targetTab:isModified() then
        pendingCloseIdx = idxToClose
        statusbar.prompt = "Save changes to " .. targetTab.name .. "? (Y)es / (N)o / (Esc) Cancel"
        return
    end

    local closedName = targetTab.name or "tab"
    table.remove(tabs, idxToClose)
    if idxToClose < activeTabIdx then activeTabIdx = activeTabIdx - 1 end
    if idxToClose < rightTabIdx then rightTabIdx = rightTabIdx - 1 end
    activeTabIdx = math.max(1, math.min(activeTabIdx, #tabs))
    rightTabIdx  = math.max(1, math.min(rightTabIdx, #tabs))

    if #tabs < 2 then
        splitScreen = false
        activePane = 1
    end

    if autocomplete and autocomplete.close then autocomplete.close() end
    if statusbar and statusbar.set then statusbar.set("Closed tab: " .. closedName) end
end

local function screenToCursor(mx, my, tab, offsetX)
    if not tab then return 1, 1 end
    sanitizeTab(tab)
    local _, textX = gutterMetrics(tab)
    local x0 = (offsetX or 0) + textX - (tab.scrollX or 0)
    local lineH = (codeFont and codeFont:getHeight() or 16) + 4

    local row = math.floor((my - TOP_Y) / lineH) + 1 + (tab.scrollY or 0)
    row = math.max(1, math.min(#tab.lines, row))

    local line = tab.lines[row] or ""
    local col = #line + 1

    local pos, prevW = 1, 0
    while pos <= #line do
        local nextPos = safeOffset(line, 2, pos) or (#line + 1)
        local w = safeWidth(codeFont, safeSub(line, 1, nextPos - 1))
        if x0 + (prevW + w) / 2 > mx then -- nearest gap between two letters
            col = pos
            break
        end
        pos, prevW = nextPos, w
    end
    return col, row
end

-- -------------------------------------------------------------------------
-- Application lifecycle
-- -------------------------------------------------------------------------

function love.load(args)
    love.window.setTitle("Old Fool's IDE")
    love.keyboard.setKeyRepeat(true)

    codeFont = loadFont(16, "dejavu-mono.ttf", "dejavu.ttf")
    uiFont = loadFont(16, "dejavu.ttf")
    love.graphics.setFont(codeFont)

    local mainPath = "main.lua"
    local f = io.open(mainPath, "r")
    if f then
        f:close()
        openFile(mainPath)
    else
        tabs = {
            tab_class:new("main.lua", {
                "function love.draw()",
                "    love.graphics.print('Welcome!', 100, 100)",
                "end"
            }),
            tab_class:new("module_2.lua", {
                "-- Second tab",
                "local x = 10",
                "return x"
            })
        }
    end

    drafts.restore(function(name, text)
        local tab = tab_class:new(name, splitLines(text))
        tab.savedIdx = -1 -- still not saved anywhere
        table.insert(tabs, tab)
        statusbar.set("Restored unsaved tabs from last time")
    end)

    if args and #args > 0 then
        for i = 1, #args do openFile(args[i]) end
    end

    search.onJump = ensureCursorVisible
end

function love.update(dt)
    dt = dt or 0
    swallowText = false

    -- Always drain background Kotlin runner output even while overlays are open
    if runner and runner.update then
        runner.update(tabs, Terminal, statusbar)
    end

    if (help and help.visible) or pendingCloseIdx then return end

    if search.visible then
        local tab = getActiveTab()
        if tab ~= search.targetTab then search.scheduleSearch(tab) end
        search.update(dt)
    end

    -- Dragging past the top or bottom edge keeps scrolling and selecting
    if isSelecting then
        local mx, my = love.mouse.getPosition()
        local bottom = love.graphics.getHeight() - BOTTOM_H - Terminal.getCoveredHeight()
        if my < TOP_Y or my > bottom then
            getActiveTab():scroll(my < TOP_Y and -1 or 1)
            love.mousemoved(mx, math.max(TOP_Y, math.min(bottom - 1, my)))
        end
    end

    -- Process debounced error-checking timer for each open tab
    for _, tab in ipairs(tabs) do
        if tab and tab.update then
            tab:update(dt)
        end
    end

    autosaveTimer = autosaveTimer + dt
    if autosaveTimer >= AUTOSAVE_INTERVAL then
        autosaveTimer = 0
        autosaveAll()
    end
end

function love.resize()
    ensureCursorVisible(getActiveTab())
end

function love.focus(focused)
    if not focused then
        mods.reset() -- Alt+Tab swallows the key release
        autosaveAll()
    end
end

function love.keyreleased(key)
    mods.release(key)
end

function love.quit()
    local failed = autosaveAll()
    if #failed > 0 and not quitAnyway then
        quitAnyway = true
        statusbar.set("Could not save " .. table.concat(failed, ", ") .. ". Quit again to leave anyway", true)
        return true
    end
    runner.shutdown()
end

function love.wheelmoved(x, y)
    if tabbar and tabbar.wheelmoved and tabbar.wheelmoved(x, y, uiFont, tabs) then
        return
    end

    if help.visible then return end

    local mx, my = love.mouse.getPosition()
    if Terminal.contains(mx, my) then
        Terminal.wheelmoved(y)
        return
    end

    -- In split-screen, scroll the pane under the mouse
    local tab = getActiveTab()
    if splitScreen then
        tab = (mx >= math.floor(love.graphics.getWidth() / 2)) and tabs[rightTabIdx] or tabs[activeTabIdx]
    end
    if mods.shift() then x, y = -y, 0 end
    if y ~= 0 then tab:scroll(-y * 3) end
    if x ~= 0 then tab.scrollX = math.max(0, tab.scrollX + x * 40) end
end

function love.mousepressed(mx, my, button, _, presses)
    if (help and help.visible) or pendingCloseIdx then return end
    local activeTab = getActiveTab()
    if not activeTab then return end

    if Terminal.contains(mx, my) then
        if button == 1 then
            local file, row = Terminal.mousepressed(mx, my)
            if file then goToLocation(file, row) end
        end
        return
    end
    Terminal.focused = false

    if search and search.visible and search.mousepressed then
        if search.mousepressed(mx, my, button, activeTab) then
            return
        end
    end

    if activeTab.renaming and activeTab.cancelRename then
        activeTab:cancelRename()
        if statusbar and statusbar.set then statusbar.set("Rename cancelled") end
    end

    if button == 1 then
        if tabbar and tabbar.getClickedIndex then
            local clicked, clickedClose = tabbar.getClickedIndex(mx, my, uiFont, tabs)
            if clicked then
                if clickedClose then
                    closeTab(clicked)
                    return
                end
                showTab(clicked)
                if statusbar and statusbar.set and tabs[clicked] then
                    statusbar.set("Switched to: " .. tabs[clicked].name)
                end
                return
            end
        end

        local barH = (tabbar and tabbar.height) or 32
        if my > barH and my < love.graphics.getHeight() - 34 then
            local offsetX = 0
            if splitScreen then
                local halfW = math.floor(love.graphics.getWidth() / 2)
                if mx >= halfW then
                    activePane = 2
                    offsetX = halfW
                else
                    activePane = 1
                end
            end

            local tab = getActiveTab()
            local cx, cy = screenToCursor(mx, my, tab, offsetX)
            if mods.shift() then
                if not tab:hasSelection() then tab.selStart = { x = tab.cx, y = tab.cy } end
                tab.selEnd = { x = cx, y = cy }
            else
                tab.selStart = { x = cx, y = cy }
                tab.selEnd = nil
            end
            tab.cx, tab.cy = cx, cy
            if presses == 2 then
                tab:selectWord()
            else
                isSelecting = true
            end
            if autocomplete and autocomplete.close then autocomplete.close() end
        end
    end
end

function love.mousemoved(mx, my)
    if not isSelecting then return end
    local offsetX = (splitScreen and activePane == 2) and math.floor(love.graphics.getWidth() / 2) or 0
    local tab = getActiveTab()
    local cx, cy = screenToCursor(mx, my, tab, offsetX)
    tab.cx, tab.cy = cx, cy
    tab.selEnd = { x = cx, y = cy }
end

function love.mousereleased(mx, my, button)
    if button == 1 then isSelecting = false end
end

function love.textinput(t)
    if swallowText then
        swallowText = false
        return
    end

    if pendingCloseIdx or help.visible then return end
    if Terminal.textinput(t) then return end

    local tab = getActiveTab()
    if not tab then return end
    sanitizeTab(tab)

    if tab.renaming then
        if tab.renameInput then tab:renameInput(t) end
        if statusbar and statusbar.set then statusbar.set("Rename tab: " .. tostring(tab.renameBuffer or "") .. "|") end
        return
    end

    if search and search.visible then
        if search.textinput then search.textinput(t, tab) end
        return
    end

    if tab.insertText then tab:insertText(t) end
    ensureCursorVisible(tab)
    if autocomplete and autocomplete.update then autocomplete.update(tab, dictionary) end
end

function love.keypressed(key, _, isRepeat)
    mods.press(key)

    -- Holding F5 or Esc must not run or quit over and over
    if isRepeat and (key == "escape" or key:match("^f%d+$")) then return end

    if pendingCloseIdx then
        local idx = pendingCloseIdx
        local targetTab = tabs[idx]

        if key == "y" then
            swallowText = true
            pendingCloseIdx, statusbar.prompt = nil, nil
            if targetTab and targetTab.save then
                local ok, path = targetTab:save(Terminal.cwd, true)
                if ok then
                    closeTab(idx, true)
                elseif statusbar and statusbar.set then
                    statusbar.set("Failed to save: " .. tostring(path), true)
                end
            end
        elseif key == "n" then
            swallowText = true
            pendingCloseIdx, statusbar.prompt = nil, nil
            closeTab(idx, true)
        elseif key == "escape" then
            pendingCloseIdx, statusbar.prompt = nil, nil
            if statusbar and statusbar.set then statusbar.set("Close cancelled") end
        end
        return
    end

    if help.visible then
        if key == "escape" or key == "f1" then help.toggle() end
        return
    end

    if Terminal.keypressed(key, getSavedFileDir(getActiveTab())) then return end

    local tab = getActiveTab()
    if not tab then return end
    sanitizeTab(tab)

    if tab.renaming then
        if key == "return" or key == "kpenter" then
            local ok, reason = tab:confirmRename()
            statusbar.set(ok and ("Renamed tab to: " .. tab.name) or reason, not ok and reason ~= "Rename cancelled")
        elseif key == "escape" then
            if tab.cancelRename then tab:cancelRename() end
            if statusbar and statusbar.set then statusbar.set("Rename cancelled") end
        elseif key == "backspace" then
            if tab.renameBackspace then tab:renameBackspace() end
            if statusbar and statusbar.set then statusbar.set("Rename tab: " .. tostring(tab.renameBuffer or "") .. "|") end
        end
        return
    end

    if search and search.visible then
        local ctrl  = mods.ctrl()
        local shift = mods.shift()
        if ctrl and key == "f" then
            if search.open then search.open(tab) end
        elseif ctrl and key == "v" then
            search.textinput(love.system.getClipboardText(), tab)
        elseif key == "escape" then
            if search.close then search.close() end
        elseif key == "backspace" then
            if search.backspace then search.backspace(tab) end
        elseif key == "return" or key == "kpenter" then
            if shift then
                if search.prev then search.prev(tab) end
            else
                if search.next then search.next(tab) end
            end
        end
        return
    end

    if key == "f1" then
        if help and help.toggle then help.toggle() end
        return
    elseif key == "f2" then
        if #tabs < 2 then
            if statusbar and statusbar.set then statusbar.set("Open at least 2 tabs (Ctrl+T) for split-screen", true) end
            return
        end
        splitScreen = not splitScreen
        if splitScreen then
            rightTabIdx = (activeTabIdx % #tabs) + 1
            activePane = 1
            if statusbar and statusbar.set then statusbar.set("Split-screen ON") end
        else
            activePane = 1
            if statusbar and statusbar.set then statusbar.set("Split-screen OFF") end
        end
        if autocomplete and autocomplete.close then autocomplete.close() end
        return
    elseif key == "f3" then
        if Terminal and Terminal.toggle then Terminal.toggle(getSavedFileDir(getActiveTab())) end
        return
    elseif key == "f5" then
        local shiftHeld = mods.shift()
        if shiftHeld then
            local ok, msg = runner.stopAny(Terminal)
            if statusbar and statusbar.set then statusbar.set(msg, not ok) end
        elseif runner and runner.run then
            local ok, msg = runner.run(tabs, Terminal.cwd, getActiveTab(), Terminal, statusbar)
            if statusbar and statusbar.set then statusbar.set(msg, not ok) end
        end
        return
    elseif key == "f6" then
        runner.initOrPickRojoProject(openFile, Terminal, statusbar)
        return
    elseif key == "f7" then
        if runner and runner.runLuaInTerminal then
            local ok, msg = runner.runLuaInTerminal(getActiveTab(), Terminal.cwd, Terminal, statusbar, tabs)
            if statusbar and statusbar.set then statusbar.set(msg, not ok) end
        end
        return
    elseif key == "f8" then
        if runner and runner.buildCSharp then
            local ok, msg = runner.buildCSharp(tabs, Terminal.cwd, getActiveTab(), Terminal, statusbar, shift)
            if statusbar and statusbar.set then statusbar.set(msg, not ok) end
        end
        return
    elseif key == "f9" then
        if runner and runner.openMgcbEditor then
            local ok, msg = runner.openMgcbEditor(Terminal.cwd, getActiveTab(), Terminal, statusbar)
            if statusbar and statusbar.set then statusbar.set(msg, not ok) end
        end
        return
    end

    if key == "f4" then
        local activeT = getActiveTab()
        if activeT and activeT.toggleMode then
            local newMode = activeT:toggleMode()
            if statusbar and statusbar.set then
                statusbar.set("Language mode switched to: " .. ((newMode == "csharp") and "C#" or newMode:upper()))
            end
        end
        return
    end

    if autocomplete.isOpen() then
        local typed = safeSub(tab.lines[tab.cy], 1, tab.cx - 1):match("([%w_]+)$")
        if key == "tab" and typed and dictionary.getMacro(typed, tab.mode) then
            autocomplete.close() -- the macro below wins over the suggestion
        elseif (key == "return" or key == "kpenter") and autocomplete.exact then
            autocomplete.close() -- "do" is complete: Enter is a new line, not "dofile"
        elseif key == "down" then
            autocomplete.move(1)
            return
        elseif key == "up" then
            autocomplete.move(-1)
            return
        elseif key == "tab" or key == "return" or key == "kpenter" then
            autocomplete.accept(tab)
            ensureCursorVisible(tab)
            return
        elseif key == "escape" then
            autocomplete.close()
            return
        end
    end

    local ctrl  = mods.ctrl()
    local shift = mods.shift()

    if key == "escape" then
        local now = love.timer.getTime()
        if tab:hasSelection() then
            tab:clearSelection()
        elseif now - lastEscape < ESC_QUIT_TIME then
            love.event.quit()
        else
            lastEscape = now
            statusbar.set("Press Esc again to quit")
        end
        return
    end

    if key == "tab" then
        local hasSel = tab.hasSelection and tab:hasSelection()
        if not shift and not hasSel then
            local line   = tab.lines[tab.cy] or ""
            local before = safeSub(line, 1, (tab.cx or 1) - 1)
            local word   = string.match(before, "([%w_]+)$")
            local macro  = word and dictionary.getMacro(word, tab.mode)

            if macro then
                local indent = string.match(line, "^%s*") or ""
                tab.lines[tab.cy] = safeSub(before, 1, #before - #word) .. safeSub(line, tab.cx)
                tab.cx = math.max(1, tab.cx - #word)

                local body = {}
                for i, l in ipairs(macro) do
                    body[i] = (i == 1) and l or (indent .. l)
                end
                local startY = tab.cy
                if tab.paste then tab:paste(table.concat(body, "\n")) end

                sanitizeTab(tab)
                if #macro > 1 then
                    tab.cy = math.min(#tab.lines, startY + 1)
                    tab.cx = #(tab.lines[tab.cy] or "") + 1
                end
                ensureCursorVisible(tab)
                if autocomplete and autocomplete.close then autocomplete.close() end
                return
            end
        end

        if shift then
            if tab.unindent then tab:unindent() end
        else
            if tab.indent then tab:indent() end
        end
        ensureCursorVisible(tab)
        if autocomplete and autocomplete.close then autocomplete.close() end
        return
    end

    if ctrl then
        autocomplete.close()
        if key == "s" then
            local defaultDir = Terminal.cwd
            local ok, path = tab:save(defaultDir, true)
            if ok then
                ensureCursorVisible(tab)
                local dir = getSavedFileDir(tab)
                if dir and Terminal and Terminal.setWorkingDir then
                    Terminal.setWorkingDir(dir)
                end
                if statusbar and statusbar.set then
                    if runner and runner.isRunningRojo then
                        statusbar.set("Saved & synced to Roblox Studio: " .. tab.name)
                    else
                        statusbar.set("Saved: " .. path)
                    end
                end
            else
                if statusbar and statusbar.set then statusbar.set("Failed to save: " .. tostring(path), true) end
            end
        elseif key == "o" then
            runner.pickPath("file", "Open file", statusbar, openFile)
        elseif key == "r" then
            if tab.startRename then tab:startRename() end
            if autocomplete and autocomplete.close then autocomplete.close() end
            if statusbar and statusbar.set then statusbar.set("Rename tab: " .. tostring(tab.renameBuffer or "") .. "|") end
        elseif key == "z" then
            if tab.undo then tab:undo() end
            ensureCursorVisible(tab)
            if statusbar and statusbar.set then statusbar.set("Undo") end
        elseif key == "y" then
            if tab.redo then tab:redo() end
            ensureCursorVisible(tab)
            if statusbar and statusbar.set then statusbar.set("Redo") end
        elseif key == "t" then
            local n = #tabs + 1
            local function taken(name)
                for _, t in ipairs(tabs) do if t.name == name then return true end end
                local f = io.open(Terminal.cwd .. "/" .. name, "r")
                if f then f:close() end
                return f ~= nil
            end
            while taken("module_" .. n .. ".lua") do n = n + 1 end
            local newName = "module_" .. n .. ".lua"
            table.insert(tabs, tab_class:new(newName))
            showTab(#tabs)
            if statusbar and statusbar.set then statusbar.set("Created tab: " .. newName) end
        elseif key == "w" then
            closeTab(shownTabIdx())
        elseif key == "f" then
            if search and search.open then search.open(tab) end
            if autocomplete and autocomplete.close then autocomplete.close() end
        elseif key == "c" then
            if tab.getSelectedText then
                local text = tab:getSelectedText()
                if text then
                    love.system.setClipboardText(text)
                    if statusbar and statusbar.set then statusbar.set("Copied to clipboard") end
                end
            end
        elseif key == "x" then
            if tab.cut then
                local text = tab:cut()
                if text then
                    love.system.setClipboardText(text)
                    ensureCursorVisible(tab)
                    if statusbar and statusbar.set then statusbar.set("Cut to clipboard") end
                end
            end
        elseif key == "v" then
            local text = love.system.getClipboardText()
            if text and #text > 0 and tab.paste then
                tab:paste(text)
                ensureCursorVisible(tab)
                if autocomplete and autocomplete.close then autocomplete.close() end
                if statusbar and statusbar.set then statusbar.set("Pasted from clipboard") end
            end
        elseif key == "d" then
            if tab.duplicateLine then tab:duplicateLine() end
            ensureCursorVisible(tab)
            if autocomplete and autocomplete.close then autocomplete.close() end
            if statusbar and statusbar.set then statusbar.set("Duplicated line " .. tab.cy) end
        elseif key == "a" then
            if tab.selectAll then tab:selectAll() end
            if autocomplete and autocomplete.close then autocomplete.close() end
            if statusbar and statusbar.set then statusbar.set("Selected all") end
        elseif key == "/" or key == "kp/" then
            tab:toggleComment()
        elseif key == "right" then
            showTab((shownTabIdx() % #tabs) + 1)
        elseif key == "left" then
            showTab(((shownTabIdx() - 2) % #tabs) + 1)
        end
        return
    end

    if key == "backspace" then
        if tab.backspace then tab:backspace() end
        sanitizeTab(tab)
        ensureCursorVisible(tab)
        if autocomplete and autocomplete.update then autocomplete.update(tab, dictionary) end
    elseif key == "delete" then
        if tab.delete then tab:delete() end
        sanitizeTab(tab)
        ensureCursorVisible(tab)
        if autocomplete and autocomplete.update then autocomplete.update(tab, dictionary) end
    elseif key == "return" or key == "kpenter" then
        if tab.newLine then tab:newLine() end
        sanitizeTab(tab)
        ensureCursorVisible(tab)
        if autocomplete and autocomplete.close then autocomplete.close() end
    elseif key == "left" or key == "right" or key == "up" or key == "down" or key == "home" or key == "end" or key == "pageup" or key == "pagedown" then
        autocomplete.close()

        local selFrom, selTo = tab:getSelectionRange()
        if shift then
            -- An old click may have left a start point behind: begin from the cursor
            if not selFrom then tab.selStart = { x = tab.cx, y = tab.cy } end
        else
            tab:clearSelection()
        end

        -- Up/Down remember the column while crossing shorter lines
        if key ~= "up" and key ~= "down" and key ~= "pageup" and key ~= "pagedown" then
            tab.goalCol = nil
        elseif not tab.goalCol or tab.goalCx ~= tab.cx or tab.goalCy ~= tab.cy then
            tab.goalCol = utf8.len(safeSub(tab.lines[tab.cy], 1, tab.cx - 1)) or (tab.cx - 1)
        end
        local function toGoalColumn()
            sanitizeTab(tab)
            local target = tab.lines[tab.cy]
            local len = utf8.len(target) or #target
            tab.cx = safeOffset(target, math.min(tab.goalCol, len) + 1) or (#target + 1)
            tab.goalCx, tab.goalCy = tab.cx, tab.cy
        end

        local line = tab.lines[tab.cy] or ""

        if selFrom and not shift and (key == "left" or key == "right") then
            local edge = (key == "left") and selFrom or selTo
            tab.cx, tab.cy = edge.x, edge.y
        elseif key == "left" then
            if tab.cx > 1 then
                tab.cx = safeOffset(line, -1, tab.cx) or 1
            elseif tab.cy > 1 then
                tab.cy = tab.cy - 1
                sanitizeTab(tab)
                tab.cx = #(tab.lines[tab.cy] or "") + 1
            end
        elseif key == "right" then
            if tab.cx <= #line then
                tab.cx = safeOffset(line, 2, tab.cx) or (#line + 1)
            elseif tab.cy < #tab.lines then
                tab.cy = tab.cy + 1
                sanitizeTab(tab)
                tab.cx = 1
            end
        elseif key == "up" then
            if tab.cy > 1 then
                tab.cy = tab.cy - 1
                toGoalColumn()
            end
        elseif key == "down" then
            if tab.cy < #tab.lines then
                tab.cy = tab.cy + 1
                toGoalColumn()
            end
        elseif key == "home" then
            -- First the start of the text, then column 1
            local textStart = #line:match("^%s*") + 1
            tab.cx = (tab.cx == textStart) and 1 or textStart
        elseif key == "end" then
            tab.cx = #line + 1
        elseif key == "pageup" or key == "pagedown" then
            local lineH = (codeFont and codeFont:getHeight() or 16) + 4
            local pageStep = math.max(1, math.floor((love.graphics.getHeight() - 45 - 34) / lineH) - 2)
            if key == "pageup" then
                tab.cy = math.max(1, tab.cy - pageStep)
            else
                tab.cy = math.min(#tab.lines, tab.cy + pageStep)
            end
            toGoalColumn()
        end

        if shift then tab.selEnd = { x = tab.cx, y = tab.cy } end
        ensureCursorVisible(tab)
    end
end

-- -------------------------------------------------------------------------
-- PANE RENDERING
-- -------------------------------------------------------------------------

local function drawPane(tab, offsetX, paneW, isFocused)
    if not tab then return end
    sanitizeTab(tab)

    local h = love.graphics.getHeight()
    local lineH = (codeFont and codeFont:getHeight() or 16) + 4
    local topY = TOP_Y
    local barH = (tabbar and tabbar.height) or 32
    local gutterW, textStart = gutterMetrics(tab)
    local x0 = offsetX + textStart - tab.scrollX -- where column 1 lands on screen
    local states = tab:getLineStates(syntax)

    local selStart, selEnd = nil, nil
    if tab.getSelectionRange then
        local ok, s1, s2 = pcall(tab.getSelectionRange, tab)
        if ok then selStart, selEnd = s1, s2 end
    end

    love.graphics.setScissor(offsetX, barH, paneW, h - barH - 34)

    -- Background & gutter
    love.graphics.setColor(0.12, 0.13, 0.17)
    love.graphics.rectangle("fill", offsetX, barH, paneW, h - barH - 34)

    love.graphics.setColor(0.10, 0.11, 0.14)
    love.graphics.rectangle("fill", offsetX, barH, gutterW, h - barH - 34)

    love.graphics.setColor(0.18, 0.20, 0.26)
    love.graphics.line(offsetX + gutterW, barH, offsetX + gutterW, h - 34)

    -- CULLING: Scan ONLY lines within the window viewport
    local scrollY = tab.scrollY or 0
    local startLine = math.max(1, math.floor(scrollY) + 1)
    local visibleCount = math.ceil((h - barH - 34) / lineH) + 2
    local endLine = math.min(#tab.lines, startLine + visibleCount)

    for i = startLine, endLine do
        local line = tostring(tab.lines[i] or "")
        local y = topY + (i - 1 - scrollY) * lineH

        if y + lineH >= barH and y <= h - 34 then
            love.graphics.setScissor(offsetX, barH, paneW, h - barH - 34)
            -- Error indicator (supports single errorLine and multi-error diagnostics)
            local lineDiags = tab.errorsByLine and tab.errorsByLine[i]
            if tab.errorLine == i or (lineDiags and #lineDiags > 0) then
                love.graphics.setColor(0.70, 0.15, 0.20, 0.30)
                love.graphics.rectangle("fill", offsetX, y, paneW, lineH)
                love.graphics.setColor(0.98, 0.28, 0.28, 0.95)
                love.graphics.circle("fill", offsetX + 8, y + lineH * 0.5, 3.5)
            end

            -- Current active line subtle highlight
            if isFocused and tab.cy == i then
                love.graphics.setColor(0.18, 0.20, 0.26, 0.4)
                love.graphics.rectangle("fill", offsetX + gutterW, y, paneW - gutterW, lineH)
            end

            -- Line numbers
            if tab.cy == i then
                love.graphics.setColor(0.85, 0.88, 0.95)
            else
                love.graphics.setColor(0.35, 0.38, 0.48)
            end
            love.graphics.printf(tostring(i), offsetX, y, gutterW - 6, "right")

            -- Text scrolled sideways must not run over the line numbers
            love.graphics.setScissor(offsetX + gutterW + 1, barH, paneW - gutterW - 1, h - barH - 34)

            -- Selection highlight
            if selStart and selEnd and i >= (selStart.y or 1) and i <= (selEnd.y or 1) then
                local c1 = (i == selStart.y) and (selStart.x or 1) or 1
                local c2 = (i == selEnd.y) and (selEnd.x or (#line + 1)) or (#line + 1)
                local x1 = x0 + safeWidth(codeFont, safeSub(line, 1, c1 - 1))
                local x2 = x0 + safeWidth(codeFont, safeSub(line, 1, c2 - 1))

                love.graphics.setColor(0.25, 0.40, 0.70, 0.50)
                love.graphics.rectangle("fill", x1, y, math.max(6, x2 - x1), lineH)
            end

            -- SEARCH HIGHLIGHTS (Immediate O(1) lookup for the current line only)
            if search.visible and tab == search.targetTab then
                local rowMatches = search.byRow[i]
                if rowMatches then
                    for _, m in ipairs(rowMatches) do
                        local xMatch = x0 + safeWidth(codeFont, safeSub(line, 1, m.col - 1))
                        local wMatch = safeWidth(codeFont, safeSub(line, m.col, m.col + m.len - 1))
                        if m.idx == search.matchIdx then
                            love.graphics.setColor(0.95, 0.70, 0.15, 0.85)
                            love.graphics.rectangle("fill", xMatch, y, wMatch, lineH, 2, 2)
                        else
                            love.graphics.setColor(0.75, 0.65, 0.20, 0.35)
                            love.graphics.rectangle("fill", xMatch, y, wMatch, lineH, 2, 2)
                        end
                    end
                end
            end

            -- Syntax text (aware of tab.mode: lua, luau, kotlin, csharp)
            love.graphics.setColor(1, 1, 1)
            local coloredText = line
            if syntax and syntax.highlightSyntax then
                local ok, res = pcall(syntax.highlightSyntax, line, tab.mode, states[i])
                if ok and res then coloredText = res end
            end
            love.graphics.print(coloredText, x0, y)

            -- Wavy red squiggly underline under C# diagnostic tokens
            if lineDiags and #lineDiags > 0 then
                love.graphics.setColor(0.98, 0.28, 0.28, 0.95)
                love.graphics.setLineWidth(1.5)
                local baseY = y + lineH - 2
                for _, d in ipairs(lineDiags) do
                    local cStart = math.max(1, d.col or 1)
                    local cLen = math.max(1, d.len or 1)
                    local sx = x0 + safeWidth(codeFont, safeSub(line, 1, cStart - 1))
                    local sw = math.max(8, safeWidth(codeFont, safeSub(line, cStart, cStart + cLen - 1)))
                    local pts = {}
                    local step = 4
                    local xPos = sx
                    local up = true
                    while xPos <= sx + sw do
                        pts[#pts + 1] = xPos
                        pts[#pts + 1] = up and (baseY - 2) or baseY
                        up = not up
                        xPos = xPos + step
                    end
                    if #pts >= 4 then love.graphics.line(pts) end
                end
                love.graphics.setLineWidth(1)
            end
        end
    end

    -- Cursor
    if isFocused and not Terminal.focused and math.floor(love.timer.getTime() * 2) % 2 == 0 then
        local line = tab.lines[tab.cy] or ""
        local cx = tab.cx or 1
        local before = safeSub(line, 1, math.max(0, cx - 1))
        local cy = tab.cy or 1
        local scrollY = tab.scrollY or 0
        local cursorY = topY + (cy - 1 - scrollY) * lineH

        love.graphics.setColor(0.30, 0.85, 1.0, 1.0)
        love.graphics.rectangle("fill", x0 + safeWidth(codeFont, before), cursorY, 2, lineH - 2)
    end

    love.graphics.setScissor()
end

local lastRenderError = nil

function love.draw()
    local ok, err = pcall(function()
        local w = love.graphics.getWidth()
        local h = love.graphics.getHeight()
        local activeTab = getActiveTab()
        local barH = (tabbar and tabbar.height) or 32

        love.graphics.clear(0.16, 0.17, 0.19)
        love.graphics.setFont(codeFont)

        if splitScreen then
            local halfW = math.floor(w / 2)
            drawPane(tabs[activeTabIdx], 0, halfW, activePane == 1)
            drawPane(tabs[rightTabIdx], halfW, w - halfW, activePane == 2)

            love.graphics.setColor(0.20, 0.80, 0.40, 0.6)
            love.graphics.rectangle("fill", halfW - 1, barH, 2, h - barH - 34)
        else
            drawPane(tabs[activeTabIdx], 0, w, true)
        end


        if autocomplete and autocomplete.draw then autocomplete.draw(codeFont, activeTab, activeTextX(activeTab)) end
        love.graphics.setFont(uiFont)
        if search and search.draw then search.draw(uiFont) end
        if tabbar and tabbar.draw then tabbar.draw(uiFont, tabs, shownTabIdx()) end
        if statusbar and statusbar.draw then statusbar.draw(uiFont, activeTab, runner and runner.isRunningRojo, runner and runner.rojoPort) end
        if Terminal and Terminal.draw then Terminal.draw(codeFont, uiFont) end
        if help and help.draw then help.draw(uiFont) end
    end)

    if not ok then
        if err ~= lastRenderError then -- once per error, not once per frame
            lastRenderError = err
            local logLine = os.date("%Y-%m-%d %H:%M:%S") .. " [RENDER ERROR]: " .. tostring(err) .. "\n"
            pcall(love.filesystem.append, "ide_render_errors.log", logLine)
        end
        love.graphics.setScissor()
        love.graphics.setColor(0.85, 0.15, 0.15, 0.95)
        love.graphics.rectangle("fill", 0, love.graphics.getHeight() - 28, love.graphics.getWidth(), 28)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print("[RENDER ERROR]: " .. tostring(err), 12, love.graphics.getHeight() - 22)
    end
end

-- -------------------------------------------------------------------------
-- GLOBAL ERROR HANDLER
-- -------------------------------------------------------------------------

-- The main loop without love.load, so the open tabs stay as they were
local function resumeLoop()
    local load = love.load
    love.load = nil
    local loop = love.run()
    love.load = load
    return loop
end

function love.errorhandler(msg)
    pcall(drafts.save, tabs)
    local resumed = nil
    local errString = tostring(msg or "Unknown error")
    local traceback = debug.traceback("Captured Error: " .. errString, 2)

    if love.system and love.system.setClipboardText then
        pcall(love.system.setClipboardText, traceback)
    end

    return function()
        if resumed then
            local ok, result = xpcall(resumed, debug.traceback)
            if ok then return result end
            traceback, resumed = "Captured Error: " .. tostring(result), nil
            pcall(drafts.save, tabs)
        end

        love.event.pump()
        for e, a in love.event.poll() do
            if e == "quit" or (e == "keypressed" and a == "escape") then
                pcall(runner.shutdown)
                return 1
            elseif e == "keypressed" and a == "r" then
                resumed = resumeLoop()
                return
            end
        end
        love.timer.sleep(0.01)

        local w = love.graphics.getWidth()
        local h = love.graphics.getHeight()

        love.graphics.setScissor()
        love.graphics.clear(0.16, 0.17, 0.19)

        love.graphics.setColor(0.95, 0.35, 0.35)
        love.graphics.printf("CRITICAL ERROR RECOVERY", 30, 30, w - 60, "left")

        love.graphics.setColor(0.85, 0.85, 0.85)
        love.graphics.printf(traceback, 30, 65, w - 60, "left")

        love.graphics.setColor(0.35, 0.85, 0.45)
        love.graphics.printf("[R] Back to the editor     [ESC] Quit (Traceback copied to clipboard)", 30, h - 45, w - 60,
        "center")

        love.graphics.present()
    end
end
