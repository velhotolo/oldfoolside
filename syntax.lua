-- =========================================================================
-- SYNTAX.LUA — Crash-Proof Syntax Highlighter (Lua / Luau / Kotlin)
-- =========================================================================
local syntax = {}

local palette = {
    normal   = { 0.85, 0.87, 0.92 }, -- Off-white text
    decl     = { 0.40, 0.75, 1.00 }, -- Sky blue: local, val, var, class
    func     = { 0.78, 0.45, 0.95 }, -- Purple/Magenta: function, fun, defs
    flow     = { 0.95, 0.45, 0.35 }, -- Coral/Orange: if, then, when, while, for
    ret      = { 0.95, 0.30, 0.40 }, -- Crimson: return, break
    bool     = { 1.00, 0.60, 0.20 }, -- Warm Orange: true, false, nil, null
    types    = { 0.25, 0.85, 0.75 }, -- Cyan/Teal: Int, String, number, boolean
    builtins = { 0.90, 0.82, 0.35 }, -- Soft Gold: println, love, @Annotations
    comment  = { 0.42, 0.46, 0.58 }, -- Muted Slate: -- and // comments
    str      = { 0.58, 0.88, 0.45 }, -- Emerald Green: strings "...", '...', `...`
    number   = { 1.00, 0.75, 0.40 }, -- Amber: numeric literals
    punct    = { 0.55, 0.60, 0.70 }, -- Punctuation & operators
}

local keywords = {
    ["local"]     = palette.decl,
    ["require"]   = palette.decl,
    ["type"]      = palette.decl,
    ["export"]    = palette.decl,

    ["function"]  = palette.func,
    ["typeof"]    = palette.func,

    ["if"]        = palette.flow,
    ["then"]      = palette.flow,
    ["elseif"]    = palette.flow,
    ["else"]      = palette.flow,
    ["end"]       = palette.flow,
    ["while"]     = palette.flow,
    ["do"]        = palette.flow,
    ["for"]       = palette.flow,
    ["in"]        = palette.flow,
    ["repeat"]    = palette.flow,
    ["until"]     = palette.flow,
    ["continue"]  = palette.flow,
    ["goto"]      = palette.flow,

    ["return"]    = palette.ret,
    ["break"]     = palette.ret,

    ["and"]       = palette.decl,
    ["or"]        = palette.decl,
    ["not"]       = palette.decl,

    ["true"]      = palette.bool,
    ["false"]     = palette.bool,
    ["nil"]       = palette.bool,

    ["number"]    = palette.types,
    ["string"]    = palette.types,
    ["boolean"]   = palette.types,
    ["any"]       = palette.types,
    ["unknown"]   = palette.types,
    ["never"]     = palette.types,
    ["thread"]    = palette.types,
    ["buffer"]    = palette.types,

    ["task"]      = palette.builtins,
    ["game"]      = palette.builtins,
    ["workspace"] = palette.builtins,
    ["script"]    = palette.builtins,
    ["math"]      = palette.builtins,
    ["table"]     = palette.builtins,
    ["Vector3"]   = palette.builtins,
    ["CFrame"]    = palette.builtins,
    ["Instance"]  = palette.builtins,
    ["Color3"]    = palette.builtins,
    ["UDim2"]     = palette.builtins,
    ["love"]      = palette.builtins
}

local kotlinKeywords = {
    ["val"]          = palette.decl,
    ["var"]          = palette.decl,
    ["package"]      = palette.decl,
    ["import"]       = palette.decl,
    ["class"]        = palette.decl,
    ["interface"]    = palette.decl,
    ["object"]       = palette.decl,
    ["data"]         = palette.decl,
    ["sealed"]       = palette.decl,
    ["enum"]         = palette.decl,
    ["companion"]    = palette.decl,
    ["override"]     = palette.decl,
    ["open"]         = palette.decl,
    ["private"]      = palette.decl,
    ["public"]       = palette.decl,
    ["protected"]    = palette.decl,
    ["internal"]     = palette.decl,
    ["abstract"]     = palette.decl,
    ["lateinit"]     = palette.decl,
    ["const"]        = palette.decl,
    ["suspend"]      = palette.decl,
    ["inline"]       = palette.decl,
    ["by"]           = palette.decl,
    ["typealias"]    = palette.decl,
    ["vararg"]       = palette.decl,

    ["fun"]          = palette.func,
    ["init"]         = palette.func,
    ["constructor"]  = palette.func,

    ["if"]           = palette.flow,
    ["else"]         = palette.flow,
    ["when"]         = palette.flow,
    ["for"]          = palette.flow,
    ["while"]        = palette.flow,
    ["do"]           = palette.flow,
    ["in"]           = palette.flow,
    ["is"]           = palette.flow,
    ["as"]           = palette.flow,
    ["try"]          = palette.flow,
    ["catch"]        = palette.flow,
    ["finally"]      = palette.flow,
    ["throw"]        = palette.flow,
    ["continue"]     = palette.flow,

    ["return"]       = palette.ret,
    ["break"]        = palette.ret,

    ["true"]         = palette.bool,
    ["false"]        = palette.bool,
    ["null"]         = palette.bool,
    ["this"]         = palette.bool,
    ["super"]        = palette.bool,

    ["Int"]          = palette.types,
    ["Long"]         = palette.types,
    ["Short"]        = palette.types,
    ["Byte"]         = palette.types,
    ["Double"]       = palette.types,
    ["Float"]        = palette.types,
    ["Boolean"]      = palette.types,
    ["String"]       = palette.types,
    ["Char"]         = palette.types,
    ["Unit"]         = palette.types,
    ["Any"]          = palette.types,
    ["Nothing"]      = palette.types,
    ["List"]         = palette.types,
    ["MutableList"]  = palette.types,
    ["Set"]          = palette.types,
    ["MutableSet"]   = palette.types,
    ["Map"]          = palette.types,
    ["MutableMap"]   = palette.types,
    ["Array"]        = palette.types,
    ["Pair"]         = palette.types,
    ["Triple"]       = palette.types,

    ["println"]      = palette.builtins,
    ["print"]        = palette.builtins,
    ["readln"]       = palette.builtins,
    ["readLine"]     = palette.builtins,
    ["listOf"]       = palette.builtins,
    ["mutableListOf"]= palette.builtins,
    ["mapOf"]        = palette.builtins,
    ["mutableMapOf"] = palette.builtins,
    ["setOf"]        = palette.builtins,
    ["arrayOf"]      = palette.builtins,
    ["TODO"]         = palette.builtins,
    ["require"]      = palette.builtins,
    ["check"]        = palette.builtins,
    ["error"]        = palette.builtins
}

