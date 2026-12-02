-- =========================================================================
-- SEARCH.LUA — Hardened, Debounced Search Engine for LÖVE2D IDE
-- Eliminates UI stutter, prevents OOM/infinite loops, and handles UTF-8 safely.
-- =========================================================================
local utf8 = require("utf8")

local MAX_MATCHES = 5000

local Search = {
    visible       = false,
    active        = false,
    ativo         = false, -- Legacy alias kept for main.lua compatibility
    query         = "",
    matches       = {},
    byRow         = {}, -- O(1) row lookup table used by drawPane
    matchIdx      = 1,
    lineHeight    = 24,

    -- Debounce settings to stop frame freeze while typing
    debounceDelay = 0.15, -- 150ms after the last keypress
    debounceTimer = 0,
    isDirty       = false,
    targetTab     = nil
}

-- -------------------------------------------------------------------------
-- UTF-8 SAFETY UTILITIES
-- -------------------------------------------------------------------------

--- Safely truncates a UTF-8 string to a maximum character count.
-- @param str string: Input text.
-- @param maxChars number: Maximum allowed Unicode characters.
-- @return string: Truncated text with ellipsis if shortened.
local function truncateUTF8(str, maxChars)
    if not str then return "" end
    local ok, valid = pcall(utf8.len, str)
    if not ok or not valid then
        return str:sub(1, maxChars)
    end

    local count = 0
    for p, _ in utf8.codes(str) do
        count = count + 1
        if count > maxChars then
            return str:sub(1, p - 1) .. "..."
        end
    end
    return str
end

--- Sanitizes invalid UTF-8 sequences to prevent LÖVE print crashes.
-- @param str string: Input string.
-- @return string: Valid UTF-8 string.
local function cleanUTF8(str)
    if not str then return "" end
    local ok, len = pcall(utf8.len, str)
    if ok and len then return str end

    local parts = {}
    local i = 1
    local totalBytes = #str
    while i <= totalBytes do
        local okOff, nextPos = pcall(utf8.offset, str, 2, i)
        if okOff and nextPos and nextPos > i then
            local char = str:sub(i, nextPos - 1)
            local okChar, charLen = pcall(utf8.len, char)
            if okChar and charLen then
                table.insert(parts, char)
            end
            i = nextPos
        else
            -- Skip invalid byte safely so the loop always advances
            i = i + 1
        end
    end
    return table.concat(parts)
end

-- -------------------------------------------------------------------------
-- NAVIGATION & HIGHLIGHTING
-- -------------------------------------------------------------------------

--- Centers the viewport on the selected match row.
-- @param tab table: The editor tab instance.
-- @param row number: The line index to focus.
local function syncViewport(tab, row)
    if not tab then return end
    tab.cy = row
    local winH = love.graphics.getHeight()
    local lineH = 20
    local visibleLines = math.max(1, math.floor((winH - 45 - 34) / lineH))
    local margin = math.floor(visibleLines / 2)
    tab.scrollY = math.max(0, row - margin)
end

--- Highlights and moves the cursor to the current active match.
-- @param tab table: The active editor tab.
function Search.jumpToCurrentMatch(tab)
    if not tab or #Search.matches == 0 then return end
    local m = Search.matches[Search.matchIdx]
    if not m then return end

    tab.cy       = m.row
    tab.cx       = m.col + m.len
    tab.selStart = { x = m.col, y = m.row }
    tab.selEnd   = { x = m.col + m.len, y = m.row }

    syncViewport(tab, m.row)
end

