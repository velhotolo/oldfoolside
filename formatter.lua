local Formatter = {}

local INDENT_UNIT = "    "

local function stripStringsAndComments(line)
    local out = {}
    local i, len = 1, #line
    while i <= len do
        local ch = line:sub(i, i)
        local two = line:sub(i, i + 1)

        if two == "--" then
            break -- rest of the line is a comment
        elseif ch == '"' or ch == "'" then
            local delim = ch
            i = i + 1
            while i <= len do
                if line:sub(i, i) == "\\" then
                    i = i + 2
                elseif line:sub(i, i) == delim then
                    i = i + 1
                    break
                else
                    i = i + 1
                end
            end
            table.insert(out, " ")
        else
            table.insert(out, ch)
            i = i + 1
        end
    end
    return table.concat(out)
end

-- Counts block openings and closings in the already cleaned line
local function countDelta(clean)
    local opens, closes = 0, 0

    -- Keywords that open a block
    for word in clean:gmatch("[%a_][%w_]*") do
        if word == "function" or word == "then" or word == "do" or word == "repeat" then
            opens = opens + 1
        elseif word == "end" or word == "until" then
            closes = closes + 1
        end
    end

    -- Table braces { and }
    for _ in clean:gmatch("{") do opens = opens + 1 end
    for _ in clean:gmatch("}") do closes = closes + 1 end

    return opens, closes
end

-- Receives a list of lines (table) and returns a new indented list
function Formatter.formatLines(lines)
    if type(lines) ~= "table" then return {} end

    local result = {}
    local level = 0
    local inLongBlock = false

    for _, rawLine in ipairs(lines) do
        local line = tostring(rawLine or ""):gsub("\r", "")

        -- Preserves multiline blocks [[ ... ]] without changing internal indentation
        if inLongBlock then
            table.insert(result, line)
            if line:find("%]%]") then
                inLongBlock = false
            end
        else
            local trimmed = line:match("^%s*(.-)%s*$")

            if trimmed == "" then
                table.insert(result, "")
            else
                local clean = stripStringsAndComments(trimmed)

                -- Checks if the line starts by closing a block (end, until, else, elseif, })
                local startsWithCloser =
                clean:match("^end%f[^%w_]") or
                clean:match("^until%f[^%w_]") or
                clean:match("^else%f[^%w_]") or
                clean:match("^elseif%f[^%w_]") or
                clean:match("^}")

                if startsWithCloser then
                    level = math.max(0, level - 1)
                end

                -- Applies the calculated indentation for the current line
                table.insert(result, string.rep(INDENT_UNIT, level) .. trimmed)

                -- Calculates the level for the next line
                local opens, closes = countDelta(clean)

                -- If the line started with else/elseif/end/until/}, that closing was already subtracted above
                if startsWithCloser then
                    if clean:match("^else%f[^%w_]") or clean:match("^elseif%f[^%w_]") then
                        -- else/elseif reopens the block immediately (elseif already has "then" counted in opens)
                        if clean:match("^else%f[^%w_]") then
                            opens = opens + 1
                        end
                    else
                        closes = math.max(0, closes - 1)
                    end
                end

                level = math.max(0, level + opens - closes)

                -- Detects the start of a long string/comment [[ without closing on the same line
                if trimmed:find("%[%[") and not trimmed:find("%]%]") then
                    inLongBlock = true
                end
            end
        end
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
