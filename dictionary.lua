-- Words are split by language so a Lua file never suggests Kotlin and vice versa
local luaWords = {
    -- Standard Lua
    "and", "break", "do", "else", "elseif", "end", "false", "for", "goto", "if", "in",
    "nil", "not", "or", "repeat", "then", "true", "until", "while", "math.floor", "math.max", "string.sub",
    "string.match", "table.insert", "table.remove", "function", "local", "return",
    "_G", "_VERSION", "assert", "collectgarbage", "dofile", "error", "getfenv",
    "getmetatable", "ipairs", "load", "loadfile", "loadstring", "module", "next",
    "pairs", "pcall", "print", "rawequal", "rawget", "rawset", "require", "select",
    "setfenv", "setmetatable", "tonumber", "tostring", "type", "unpack", "xpcall",
    "coroutine.create", "coroutine.isyieldable", "coroutine.resume",
    "coroutine.running", "coroutine.status", "coroutine.wrap", "coroutine.yield",
    "string.byte", "string.char", "string.dump", "string.find", "string.format",
    "string.gmatch", "string.gsub", "string.len", "string.lower", "string.rep",
    "string.reverse", "string.upper",
    "table.concat", "table.maxn", "table.move", "table.sort",
    "math.abs", "math.acos", "math.asin", "math.atan", "math.atan2", "math.ceil",
    "math.cos", "math.cosh", "math.deg", "math.exp", "math.fmod", "math.frexp",
    "math.huge", "math.ldexp", "math.log", "math.log10", "math.min", "math.modf",
    "math.pi", "math.pow", "math.rad", "math.random", "math.randomseed", "math.sin",
    "math.sinh", "math.sqrt", "math.tan", "math.tanh",
    "io.close", "io.flush", "io.input", "io.lines", "io.open", "io.output", "io.popen",
    "io.read", "io.stderr", "io.stdin", "io.stdout", "io.tmpfile", "io.type", "io.write",
    "os.clock", "os.date", "os.difftime", "os.execute", "os.exit", "os.getenv",
    "os.remove", "os.rename", "os.setlocale", "os.time", "os.tmpname",
}

-- LOVE 11.5: the most used ones come first; the rest is read from love itself
local loveWords = {
    "love.load", "love.update", "love.draw", "love.keypressed", "love.keyreleased",
    "love.mousepressed", "love.mousereleased", "love.mousemoved", "love.wheelmoved",
    "love.textinput", "love.resize", "love.focus", "love.quit", "love.filedropped",
    "love.graphics.print", "love.graphics.rectangle", "love.graphics.setColor", "love.graphics.clear",
    "love.graphics.draw", "love.graphics.newImage", "love.graphics.newFont", "love.graphics.setScissor",
    "love.window.setTitle", "love.window.setMode", "love.keyboard.isDown", "love.timer.getTime",
}

local luauWords = {
    -- Luau / Roblox keywords and types
    "continue", "export", "typeof",
    "number", "string", "boolean", "any", "unknown", "never", "buffer",

    -- Luau Task Library
    "task.wait", "task.spawn", "task.delay", "task.defer", "task.cancel",

    -- Roblox Globals and Constructors
    "game", "workspace", "script", "Enum", "Instance.new",
    "Vector3.new", "Vector3.zero", "Vector3.one",
    "CFrame.new", "CFrame.Angles", "CFrame.lookAt",
    "Color3.new", "Color3.fromRGB", "Color3.fromHex",
    "UDim2.new", "UDim2.fromScale", "UDim2.fromOffset",
}

local kotlinWords = {
    -- Kotlin Keywords & Standard Library
    "fun", "val", "var", "package", "import", "class", "interface", "object",
    "data", "sealed", "enum", "companion", "override", "open", "private", "public",
    "protected", "internal", "abstract", "lateinit", "const", "suspend", "inline",
    "when", "null", "this", "super", "try", "catch", "finally", "throw",
    "println", "readln", "readLine", "listOf", "mutableListOf", "mapOf", "mutableMapOf",
    "setOf", "arrayOf", "Int", "Long", "Double", "Float", "Boolean", "String",
    "Char", "Unit", "Any", "Nothing", "List", "MutableList", "Map", "MutableMap", "Array",
    "if", "else", "for", "while", "do", "in", "is", "as", "return", "break", "continue", "true", "false"
}

