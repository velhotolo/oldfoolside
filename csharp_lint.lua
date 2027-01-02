-- =========================================================================
-- CSHARP_LINT.LUA: Real-time C# syntax & typo analyzer (zero-freeze, pure Lua)
-- Returns a list of diagnostics: { line, col, len, msg, severity }
-- =========================================================================
local M = {}

local TYPOS = {
    -- C# keywords
    pubilc = "public", publc = "public", publci = "public",
    privte = "private", priavte = "private", privaet = "private",
    protecetd = "protected", protectd = "protected",
    statci = "static", staic = "static",
    viod = "void", vodi = "void",
    strign = "string", strng = "string", stirng = "string",
    flaot = "float", flaot32 = "float", folat = "float",
    doubel = "double", doulbe = "double",
    boool = "bool", bol = "bool", boolean = "bool",
    retrun = "return", reutrn = "return", retunr = "return",
    usign = "using", uisng = "using",
    namesapce = "namespace", namspace = "namespace",
    calss = "class", clss = "class", clas = "class",
    strcut = "struct", srutct = "struct",
    interfce = "interface", itnerface = "interface",
    ovveride = "override", overide = "override", overrride = "override",
    virutal = "virtual", virtal = "virtual",
    asnyc = "async", aysnc = "async",
    awiat = "await", awati = "await",
    forech = "foreach", foreahc = "foreach",
    swicth = "switch", swtich = "switch",
    brerak = "break", breka = "break",
    contniue = "continue", cotninue = "continue",
    flase = "false", fasle = "false",
    ture = "true", treu = "true",
    nul = "null", nulll = "null",
    ["elseif"] = "else if", elif = "else if",
    -- Common .NET / MonoGame types
    Cosnole = "Console", Conosle = "Console",
    Vectro2 = "Vector2", Vecotr2 = "Vector2", vector2 = "Vector2",
    Vectro3 = "Vector3", Vecotr3 = "Vector3", vector3 = "Vector3",
    Texture2d = "Texture2D", texture2d = "Texture2D",
    Spritebatch = "SpriteBatch", spriteBatch = "SpriteBatch",
    GameTIme = "GameTime", Gametime = "GameTime",
    Keybaord = "Keyboard", Keybord = "Keyboard",
    MousState = "MouseState", MouseStae = "MouseState",
    RandomShared = "Random.Shared",
}

local LUA_HABITS = {
    ["nil"]   = "Use 'null' instead of Lua 'nil'",
    ["local"] = "Use 'var' or an explicit type instead of Lua 'local'",
    ["then"]  = "C# does not use 'then'; use '{ ... }' blocks",
    ["end"]   = "C# does not use 'end'; close blocks with '}'",
}

local KEYWORDS_NO_SEMI = {
    ["if"] = true, ["else"] = true, ["for"] = true, ["foreach"] = true,
    ["while"] = true, ["switch"] = true, ["try"] = true, ["catch"] = true,
    ["finally"] = true, ["do"] = true, ["lock"] = true, ["checked"] = true,
    ["unchecked"] = true, ["unsafe"] = true, ["fixed"] = true,
    ["namespace"] = true, ["class"] = true, ["struct"] = true,
    ["interface"] = true, ["enum"] = true, ["record"] = true,
    ["get"] = true, ["set"] = true, ["init"] = true, ["add"] = true, ["remove"] = true,
}

local CONTINUATION_END = {
    ["+"] = true, ["-"] = true, ["*"] = true, ["/"] = true, ["%"] = true,
    ["="] = true, ["=="] = true, ["!="] = true, ["<"] = true, [">"] = true,
    ["<="] = true, [">="] = true, ["&&"] = true, ["||"] = true, ["&"] = true,
    ["|"] = true, ["^"] = true, ["?"] = true, ["??"] = true, [":"] = true,
    [","] = true, ["."] = true, ["=>"] = true, ["("] = true, ["["] = true,
    ["{"] = true, [";"] = true,
}

