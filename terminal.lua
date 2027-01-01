-- =========================================================================
-- TERMINAL.LUA - Integrated Command Shell Overlay with Working Directory
-- =========================================================================
local utf8 = require("utf8")
local jobs = require("jobs")
local mods = require("mods")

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
local WELCOME = "Old Fool's Terminal - Type a command (e.g. ls -la) | [F3] Close"

local Terminal = {
    isOpen       = false,
    focused      = false, -- when false the panel stays visible and keys go to the editor
    input        = "",
    cwd          = initialCwd,
    history      = { WELCOME },
    cmdHistory   = {},
    cmdHistIdx   = 0,
    maxLines     = 2000,
    scroll       = 0,     -- lines scrolled up from the newest one
    job          = nil,   -- command running in the background
    rows         = {},    -- what each screen row shows, for clicks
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

-- Drops bytes the font cannot print and terminal colour codes
local function cleanLine(line)
    line = line:gsub("\27%[[%d;?]*%a", ""):gsub("[%z\1-\8\11-\31\127]", "")
    while true do
        local len, bad = utf8.len(line)
        if len then return line end
        line = line:sub(1, bad - 1) .. "?" .. line:sub(bad + 1)
    end
end

-- Splits text by newline and appends lines to the output buffer
local function addLine(text)
    text = tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    for line in (text .. "\n"):gmatch("(.-)\n") do
        table.insert(Terminal.history, cleanLine(line))
        if Terminal.scroll > 0 then Terminal.scroll = Terminal.scroll + 1 end
    end
    -- Trim in blocks: removing one by one from the front would be slow
    if #Terminal.history > Terminal.maxLines + 500 then
        local kept = {}
        for i = #Terminal.history - Terminal.maxLines + 1, #Terminal.history do
            kept[#kept + 1] = Terminal.history[i]
        end
        Terminal.history = kept
    end
end

Terminal.addLine = addLine

-- Opens the terminal overlay and optionally sets its working directory.
-- focus = false keeps the keyboard in the editor.
function Terminal.open(dir, focus)
    if dir and dir ~= "" then
        Terminal.setWorkingDir(dir)
    end
    Terminal.isOpen = true
    Terminal.focused = (focus ~= false)
    Terminal.scroll = 0
end

-- Toggles terminal visibility; syncs working directory when opening
function Terminal.toggle(dir)
    if Terminal.isOpen then
        Terminal.isOpen, Terminal.focused = false, false
    else
        Terminal.open(dir)
    end
end

function Terminal.isRunning()
    return Terminal.job ~= nil and Terminal.job.running
end

function Terminal.stop()
    if not Terminal.isRunning() then return false end
    jobs.stop(Terminal.job)
    return true
end

local function changeDirectory(cmd, cwd)
    local cdCmd
    if isWindows then
        cdCmd = "cd /d " .. quotePath(cwd) .. " && " .. cmd .. " 2>&1 && cd"
    else
        cdCmd = "cd " .. quotePath(cwd) .. " && " .. cmd .. " && pwd"
    end
    local ok, handle = pcall(io.popen, cdCmd .. " 2>&1")
    local output = ""
    if ok and handle then
        output = (handle:read("*a") or ""):gsub("\r", ""):gsub("%s+$", "")
        handle:close()
    end
    local verified = output ~= "" and resolveDir(output:match("([^\n]+)$"))
    if verified then
        Terminal.cwd = verified
        addLine(verified)
    else
        addLine(output ~= "" and output or "[ERROR: Failed to change directory]")
    end
end

-- Runs a shell command in the background inside Terminal.cwd.
-- opts (optional): label shown instead of the command, onLine, onDone
function Terminal.execute(cmd, opts)
    opts = opts or {}
    cmd = tostring(cmd or ""):match("^%s*(.-)%s*$")
    if cmd == "" then return true end

    if Terminal.isRunning() then
        addLine("[A command is still running. Ctrl+C stops it]")
        return false
    end

    Terminal.scroll = 0
    if opts.label then
        addLine(opts.label)
    else
        table.insert(Terminal.cmdHistory, cmd)
        if #Terminal.cmdHistory > 50 then
            table.remove(Terminal.cmdHistory, 1)
        end
        Terminal.cmdHistIdx = #Terminal.cmdHistory + 1
        addLine("> " .. cmd)
    end

    if cmd == "clear" or cmd == "cls" then
        Terminal.history = {}
        return true
    end

    local cwd = Terminal.cwd or initialCwd

    -- Handle plain directory changes so Terminal.cwd persists across commands
    if (cmd == "cd" or cmd:match("^cd%s+")) and not cmd:find("[;&|\n]") then
        changeDirectory(cmd, cwd)
        return true
    end

    local hadOutput = false
    Terminal.job = jobs.start({
        cmd = cmd,
        cwd = cwd,
        onLine = function(line)
            hadOutput = true
            addLine(line)
            if opts.onLine then opts.onLine(line) end
        end,
        onDone = function(code, stopped)
            if stopped then
                addLine("[Stopped]")
            elseif code ~= 0 then
                addLine("[Exit code " .. code .. "]")
            elseif not hadOutput then
                addLine("[OK]")
            end
            if opts.onDone then opts.onDone(code, stopped) end
        end,
    })
    return true
end

-- Handles keyboard input when the terminal overlay is open
function Terminal.keypressed(key, activeDir)
    if key == "f3" then
        Terminal.toggle(activeDir)
        return true
    end
    if not (Terminal.isOpen and Terminal.focused) then return false end

    if key:match("^f%d+$") then return false end -- F5, F7... keep working

    if mods.ctrl() then
        if key == "c" then
            if not Terminal.stop() then Terminal.input = "" end
        elseif key == "l" then
            Terminal.history, Terminal.scroll = {}, 0
        elseif key == "v" then
            Terminal.textinput((love.system.getClipboardText():gsub("[\r\n]+", " ")))
        else
            return key ~= "s" -- saving still works from here
        end
        return true
    end

    if key == "escape" then
        Terminal.isOpen, Terminal.focused = false, false
    elseif key == "pageup" then
        Terminal.wheelmoved(3)
    elseif key == "pagedown" then
        Terminal.wheelmoved(-3)
    elseif key == "return" or key == "kpenter" then
        if Terminal.execute(Terminal.input) then Terminal.input = "" end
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
    if not (Terminal.isOpen and Terminal.focused) then return false end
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
        truncated = truncated:sub(utf8.offset(truncated, 2) or 2)
    end
    return "..." .. truncated
end

-- Panel position and size on the current window
local function getPanel()
    local w, h = love.graphics.getDimensions()
    local tw, th = math.min(760, w - 40), math.min(282, h - 90)
    return math.floor((w - tw) / 2), h - th - 40, tw, th
end

-- Vertical space the panel takes from the editor, counted above the status bar
function Terminal.getCoveredHeight()
    if not Terminal.isOpen then return 0 end
    local _, _, _, th = getPanel()
    return th + 6
end

function Terminal.contains(mx, my)
    if not Terminal.isOpen then return false end
    local tx, ty, tw, th = getPanel()
    return mx >= tx and mx <= tx + tw and my >= ty and my <= ty + th
end

-- "main.lua:12: message" or "Game1.cs(12,5): error CS1002: ; expected" -> file, 12, message
function Terminal.parseLocation(line)
    local csFile, csRow, csMsg = line:match("([^%s:\"'%(%)%[%]]+%.cs)%((%d+),%d+%):%s*(.*)")
    if csFile then
        csMsg = csMsg:gsub("%s*%[[^%]]+%.csproj%]%s*$", "")
        return csFile, tonumber(csRow), csMsg
    end
    local file, row, msg = line:match("([^%s:\"'%(%)%[%]]+%.%a+):(%d+):?%s*(.*)")
    if file then return file, tonumber(row), msg end
end

-- Which open tab an error line talks about. Several folders may have a
-- main.lua, so the full path decides; the bare name is only a last resort for
-- paths that Lua shortened ("...folder/main.lua").
function Terminal.findTab(tabs, file)
    local full = file:gsub("^%./", "")
    if not full:match("^/") then full = Terminal.cwd:gsub("/$", "") .. "/" .. full end
    for i, tab in ipairs(tabs) do
        if tab.filepath == full then return i, full end
    end
    if file:match("^%.%.%.") then
        local baseName = file:match("([^/\\]+)$")
        for i, tab in ipairs(tabs) do
            if tab.name == baseName then return i, full end
        end
    end
    return nil, full
end

function Terminal.wheelmoved(dy)
    Terminal.scroll = math.max(0, math.min(#Terminal.history - 1, Terminal.scroll + dy * 3))
end

-- Focuses the panel; returns a file and a line when an error line was clicked
function Terminal.mousepressed(mx, my)
    Terminal.focused = true
    for _, row in ipairs(Terminal.rows) do
        if my >= row.y and my < row.y + row.h then
            return Terminal.parseLocation(row.text)
        end
    end
end

-- Renders the terminal panel, working directory indicator, output log, and prompt
function Terminal.draw(font, uiFont)
    if not Terminal.isOpen then return end
    font = font or love.graphics.getFont()
    uiFont = uiFont or font

    local tx, ty, tw, th = getPanel()
    local lineH = font:getHeight()
    local outY, outH = ty + 50, th - 84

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
    if Terminal.focused then
        love.graphics.setColor(0.92, 0.68, 0.18)
    else
        love.graphics.setColor(0.46, 0.48, 0.53)
    end
    love.graphics.rectangle("line", tx, ty, tw, th)

    -- Header bar
    love.graphics.setFont(uiFont)
    love.graphics.setColor(0.92, 0.68, 0.18)
    love.graphics.print("TERMINAL [F3: Hide | F7: Run .lua | 'clear': Wipe]", tx + 12, ty + 6)
    if Terminal.isRunning() then
        love.graphics.setColor(0.35, 0.96, 0.58)
        love.graphics.printf("RUNNING - Ctrl+C", tx, ty + 6, tw - 12, "right")
    end

    -- Working directory line
    local dirDisplay = formatDisplayPath(Terminal.cwd, uiFont, tw - 70)
    love.graphics.setColor(0.62, 0.74, 0.86)
    love.graphics.print("Dir: " .. dirDisplay, tx + 12, ty + 26)

    love.graphics.setFont(font)

    -- Output: wrapped, drawn from the newest line up until the panel is full
    Terminal.scroll = math.max(0, math.min(Terminal.scroll, #Terminal.history - 1))
    local first = #Terminal.history - Terminal.scroll
    local blocks, used = {}, 0
    for i = first, 1, -1 do
        if used >= outH then break end
        local line = Terminal.history[i]
        local _, wrapped = font:getWrap(line, tw - 30)
        if #wrapped == 0 then wrapped = { "" } end
        blocks[#blocks + 1] = { text = line, wrapped = wrapped }
        used = used + #wrapped * lineH
    end

    love.graphics.setScissor(tx + 8, outY, tw - 16, outH)
    Terminal.rows = {}
    local y = (used > outH) and (outY + outH - used) or (outY + 2)
    for i = #blocks, 1, -1 do
        local block = blocks[i]
        if block.text:match("^> ") or block.text:match("^=== ") then
            love.graphics.setColor(1.0, 0.85, 0.35)
        elseif Terminal.parseLocation(block.text) then
            love.graphics.setColor(1.0, 0.55, 0.50)
        else
            love.graphics.setColor(0.82, 0.88, 0.85)
        end
        for _, piece in ipairs(block.wrapped) do
            love.graphics.print(piece, tx + 14, y)
            if y >= outY - lineH / 2 and y < outY + outH then
                Terminal.rows[#Terminal.rows + 1] = { y = y, h = lineH, text = block.text }
            end
            y = y + lineH
        end
    end
    if Terminal.scroll > 0 then
        local label = "+" .. Terminal.scroll .. " below"
        love.graphics.setColor(0.92, 0.68, 0.18)
        love.graphics.printf(label, tx, outY + outH - lineH, tw - 16, "right")
    end
    love.graphics.setScissor()

    -- Command prompt with blinking cursor; long commands show their end
    love.graphics.setScissor(tx + 8, ty + th - 30, tw - 16, 26)
    local blink = Terminal.focused and math.floor(love.timer.getTime() * 2) % 2 == 0
    local prompt = "$ " .. Terminal.input
    local overflow = math.max(0, font:getWidth(prompt .. "_") - (tw - 28))
    if Terminal.focused then
        love.graphics.setColor(1.0, 0.85, 0.35)
    else
        love.graphics.setColor(0.55, 0.58, 0.65)
    end
    love.graphics.print(prompt .. (blink and "_" or ""), tx + 14 - overflow, ty + th - 26)
    love.graphics.setScissor()

    love.graphics.setColor(1, 1, 1, 1)
end

return Terminal
