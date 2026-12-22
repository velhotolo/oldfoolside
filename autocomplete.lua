-- Autocomplete popup powered by language keywords, standard libraries, and the
-- words already used in the file
local syntax = require("syntax")

local MAX_SUGGESTIONS = 8
local SCAN_LINES = 1500 -- lines read above and below the cursor

local autocomplete = {
    suggestions = {},
    selectedIdx = 1,
    prefix = "",
    exact = false -- what was typed is already a complete word
}

-- Returns true if the autocomplete dropdown currently has suggestions to display
function autocomplete.isOpen()
    return #autocomplete.suggestions > 0
end

-- Clears all suggestions and resets autocomplete state
function autocomplete.close()
    autocomplete.suggestions = {}
    autocomplete.selectedIdx = 1
    autocomplete.prefix = ""
    autocomplete.exact = false
end

local function startsWith(word, lowerPrefix)
    return string.sub(string.lower(word), 1, #lowerPrefix) == lowerPrefix
end

-- Adds identifiers from the file itself, skipping the one being typed
local function addFileWords(tab, prefix, add)
    local lowerPrefix = string.lower(prefix)
    for row = math.max(1, tab.cy - SCAN_LINES), math.min(#tab.lines, tab.cy + SCAN_LINES) do
        for word, stop in string.gmatch(tab.lines[row], "([%a_][%w_]+)()") do
            local isCursorWord = (row == tab.cy and stop == tab.cx)
            if not isCursorWord and startsWith(word, lowerPrefix) then add(word, prefix) end
        end
    end
end

-- Scans the word before the cursor and populates up to 8 matching suggestions
function autocomplete.update(tab, dict)
    autocomplete.close()

    local line = tab.lines[tab.cy] or ""
    local before = string.sub(line, 1, tab.cx - 1)
    local prefix = string.match(before, "[%w_%.]+$")

    if not prefix or #prefix < 2 or prefix:match("^[%d%.]") then return end

    local state = tab:getLineStates(syntax)[tab.cy]
    if syntax.kindAt(line, tab.mode, state, tab.cx - 1) ~= "code" then return end

    local seen, exact = {}, false
    local function add(word, typed)
        if word == typed then
            exact = true
        elseif not seen[word] and #autocomplete.suggestions < MAX_SUGGESTIONS then
            seen[word] = true
            table.insert(autocomplete.suggestions, word)
        end
    end

    local lowerPrefix = string.lower(prefix)
    for _, word in ipairs(dict.words[tab.mode] or dict.words.lua) do
        if startsWith(word, lowerPrefix) then add(word, prefix) end
    end

    -- "player.na" is not in any library: complete only what follows the dot
    if #autocomplete.suggestions == 0 and not exact and prefix:find(".", 1, true) then
        prefix = prefix:match("[^%.]*$")
    end
    if #prefix >= 2 and not prefix:find(".", 1, true) then
        addFileWords(tab, prefix, add)
    end

    if #autocomplete.suggestions > 0 then
        autocomplete.prefix = prefix
        autocomplete.exact = exact
        autocomplete.selectedIdx = 1
    end
end

-- Moves the highlighted suggestion index up or down, wrapping around the list
function autocomplete.move(dir)
    if not autocomplete.isOpen() then return end
    autocomplete.selectedIdx = ((autocomplete.selectedIdx - 1 + dir) % #autocomplete.suggestions) + 1
end

-- Replaces the current word prefix with the selected suggestion and updates tab history
function autocomplete.accept(tab)
    if not autocomplete.isOpen() then return false end

    local choice   = autocomplete.suggestions[autocomplete.selectedIdx]
    local line     = tab.lines[tab.cy]
    local startCol = tab.cx - #autocomplete.prefix

    local before = string.sub(line, 1, startCol - 1)
    local after  = string.sub(line, tab.cx)

    tab.lines[tab.cy] = before .. choice .. after
    tab.cx            = startCol + #choice
    tab:requestErrorCheck()
    tab:saveHistory()

    autocomplete.close()
    return true
end

-- Renders the autocomplete suggestion box anchored near the cursor
-- textX is where column 1 of the text is on screen (gutter and scroll included)
function autocomplete.draw(font, tab, textX)
    if not autocomplete.isOpen() then return end

    local winW, winH = love.graphics.getDimensions()
    local lineH  = font:getHeight() + 4
    local before = string.sub(tab.lines[tab.cy] or "", 1, math.max(0, (tab.cx or 1) - 1))

    -- Calculate box dimensions based on the longest suggestion
    local boxW = 180
    for _, word in ipairs(autocomplete.suggestions) do
        boxW = math.max(boxW, font:getWidth(word) + 24)
    end
    local boxH = #autocomplete.suggestions * lineH + 8

    local boxX = (textX or 60) + font:getWidth(before)
    boxX = math.max(8, math.min(boxX, winW - boxW - 8))

    -- Place below cursor by default; flip above cursor if close to the status bar
    local boxY = 45 + (tab.cy - tab.scrollY) * lineH
    if boxY + boxH > winH - 38 then
        boxY = math.max(38, 45 + (tab.cy - 1 - tab.scrollY) * lineH - boxH)
    end

    -- Background and border
    love.graphics.setColor(0.11, 0.12, 0.16, 0.96)
    love.graphics.rectangle("fill", boxX, boxY, boxW, boxH, 4, 4)
    love.graphics.setColor(0.20, 0.80, 0.40)
    love.graphics.rectangle("line", boxX, boxY, boxW, boxH, 4, 4)

    -- Suggestion items
    for i, word in ipairs(autocomplete.suggestions) do
        local itemY = boxY + 4 + (i - 1) * lineH
        if i == autocomplete.selectedIdx then
            love.graphics.setColor(0.20, 0.45, 0.30)
            love.graphics.rectangle("fill", boxX + 2, itemY, boxW - 4, lineH)
            love.graphics.setColor(1, 1, 1)
        else
            love.graphics.setColor(0.75, 0.78, 0.85)
        end
        love.graphics.print(word, boxX + 10, itemY + 2)
    end
end

return autocomplete