--- Executes the full string scan across all lines in the active tab.
-- Called after the debounce timer expires to avoid locking up during fast typing.
-- @param tab table: Active tab to search through.
function Search.executeSearch(tab)
    Search.matches = {}
    Search.byRow = {}
    Search.matchIdx = 1
    Search.isDirty = false

    if not tab or type(tab.lines) ~= "table" or Search.query == "" then return end

    local qLower = Search.query:lower()
    if #qLower == 0 then return end

    local curY = tab.cy or 1
    local curX = tab.cx or 1
    local bestIndex = 1
    local foundAhead = false
    local matchCount = 0

    -- Bounded plain-text scan across lines
    for row, line in ipairs(tab.lines) do
        local lLower = tostring(line or ""):lower()
        local lineLen = #lLower
        local s = 1

        while s <= lineLen do
            local startPos, endPos = string.find(lLower, qLower, s, true)
            if not startPos then break end

            matchCount = matchCount + 1
            local match = {
                idx = matchCount,
                row = row,
                col = startPos,
                len = (endPos - startPos + 1)
            }
            Search.matches[matchCount] = match

            if not Search.byRow[row] then
                Search.byRow[row] = {}
            end
            table.insert(Search.byRow[row], match)

            -- Keep focus on the closest match ahead of the current cursor
            if not foundAhead and (row > curY or (row == curY and startPos >= curX)) then
                bestIndex = matchCount
                foundAhead = true
            end

            -- Always guarantee forward progress
            s = math.max(s + 1, endPos + 1)

            if matchCount >= MAX_MATCHES then
                break
            end
        end

        if matchCount >= MAX_MATCHES then
            break
        end
    end

    if #Search.matches > 0 then
        Search.matchIdx = bestIndex
        Search.jumpToCurrentMatch(tab)
    end
end

--- Schedules a search execution through the debouncer.
-- @param tab table: The active editor tab.
function Search.scheduleSearch(tab)
    Search.targetTab = tab
    Search.debounceTimer = Search.debounceDelay
    Search.isDirty = true
end

--- Must be called inside love.update(dt) to tick the debounce timer.
-- @param dt number: Delta time in seconds.
function Search.update(dt)
    if Search.isDirty then
        Search.debounceTimer = Search.debounceTimer - (dt or 0)
        if Search.debounceTimer <= 0 then
            Search.executeSearch(Search.targetTab)
        end
    end
end

-- -------------------------------------------------------------------------
-- SEARCH CONTROLS
-- -------------------------------------------------------------------------

--- Opens the search dialog and prefills selection if one exists.
-- @param tab table: The active editor tab.
function Search.open(tab)
    Search.visible   = true
    Search.active    = true
    Search.ativo     = true
    Search.targetTab = tab

    if tab and tab.hasSelection and tab:hasSelection() then
        local txt = tab:getSelectedText()
        if txt and not txt:find("\n") then
            Search.query = txt
            Search.executeSearch(tab)
            return
        end
    end

    if Search.query ~= "" then
        Search.executeSearch(tab)
    end
end

--- Closes the search dialog and clears search state.
function Search.close()
    Search.visible = false
    Search.active  = false
    Search.ativo   = false
    Search.isDirty = false
    Search.matches = {}
    Search.byRow   = {}
end

