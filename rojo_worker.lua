-- =========================================================================
-- ROJO_WORKER.LUA — Background Rojo Live-Sync Server Thread (Roblox Studio)
-- =========================================================================
local job = ...
local ch = love.thread.getChannel("rojo_out")

local function send(kind, text)
    ch:push({ type = kind, text = tostring(text or "") })
end

local function sq(s)
    return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local rojoBin    = job and job.rojoBin or "rojo"
local projectDir = job and job.projectDir or "."
local port       = tostring((job and job.port) or 34872)
local pidFile    = job and job.pidFile or "/tmp/oldfool_rojo.pid"

local isWindows = package.config:sub(1, 1) == "\\"
local cmd
if isWindows then
    cmd = string.format('"%s" serve "%s" --address 127.0.0.1 --port %s 2>&1', rojoBin, projectDir, port)
else
    -- Using exec ensures $$ in pidFile is the exact PID of the rojo binary itself
    cmd = string.format(
        "sh -c 'echo $$ > %s; exec %s serve %s --address 127.0.0.1 --port %s' 2>&1",
        sq(pidFile), sq(rojoBin), sq(projectDir), port
    )
end

send("log", "=== ROJO LIVE-SYNC (" .. projectDir .. ") ===")
send("status", "Rojo live-sync ON (127.0.0.1:" .. port .. ") — Connect in Roblox Studio!")

local handle = io.popen(cmd, "r")
if not handle then
    send("error", "Failed to start rojo serve.")
    send("done", "Rojo failed to launch.")
    return
end

for line in handle:lines() do
    local clean = line:gsub("\r", "")
    if clean ~= "" then
        send("log", "[rojo] " .. clean)
        local low = clean:lower()
        if low:find("error") or low:find("failed") or low:find("address already in use") then
            send("error", clean)
        end
    end
end

handle:close()
pcall(os.remove, pidFile)
send("done", "Rojo live-sync stopped.")
