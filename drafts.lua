-- =========================================================================
-- DRAFTS.LUA - Keeps a copy of tabs that were never saved to a file
-- =========================================================================
-- They live in the LOVE save directory and come back on the next start, so
-- closing the IDE never loses text nor drops loose files in the project folder.
local drafts = {}

local DIR = "drafts"
local owned = {}
local lastSignature = ""

local function isDraft(tab)
    return not tab.filepath and tab:isModified() and table.concat(tab.lines):match("%S") ~= nil
end

function drafts.save(tabs)
    local signature = {}
    for _, tab in ipairs(tabs) do
        if isDraft(tab) then
            signature[#signature + 1] = tostring(tab) .. tab.name .. ":" .. tab.rev
        end
    end
    signature = table.concat(signature, "|")
    if signature == lastSignature then return end

    love.filesystem.createDirectory(DIR)
    for _, path in ipairs(owned) do love.filesystem.remove(path) end
    owned = {}

    local prefix = DIR .. "/" .. os.time() .. "_" .. love.math.random(1000, 9999) .. "_"
    local allWritten = true
    for i, tab in ipairs(tabs) do
        if isDraft(tab) then
            local path = string.format("%s%03d.txt", prefix, i)
            if love.filesystem.write(path, tab.name .. "\n" .. table.concat(tab.lines, "\n")) then
                owned[#owned + 1] = path
            else
                allWritten = false
            end
        end
    end
    if allWritten then lastSignature = signature end
    return allWritten
end

-- Calls onDraft(name, text) for each stored draft, oldest first
function drafts.restore(onDraft)
    local files = love.filesystem.getDirectoryItems(DIR)
    table.sort(files)
    for _, file in ipairs(files) do
        local path = DIR .. "/" .. file
        local content = love.filesystem.read(path)
        local name, text = (content or ""):match("^([^\n]+)\n(.*)$")
        if name then
            onDraft(name, text)
            owned[#owned + 1] = path
        end
    end
    lastSignature = "restored"
    return #owned
end

return drafts