-- Auto-clearing cache to keep RAM usage bounded
local lineCache = {}
local cacheSize = 0
local MAX_CACHE = 3000

function syntax.clearCache()
    lineCache = {}
    cacheSize = 0
end

function syntax.highlightSyntax(line, mode)
    line = tostring(line or "")
    mode = mode or "lua"
    if line == "" then return { palette.normal, "" } end

    local cacheKey = mode .. "\0" .. line
    if lineCache[cacheKey] then
        return lineCache[cacheKey]
    end

    local isKotlin = (mode == "kotlin")
    local kwTable = isKotlin and kotlinKeywords or keywords

    local out = {}
    local len = #line
    local i = 1

    local function push(color, text)
        if text and #text > 0 then
            table.insert(out, color)
            table.insert(out, text)
        end
    end

    while i <= len do
        local c = line:sub(i, i)
        local c2 = line:sub(i, i + 1)

        -- 1. Line Comments
        if (not isKotlin and c2 == "--") or (isKotlin and c2 == "//") then
            push(palette.comment, line:sub(i))
            break

        -- 1b. Kotlin Block Comment /* ... */
        elseif isKotlin and c2 == "/*" then
            local closeIdx = line:find("%*/", i + 2)
            if closeIdx then
                push(palette.comment, line:sub(i, closeIdx + 1))
                i = closeIdx + 2
            else
                push(palette.comment, line:sub(i))
                break
            end

        -- 1c. Kotlin Annotations (@Override, @JvmStatic, etc.)
        elseif isKotlin and c == "@" then
            local start = i
            i = i + 1
            while i <= len and line:sub(i, i):match("[%w_]") do
                i = i + 1
            end
            push(palette.builtins, line:sub(start, i - 1))

        -- 2. Strings ('...', "...", `...`)
        elseif c == '"' or c == "'" or c == "`" then
            local quote = c
            local start = i
            i = i + 1
            local escaped = false
            while i <= len do
                local cur = line:sub(i, i)
                if escaped then
                    escaped = false
                elseif cur == "\\" then
                    escaped = true
                elseif cur == quote then
                    i = i + 1
                    break
                end
                i = i + 1
            end
            push(palette.str, line:sub(start, i - 1))

        -- 3. Identifiers / Keywords
        elseif c:match("[%a_]") then
            local start = i
            while i <= len and line:sub(i, i):match("[%w_]") do
                i = i + 1
            end
            local word = line:sub(start, i - 1)
            push(kwTable[word] or palette.normal, word)

        -- 4. Numbers
        elseif c:match("%d") then
            local start = i
            while i <= len and line:sub(i, i):match("[%w%.]") do
                i = i + 1
            end
            push(palette.number, line:sub(start, i - 1))

        -- 5. Punctuation & Operators
        elseif c:match("[%p]") then
            push(palette.punct, c)
            i = i + 1

        -- 6. Whitespace
        elseif c:match("%s") then
            local start = i
            while i <= len and line:sub(i, i):match("%s") do
                i = i + 1
            end
            push(palette.normal, line:sub(start, i - 1))

        -- 7. Safe fallback: consume full multi-byte UTF-8 sequences intact
        else
            local start = i
            i = i + 1
            while i <= len do
                local b = line:byte(i)
                if not b or b < 128 or b >= 192 then break end
                i = i + 1
            end
            push(palette.normal, line:sub(start, i - 1))
        end
    end

    if cacheSize >= MAX_CACHE then
        lineCache = {}
        cacheSize = 0
    end
    lineCache[cacheKey] = out
    cacheSize = cacheSize + 1

    return out
end

return syntax
