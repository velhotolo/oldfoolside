-- =========================================================================
-- TERMINAL.LUA - Integrated Command Shell Overlay with Working Directory
-- =========================================================================
local utf8 = require("utf8")

local isWindows = package.config:sub(1, 1) == "\\"

-- Quotes a path safely for POSIX sh or Windows cmd.exe
local function quotePath(path)
    path = tostring(path or ".")
    if isWindows then
        return '"' .. path:gsub('"', '""') .. '"'
    end
    return "'" .. path:gsub("'", "'\\''") .. "'"
end

-- Resolves any directory path to a normalized absolute filesystem path
local function resolveDir(dir)
    if not dir or dir == "" then dir = "." end
    local cmd
    if isWindows then
        cmd = "cd /d " .. quotePath(dir) .. " 2>nul && cd"
    else
        cmd = "cd " .. quotePath(dir) .. " 2>/dev/null && pwd"
    end
    local ok, handle = pcall(io.popen, cmd)
    if ok and handle then
        local out = handle:read("*l")
        handle:close()
        if out then
            out = out:gsub("\r", ""):match("^%s*(.-)%s*$")
            if out and out ~= "" then
                return out
            end
        end
    end
    return nil
end

local initialCwd = resolveDir(".") or "."

local Terminal = {
    isOpen       = false,
    input        = "",
    cwd          = initialCwd,
    history      = { "Old Fool's Terminal - Type a command (e.g. ls -la) | [F3] Close" },
    cmdHistory   = {},
    cmdHistIdx   = 0,
    maxLines     = 11,
}

-- Extracts and resolves the parent directory of a saved file path
function Terminal.getDirFromFilepath(filepath)
    if not filepath or filepath == "" then return nil end
    local dir = filepath:match("^(.*)[/\\][^/\\]+$")
    if dir == "" then
        dir = isWindows and "\\" or "/"
    elseif not dir then
        dir = "."
    end
    return resolveDir(dir)
end

-- Updates the terminal's active working directory if the target path exists
function Terminal.setWorkingDir(dir)
    if not dir or dir == "" then return false end
    local resolved = resolveDir(dir)
    if resolved then
        Terminal.cwd = resolved
        return true
    end
    return false
end

-- Splits text by newline and appends lines to the circular output buffer
local function addLine(text)
    text = tostring(text or ""):gsub("\r", "")
    for line in (text .. "\n"):gmatch("(.-)\n") do
        table.insert(Terminal.history, line)
    end
    while #Terminal.history > Terminal.maxLines do
        table.remove(Terminal.history, 1)
    end
end

Terminal.addLine = addLine

-- Opens the terminal overlay and optionally sets its working directory
function Terminal.open(dir)
    if dir and dir ~= "" then
        Terminal.setWorkingDir(dir)
    end
    Terminal.isOpen = true
end

-- Toggles terminal visibility; syncs working directory when opening
function Terminal.toggle(dir)
    if not Terminal.isOpen and dir and dir ~= "" then
        Terminal.setWorkingDir(dir)
    end
    Terminal.isOpen = not Terminal.isOpen
end

-- Executes a shell command inside Terminal.cwd and captures stdout/stderr
function Terminal.execute(cmd)
    cmd = tostring(cmd or ""):match("^%s*(.-)%s*$")
    if cmd == "" then return end

    table.insert(Terminal.cmdHistory, cmd)
    if #Terminal.cmdHistory > 50 then
        table.remove(Terminal.cmdHistory, 1)
    end
    Terminal.cmdHistIdx = #Terminal.cmdHistory + 1

    addLine("> " .. cmd)

    if cmd == "clear" or cmd == "cls" then
        Terminal.history = {}
        return
    end

    local cwd = Terminal.cwd or initialCwd

    -- Handle directory changes so Terminal.cwd persists across commands
    if cmd == "cd" or cmd:match("^cd%s+") then
        local cdCmd
        if isWindows then
            cdCmd = "cd /d " .. quotePath(cwd) .. " && " .. cmd .. " 2>&1 && cd"
        else
            cdCmd = "cd " .. quotePath(cwd) .. " && " .. cmd .. " && pwd"
        end
        local ok, handle = pcall(io.popen, cdCmd .. " 2>&1")
        if ok and handle then
            local output = (handle:read("*a") or ""):gsub("\r", ""):gsub("%s+$", "")
            handle:close()
            local lastLine = output:match("([^\n]+)$") or ""
            local verified = resolveDir(lastLine)
            if verified then
                Terminal.cwd = verified
                addLine(verified)
            elseif output ~= "" then
                addLine(output)
            else
                addLine("[ERROR: Failed to change directory]")
            end
        else
            addLine("[ERROR: Failed to change directory]")
        end
        return
    end

    -- Execute the command inside Terminal.cwd and capture both stdout and stderr
    local fullCmd
    if isWindows then
        fullCmd = "cd /d " .. quotePath(cwd) .. " && (" .. cmd .. ") 2>&1"
    else
        fullCmd = "cd " .. quotePath(cwd) .. " && { " .. cmd .. "; } 2>&1"
    end

    local ok, handle = pcall(io.popen, fullCmd)
    if ok and handle then
        local output = handle:read("*a")
        handle:close()
        if output and output ~= "" then
            addLine(output:gsub("%s+$", ""))
        else
            addLine("[OK]")
        end
    else
        addLine("[ERROR: Command execution failed]")
    end
