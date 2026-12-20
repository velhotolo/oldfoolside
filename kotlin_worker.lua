-- =========================================================================
-- KOTLIN_WORKER.LUA - Background Kotlin Compiler & Runner Thread
-- =========================================================================
local job = ...
local ch = love.thread.getChannel("kotlin_out")

local function send(kind, text)
    ch:push({ type = kind, text = tostring(text or "") })
end

local function fileExists(path)
    if not path or path == "" then return false end
    local f = io.open(path, "r")
    if f then
        f:close()
        return true
    end
    return false
end

local isWindows = package.config:sub(1, 1) == "\\"

local function findBin(name, extraCandidates)
    local cmd = isWindows and ("where " .. name .. " 2>nul") or ("command -v " .. name .. " 2>/dev/null")
    local h = io.popen(cmd)
    if h then
        local p = (h:read("*l") or ""):match("^%s*(.-)%s*$")
        h:close()
        if p ~= "" and fileExists(p) then return p end
    end
    if not isWindows then
        local home = os.getenv("HOME") or ""
        local defaults = {
            "/usr/bin/" .. name,
            "/usr/local/bin/" .. name,
            home .. "/.local/bin/" .. name,
        }
        for _, c in ipairs(extraCandidates or {}) do
            table.insert(defaults, c)
        end
        for _, c in ipairs(defaults) do
            if fileExists(c) then return c end
        end
    end
    return name
end

local function runCmd(cmd)
    local wrapped
    if isWindows then
        wrapped = cmd .. " 2>&1 & echo __EXIT_CODE__:%ERRORLEVEL%"
    else
        wrapped = cmd .. " 2>&1; echo __EXIT_CODE__:$?"
    end

    local handle = io.popen(wrapped)
    if not handle then
        return false, "Failed to start process: " .. cmd
    end

    local raw = handle:read("*a") or ""
    handle:close()

    local exitCode = raw:match("__EXIT_CODE__:(%d+)%s*$")
    local cleanOut = raw:gsub("__EXIT_CODE__:%d+%s*$", ""):gsub("%s+$", "")
    local ok = (tonumber(exitCode) == 0)
    return ok, cleanOut
end

local home = os.getenv("HOME") or ""
local kotlincBin = findBin("kotlinc", {
    home .. "/.sdkman/candidates/kotlin/current/bin/kotlinc",
    "/opt/kotlin/bin/kotlinc",
    "/snap/bin/kotlinc",
})
local javaBin = findBin("java", {
    home .. "/.sdkman/candidates/java/current/bin/java",
    "/usr/lib/jvm/default/bin/java",
})

local projectDir = (job and job.projectDir) or "."
local targetFile = job and job.targetFile
local kotlinFiles = (job and job.kotlinFiles) or {}

-- 1. Gradle Project Mode (if build.gradle.kts or build.gradle exists)
if fileExists(projectDir .. "/build.gradle.kts") or fileExists(projectDir .. "/build.gradle") then
    send("status", "Building & running Gradle project...")
    send("log", "=== GRADLE RUN ===")

    local gradleCmd
    if isWindows then
        gradleCmd = fileExists(projectDir .. "/gradlew.bat") and "gradlew.bat run" or "gradle run"
    else
        gradleCmd = fileExists(projectDir .. "/gradlew") and "./gradlew run" or "gradle run"
    end

    local ok, out = runCmd(string.format('cd "%s" && %s', projectDir, gradleCmd))
    if out ~= "" then send("log", out) end
    if not ok then
        send("compile_error", out)
        send("done", "Gradle build/run failed.")
    else
        send("done", "Gradle finished.")
    end
    return
end

-- 2. Kotlin Script Mode (.kts)
if targetFile and targetFile:match("%.kts$") then
    send("status", "Running Kotlin script: " .. targetFile .. " ...")
    send("log", "=== KOTLIN SCRIPT: " .. targetFile .. " ===")

    local ok, out = runCmd(string.format('"%s" -script "%s"', kotlincBin, targetFile))
    if out ~= "" then
        send("log", out)
    else
        send("log", "[Script exited with no output]")
    end

    if not ok then
        send("compile_error", out)
        send("done", "Kotlin script failed.")
    else
        send("done", "Kotlin script finished.")
    end
    return
end

-- 3. Standard Kotlin Compiler Mode (.kt -> .jar -> java -jar)
local sources = {}
if #kotlinFiles > 0 then
    for _, f in ipairs(kotlinFiles) do
        table.insert(sources, string.format('"%s"', f))
    end
elseif targetFile and targetFile ~= "" then
    table.insert(sources, string.format('"%s"', targetFile))
end

if #sources == 0 then
    send("error", "No Kotlin (.kt) file found to compile.")
    send("done", "Build aborted.")
    return
end

local jarPath = isWindows and (projectDir .. "\\.oldfool_build.jar") or ("/tmp/oldfool_kotlin_build_" .. tostring(os.time()) .. ".jar")
local srcArgs = table.concat(sources, " ")

send("status", "Compiling Kotlin...")
send("log", "=== COMPILING KOTLIN ===")

local compileCmd = string.format('"%s" %s -include-runtime -d "%s"', kotlincBin, srcArgs, jarPath)
local okComp, compOut = runCmd(compileCmd)

if compOut ~= "" then
    send("log", compOut)
end

if not okComp or compOut:match(":%d+:%d+:%s*error:") or compOut:match("^e:%s*file://") then
    send("compile_error", compOut)
    send("done", "Kotlin compilation failed.")
    pcall(os.remove, jarPath)
    return
end

send("status", "Running Kotlin app...")
send("log", "=== RUNNING APP ===")

local okRun, runOut = runCmd(string.format('"%s" -jar "%s"', javaBin, jarPath))
pcall(os.remove, jarPath)

if runOut ~= "" then
    send("log", runOut)
else
    send("log", "[Program exited with no output]")
end

if okRun then
    send("done", "Kotlin finished.")
else
    send("done", "Kotlin exited with error.")
end
