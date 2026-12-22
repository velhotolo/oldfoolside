-- =========================================================================
-- JOBS.LUA - Background shell commands that never freeze the editor
-- =========================================================================
local jobs = { list = {} }

local isWindows = package.config:sub(1, 1) == "\\"
local MAX_MESSAGES_PER_FRAME = 400

local function sq(s)
    return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end
jobs.quote = sq

-- Asks the shell once whether a program exists and remembers the answer
local known = {}
function jobs.hasProgram(name)
    if known[name] == nil then
        local h = not isWindows and io.popen("command -v " .. name .. " 2>/dev/null")
        local out = h and h:read("*l")
        if h then h:close() end
        known[name] = (out ~= nil and out ~= "")
    end
    return known[name]
end

local function readPid(path)
    local f = path and io.open(path, "r")
    if not f then return nil end
    local pid = (f:read("*l") or ""):match("^(%d+)")
    f:close()
    return pid
end

-- Kills a whole process group by the pid stored in pidFile (Unix only)
function jobs.killGroup(pidFile)
    if isWindows or not pidFile then return end
    local pid = readPid(pidFile)
    local tries = 0
    while not pid and tries < 20 do -- the command may have started just now
        love.timer.sleep(0.01)
        pid = readPid(pidFile)
        tries = tries + 1
    end
    if pid then
        -- Polite first, then by force after half a second
        os.execute("kill -s TERM -- -" .. pid .. " 2>/dev/null; for i in 1 2 3 4 5 6 7 8 9 10; do " ..
            "kill -s 0 -- -" .. pid .. " 2>/dev/null || exit 0; sleep 0.05; done; " ..
            "kill -s KILL -- -" .. pid .. " 2>/dev/null")
    end
    os.remove(pidFile)
end

-- opts: cmd, cwd, onLine(text), onDone(exitCode)
function jobs.start(opts)
    local pidFile, full
    local cwd = opts.cwd or "."
    if isWindows then
        full = 'cd /d "' .. cwd .. '" && (' .. opts.cmd .. ") 2>&1 & echo. & call echo \1OLDFOOL_EXIT:%^errorlevel%"
    else
        pidFile = os.tmpname()
        local script = "echo $$ > " .. sq(pidFile) .. "\nexec 2>&1 </dev/null\ncd " .. sq(cwd) .. " || exit 1\n" .. opts.cmd .. "\n"
        full = "exec 2>/dev/null; " .. (jobs.hasProgram("setsid") and "setsid -w " or "") .. "sh -c " .. sq(script) ..
            "; printf '\\n\\001OLDFOOL_EXIT:%d\\n' $?"
    end

    local job = {
        channel = love.thread.newChannel(),
        pidFile = pidFile,
        onLine  = opts.onLine,
        onDone  = opts.onDone,
        running = true,
    }
    job.thread = love.thread.newThread("job_worker.lua")
    job.thread:start({ cmd = full, channel = job.channel })
    table.insert(jobs.list, job)
    return job
end

function jobs.stop(job)
    if not job or job.closed then return end
    job.stopped = true
    jobs.killGroup(job.pidFile)
end

function jobs.stopAll()
    for _, job in ipairs(jobs.list) do jobs.stop(job) end
end

local function finish(job, code)
    if not job.running then return end
    job.running = false
    if job.onDone then job.onDone(code, job.stopped) end
end

function jobs.update()
    for i = #jobs.list, 1, -1 do
        local job = jobs.list[i]
        local alive = job.thread:isRunning() -- read before draining: nothing gets lost
        for _ = 1, MAX_MESSAGES_PER_FRAME do
            local msg = job.channel:pop()
            if not msg then break end
            if msg.type == "line" then
                if job.onLine then job.onLine(msg.text) end
            elseif msg.type == "done" then
                finish(job, tonumber(msg.text) or -1)
            elseif msg.type == "eof" then
                job.closed = true
            end
        end
        if not alive and job.channel:getCount() == 0 then
            local err = job.thread:getError()
            if err and job.onLine then job.onLine("[THREAD ERROR] " .. err) end
            job.closed = true
        end
        if job.closed then
            finish(job, -1)
            if job.pidFile then os.remove(job.pidFile) end
            for k, other in ipairs(jobs.list) do
                if other == job then table.remove(jobs.list, k); break end
            end
        end
    end
end

return jobs
