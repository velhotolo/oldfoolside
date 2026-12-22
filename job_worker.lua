-- =========================================================================
-- JOB_WORKER.LUA - Runs one shell command in a thread and streams its output
-- =========================================================================
require("love.timer")
local pipe = require("pipe")

local job = ...
local ch = job.channel
local MARK = "\1OLDFOOL_EXIT:"
local MAX_QUEUED = 1000

local function send(kind, text)
    -- Wait for the UI to catch up so an endless print loop cannot fill the RAM
    while ch:getCount() > MAX_QUEUED do love.timer.sleep(0.005) end
    ch:push({ type = kind, text = text })
end

local nextLine = pipe.lines(job.cmd)
if not nextLine then
    send("line", "[ERROR: Could not start the command]")
    send("done", "-1")
    send("eof", "")
    return
end

-- Blank lines are held back: the exit marker always adds one of its own
local blanks = 0
for line in nextLine do
    line = line:gsub("\r$", "")
    local code = line:match("^" .. MARK .. "(%-?%d+)")
    if code then
        for _ = 1, blanks - 1 do send("line", "") end
        blanks = 0
        send("done", code)
    elseif line == "" then
        blanks = blanks + 1
    else
        for _ = 1, blanks do send("line", "") end
        blanks = 0
        send("line", line)
    end
end
send("eof", "")
