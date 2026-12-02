-- formatter.lua: auto-indentação hierárquica idempotente para Lua (estilo micro on-save)
local Formatter = {}

local INDENT_UNIT = "    " -- 4 espaços por nível

-- Remove strings e comentários de linha única para não confundir a contagem de blocos
local function stripStringsAndComments(line)
    local out = {}
    local i, len = 1, #line
    while i <= len do
        local ch = line:sub(i, i)
        local two = line:sub(i, i + 1)

        if two == "--" then
            break -- resto da linha é comentário
        elseif ch == '"' or ch == "'" then
            local delim = ch
            i = i + 1
            while i <= len do
                if line:sub(i, i) == "\\" then
                    i = i + 2
                elseif line:sub(i, i) == delim then
                    i = i + 1
                    break
                else
                    i = i + 1
                end
            end
            table.insert(out, " ")
        else
            table.insert(out, ch)
            i = i + 1
        end
    end
    return table.concat(out)
end

-- Conta aberturas e fechamentos de bloco na linha já limpa
local function countDelta(clean)
    local opens, closes = 0, 0

    -- Palavras-chave que abrem bloco
    for word in clean:gmatch("[%a_][%w_]*") do
        if word == "function" or word == "then" or word == "do" or word == "repeat" then
            opens = opens + 1
        elseif word == "end" or word == "until" then
            closes = closes + 1
        end
    end

    -- Chaves de tabelas { e }
    for _ in clean:gmatch("{") do opens = opens + 1 end
    for _ in clean:gmatch("}") do closes = closes + 1 end

    return opens, closes
end

-- Recebe uma lista de linhas (tabela) e devolve uma nova lista indentada
function Formatter.formatLines(lines)
    if type(lines) ~= "table" then return {} end

    local result = {}
    local level = 0
    local inLongBlock = false

    for _, rawLine in ipairs(lines) do
        local line = tostring(rawLine or ""):gsub("\r", "")

        -- Preserva blocos multilinhas [[ ... ]] sem alterar a indentação interna
        if inLongBlock then
            table.insert(result, line)
            if line:find("%]%]") then
                inLongBlock = false
            end
        else
            local trimmed = line:match("^%s*(.-)%s*$")

            if trimmed == "" then
                table.insert(result, "")
            else
                local clean = stripStringsAndComments(trimmed)

                -- Verifica se a linha começa fechando um bloco (end, until, else, elseif, })
                local startsWithCloser =
                    clean:match("^end%f[^%w_]") or
                    clean:match("^until%f[^%w_]") or
                    clean:match("^else%f[^%w_]") or
                    clean:match("^elseif%f[^%w_]") or
                    clean:match("^}")

                if startsWithCloser then
                    level = math.max(0, level - 1)
                end

                -- Aplica a indentação calculada para a linha atual
                table.insert(result, string.rep(INDENT_UNIT, level) .. trimmed)

                -- Calcula o nível para a próxima linha
                local opens, closes = countDelta(clean)

                -- Se a linha começou com else/elseif/end/until/}, esse fechamento já foi descontado acima
                if startsWithCloser then
                    if clean:match("^else%f[^%w_]") or clean:match("^elseif%f[^%w_]") then
                        -- else/elseif reabre o bloco imediatamente (elseif já tem "then" contado em opens)
                        if clean:match("^else%f[^%w_]") then
                            opens = opens + 1
                        end
                    else
                        closes = math.max(0, closes - 1)
                    end
                end

                level = math.max(0, level + opens - closes)

                -- Detecta início de string/comentário longo [[ sem fechar na mesma linha
                if trimmed:find("%[%[") and not trimmed:find("%]%]") then
                    inLongBlock = true
                end
            end
        end
    end

    return result
end

-- Atalho caso sua IDE guarde o texto como string única em vez de tabela de linhas
function Formatter.formatText(text)
    local lines = {}
    for line in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        table.insert(lines, line)
    end
    return table.concat(Formatter.formatLines(lines), "\n")
end

return Formatter