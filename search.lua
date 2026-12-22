-- =========================================================================
-- SEARCH.LUA - Incremental in-file search overlay
-- =========================================================================
local utf8 = require("utf8")

local MAX_MATCHES = 5000

local Search = {
    visible       = false,
    active        = false,
    query         = "",
    matches       = {},
    byRow         = {}, -- O(1) row lookup table used by pane renderer
    matchIdx      = 1,
    lineHeight    = 24,

    -- Debounce settings to avoid frame drops while typing
    debounceDelay = 0.15,
    debounceTimer = 0,
    isDirty       = false,
    targetTab     = nil,
    anchor        = nil, -- where the cursor was when typing began
    onJump        = nil  -- set by main.lua to keep the match on screen
}

-- Keeps the last maxChars characters, so the end being typed stays visible
local function truncateUTF8(str, maxChars)
    local count = utf8.len(str)
    if not count or count <= maxChars then return str end
    return "..." .. str:sub(utf8.offset(str, -maxChars))
end

-- Sanitizes invalid UTF-8 sequences to prevent rendering errors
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
            i = i + 1
        end
    end
    return table.concat(parts)
end

-- Resets the query, matches, and debounce state to a clean slate
local function resetState()
    Search.query         = ""
    Search.matches       = {}
    Search.byRow         = {}
    Search.matchIdx      = 1
    Search.isDirty       = false
    Search.debounceTimer = 0
end

-- Centers the viewport on the selected match row
local function syncViewport(tab, row)
    if not tab then return end
    tab.cy = row
    local winH = love.graphics.getHeight()
    local font = love.graphics.getFont()
    local lineH = ((font and font:getHeight()) or 16) + 4
    local visibleLines = math.max(1, math.floor((winH - 45 - 34) / lineH))
    local margin = math.floor(visibleLines / 2)
    tab.scrollY = math.max(0, row - margin)
end

-- Highlights and moves the cursor to the active match
function Search.jumpToCurrentMatch(tab)
    if not tab or #Search.matches == 0 then return end
    local m = Search.matches[Search.matchIdx]
    if not m then return end

    tab.cy       = m.row
    tab.cx       = m.col + m.len
    tab.selStart = { x = m.col, y = m.row }
    tab.selEnd   = { x = m.col + m.len, y = m.row }

    syncViewport(tab, m.row)
    if Search.onJump then Search.onJump(tab) end
end

-- Scans all lines in the active tab for case-insensitive plain-text matches
function Search.executeSearch(tab)
    Search.matches = {}
    Search.byRow = {}
    Search.matchIdx = 1
    Search.isDirty = false

    if not tab or type(tab.lines) ~= "table" or Search.query == "" then return end

    local qLower = Search.query:lower()
    if #qLower == 0 then return end

    -- Search from where the user started, not from the previous partial match
    local from = Search.anchor or { x = tab.cx or 1, y = tab.cy or 1 }
    local curY, curX = from.y, from.x
    local bestIndex = 1
    local foundAhead = false
    local matchCount = 0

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

            -- Focus the closest match ahead of the current cursor position
            if not foundAhead and (row > curY or (row == curY and startPos >= curX)) then
                bestIndex = matchCount
                foundAhead = true
            end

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

-- Schedules a debounced search pass
function Search.scheduleSearch(tab)
    if tab ~= Search.targetTab or not Search.anchor then
        Search.anchor = { x = tab.cx, y = tab.cy }
        Search.matches, Search.byRow = {}, {}
    end
    Search.targetTab = tab
    Search.debounceTimer = Search.debounceDelay
    Search.isDirty = true
end

-- Ticks the debounce timer each frame
function Search.update(dt)
    if Search.isDirty then
        Search.debounceTimer = Search.debounceTimer - (dt or 0)
        if Search.debounceTimer <= 0 then
            Search.executeSearch(Search.targetTab)
        end
    end
end

-- Opens the search bar with a clean, empty query ready for a new term
function Search.open(tab)
    resetState()
    Search.visible   = true
    Search.active    = true
    Search.targetTab = tab

    -- A selected piece of a line becomes the first query
    local s, e = tab:getSelectionRange()
    Search.anchor = { x = s and s.x or tab.cx, y = s and s.y or tab.cy }
    if s and s.y == e.y then
        Search.query = tab:getSelectedText()
        Search.executeSearch(tab)
    end
end

