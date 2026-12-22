-- =========================================================================
-- TABBAR.LUA
-- =========================================================================
local tabbar = {
    height  = 34,
    scrollX = 0,
    btnW    = 24
}

local CLOSE_BTN_W = 22
local fallbackFont = nil -- Cached once to prevent per-frame font allocation leaks

local function getSafeFont(font)
    local f = (type(font) == "userdata" and font) or love.graphics.getFont()
    if not f then
        if not fallbackFont then
            fallbackFont = love.graphics.newFont(12)
        end
        f = fallbackFont
        love.graphics.setFont(f)
    end
    return f
end

local function getTabLabel(tab)
    if not tab then return "untitled" end
    local name = tostring(tab.name or "untitled")
    local modified = (tab.isModified and tab:isModified()) and " *" or ""
    return name .. modified
end

local function getTabWidth(font, tab)
    if type(font) == "table" and type(tab) ~= "table" and font.name then
        font, tab = tab, font
    end

    local f = getSafeFont(font)
    local label = getTabLabel(tab)
    local padding = 14 + CLOSE_BTN_W + 14
    local ok, textW = pcall(f.getWidth, f, label)
    return ((ok and textW) or (#label * 8)) + padding
end

local function getTotalWidth(font, tabs)
    local total = 0
    if not tabs or type(tabs) ~= "table" then return 0 end
    for _, tab in ipairs(tabs) do
        total = total + getTabWidth(font, tab)
    end
    return total
end

local function getScrollMetrics(font, tabs)
    local w = love.graphics.getWidth()
    local totalW = getTotalWidth(font, tabs)
    local needScroll = totalW > w
    local viewX = needScroll and tabbar.btnW or 0
    local viewW = needScroll and (w - tabbar.btnW * 2) or w
    local maxScroll = math.max(0, totalW - viewW)
    tabbar.scrollX = math.max(0, math.min(tabbar.scrollX, maxScroll))
    return w, needScroll, viewX, viewW, maxScroll
end

function tabbar.ensureVisible(font, tabs, activeIdx)
    if not tabs or type(tabs) ~= "table" or #tabs == 0 then return end
    activeIdx = math.max(1, math.min(activeIdx or 1, #tabs))

    local _, _, _, viewW, maxScroll = getScrollMetrics(font, tabs)
    local tabX = 0
    for i = 1, activeIdx - 1 do
        tabX = tabX + getTabWidth(font, tabs[i])
    end
    local tabW = getTabWidth(font, tabs[activeIdx])

    if tabX < tabbar.scrollX then
        tabbar.scrollX = tabX
    elseif tabX + tabW > tabbar.scrollX + viewW then
        tabbar.scrollX = (tabX + tabW) - viewW
    end
    tabbar.scrollX = math.max(0, math.min(tabbar.scrollX, maxScroll))
end

function tabbar.wheelmoved(dx, dy, font, tabs)
    if not tabs or type(tabs) ~= "table" then return false end
    local _, my = love.mouse.getPosition()
    if my > tabbar.height then return false end
    local _, needScroll, _, _, maxScroll = getScrollMetrics(font, tabs)
    if not needScroll then return false end

    tabbar.scrollX = math.max(0, math.min(tabbar.scrollX - dy * 45, maxScroll))
    return true
end

function tabbar.draw(font, tabs, activeIdx)
    if not tabs or type(tabs) ~= "table" then return end

    -- Bring the active tab into view when it changes, but not on every frame,
    -- so the user can still scroll the bar freely
    local active = tabs[activeIdx]
    if active ~= tabbar.lastActive or #tabs ~= tabbar.lastCount then
        tabbar.lastActive, tabbar.lastCount = active, #tabs
        tabbar.ensureVisible(font, tabs, activeIdx)
    end

    local h = tabbar.height
    local w, needScroll, viewX, viewW, maxScroll = getScrollMetrics(font, tabs)

    -- Tab bar background and border
    love.graphics.setColor(0.21, 0.22, 0.25)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setColor(0.46, 0.48, 0.53)
    love.graphics.rectangle("fill", 0, 0, w, 1)
    love.graphics.setColor(0.10, 0.11, 0.13)
    love.graphics.rectangle("fill", 0, h - 2, w, 2)

    love.graphics.setScissor(viewX, 0, viewW, h)
    local x = viewX - tabbar.scrollX

    for i, tab in ipairs(tabs) do
        local label = getTabLabel(tab)
        local tabW = getTabWidth(font, tab)
        local isActive = (i == activeIdx)

        if isActive then
            love.graphics.setColor(0.32, 0.34, 0.38)
            love.graphics.rectangle("fill", x, 1, tabW, h - 1)
            love.graphics.setColor(0.92, 0.68, 0.18)
            love.graphics.rectangle("fill", x, 0, tabW, 3)
            love.graphics.setColor(0.48, 0.50, 0.55)
            love.graphics.rectangle("fill", x, 3, 1, h - 3)
        else
            love.graphics.setColor(0.24, 0.25, 0.28)
            love.graphics.rectangle("fill", x, 2, tabW, h - 4)
            love.graphics.setColor(0.40, 0.42, 0.46)
            love.graphics.rectangle("fill", x, 2, tabW, 1)
        end

        love.graphics.setColor(0.10, 0.11, 0.13)
        love.graphics.rectangle("fill", x + tabW - 1, 0, 1, h)

        if tab.errorMsg then
            love.graphics.setColor(0.95, 0.35, 0.35)
        elseif isActive then
            love.graphics.setColor(0.96, 0.96, 0.98)
        else
            love.graphics.setColor(0.68, 0.71, 0.76)
        end
        love.graphics.print(label, x + 14, 7)

        -- Close button
        love.graphics.setColor(0.55, 0.58, 0.65)
        love.graphics.print("x", x + tabW - CLOSE_BTN_W + 4, 6)

        x = x + tabW
    end
    love.graphics.setScissor()

    if needScroll then
        love.graphics.setColor(0.10, 0.11, 0.14)
        love.graphics.rectangle("fill", 0, 0, tabbar.btnW, h - 2)
        love.graphics.rectangle("fill", w - tabbar.btnW, 0, tabbar.btnW, h - 2)

        love.graphics.setColor(0.16, 0.18, 0.23)
        love.graphics.rectangle("fill", tabbar.btnW - 1, 0, 1, h)
        love.graphics.rectangle("fill", w - tabbar.btnW, 0, 1, h)

        love.graphics.setColor(tabbar.scrollX > 0 and { 0.95, 0.95, 0.98 } or { 0.35, 0.38, 0.42 })
        love.graphics.printf("<", 0, 7, tabbar.btnW, "center")

        love.graphics.setColor(tabbar.scrollX < maxScroll and { 0.95, 0.95, 0.98 } or { 0.35, 0.38, 0.42 })
        love.graphics.printf(">", w - tabbar.btnW, 7, tabbar.btnW, "center")
    end

    love.graphics.setColor(1, 1, 1, 1)
end

function tabbar.getClickedIndex(mx, my, font, tabs)
    if not tabs or type(tabs) ~= "table" or my > tabbar.height then
        return nil, false
    end

    local _, needScroll, viewX, viewW, maxScroll = getScrollMetrics(font, tabs)

    if needScroll then
        if mx < viewX then
            tabbar.scrollX = math.max(0, tabbar.scrollX - 120)
            return nil, false
        elseif mx > viewX + viewW then
            tabbar.scrollX = math.min(maxScroll, tabbar.scrollX + 120)
            return nil, false
        end
    end

    local x = viewX - tabbar.scrollX
    for i, tab in ipairs(tabs) do
        local tabW = getTabWidth(font, tab)
        if mx >= x and mx <= x + tabW then
            local closeHitboxX = x + tabW - CLOSE_BTN_W - 6
            local clickedClose = mx >= closeHitboxX
            return i, clickedClose
        end
        x = x + tabW
    end
    return nil, false
end

return tabbar