-- Adds every function the running LOVE offers (love.graphics.circle, ...)
do
    pcall(require, "love.physics")
    local seen, extra = {}, {}
    for _, w in ipairs(loveWords) do seen[w] = true end
    for modName, mod in pairs(love) do
        if type(mod) == "table" and modName ~= "handlers" and not modName:match("^_") then
            for fnName, fn in pairs(mod) do
                local word = "love." .. modName .. "." .. tostring(fnName)
                if type(fn) == "function" and not tostring(fnName):match("^_") and not seen[word] then
                    extra[#extra + 1] = word
                end
            end
        end
    end
    table.sort(extra)
    for _, w in ipairs(extra) do loveWords[#loveWords + 1] = w end
end

local function join(...)
    local out = {}
    for _, list in ipairs({ ... }) do
        for _, w in ipairs(list) do out[#out + 1] = w end
    end
    return out
end

local words = {
    lua    = join(luaWords, loveWords),
    luau   = join(luaWords, luauWords),
    kotlin = kotlinWords,
}

local macros = {
    -- Lua Macros
    ["func"]         = { "local function name()", "    ", "end" },
    ["funcg"]        = { "function name()", "    ", "end" },
    ["funca"]        = { "function()", "    ", "end" },
    ["if"]           = { "if condition then", "    ", "end" },
    ["ifelse"]       = { "if condition then", "    ", "else", "    ", "end" },
    ["while"]        = { "while condition do", "    ", "end" },
    ["repeat"]       = { "repeat", "    ", "until condition" },
    ["for"]          = { "for i = 1, 10 do", "    ", "end" },
    ["forpairs"]     = { "for k, v in pairs(tbl) do", "    ", "end" },
    ["foripairs"]    = { "for i, v in ipairs(tbl) do", "    ", "end" },

    -- Specific Macros for Luau / Roblox
    ["luau_type"]    = { "type Props = {", "    ", "}" },
    ["luau_export"]  = { "export type Props = {", "    ", "}" },
    ["luau_spawn"]   = { "task.spawn(function()", "    ", "end)" },
    ["luau_delay"]   = { "task.delay(1, function()", "    ", "end)" },
    ["luau_service"] = { 'local Service = game:GetService("ServiceName")' },
    ["luau_class"]   = {
        "local Class = {}",
        "Class.__index = Class",
        "",
        "function Class.new()",
        "    local self = setmetatable({}, Class)",
        "    return self",
        "end",
        "",
        "return Class"
    },

    -- Kotlin Macros
    ["kt_main"]      = { "fun main() {", '    println("Hello from Old Fool\'s IDE!")', "}" },
    ["kt_fun"]       = { "fun name() {", "    ", "}" },
    ["kt_class"]     = { "class Name {", "    ", "}" },
    ["kt_data"]      = { "data class Name(val id: Int, val name: String)" },
    ["kt_when"]      = { "when (x) {", "    1 -> ", "    else -> ", "}" },
    ["kt_for"]       = { "for (i in 1..10) {", "    ", "}" },
    ["kt_if"]        = { "if (condition) {", "    ", "}" }
}

-- In Kotlin tabs the short names expand to the Kotlin versions
local kotlinAliases = {
    main = "kt_main", fun = "kt_fun", class = "kt_class", data = "kt_data",
    when = "kt_when", ["for"] = "kt_for", ["if"] = "kt_if"
}

local function getMacro(word, mode)
    if mode == "kotlin" then
        word = kotlinAliases[word] or word
        return word:match("^kt_") and macros[word] or nil
    end
    return macros[word]
end

return { words = words, macros = macros, getMacro = getMacro }