-- Closes the search bar and clears the query and match list
function Search.close()
    Search.visible   = false
    Search.active    = false
    Search.targetTab = nil
    Search.anchor    = nil
    resetState()
end

-- Advances to the next match occurrence
function Search.next(tab)
    if Search.isDirty then Search.executeSearch(tab) return end
    if #Search.matches == 0 then return end
    Search.matchIdx = (Search.matchIdx % #Search.matches) + 1
    Search.jumpToCurrentMatch(tab)
    Search.anchor = { x = tab.selStart.x, y = tab.selStart.y }
end

-- Moves to the previous match occurrence
function Search.prev(tab)
    if #Search.matches == 0 then return end
    Search.matchIdx = Search.matchIdx - 1
    if Search.matchIdx < 1 then Search.matchIdx = #Search.matches end
    Search.jumpToCurrentMatch(tab)
    Search.anchor = { x = tab.selStart.x, y = tab.selStart.y }
end

-- Appends typed characters to the query and schedules a search
function Search.textinput(t, tab)
    if not Search.visible then return end
    Search.query = Search.query .. tostring(t or ""):gsub("[\r\n].*", "")
    Search.scheduleSearch(tab)
end

-- Removes the last UTF-8 character from the query
function Search.backspace(tab)
    if not Search.visible then return end
    local ok, offset = pcall(utf8.offset, Search.query, -1)
    if ok and offset and offset > 1 then
        Search.query = string.sub(Search.query, 1, offset - 1)
        Search.scheduleSearch(tab)
    else
        resetState()
    end
end

-- Handles mouse clicks on the floating search bar controls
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

    -- Close [x] button
    if mx >= boxX + boxW - 30 and mx <= boxX + boxW - 6 then
        Search.close()
        return true
    end

    -- Next [v] button
    if mx >= boxX + boxW - 60 and mx <= boxX + boxW - 34 then
        Search.next(tab)
        return true
    end

    -- Previous [^] button
    if mx >= boxX + boxW - 90 and mx <= boxX + boxW - 64 then
        Search.prev(tab)
        return true
    end

    return true
end

-- Renders the floating search bar overlay
function Search.draw(font)
    if not Search.visible then return end

    local w = love.graphics.getWidth()
    local boxW = math.min(520, w - 40)
    local boxH = 38
    local boxX = w - boxW - 20
    local boxY = 46

    -- Container panel
    love.graphics.setColor(0.12, 0.14, 0.18, 0.98)
    love.graphics.rectangle("fill", boxX, boxY, boxW, boxH, 6, 6)
    love.graphics.setColor(0.35, 0.45, 0.65, 0.9)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", boxX, boxY, boxW, boxH, 6, 6)
    love.graphics.setLineWidth(1)

    -- Label
    love.graphics.setColor(0.40, 0.75, 1.0)
    love.graphics.print("Find:", boxX + 12, boxY + 10)

    -- Query text with blinking cursor
    local cursor = (math.floor(love.timer.getTime() * 2) % 2 == 0) and "|" or ""
    local safeText = truncateUTF8(cleanUTF8(Search.query), 24)
    love.graphics.setColor(0.95, 0.95, 0.95)
    love.graphics.print(safeText .. cursor, boxX + 58, boxY + 10)

    -- Match counter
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

    -- Previous (^) button
    local btnY = boxY + 7
    love.graphics.setColor(0.20, 0.24, 0.32, 0.95)
    love.graphics.rectangle("fill", boxX + boxW - 90, btnY, 24, 24, 4, 4)
    love.graphics.setColor(0.80, 0.85, 0.95)
    love.graphics.printf("^", boxX + boxW - 90, btnY + 4, 24, "center")

    -- Next (v) button
    love.graphics.setColor(0.20, 0.24, 0.32, 0.95)
    love.graphics.rectangle("fill", boxX + boxW - 60, btnY, 24, 24, 4, 4)
    love.graphics.setColor(0.80, 0.85, 0.95)
    love.graphics.printf("v", boxX + boxW - 60, btnY + 4, 24, "center")

    -- Close (x) button
    love.graphics.setColor(0.60, 0.20, 0.25, 0.95)
    love.graphics.rectangle("fill", boxX + boxW - 30, btnY, 24, 24, 4, 4)
    love.graphics.setColor(1, 1, 1)
    love.graphics.printf("x", boxX + boxW - 30, btnY + 3, 24, "center")

    love.graphics.setColor(1, 1, 1, 1)
end

return Search
