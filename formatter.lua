-- =========================================================================
-- FORMATTER.LUA - Re-indents Lua code without touching string contents
-- =========================================================================
local Formatter = {}

local INDENT_UNIT = "    "

local OPENERS = { ["function"] = true, ["then"] = true, ["do"] = true, ["repeat"] = true }
local CLOSERS = { ["end"] = true, ["until"] = true, ["elseif"] = true, ["else"] = true }
local HEADS = { ["if"] = "then", ["elseif"] = "then", ["while"] = "do", ["for"] = "do" }

-- A line that begins with one of these continues the previous one
local function startsWithOperator(code)
    if code:match("^and%f[^%w_]") or code:match("^or%f[^%w_]") then return true end
    if code:match("^%-%-") or code:match("^::") or code:match("^%.%.%.") then return false end
    return code:match("^[%+%-%*/%%%^<>%.:]") ~= nil or code:match("^[=~]=") ~= nil
end

-- Reads one line starting in "state" (nil, or the text that closes an open
-- string/comment). Returns the structural tokens, the new state and whether
-- the last piece of code asks for a continuation on the next line.
local function scan(line, state)
    local tokens = {}
    local i, len = 1, #line
    local continues = nil

    if state then
        if state == '"' or state == "'" then
            i = 0 -- the quote scanner below starts at i + 1
        else
            local _, e = line:find(state, 1, true)
            if not e then return tokens, state, nil end
            i, state = e + 1, nil
        end
    end

    while i <= len do
        local c = state or line:sub(i, i)
        if c == '"' or c == "'" then
            state = c
            i = i + 1
            while i <= len do
                local s = line:sub(i, i)
                if s == "\\" then
                    if line:match("^\\z%s*$", i) then i = len + 1; break end
                    i = i + 2
                elseif s == c then
                    state = nil
                    break
                else
                    i = i + 1
                end
            end
            if state then
                -- Only a trailing backslash (or \z) carries a string to the next line
                local slashes = #line:match("(\\*)$")
                if slashes % 2 == 0 and not line:match("\\z%s*$") then state = nil end
                return tokens, state, false
            end
            i = i + 1
            tokens[#tokens + 1] = "other"
            continues = false
        elseif line:match("^%-%-", i) then
            local eq = line:match("^%-%-%[(=*)%[", i)
            if not eq then break end
            local closer = "]" .. eq .. "]"
            local _, e = line:find(closer, i + 4 + #eq, true)
            if not e then return tokens, closer, continues end
            i = e + 1
        elseif line:match("^%[=*%[", i) then
            local eq = line:match("^%[(=*)%[", i)
            local closer = "]" .. eq .. "]"
            local _, e = line:find(closer, i + 2 + #eq, true)
            tokens[#tokens + 1] = "other"
            continues = false
            if not e then return tokens, closer, false end
            i = e + 1
        elseif c:match("[%a_]") then
            local word = line:match("^[%w_]+", i)
            tokens[#tokens + 1] = word
            continues = (word == "and" or word == "or" or word == "not")
            i = i + #word
        elseif c:match("%s") then
            i = i + 1
        else
            tokens[#tokens + 1] = c
            continues = c:match("[=%+%-%*/%%%^<]") ~= nil or (c == "." and line:match("^%.%.%s*$", i - 1) ~= nil)
            i = i + 1
        end
    end
    return tokens, nil, continues
end

-- Receives a list of lines and returns a new, re-indented list
function Formatter.formatLines(lines)
    if type(lines) ~= "table" then return {} end

    local result = {}
    local stack = {} -- open blocks/brackets, each with the indent of its first line
    local heads = {} -- if/while/for still waiting for their then/do
    local state = nil
    local continues = false

    for _, rawLine in ipairs(lines) do
        local line = tostring(rawLine or ""):gsub("\r", "")
        local startedInside = state ~= nil
        local tokens, newState, lineContinues = scan(line, state)
        local trimmed = line:match("^%s*(.*)$")
        if not newState then trimmed = trimmed:match("^(.-)%s*$") end

        local top = stack[#stack]
        local indent = top and top + 1 or 0
        local first = tokens[1]
        local closes = first and (CLOSERS[first] or first == ")" or first == "]" or first == "}")
        if closes then
            indent = top or 0
        elseif continues or startsWithOperator(trimmed) then
            indent = indent + 1
        end

        if startedInside then
            table.insert(result, line) -- inside a long string/comment: hands off
        elseif trimmed == "" then
            table.insert(result, "")
        else
            table.insert(result, INDENT_UNIT:rep(indent) .. trimmed)
        end

        for _, tok in ipairs(tokens) do
            if CLOSERS[tok] or tok == ")" or tok == "]" or tok == "}" then
                local popped = table.remove(stack) or 0
                if tok == "else" then
                    stack[#stack + 1] = popped
                elseif tok == "elseif" then
                    heads[#heads + 1] = { closer = "then", indent = popped }
                end
            elseif HEADS[tok] then
                heads[#heads + 1] = { closer = HEADS[tok], indent = indent }
            elseif OPENERS[tok] or tok == "(" or tok == "[" or tok == "{" then
                local head = heads[#heads]
                if head and head.closer == tok then
                    table.remove(heads)
                    stack[#stack + 1] = head.indent
                else
                    stack[#stack + 1] = indent
                end
            end
        end

        if lineContinues ~= nil then continues = lineContinues end
        state = newState
    end

    return result
end

function Formatter.formatText(text)
    local lines = {}
    for line in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        table.insert(lines, line)
    end
    return table.concat(Formatter.formatLines(lines), "\n")
end

return Formatter
