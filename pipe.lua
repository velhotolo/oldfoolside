-- =========================================================================
-- PIPE.LUA - Reads a command's output from a thread, line by line
-- =========================================================================
-- io.popen is not safe for this. While a thread waits inside handle:read(), the
-- C library keeps that file locked, and every io.popen in LuaJIT flushes all
-- open files first. The next io.popen in the editor (saving a file calls one)
-- would wait for that lock and freeze the window. Reading the descriptor
-- directly holds no lock.
local pipe = {}

local isWindows = package.config:sub(1, 1) == "\\"
local CHUNK = 65536

-- Returns a function that gives the next line, or nil at the end.
-- Returns nil if the command could not start.
function pipe.lines(cmd)
    if isWindows then
        local handle = io.popen(cmd, "r")
        return handle and function()
            local line = handle:read("*l")
            if not line then handle:close() end
            return line
        end
    end

    local ffi = require("ffi")
    ffi.cdef [[
        typedef struct OldFoolPipe OldFoolPipe;
        OldFoolPipe *popen(const char *command, const char *mode);
        int pclose(OldFoolPipe *stream);
        int fileno(OldFoolPipe *stream);
        long read(int fd, void *buf, unsigned long count);
    ]]
    local EINTR = 4

    local stream = ffi.C.popen(cmd, "r")
    if stream == nil then return nil end
    local fd = ffi.C.fileno(stream)
    local buf = ffi.new("char[?]", CHUNK)
    local pending, from, closed = "", 1, false

    return function()
        while true do
            local stop = pending:find("\n", from, true)
            if stop then
                local line = pending:sub(from, stop - 1)
                from = stop + 1
                return line
            end
            pending, from = pending:sub(from), 1
            if closed then
                if pending == "" then return nil end
                local line = pending
                pending = ""
                return line
            end
            local n = tonumber(ffi.C.read(fd, buf, CHUNK))
            if n > 0 then
                pending = pending .. ffi.string(buf, n)
            elseif n == 0 or ffi.errno() ~= EINTR then
                closed = true
                ffi.C.pclose(stream)
            end
        end
    end
end

return pipe
