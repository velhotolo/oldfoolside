-- =========================================================================
-- SYNTAX.LUA - Crash-Proof Syntax Highlighter (Lua / Luau / Kotlin / C#)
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


local csharpKeywords = {
    ["using"]        = palette.decl,
    ["namespace"]    = palette.decl,
    ["class"]        = palette.decl,
    ["struct"]       = palette.decl,
    ["record"]       = palette.decl,
    ["interface"]    = palette.decl,
    ["enum"]         = palette.decl,
    ["delegate"]     = palette.decl,
    ["event"]        = palette.decl,
    ["public"]       = palette.decl,
    ["private"]      = palette.decl,
    ["protected"]    = palette.decl,
    ["internal"]     = palette.decl,
    ["static"]       = palette.decl,
    ["readonly"]     = palette.decl,
    ["const"]        = palette.decl,
    ["sealed"]       = palette.decl,
    ["abstract"]     = palette.decl,
    ["virtual"]      = palette.decl,
    ["override"]     = palette.decl,
    ["partial"]      = palette.decl,
    ["extern"]       = palette.decl,
    ["unsafe"]       = palette.decl,
    ["volatile"]     = palette.decl,
    ["async"]        = palette.decl,
    ["await"]        = palette.decl,
    ["var"]          = palette.decl,
    ["new"]          = palette.decl,
    ["ref"]          = palette.decl,
    ["out"]          = palette.decl,
    ["in"]           = palette.decl,
    ["params"]       = palette.decl,
    ["get"]          = palette.decl,
    ["set"]          = palette.decl,
    ["init"]         = palette.decl,
    ["where"]        = palette.decl,
    ["operator"]     = palette.decl,
    ["implicit"]     = palette.decl,
    ["explicit"]     = palette.decl,

    ["void"]         = palette.func,
    ["typeof"]       = palette.func,
    ["sizeof"]       = palette.func,
    ["nameof"]       = palette.func,
    ["default"]      = palette.func,

    ["if"]           = palette.flow,
    ["else"]         = palette.flow,
    ["switch"]       = palette.flow,
    ["case"]         = palette.flow,
    ["for"]          = palette.flow,
    ["foreach"]      = palette.flow,
    ["while"]        = palette.flow,
    ["do"]           = palette.flow,
    ["try"]          = palette.flow,
    ["catch"]        = palette.flow,
    ["finally"]      = palette.flow,
    ["lock"]         = palette.flow,
    ["checked"]      = palette.flow,
    ["unchecked"]    = palette.flow,
    ["is"]           = palette.flow,
    ["as"]           = palette.flow,
    ["yield"]        = palette.flow,
    ["goto"]         = palette.flow,
    ["from"]         = palette.flow,
    ["select"]       = palette.flow,

    ["return"]       = palette.ret,
    ["break"]        = palette.ret,
    ["continue"]     = palette.ret,
    ["throw"]        = palette.ret,

    ["true"]         = palette.bool,
    ["false"]        = palette.bool,
    ["null"]         = palette.bool,
    ["this"]         = palette.bool,
    ["base"]         = palette.bool,
    ["value"]        = palette.bool,

    ["bool"]         = palette.types,
    ["byte"]         = palette.types,
    ["sbyte"]        = palette.types,
    ["char"]         = palette.types,
    ["decimal"]      = palette.types,
    ["double"]       = palette.types,
    ["float"]        = palette.types,
    ["int"]          = palette.types,
    ["uint"]         = palette.types,
    ["long"]         = palette.types,
    ["ulong"]        = palette.types,
    ["short"]        = palette.types,
    ["ushort"]       = palette.types,
    ["object"]       = palette.types,
    ["string"]       = palette.types,
    ["dynamic"]      = palette.types,
    ["nint"]         = palette.types,
    ["nuint"]        = palette.types,
    ["List"]         = palette.types,
    ["Dictionary"]   = palette.types,
    ["HashSet"]      = palette.types,
    ["Queue"]        = palette.types,
    ["Stack"]        = palette.types,
    ["Task"]         = palette.types,
    ["Action"]       = palette.types,
    ["Func"]         = palette.types,
    ["Random"]       = palette.types,

    -- MonoGame / XNA & .NET common builtins
    ["Console"]              = palette.builtins,
    ["Math"]                 = palette.builtins,
    ["MathF"]                = palette.builtins,
    ["MathHelper"]           = palette.builtins,
    ["Game"]                 = palette.builtins,
    ["GameTime"]             = palette.builtins,
    ["GraphicsDeviceManager"]= palette.builtins,
    ["GraphicsDevice"]       = palette.builtins,
    ["SpriteBatch"]          = palette.builtins,
    ["Texture2D"]            = palette.builtins,
    ["SpriteFont"]           = palette.builtins,
    ["SoundEffect"]          = palette.builtins,
    ["Song"]                 = palette.builtins,
    ["MediaPlayer"]          = palette.builtins,
    ["Content"]              = palette.builtins,
    ["Window"]               = palette.builtins,
    ["Vector2"]              = palette.builtins,
    ["Vector3"]              = palette.builtins,
    ["Vector4"]              = palette.builtins,
    ["Point"]                = palette.builtins,
    ["Rectangle"]            = palette.builtins,
    ["Color"]                = palette.builtins,
    ["Matrix"]               = palette.builtins,
    ["Keyboard"]             = palette.builtins,
    ["KeyboardState"]        = palette.builtins,
    ["Mouse"]                = palette.builtins,
    ["MouseState"]           = palette.builtins,
    ["GamePad"]              = palette.builtins,
    ["Keys"]                 = palette.builtins,
    ["ButtonState"]          = palette.builtins,
    ["SpriteEffects"]        = palette.builtins,
    ["SpriteSortMode"]       = palette.builtins,
    ["BlendState"]           = palette.builtins,
    ["SamplerState"]         = palette.builtins,
    ["Viewport"]             = palette.builtins,
    ["RenderTarget2D"]       = palette.builtins,
    ["Effect"]               = palette.builtins,
    ["BasicEffect"]          = palette.builtins,
}

function syntax.clearCache()
    lineCache = {}
    cacheSize = 0
end

-- Finds what is still open at the end of each line. A state is one letter
-- (c = comment, s = string) followed by the text that closes it.
function syntax.computeStates(lines, mode)
    local states, state = {}, nil
    local cstyle = (mode == "kotlin" or mode == "csharp")
    for i, line in ipairs(lines) do
        states[i] = state
        local maybeOpens
        if cstyle then
            maybeOpens = line:find("/*", 1, true) or line:find('"""', 1, true)
        else
            maybeOpens = line:find("[[", 1, true) or line:find("[=", 1, true)
        end
        if state and not line:find(state:sub(2), 1, true) then
            maybeOpens = nil -- nothing closes here, same state goes on
        elseif state then
            maybeOpens = true
        end
        if maybeOpens then
            local _, after = syntax.highlightSyntax(line, mode, state)
            state = after
        end
    end
    return states
end

-- What is at a byte column: "comment", "string" or "code"
function syntax.kindAt(line, mode, state, col)
    local parts = syntax.highlightSyntax(line, mode, state)
    local pos = 0
    for i = 1, #parts, 2 do
        pos = pos + #parts[i + 1]
        if col <= pos then
            if parts[i] == palette.comment then return "comment" end
            if parts[i] == palette.str then return "string" end
            return "code"
        end
    end
    return "code"
end

-- Returns the coloured pieces of a line and the state left open at its end
function syntax.highlightSyntax(line, mode, state)
    line = tostring(line or "")
    mode = mode or "lua"
    if line == "" then return { palette.normal, "" }, state end

    local cacheKey = mode .. "\0" .. (state or "") .. "\0" .. line
    local cached = lineCache[cacheKey]
    if cached then return cached.out, cached.state end

    local isKotlin = (mode == "kotlin")
    local isCSharp = (mode == "csharp")
    local isCStyle = isKotlin or isCSharp
    local kwTable = isKotlin and kotlinKeywords or (isCSharp and csharpKeywords or keywords)

    local out = {}
    local len = #line
    local i = 1

    local function push(color, text)
        if text and #text > 0 then
            table.insert(out, color)
            table.insert(out, text)
        end
    end

    -- Consumes a long string/comment up to its closer, or leaves it open
    local function long(kind, closer, from)
        local _, e = line:find(closer, from, true)
        push(kind == "c" and palette.comment or palette.str, line:sub(i, e or len))
        state = (not e) and (kind .. closer) or nil
        i = (e or len) + 1
    end

    if state then long(state:sub(1, 1), state:sub(2), 1) end

    while i <= len do
        local c = line:sub(i, i)
        local c2 = line:sub(i, i + 1)
        local commentEq = not isCStyle and c2 == "--" and line:match("^%-%-%[(=*)%[", i)
        local stringEq = not isCStyle and c == "[" and line:match("^%[(=*)%[", i)

        -- 0. Blocks that may span several lines
        if commentEq then
            long("c", "]" .. commentEq .. "]", i + 4 + #commentEq)
        elseif stringEq then
            long("s", "]" .. stringEq .. "]", i + 2 + #stringEq)
        elseif isCStyle and c2 == "/*" then
            long("c", "*/", i + 2)
        elseif isCStyle and line:sub(i, i + 2) == '"""' then
            long("s", '"""', i + 3)

        -- 1. Line Comments
        elseif (not isCStyle and c2 == "--") or (isCStyle and c2 == "//") then
            push(palette.comment, line:sub(i))
            break

        -- 1a. C# Preprocessor directives (#region, #if, #endif, etc.)
        elseif isCSharp and c == "#" and line:sub(1, i - 1):match("^%s*$") then
            push(palette.builtins, line:sub(i))
            break

        -- 1b. Kotlin Annotations (@Override, @JvmStatic, etc.)
        elseif isKotlin and c == "@" then
            local start = i
            i = i + 1
            while i <= len and line:sub(i, i):match("[%w_]") do
                i = i + 1
            end
            push(palette.builtins, line:sub(start, i - 1))

        -- 2a. C# interpolated / verbatim string prefixes ($"...", @"...")
        elseif isCSharp and ((c == "$" or c == "@") and (c2 == '$"' or c2 == '@"' or line:sub(i, i + 2) == '$@"' or line:sub(i, i + 2) == '@$"')) then
            local start = i
            local verbatim = (c == "@" or c2 == "$@" or c2 == "@$")
            while i <= len and line:sub(i, i) ~= '"' do i = i + 1 end
            i = i + 1
            local escaped = false
            while i <= len do
                local cur = line:sub(i, i)
                if verbatim then
                    if cur == '"' then
                        if line:sub(i + 1, i + 1) == '"' then i = i + 2 else i = i + 1; break end
                    else
                        i = i + 1
                    end
                else
                    if escaped then escaped = false
                    elseif cur == "\\" then escaped = true
                    elseif cur == '"' then i = i + 1; break end
                    i = i + 1
                end
            end
            push(palette.str, line:sub(start, i - 1))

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
    lineCache[cacheKey] = { out = out, state = state }
    cacheSize = cacheSize + 1

    return out, state
end

return syntax