--- Selects the next match occurrence.
-- @param tab table: The active editor tab.
function Search.next(tab)
    if #Search.matches == 0 then return end
    Search.matchIdx = (Search.matchIdx % #Search.matches) + 1
    Search.jumpToCurrentMatch(tab)
end

--- Selects the previous match occurrence.
-- @param tab table: The active editor tab.
function Search.prev(tab)
    if #Search.matches == 0 then return end
    Search.matchIdx = Search.matchIdx - 1
    if Search.matchIdx < 1 then Search.matchIdx = #Search.matches end
    Search.jumpToCurrentMatch(tab)
end

--- Handles character inputs with debounced search execution.
-- @param t string: The text input from love.textinput.
-- @param tab table: The active editor tab.
function Search.textinput(t, tab)
    if not Search.visible then return end
    Search.query = Search.query .. tostring(t or "")
    Search.scheduleSearch(tab)
end

--- Handles backspace deletion with debounced search execution.
-- @param tab table: The active editor tab.
function Search.backspace(tab)
    if not Search.visible then return end
    local ok, offset = pcall(utf8.offset, Search.query, -1)
    if ok and offset then
        Search.query = string.sub(Search.query, 1, offset - 1)
        Search.scheduleSearch(tab)
    else
        Search.query = ""
        Search.matches = {}
        Search.byRow = {}
        Search.matchIdx = 1
        Search.isDirty = false
    end
end

--- Handles mouse clicks on search navigation buttons.
function Search.mousepressed(mx, my, button, tab)
    if not Search.visible or button ~= 1 then return false end

    local w = love.graphics.getWidth()
    local boxW = math.min(520, w - 40)
    local boxH = 38
    local boxX = w - boxW - 20
    local boxY = 46

    if mx < boxX or mx > boxX + boxW or my < boxY or my > boxY + boxH then
        return false
    end

    -- Close [x] Button
    if mx >= boxX + boxW - 30 and mx <= boxX + boxW - 6 then
        Search.close()
        return true
    end

    -- Next [v] Button
    if mx >= boxX + boxW - 60 and mx <= boxX + boxW - 34 then
        Search.next(tab)
        return true
    end

    -- Previous [^] Button
    if mx >= boxX + boxW - 90 and mx <= boxX + boxW - 64 then
        Search.prev(tab)
        return true
    end

    return true
end

-- -------------------------------------------------------------------------
-- SEARCH BAR DRAW ROUTINE
-- -------------------------------------------------------------------------

--- Renders the search floating bar UI.
-- @param font userdata: Font used for rendering.
function Search.draw(font)
    if not Search.visible then return end

    local w = love.graphics.getWidth()
    local boxW = math.min(520, w - 40)
    local boxH = 38
    local boxX = w - boxW - 20
    local boxY = 46

    -- Container Background Panel
    love.graphics.setColor(0.12, 0.14, 0.18, 0.98)
    love.graphics.rectangle("fill", boxX, boxY, boxW, boxH, 6, 6)
    love.graphics.setColor(0.35, 0.45, 0.65, 0.9)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", boxX, boxY, boxW, boxH, 6, 6)
    love.graphics.setLineWidth(1)

    -- "Find:" Label
    love.graphics.setColor(0.40, 0.75, 1.0)
    love.graphics.print("Find:", boxX + 12, boxY + 10)

    -- Query String with blinking cursor
    local cursor = (math.floor(love.timer.getTime() * 2) % 2 == 0) and "|" or ""
    local safeText = truncateUTF8(cleanUTF8(Search.query), 24)
    love.graphics.setColor(0.95, 0.95, 0.95)
    love.graphics.print(safeText .. cursor, boxX + 58, boxY + 10)

    -- Results Counter
    local countText = ""
    if Search.isDirty then
        countText = "..."
    elseif #Search.matches > 0 then
        local capSuffix = (#Search.matches >= MAX_MATCHES) and "+" or ""
        countText = string.format("%d/%d%s", Search.matchIdx, #Search.matches, capSuffix)
    elseif Search.query ~= "" then
        countText = "0/0"
    end

    love.graphics.setColor(0.60, 0.65, 0.75)
    love.graphics.printf(countText, boxX + 180, boxY + 10, boxW - 280, "right")

    -- Navigation Button: Previous (^)
    local btnY = boxY + 7
    love.graphics.setColor(0.20, 0.24, 0.32, 0.95)
    love.graphics.rectangle("fill", boxX + boxW - 90, btnY, 24, 24, 4, 4)
    love.graphics.setColor(0.80, 0.85, 0.95)
    love.graphics.printf("^", boxX + boxW - 90, btnY + 4, 24, "center")

    -- Navigation Button: Next (v)
    love.graphics.setColor(0.20, 0.24, 0.32, 0.95)
    love.graphics.rectangle("fill", boxX + boxW - 60, btnY, 24, 24, 4, 4)
    love.graphics.setColor(0.80, 0.85, 0.95)
    love.graphics.printf("v", boxX + boxW - 60, btnY + 4, 24, "center")

    -- Navigation Button: Close (x)
    love.graphics.setColor(0.60, 0.20, 0.25, 0.95)
    love.graphics.rectangle("fill", boxX + boxW - 30, btnY, 24, 24, 4, 4)
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf("x", boxX + boxW - 30, btnY + 3, 24, "center")

    love.graphics.setColor(1, 1, 1, 1)
end

return Search