local CONTINUATION_START = {
    ["."] = true, ["?."] = true, ["&&"] = true, ["||"] = true,
    ["?"] = true, [":"] = true, ["+"] = true, ["-"] = true,
    ["*"] = true, ["/"] = true, ["??"] = true, ["=>"] = true,
    ["{"] = true, ["}"] = true, [")"] = true, ["]"] = true,
    [","] = true, [";"] = true, ["where"] = true,
}

local MATCH_CLOSE = { ["("] = ")", ["["] = "]", ["{"] = "}" }
local MATCH_OPEN  = { [")"] = "(", ["]"] = "[", ["}"] = "{" }

-- Tokenizes all lines while tracking multi-line comments & verbatim strings
local function tokenize(lines, diags)
    local allTokens = {}
    local inBlockComment = false
    local blockCommentLine = 1
    local blockCommentCol = 1
    local inVerbatimString = false
    local verbatimLine = 1
    local verbatimCol = 1

    for row, line in ipairs(lines) do
        local toks = {}
        local i, n = 1, #line

        while i <= n do
            if inBlockComment then
                local closePos = line:find("*/", i, true)
                if closePos then
                    inBlockComment = false
                    i = closePos + 2
                else
                    break
                end
            elseif inVerbatimString then
                local q = line:find('"', i, true)
                if q then
                    if line:sub(q + 1, q + 1) == '"' then
                        i = q + 2 -- escaped "" inside @"..."
                    else
                        inVerbatimString = false
                        i = q + 1
                    end
                else
                    break
                end
            else
                local c = line:sub(i, i)
                local two = line:sub(i, i + 1)

                if c == " " or c == "\t" or c == "\r" then
                    i = i + 1
                elseif two == "//" then
                    break -- rest of line is comment
                elseif two == "/*" then
                    inBlockComment = true
                    blockCommentLine, blockCommentCol = row, i
                    i = i + 2
                elseif c == "#" and #toks == 0 then
                    -- Preprocessor directive (#region, #if, #pragma, etc.)
                    toks[#toks + 1] = { kind = "preproc", text = line:sub(i), col = i, len = n - i + 1 }
                    break
                elseif (two == '@"' or line:sub(i, i + 2) == '$@"' or line:sub(i, i + 2) == '@$"') then
                    local startCol = i
                    local qIdx = line:find('"', i, true)
                    i = qIdx + 1
                    local closed = false
                    while i <= n do
                        local q = line:find('"', i, true)
                        if not q then break end
                        if line:sub(q + 1, q + 1) == '"' then
                            i = q + 2
                        else
                            i = q + 1
                            closed = true
                            break
                        end
                    end
                    toks[#toks + 1] = { kind = "string", text = '""', col = startCol, len = math.max(2, i - startCol) }
                    if not closed then
                        inVerbatimString = true
                        verbatimLine, verbatimCol = row, startCol
                        break
                    end
                elseif c == '"' or two == '$"' then
                    local startCol = i
                    i = (two == '$"') and (i + 2) or (i + 1)
                    local closed = false
                    while i <= n do
                        local ch = line:sub(i, i)
                        if ch == "\\" then
                            i = i + 2
                        elseif ch == '"' then
                            i = i + 1
                            closed = true
                            break
                        else
                            i = i + 1
                        end
                    end
                    toks[#toks + 1] = { kind = "string", text = '""', col = startCol, len = math.max(1, i - startCol) }
                    if not closed then
                        diags[#diags + 1] = {
                            line = row, col = startCol, len = math.max(1, n - startCol + 1),
                            msg = "Unterminated string literal", severity = "error"
                        }
                    end
                elseif c == "'" then
                    local startCol = i
                    i = i + 1
                    local closed = false
                    while i <= n do
                        local ch = line:sub(i, i)
                        if ch == "\\" then
                            i = i + 2
                        elseif ch == "'" then
                            i = i + 1
                            closed = true
                            break
                        else
                            i = i + 1
                        end
                    end
                    toks[#toks + 1] = { kind = "char", text = "''", col = startCol, len = math.max(1, i - startCol) }
                    if not closed then
                        diags[#diags + 1] = {
                            line = row, col = startCol, len = math.max(1, n - startCol + 1),
                            msg = "Unterminated char literal", severity = "error"
                        }
                    end
                elseif c:match("[%a_]") then
                    local s, e = line:find("^[%a_][%w_]*", i)
                    local word = line:sub(s, e)
                    toks[#toks + 1] = { kind = "ident", text = word, col = s, len = e - s + 1 }
                    i = e + 1
                elseif c:match("%d") then
                    local s, e = line:find("^0[xXbB][%x_]+", i)
                    if not s then s, e = line:find("^%d[%d_]*%.?[%d_]*[eE]?[%+%-]?%d*[fFdDmMuUlL]*", i) end
                    toks[#toks + 1] = { kind = "number", text = line:sub(s, e), col = s, len = e - s + 1 }
                    i = e + 1
                elseif two == "~=" then
                    toks[#toks + 1] = { kind = "op", text = "~=", col = i, len = 2 }
                    diags[#diags + 1] = {
                        line = row, col = i, len = 2,
                        msg = "Invalid operator '~=' (use '!=' in C#)", severity = "error"
                    }
                    i = i + 2
                elseif two == ".." and line:sub(i, i + 2) ~= "..." then
                    toks[#toks + 1] = { kind = "op", text = "..", col = i, len = 2 }
                    i = i + 2
                elseif two == "==" or two == "!=" or two == "<=" or two == ">="
                    or two == "&&" or two == "||" or two == "=>" or two == "??"
                    or two == "++" or two == "--" or two == "+=" or two == "-="
                    or two == "*=" or two == "/=" or two == "%=" or two == "?." then
                    toks[#toks + 1] = { kind = "op", text = two, col = i, len = 2 }
                    i = i + 2
                else
                    toks[#toks + 1] = { kind = "sym", text = c, col = i, len = 1 }
                    i = i + 1
                end
            end
        end

        allTokens[row] = toks
    end

    if inBlockComment then
        diags[#diags + 1] = {
            line = blockCommentLine, col = blockCommentCol, len = 2,
            msg = "Unterminated block comment '/*'", severity = "error"
        }
    end
    if inVerbatimString then
        diags[#diags + 1] = {
            line = verbatimLine, col = verbatimCol, len = 2,
            msg = "Unterminated verbatim string '@\"'", severity = "error"
        }
    end

    return allTokens
end

-- Helper: next non-empty token line after row
local function nextNonEmptyTokens(allTokens, row, total)
    for r = row + 1, total do
        local t = allTokens[r]
        if t and #t > 0 and t[1].kind ~= "preproc" then
            return t, r
        end
    end
    return nil, nil
end

function M.check(lines)
    local diags = {}
    if not lines or #lines == 0 then return diags end

    local allTokens = tokenize(lines, diags)
    local total = #lines

    -- 1. Bracket / Brace / Paren balance across file
    local stack = {}
    for row = 1, total do
        local toks = allTokens[row]
        for idx, tok in ipairs(toks) do
            local t = tok.text
            if MATCH_CLOSE[t] then
                stack[#stack + 1] = { ch = t, line = row, col = tok.col }
            elseif MATCH_OPEN[t] then
                local top = stack[#stack]
                if not top then
                    diags[#diags + 1] = {
                        line = row, col = tok.col, len = 1,
                        msg = "Unexpected '" .. t .. "' (no matching '" .. MATCH_OPEN[t] .. "')",
                        severity = "error"
                    }
                elseif top.ch ~= MATCH_OPEN[t] then
                    diags[#diags + 1] = {
                        line = row, col = tok.col, len = 1,
                        msg = string.format("Mismatched '%s' (expected '%s' to close line %d)",
                            t, MATCH_CLOSE[top.ch], top.line),
                        severity = "error"
                    }
                    stack[#stack] = nil
                else
                    stack[#stack] = nil
                end
            end

            -- 2. Typo & Lua-habit checks on identifiers
            if tok.kind == "ident" then
                local fix = TYPOS[t]
                if fix then
                    diags[#diags + 1] = {
                        line = row, col = tok.col, len = tok.len,
                        msg = string.format("Possible typo '%s' — did you mean '%s'?", t, fix),
                        severity = "error"
                    }
                elseif LUA_HABITS[t] then
                    -- Avoid false positive if preceded by '.' (e.g. obj.end)
                    local prev = toks[idx - 1]
                    if not prev or prev.text ~= "." then
                        diags[#diags + 1] = {
                            line = row, col = tok.col, len = tok.len,
                            msg = LUA_HABITS[t], severity = "error"
                        }
                    end
                end
            end

            -- 3. Trailing dot before ';' or ')' (e.g. GraphicsDevice.Viewport.;)
            if t == "." then
                local nxt = toks[idx + 1]
                if nxt and (nxt.text == ";" or nxt.text == ")" or nxt.text == "," or nxt.text == "}") then
                    diags[#diags + 1] = {
                        line = row, col = tok.col, len = 1,
                        msg = "Identifier expected after '.'", severity = "error"
                    }
                end
            end

            -- 4. Empty condition: if () / while ()
            if (t == "if" or t == "while") and toks[idx + 1] and toks[idx + 1].text == "("
                and toks[idx + 2] and toks[idx + 2].text == ")" then
                diags[#diags + 1] = {
                    line = row, col = toks[idx + 1].col, len = 2,
                    msg = "Empty condition in '" .. t .. "()'", severity = "error"
                }
            end
        end
    end

    -- Report any unclosed delimiters
    for _, item in ipairs(stack) do
        diags[#diags + 1] = {
            line = item.line, col = item.col, len = 1,
            msg = "Unclosed '" .. item.ch .. "' (missing '" .. MATCH_CLOSE[item.ch] .. "')",
            severity = "error"
        }
    end

    -- 5. Missing semicolon heuristic (only on clean, balanced lines)
    local parenDepth = 0
    for row = 1, total do
        local toks = allTokens[row]
        local startParen = parenDepth
        for _, tok in ipairs(toks) do
            if tok.text == "(" or tok.text == "[" then parenDepth = parenDepth + 1
            elseif tok.text == ")" or tok.text == "]" then parenDepth = math.max(0, parenDepth - 1) end
        end

        if #toks > 0 and toks[1].kind ~= "preproc" and parenDepth == 0 and startParen == 0 then
            local first = toks[1]
            local last = toks[#toks]
            local skip = false

            if CONTINUATION_END[last.text] then skip = true end
            if KEYWORDS_NO_SEMI[first.text] then skip = true end

            -- Attributes: [SerializeField], [Header("...")]
            if first.text == "[" and last.text == "]" then skip = true end

            -- Switch/goto labels: case X: / default:
            if last.text == ":" then skip = true end

            -- Declarations (class/struct/interface/enum/namespace/method/constructor)
            if not skip then
                local nextToks = nextNonEmptyTokens(allTokens, row, total)
                if nextToks and CONTINUATION_START[nextToks[1].text] then
                    skip = true
                end
            end

            -- Skip if line contains class/struct/interface/enum/namespace declaration
            if not skip then
                for _, tok in ipairs(toks) do
                    if tok.text == "class" or tok.text == "struct" or tok.text == "interface"
                        or tok.text == "enum" or tok.text == "record" or tok.text == "namespace" then
                        skip = true
                        break
                    end
                end
            end

            -- Skip method/property signatures whose body starts on next line
            if not skip and last.text == ")" then
                -- Check if it's a control statement like "else if (...)"
                if first.text == "else" or first.text == "using" or first.text == "foreach"
                    or first.text == "for" or first.text == "while" or first.text == "if"
                    or first.text == "switch" or first.text == "catch" or first.text == "lock" then
                    skip = true
                end
            end

            if not skip then
                diags[#diags + 1] = {
                    line = row, col = last.col + last.len - 1, len = 1,
                    msg = "Missing ';' at end of statement", severity = "error"
                }
            end
        end
    end

    table.sort(diags, function(a, b)
        if a.line ~= b.line then return a.line < b.line end
        return (a.col or 1) < (b.col or 1)
    end)
    return diags
end

return M
