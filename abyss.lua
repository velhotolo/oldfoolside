-- Bottom status bar ("The Abyss") that displays messages, syntax errors, and launch status
local abyss = {
    message = "Old Fool's IDE ready | Press F1 for shortcuts | F6: Roblox Rojo Project",
    isError = false
}

local modeColors = {
    lua    = { 0.40, 0.75, 1.00 }, -- Azul (Lua)
    luau   = { 0.25, 0.85, 0.75 }, -- Ciano (Luau / Roblox)
    kotlin = { 0.68, 0.45, 1.00 }, -- Roxo (Kotlin)
}

function abyss.set(msg, isError)
    abyss.message = msg
    abyss.isError = isError or false
end

function abyss.draw(font, tab, rojoActive, rojoPort)
    local w = love.graphics.getWidth()
    local h = love.graphics.getHeight()
    local barH = 34
    local y = h - barH
    font = font or love.graphics.getFont()

    -- LightWave 3D Steel Status Bar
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
    local modeLabel = mode:upper()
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

    -- Optional live Rojo Sync badge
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

    -- Status or syntax error message (clipped so long errors never overlap badges)
    local maxMsgW = math.max(0, leftBoundX - 25)
    love.graphics.setScissor(15, y, maxMsgW, barH)
    if tab and tab.errorMsg then
        love.graphics.setColor(0.95, 0.30, 0.30)
        love.graphics.print(tab.errorMsg, 15, y + 7)
    else
        if abyss.isError then
            love.graphics.setColor(0.95, 0.30, 0.30)
        else
            love.graphics.setColor(0.94, 0.72, 0.22)
        end
        love.graphics.print(abyss.message, 15, y + 7)
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1, 1)
end

return abyss
