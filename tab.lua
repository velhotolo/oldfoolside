local csharpLint = require("csharp_lint")
-- =========================================================================
-- TAB.LUA - Tab Buffer with Debounced Error Check (Lua / Luau / Kotlin / C#)
-- =========================================================================
local utf8 = require("utf8")
local Formatter = require("formatter")
local compileChunk = loadstring or load

local tab = {}
tab.__index = tab

local INDENT_STR = "    "
local INDENT_SIZE = #INDENT_STR

local MAX_HISTORY = 300
local TYPING_GROUP_TIME = 1.0 -- Letters typed within this time share one undo step

-- Static cache for the Luau binary to avoid calling command -v repeatedly.
-- Only checkers are accepted: plain "luau" would run the script on every pause.
local luauBin = nil
local luauChecked = false

local function getLuauBin()
    if not luauChecked then
        luauChecked = true
        local handle = io.popen("command -v luau-compile 2>/dev/null || command -v luau-analyze 2>/dev/null")
        if handle then
            local p = handle:read("*l")
            handle:close()
            if p and p ~= "" then
                luauBin = "'" .. p:gsub("'", "'\\''") .. "'"
                if p:match("luau%-compile$") then luauBin = luauBin .. " --null" end
            end
        end
    end
    return luauBin
end

local function cloneLines(lines)
    local copy = {}
    for i, line in ipairs(lines) do copy[i] = line end
    return copy
end

local function stripInlineComment(line, mode)
    if mode == "kotlin" or mode == "csharp" then
        return line:gsub("//.*$", "")
    end
    return line:gsub("%-%-.*$", "")
end

local function fileExists(path)
    local f = io.open(path, "r")
    if f then
        f:close()
        return true
    end
    return false
end

local function detectMode(name, filepath)
    local target = name or ""
    local path = filepath or ""
    if target:match("%.cs$") or path:match("%.cs$") then
        return "csharp"
    elseif target:match("%.kts?$") or path:match("%.kts?$") then
        return "kotlin"
    elseif target:match("%.luau$") or path:match("%.luau$") then
        return "luau"
    end
    return "lua"
end

function tab:new(name, lines, filepath)
    local initialLines = lines and cloneLines(lines) or { "" }
    if #initialLines == 0 then initialLines = { "" } end

    local initialName = name or "untitled.lua"
    local detectedMode = detectMode(initialName, filepath)

    local instance = setmetatable({
        name              = initialName,
        filepath          = filepath,
        lines             = initialLines,
        cx                = 1,
        cy                = 1,
        selStart          = nil,
        selEnd            = nil,
        errorLine         = nil,
        errorMsg          = nil,
        errors            = {},
        errorsByLine      = {},
        errorCheckPending = false,
        errorTimer        = 0,
        history           = {},
        histIdx           = 0,
        savedIdx          = 0,
        rev               = 0,
        eol               = "\n",
        scrollX           = 0,
        scrollY           = 0,
        renaming          = false,
        renameBuffer      = "",
        mode              = detectedMode
    }, self)

    instance:checkErrors()
    instance:saveHistory()
    instance.savedIdx = instance.histIdx
    return instance
end

function tab:toggleMode()
    if self.mode == "lua" then
        self.mode = "luau"
    elseif self.mode == "luau" then
        self.mode = "kotlin"
    elseif self.mode == "kotlin" then
        self.mode = "csharp"
    else
        self.mode = "lua"
    end
    -- A tab that was never saved follows the language in its extension too
    if not self.filepath then
        local ext = (self.mode == "kotlin") and ".kt" or ((self.mode == "csharp") and ".cs" or ("." .. self.mode))
        self.name = self.name:gsub("%.[%w]+$", "") .. ext
    end
    self:checkErrors()
    return self.mode
end

function tab:requestErrorCheck()
    self.errorCheckPending = true
    self.errorTimer = 0.35 -- Triggers 350ms after typing stops
end

function tab:update(dt)
    if self.errorCheckPending then
        self.errorTimer = self.errorTimer - dt
        if self.errorTimer <= 0 then
            self.errorCheckPending = false
            self:checkErrors()
        end
    end
end

function tab:startRename()
    self.renaming = true
    self.renameBuffer = self.name
end

function tab:cancelRename()
    self.renaming = false
    self.renameBuffer = ""
end

function tab:renameInput(text)
    if not self.renaming then return end
    self.renameBuffer = self.renameBuffer .. text
end

function tab:renameBackspace()
    if not self.renaming then return end
    local byteoffset = utf8.offset(self.renameBuffer, -1)
    if byteoffset then
        self.renameBuffer = string.sub(self.renameBuffer, 1, byteoffset - 1)
    end
end

function tab:confirmRename(projectDir)
    if not self.renaming then return false end
    local newName = self.renameBuffer:match("^%s*(.-)%s*$")
    self.renaming = false
    self.renameBuffer = ""

    if newName == "" or newName == self.name then return false, "Rename cancelled" end
    if newName:find("[/\\]") then return false, "The name cannot contain slashes" end

    if self.filepath then
        local dir = self.filepath:match("^(.*[/\\])") or ""
        local newPath = dir .. newName
        if fileExists(newPath) then return false, newName .. " already exists in this folder" end
        local ok, err = os.rename(self.filepath, newPath)
        if not ok then return false, "Rename failed: " .. tostring(err) end
        self.filepath = newPath
    end

    self.name = newName
    if newName:match("%.cs$") then
        self.mode = "csharp"
    elseif newName:match("%.kts?$") then
        self.mode = "kotlin"
    elseif newName:match("%.luau$") then
        self.mode = "luau"
    elseif newName:match("%.lua$") then
        self.mode = "lua"
    end
    self:checkErrors()
    return true
end

function tab:checkErrors()
    self.errorCheckPending = false
    self.errors = {}
    self.errorsByLine = {}
    local code = table.concat(self.lines, "\n")

    if self.mode == "lua" then
        -- "#!/usr/bin/env lua" is valid in files, but not for loadstring
        local _, err = compileChunk((code:gsub("^#", "--#", 1)), "=" .. self.name)
        if err then
            self.errorLine = tonumber(string.match(err:sub(#self.name + 1), "^:(%d+):"))
            self.errorMsg = "[LUA SYNTAX ERROR] " .. err
        else
            self.errorLine = nil
            self.errorMsg = nil
        end
    elseif self.mode == "luau" then
        local binPath = getLuauBin()
        if binPath then
            local tmp = os.tmpname()
            local f = io.open(tmp, "w")
            if f then
                f:write(code)
                f:close()
                local check = io.popen(binPath .. " " .. tmp .. " 2>&1")
                local out = check and check:read("*a") or ""
                if check then check:close() end
                os.remove(tmp)

                -- Format: path(line,col): SyntaxError: message
                local errLine, errText = out:match("%((%d+),%d+%): SyntaxError: ([^\n]*)")
                if errLine then
                    self.errorLine = tonumber(errLine)
                    self.errorMsg = "[LUAU ERROR] Line " .. errLine .. ": " .. errText
                else
                    self.errorLine = nil
                    self.errorMsg = nil
                end
            end
        else
            self.errorLine = nil
            self.errorMsg = nil
        end
    elseif self.mode == "csharp" then
        local diags = csharpLint.check(self.lines)
        self.errors = diags
        local byLine = {}
        for _, d in ipairs(diags) do
            byLine[d.line] = byLine[d.line] or {}
            table.insert(byLine[d.line], d)
        end
        self.errorsByLine = byLine
        if #diags > 0 then
            local first = diags[1]
            self.errorLine = first.line
            local extra = (#diags > 1) and string.format(" (+%d more)", #diags - 1) or ""
            self.errorMsg = string.format("[C#] Line %d: %s%s", first.line, first.msg, extra)
        else
            self.errorLine = nil
            self.errorMsg = nil
        end
    elseif self.mode == "kotlin" then
        -- Kotlin compilation happens asynchronously on F5 so typing never freezes
        self.errorLine = nil
        self.errorMsg = nil
        self.errors = {}
        self.errorsByLine = {}
    end
end

function tab:delete()
    if self:getSelectionRange() then
        self:deleteSelection()
        self:requestErrorCheck()
        self:saveHistory()
        return
    end

    local line = self.lines[self.cy]
    if self.cx <= #line then
        local nextCx = utf8.offset(line, 2, self.cx) or (#line + 1)
        self.lines[self.cy] = string.sub(line, 1, self.cx - 1) .. string.sub(line, nextCx)
    elseif self.cy < #self.lines then
        self.lines[self.cy] = line .. self.lines[self.cy + 1]
        table.remove(self.lines, self.cy + 1)
    end
    self:requestErrorCheck()
    self:saveHistory()
end

-- group is "typing" when consecutive letters may share a single undo step
function tab:saveHistory(group)
    self.rev = self.rev + 1
    local now = love.timer.getTime()
    local top = self.history[self.histIdx]
    if group and top and top.group == group and self.histIdx == #self.history
        and self.histIdx ~= self.savedIdx and top.cy == self.cy
        and self.cx > top.cx and self.cx - top.cx <= 4 and now - top.time < TYPING_GROUP_TIME then
        top.lines, top.cx, top.time = cloneLines(self.lines), self.cx, now
        return
    end

    if self.savedIdx > self.histIdx then self.savedIdx = -1 end
    for i = #self.history, self.histIdx + 1, -1 do table.remove(self.history, i) end
    table.insert(self.history, {
        lines = cloneLines(self.lines), cx = self.cx, cy = self.cy, group = group, time = now
    })
    if #self.history > MAX_HISTORY then
        table.remove(self.history, 1)
        self.savedIdx = self.savedIdx - 1
    end
    self.histIdx = #self.history
end

function tab:undo()
    if self.histIdx <= 1 then return end
    self.histIdx = self.histIdx - 1
    local state = self.history[self.histIdx]
    self.lines = cloneLines(state.lines)
    self.cx, self.cy = state.cx, state.cy
    self.rev = self.rev + 1
    self:clearSelection()
    self:requestErrorCheck()
end

function tab:redo()
    if self.histIdx >= #self.history then return end
    self.histIdx = self.histIdx + 1
    local state = self.history[self.histIdx]
    self.lines = cloneLines(state.lines)
    self.cx, self.cy = state.cx, state.cy
    self.rev = self.rev + 1
    self:clearSelection()
    self:requestErrorCheck()
end

function tab:isModified()
    return self.histIdx ~= self.savedIdx
end

function tab:clearSelection()
    self.selStart = nil
    self.selEnd = nil
end

-- True when the current line sits where the block body goes, so a closing
-- keyword typed there should step back one level
local function isAtBodyIndent(self, spaces)
    for i = self.cy - 1, 1, -1 do
        local prev = self.lines[i]
        if prev:match("%S") then
            local prevIndent = #prev:match("^ *")
            local expected = prevIndent + (self:opensBlock(prev) and INDENT_SIZE or 0)
            return spaces >= expected
        end
    end
    return true
end

function tab:insertText(text)
    self:deleteSelection()
    self:clearSelection()
    local before                 = string.sub(self.lines[self.cy], 1, self.cx - 1)
    local after                  = string.sub(self.lines[self.cy], self.cx)
    local newLine                = before .. text .. after
    self.lines[self.cy]          = newLine
    self.cx                      = self.cx + #text

    local leadingSpaces, keyword = newLine:match("^( +)(%S+)$")
    if leadingSpaces and #leadingSpaces >= INDENT_SIZE then
        local closes = keyword == "}" or (self.mode ~= "kotlin" and self.mode ~= "csharp"
            and (keyword == "end" or keyword == "else" or keyword == "until"))
        if closes and isAtBodyIndent(self, #leadingSpaces) then
            self.lines[self.cy] = string.sub(newLine, INDENT_SIZE + 1)
            self.cx = math.max(1, self.cx - INDENT_SIZE)
        end
    end

    self:requestErrorCheck()
    self:saveHistory((text:match("^[%w_]$") or text:byte() >= 128) and "typing" or nil)
end

function tab:backspace()
    if self:deleteSelection() then
        self:requestErrorCheck()
        self:saveHistory()
        return
    end
    self:clearSelection()

    if self.cx > 1 then
        local line          = self.lines[self.cy]
        local prevCx        = utf8.offset(line, -1, self.cx) or 1
        if line:sub(1, self.cx - 1):match("^ +$") then
            -- Inside the indentation: go back to the previous 4-space stop
            prevCx = self.cx - ((self.cx - 2) % INDENT_SIZE + 1)
        end
        self.lines[self.cy] = string.sub(line, 1, prevCx - 1) .. string.sub(line, self.cx)
        self.cx             = prevCx
    elseif self.cy > 1 then
        local rest = self.lines[self.cy]
        table.remove(self.lines, self.cy)
        self.cy = self.cy - 1
        self.cx = #self.lines[self.cy] + 1
        self.lines[self.cy] = self.lines[self.cy] .. rest
    end

    self:requestErrorCheck()
    self:saveHistory()
end

-- Does this line end by opening a block (so the next one goes in one level)?
function tab:opensBlock(line)
    local clean = stripInlineComment(line, self.mode)
    if clean:match("[{%(]%s*$") then return true end
    if self.mode == "kotlin" or self.mode == "csharp" then return false end
    return (clean:match("%f[%w_]then%s*$")
        or clean:match("%f[%w_]do%s*$")
        or clean:match("%f[%w_]else%s*$")
        or clean:match("%f[%w_]repeat%s*$")
        or clean:match("function%s*[%w_%.%:]*%s*%b()%s*$")) ~= nil
end

function tab:newLine()
    self:deleteSelection()
    self:clearSelection()
    local before      = string.sub(self.lines[self.cy], 1, self.cx - 1)
    local after       = string.sub(self.lines[self.cy], self.cx)
    local indent      = string.match(before, "^%s*") or ""
    if self:opensBlock(before) then indent = indent .. INDENT_STR end

    self.lines[self.cy] = before
    table.insert(self.lines, self.cy + 1, indent .. after)
    self.cy = self.cy + 1
    self.cx = #indent + 1
    self:requestErrorCheck()
    self:saveHistory()
end

-- Lines touched by the selection; one that ends at column 1 leaves that line out
function tab:selectedRows()
    local s, e = self:getSelectionRange()
    if not s then return self.cy, self.cy end
    return s.y, (e.x == 1 and e.y > s.y) and e.y - 1 or e.y
end

-- Shifts the cursor and selection columns that sit on a given row
function tab:shiftColumns(row, delta)
    if self.selStart and self.selStart.y == row then self.selStart.x = math.max(1, self.selStart.x + delta) end
    if self.selEnd and self.selEnd.y == row then self.selEnd.x = math.max(1, self.selEnd.x + delta) end
    if self.cy == row then self.cx = math.max(1, self.cx + delta) end
end

function tab:indent()
    if self:hasSelection() then
        local first, last = self:selectedRows()
        for i = first, last do
            if self.lines[i] ~= "" then
                self.lines[i] = INDENT_STR .. self.lines[i]
                self:shiftColumns(i, INDENT_SIZE)
            end
        end
    else
        self:clearSelection()
        local before        = string.sub(self.lines[self.cy], 1, self.cx - 1)
        local after         = string.sub(self.lines[self.cy], self.cx)
        self.lines[self.cy] = before .. INDENT_STR .. after
        self.cx             = self.cx + INDENT_SIZE
    end
    self:requestErrorCheck()
    self:saveHistory()
end

function tab:unindent()
    local startLine, endLine = self:selectedRows()

    for i = startLine, endLine do
        local line = self.lines[i]
        local spaces = line:match("^ +")
        local removed = 0

        if spaces then
            removed = math.min(#spaces, INDENT_SIZE)
            self.lines[i] = string.sub(line, removed + 1)
        elseif string.sub(line, 1, 1) == "\t" then
            removed = 1
            self.lines[i] = string.sub(line, 2)
        end

        if removed > 0 then self:shiftColumns(i, -removed) end
    end
    self:requestErrorCheck()
    self:saveHistory()
end

-- Comments or uncomments the current line or the selected ones
function tab:toggleComment()
    local first, last = self:selectedRows()
    local mark = (self.mode == "kotlin" or self.mode == "csharp") and "//" or "--"
    local minIndent, allCommented = math.huge, true
    for i = first, last do
        local indent, rest = self.lines[i]:match("^(%s*)(.*)$")
        if rest ~= "" then
            minIndent = math.min(minIndent, #indent)
            if rest:sub(1, 2) ~= mark then allCommented = false end
        end
    end
    if minIndent == math.huge then return end

    for i = first, last do
        local line = self.lines[i]
        if line:match("%S") then
            if allCommented then
                local indent, rest = line:match("^(%s*)(.*)$")
                self.lines[i] = indent .. rest:sub(3):gsub("^ ", "", 1)
            else
                self.lines[i] = line:sub(1, minIndent) .. mark .. " " .. line:sub(minIndent + 1)
            end
            self:shiftColumns(i, #self.lines[i] - #line)
        end
    end
    self:requestErrorCheck()
    self:saveHistory()
end

-- Selects the word around the cursor (double click)
function tab:selectWord()
    local line = self.lines[self.cy]
    local function isWord(i) return i >= 1 and i <= #line and line:sub(i, i):match("[%w_\128-\255]") end
    local a, b = self.cx, self.cx
    while isWord(a - 1) do a = a - 1 end
    while isWord(b) do b = b + 1 end
    if a == b then return end
    self.selStart, self.selEnd = { x = a, y = self.cy }, { x = b, y = self.cy }
    self.cx = b
end

-- Syntax state (open long string/comment) at the start of every line
function tab:getLineStates(syntax)
    if self.statesRev ~= self.rev or self.statesMode ~= self.mode then
        self.states = syntax.computeStates(self.lines, self.mode)
        self.statesRev, self.statesMode = self.rev, self.mode
    end
    return self.states
end

function tab:save(projectDir, shouldFormat)
    local path = self.filepath or ((projectDir or ".") .. "/" .. self.name)
    -- A tab that never touched the disk must not replace someone else's file
    if not self.filepath and fileExists(path) then
        return false, path .. " already exists. Rename this tab first (Ctrl+R)"
    end

    if shouldFormat and self.mode == "lua" and path:match("%.lua$") then
        local before = table.concat(self.lines, "\n")
        self.lines = Formatter.formatLines(self.lines)
        -- Ensure the cursor stays within line bounds after stripping spaces
        self.cy = math.max(1, math.min(self.cy or 1, #self.lines))
        if self.lines[self.cy] and self.cx then
            self.cx = math.min(self.cx, #self.lines[self.cy] + 1)
        end
        self:clearSelection()
        if table.concat(self.lines, "\n") ~= before then
            self:requestErrorCheck()
            self:saveHistory()
        end
    end

    local file, err = io.open(path, "wb")
    if not file then return false, err or path end
    local ok, writeErr = file:write(table.concat(self.lines, self.eol))
    local closed, closeErr = file:close()
    if not ok or not closed then return false, writeErr or closeErr or path end

    self.filepath = path
    self.savedIdx = self.histIdx
    return true, path
end

function tab:scroll(delta)
    local maxScroll = math.max(0, #self.lines - 1)
    self.scrollY = math.max(0, math.min(maxScroll, self.scrollY + delta))
end

function tab:hasSelection()
    return self.selStart ~= nil and self.selEnd ~= nil
        and (self.selStart.x ~= self.selEnd.x or self.selStart.y ~= self.selEnd.y)
end

function tab:getSelectionRange()
    if not self:hasSelection() then return nil, nil end
    local a, b = self.selStart, self.selEnd
    if a.y > b.y or (a.y == b.y and a.x > b.x) then return b, a end
    return a, b
end

function tab:deleteSelection()
    local s, e = self:getSelectionRange()
    if not s then return false end

    local before = string.sub(self.lines[s.y], 1, s.x - 1)
    local after  = string.sub(self.lines[e.y], e.x)

    for i = e.y, s.y + 1, -1 do table.remove(self.lines, i) end

    self.lines[s.y] = before .. after
    self.cx, self.cy = s.x, s.y
    self:clearSelection()
    return true
end

function tab:getSelectedText()
    local s, e = self:getSelectionRange()
    if not s then return nil end
    if s.y == e.y then return string.sub(self.lines[s.y], s.x, e.x - 1) end

    local result = { string.sub(self.lines[s.y], s.x) }
    for i = s.y + 1, e.y - 1 do table.insert(result, self.lines[i]) end
    table.insert(result, string.sub(self.lines[e.y], 1, e.x - 1))
    return table.concat(result, "\n")
end

function tab:cut()
    local text = self:getSelectedText()
    if not text then return nil end
    self:deleteSelection()
    self:requestErrorCheck()
    self:saveHistory()
    return text
end

function tab:paste(text)
    if not text or #text == 0 then return end
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    self:deleteSelection()

    local pastedLines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do table.insert(pastedLines, line) end

    local before = string.sub(self.lines[self.cy], 1, self.cx - 1)
    local after  = string.sub(self.lines[self.cy], self.cx)

    if #pastedLines == 1 then
        self.lines[self.cy] = before .. pastedLines[1] .. after
        self.cx = self.cx + #pastedLines[1]
    else
        self.lines[self.cy] = before .. pastedLines[1]
        for i = 2, #pastedLines - 1 do table.insert(self.lines, self.cy + i - 1, pastedLines[i]) end
        local lastLine = pastedLines[#pastedLines]
        table.insert(self.lines, self.cy + #pastedLines - 1, lastLine .. after)
        self.cy = self.cy + #pastedLines - 1
        self.cx = #lastLine + 1
    end

    self:requestErrorCheck()
    self:saveHistory()
end

function tab:duplicateLine()
    local currentLine = self.lines[self.cy]
    table.insert(self.lines, self.cy + 1, currentLine)
    self.cy = self.cy + 1
    self:clearSelection()
    self:requestErrorCheck()
    self:saveHistory()
end

function tab:selectAll()
    local lastLine   = #self.lines
    local lastCol    = #self.lines[lastLine] + 1
    self.selStart    = { x = 1, y = 1 }
    self.selEnd      = { x = lastCol, y = lastLine }
    self.cx, self.cy = lastCol, lastLine
end

return tab