end

-- Handles keyboard input when the terminal overlay is open
function Terminal.keypressed(key, activeDir)
    if key == "f3" then
        Terminal.toggle(activeDir)
        return true
    end
    if not Terminal.isOpen then return false end

    if key == "escape" then
        Terminal.isOpen = false
    elseif key == "return" or key == "kpenter" then
        Terminal.execute(Terminal.input)
        Terminal.input = ""
    elseif key == "backspace" then
        local offset = utf8.offset(Terminal.input, -1)
        if offset then
            Terminal.input = string.sub(Terminal.input, 1, offset - 1)
        else
            Terminal.input = ""
        end
    elseif key == "up" then
        if #Terminal.cmdHistory > 0 then
            Terminal.cmdHistIdx = math.max(1, Terminal.cmdHistIdx - 1)
            Terminal.input = Terminal.cmdHistory[Terminal.cmdHistIdx] or ""
        end
    elseif key == "down" then
        if #Terminal.cmdHistory > 0 then
            Terminal.cmdHistIdx = math.min(#Terminal.cmdHistory + 1, Terminal.cmdHistIdx + 1)
            Terminal.input = Terminal.cmdHistory[Terminal.cmdHistIdx] or ""
        end
    end
    return true
end

-- Captures typed characters when the terminal overlay is open
function Terminal.textinput(t)
    if not Terminal.isOpen then return false end
    Terminal.input = Terminal.input .. tostring(t or "")
    return true
end

-- Truncates a path from the left so the deepest folder names remain visible
local function formatDisplayPath(path, font, maxW)
    path = tostring(path or ".")
    if not font or font:getWidth(path) <= maxW then
        return path
    end
    local truncated = path
    while #truncated > 4 and font:getWidth("..." .. truncated) > maxW do
        truncated = truncated:sub(2)
    end
    return "..." .. truncated
end

-- Renders the terminal panel, working directory indicator, output log, and prompt
function Terminal.draw()
    if not Terminal.isOpen then return end

    local w, h = love.graphics.getDimensions()
    local tw, th = math.min(760, w - 40), 282
    local tx, ty = math.floor((w - tw) / 2), h - th - 40
    local font = love.graphics.getFont()

    -- Beveled terminal panel
    love.graphics.setColor(0.24, 0.25, 0.28, 0.98)
    love.graphics.rectangle("fill", tx, ty, tw, th)
    love.graphics.setColor(0.13, 0.14, 0.16, 0.98)
    love.graphics.rectangle("fill", tx + 6, ty + 48, tw - 12, th - 54)
    love.graphics.setColor(0.48, 0.50, 0.55)
    love.graphics.line(tx, ty, tx + tw, ty)
    love.graphics.line(tx, ty, tx, ty + th)
    love.graphics.setColor(0.10, 0.11, 0.13)
    love.graphics.line(tx, ty + th, tx + tw, ty + th)
    love.graphics.line(tx + tw, ty, tx + tw, ty + th)
    love.graphics.setColor(0.92, 0.68, 0.18)
    love.graphics.rectangle("line", tx, ty, tw, th)

    -- Header bar
    love.graphics.setColor(0.92, 0.68, 0.18)
    love.graphics.print("TERMINAL [F3: Hide | F7: Run .lua | 'clear': Wipe]", tx + 12, ty + 6)

    -- Working directory line
    local dirDisplay = formatDisplayPath(Terminal.cwd, font, tw - 70)
    love.graphics.setColor(0.62, 0.74, 0.86)
    love.graphics.print("Dir: " .. dirDisplay, tx + 12, ty + 26)

    -- Output buffer clipped inside the terminal interior
    love.graphics.setScissor(tx + 8, ty + 50, tw - 16, th - 82)
    love.graphics.setColor(0.82, 0.88, 0.85)
    for i, line in ipairs(Terminal.history) do
        love.graphics.print(line, tx + 14, ty + 52 + (i - 1) * 16)
    end
    love.graphics.setScissor()

    -- Command prompt with blinking cursor
    love.graphics.setScissor(tx + 8, ty + th - 30, tw - 16, 26)
    local cursor = (math.floor(love.timer.getTime() * 2) % 2 == 0) and "_" or ""
    love.graphics.setColor(1.0, 0.85, 0.35)
    love.graphics.print("$ " .. Terminal.input .. cursor, tx + 14, ty + th - 26)
    love.graphics.setScissor()

    love.graphics.setColor(1, 1, 1, 1)
end

return Terminal
