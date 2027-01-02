-- Bottom status bar displaying messages, syntax errors, and language/sync indicators
local statusbar = {
    message = "Old Fool's IDE ready | Press F1 for shortcuts | F3: Terminal | F6: Roblox Rojo Project",
    isError = false,
    prompt = nil, -- a question waiting for an answer stays above everything else
    setAt = -10,
}

-- How long a fresh message stays visible over a pending syntax error
local MESSAGE_TIME = 2.5

local modeColors = {
    lua    = { 0.40, 0.75, 1.00 },
    luau   = { 0.25, 0.85, 0.75 },
    kotlin = { 0.68, 0.45, 1.00 },
    csharp = { 0.36, 0.85, 0.42 },
}

-- Sets the status bar message and error flag
function statusbar.set(msg, isError)
    statusbar.message = msg
    statusbar.isError = isError or false
    statusbar.setAt = love.timer.getTime()
end

-- Renders the bottom status bar with message, error display, and right-aligned badges
function statusbar.draw(font, tab, rojoActive, rojoPort)
    local w = love.graphics.getWidth()
    local h = love.graphics.getHeight()
    local barH = 34
    local y = h - barH
    font = font or love.graphics.getFont()

    -- Background and top bevel line
    love.graphics.setColor(0.21, 0.22, 0.25)
    love.graphics.rectangle("fill", 0, y, w, barH)
    love.graphics.setColor(0.46, 0.48, 0.53)
    love.graphics.rectangle("fill", 0, y, w, 1)
    love.graphics.setColor(0.10, 0.11, 0.13)
    love.graphics.rectangle("fill", 0, y + 1, w, 1)

    -- Right-aligned hints: [ROJO] + [MODE] + F1: Help
    local hint = "F1: Help"
    local hintW = font:getWidth(hint)
    local hintX = w - hintW - 15

    local mode = (tab and tab.mode) or "lua"
    local modeLabel = (mode == "csharp") and "C#" or mode:upper()
    local modeColor = modeColors[mode] or { 0.75, 0.78, 0.85 }
    local padX = 8
    local badgeW = font:getWidth(modeLabel) + padX * 2
    local badgeH = 22
    local badgeX = hintX - badgeW - 14
    local badgeY = y + math.floor((barH - badgeH) / 2) + 1

    -- Language badge
    love.graphics.setColor(modeColor[1], modeColor[2], modeColor[3], 0.16)
    love.graphics.rectangle("fill", badgeX, badgeY, badgeW, badgeH, 4, 4)
    love.graphics.setColor(modeColor[1], modeColor[2], modeColor[3], 0.75)
    love.graphics.rectangle("line", badgeX, badgeY, badgeW, badgeH, 4, 4)
    love.graphics.setColor(modeColor[1], modeColor[2], modeColor[3], 1.0)
    love.graphics.print(modeLabel, badgeX + padX, y + 7)

    local leftBoundX = badgeX

    -- Optional live Rojo sync badge
    if rojoActive then
        local rLabel = "ROJO :" .. tostring(rojoPort or 34872)
        local rW = font:getWidth(rLabel) + padX * 2
        local rX = badgeX - rW - 10
        love.graphics.setColor(0.18, 0.85, 0.45, 0.18)
        love.graphics.rectangle("fill", rX, badgeY, rW, badgeH, 4, 4)
        love.graphics.setColor(0.22, 0.90, 0.48, 0.85)
        love.graphics.rectangle("line", rX, badgeY, rW, badgeH, 4, 4)
        love.graphics.setColor(0.35, 0.96, 0.58, 1.0)
        love.graphics.print(rLabel, rX + padX, y + 7)
        leftBoundX = rX
    end

    -- Help hint
    love.graphics.setColor(0.45, 0.48, 0.55)
    love.graphics.print(hint, hintX, y + 7)

    -- Status or syntax error message (clipped so long text never overlaps badges)
    local maxMsgW = math.max(0, leftBoundX - 25)
    love.graphics.setScissor(15, y, maxMsgW, barH)
    local fresh = love.timer.getTime() - statusbar.setAt < MESSAGE_TIME
    if statusbar.prompt then
        love.graphics.setColor(0.95, 0.30, 0.30)
        love.graphics.print(statusbar.prompt, 15, y + 7)
    elseif tab and tab.errorMsg and not fresh then
        local msg = tab.errorMsg
        if tab.errorsByLine and tab.cy and tab.errorsByLine[tab.cy] and #tab.errorsByLine[tab.cy] > 0 then
            local d = tab.errorsByLine[tab.cy][1]
            local total = tab.errors and #tab.errors or 1
            local extra = (total > 1) and string.format(" (%d issues)", total) or ""
            msg = string.format("[C#] Line %d:%d: %s%s", d.line, d.col or 1, d.msg, extra)
        end
        love.graphics.setColor(0.95, 0.30, 0.30)
        love.graphics.print(msg, 15, y + 7)
    else
        if statusbar.isError then
            love.graphics.setColor(0.95, 0.30, 0.30)
        else
            love.graphics.setColor(0.94, 0.72, 0.22)
        end
        love.graphics.print(statusbar.message, 15, y + 7)
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1, 1)
end

return statusbar
