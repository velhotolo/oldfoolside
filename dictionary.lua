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


local csharpWords = {
    -- C# Keywords & Types
    "using", "namespace", "class", "struct", "record", "interface", "enum",
    "public", "private", "protected", "internal", "static", "readonly", "const",
    "sealed", "abstract", "virtual", "override", "partial", "async", "await",
    "var", "void", "new", "ref", "out", "in", "params", "return", "break", "continue",
    "if", "else", "switch", "case", "default", "for", "foreach", "while", "do",
    "try", "catch", "finally", "throw", "true", "false", "null", "this", "base",
    "bool", "byte", "char", "decimal", "double", "float", "int", "long", "short",
    "object", "string", "List", "Dictionary", "HashSet", "Queue", "Stack", "Random",
    "Console.WriteLine", "Console.ReadLine", "Math.Clamp", "MathF.Sin", "MathF.Cos",
    "MathF.Sqrt", "MathF.Abs", "MathF.Floor", "MathF.Ceiling",

    -- MonoGame / XNA Framework
    "Microsoft.Xna.Framework",
    "Microsoft.Xna.Framework.Graphics",
    "Microsoft.Xna.Framework.Input",
    "Microsoft.Xna.Framework.Audio",
    "Microsoft.Xna.Framework.Media",
    "Game", "GameTime", "Initialize", "LoadContent", "Update", "Draw", "Exit",
    "GraphicsDeviceManager", "GraphicsDevice", "GraphicsDevice.Clear",
    "SpriteBatch", "SpriteBatch.Begin", "SpriteBatch.Draw", "SpriteBatch.DrawString", "SpriteBatch.End",
    "Texture2D", "SpriteFont", "RenderTarget2D", "Content.Load", "Content.RootDirectory",
    "SoundEffect", "Song", "MediaPlayer.Play", "MediaPlayer.Stop", "MediaPlayer.IsRepeating",
    "Vector2", "Vector2.Zero", "Vector2.One", "Vector2.Normalize", "Vector2.Distance",
    "Vector3", "Vector4", "Point", "Rectangle", "Color", "Color.White", "Color.Black",
    "Color.CornflowerBlue", "Color.Red", "Color.Green", "Color.Blue", "Color.Gold",
    "Matrix", "MathHelper.Clamp", "MathHelper.Lerp", "MathHelper.ToRadians",
    "Keyboard.GetState", "KeyboardState", "IsKeyDown", "IsKeyUp", "Keys",
    "Keys.W", "Keys.A", "Keys.S", "Keys.D", "Keys.Up", "Keys.Down", "Keys.Left", "Keys.Right",
    "Keys.Space", "Keys.Enter", "Keys.Escape",
    "Mouse.GetState", "MouseState", "ButtonState.Pressed", "ButtonState.Released",
    "SpriteEffects.None", "SpriteEffects.FlipHorizontally", "SpriteEffects.FlipVertically",
    "SpriteSortMode.Deferred", "BlendState.AlphaBlend", "SamplerState.PointClamp",
    "ElapsedGameTime.TotalSeconds", "IsMouseVisible", "Window.Title",
    "Viewport", "GraphicsDevice.Viewport", "SpriteFont.MeasureString", "Texture2D.FromStream",
    "GamePad.GetState", "GamePadState", "PlayerIndex.One",
    "BasicEffect", "VertexPositionColor", "VertexPositionTexture",
    "DepthStencilState.Default", "RasterizerState.CullNone",
    "MathHelper.Pi", "MathHelper.PiOver2", "MathHelper.PiOver4",
    "Color.Transparent", "Color.DarkSlateGray", "Color.Yellow", "Color.Orange", "Color.Purple",
    "System.Linq", "System.IO", "System.Text", "System.Collections.Generic",
    "StringBuilder", "Action", "Func", "Task", "event", "delegate",
}

local words = {
    lua    = join(luaWords, loveWords),
    luau   = join(luaWords, luauWords),
    kotlin = kotlinWords,
    csharp = csharpWords,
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
    ["kt_if"]        = { "if (condition) {", "    ", "}" },

    -- C# & MonoGame Macros
    ["cs_main"]      = { "using System;", "", "class Program", "{", "    static void Main(string[] args)", "    {", '        Console.WriteLine("Hello from C#!");', "    }", "}" },
    ["cs_class"]     = { "public class Name", "{", "    ", "}" },
    ["cs_if"]        = { "if (condition)", "{", "    ", "}" },
    ["cs_for"]       = { "for (int i = 0; i < 10; i++)", "{", "    ", "}" },
    ["cs_foreach"]   = { "foreach (var item in collection)", "{", "    ", "}" },
    ["cs_while"]     = { "while (condition)", "{", "    ", "}" },
    ["cs_switch"]    = { "switch (value)", "{", "    case 0:", "        break;", "    default:", "        break;", "}" },
    ["cs_prop"]      = { "public int Value { get; set; }" },
    ["cs_cw"]        = { 'Console.WriteLine("");' },
    ["mg_game"]      = {
        "using Microsoft.Xna.Framework;",
        "using Microsoft.Xna.Framework.Graphics;",
        "using Microsoft.Xna.Framework.Input;",
        "",
        "public class Game1 : Game",
        "{",
        "    private GraphicsDeviceManager _graphics;",
        "    private SpriteBatch _spriteBatch;",
        "",
        "    public Game1()",
        "    {",
        "        _graphics = new GraphicsDeviceManager(this);",
        '        Content.RootDirectory = "Content";',
        "        IsMouseVisible = true;",
        "    }",
        "",
        "    protected override void LoadContent()",
        "    {",
        "        _spriteBatch = new SpriteBatch(GraphicsDevice);",
        "    }",
        "",
        "    protected override void Update(GameTime gameTime)",
        "    {",
        "        if (Keyboard.GetState().IsKeyDown(Keys.Escape)) Exit();",
        "        float dt = (float)gameTime.ElapsedGameTime.TotalSeconds;",
        "        base.Update(gameTime);",
        "    }",
        "",
        "    protected override void Draw(GameTime gameTime)",
        "    {",
        "        GraphicsDevice.Clear(Color.CornflowerBlue);",
        "        _spriteBatch.Begin(samplerState: SamplerState.PointClamp);",
        "        _spriteBatch.End();",
        "        base.Draw(gameTime);",
        "    }",
        "}",
    },
    ["mg_draw"]      = { "_spriteBatch.Begin(samplerState: SamplerState.PointClamp);", "    ", "_spriteBatch.End();" },
    ["mg_key"]       = { "var ks = Keyboard.GetState();", "if (ks.IsKeyDown(Keys.Escape)) Exit();" },
    ["mg_load"]      = { 'Texture2D tex = Content.Load<Texture2D>("sprite");' },
    ["mg_font"]      = { 'SpriteFont font = Content.Load<SpriteFont>("font");', '_spriteBatch.DrawString(font, "Hello", new Vector2(16, 16), Color.White);' },
    ["mg_sfx"]       = { 'SoundEffect sfx = Content.Load<SoundEffect>("hit");', "sfx.Play();" },
    ["mg_dt"]        = { "float dt = (float)gameTime.ElapsedGameTime.TotalSeconds;" },
    ["mg_rect"]      = { "var rect = new Rectangle(x, y, width, height);" },
    ["mg_pixel"]     = {
        "Texture2D pixel = new Texture2D(GraphicsDevice, 1, 1);",
        "pixel.SetData(new[] { Color.White });",
    },
    ["mg_input"]     = {
        "private KeyboardState _ks, _prevKs;",
        "private bool IsKeyPressed(Keys k) => _ks.IsKeyDown(k) && _prevKs.IsKeyUp(k);",
    },
    ["mg_mouse"]     = {
        "var ms = Mouse.GetState();",
        "bool clicked = ms.LeftButton == ButtonState.Pressed && rect.Contains(ms.Position);",
    },
    ["mg_grid"]      = {
        "for (int y = 0; y < mapHeight; y++)",
        "{",
        "    for (int x = 0; x < mapWidth; x++)",
        "    {",
        "        ",
        "    }",
        "}",
    },
    ["cs_struct"]    = { "public struct Name", "{", "    ", "}" },
    ["cs_enum"]      = { "public enum Name", "{", "    None,", "}" },
    ["cs_record"]    = { "public record Name(int Id, string Title);" },
    ["cs_try"]       = { "try", "{", "    ", "}", "catch (Exception ex)", "{", "    Console.WriteLine(ex.Message);", "}" },
}

-- In Kotlin tabs the short names expand to the Kotlin versions
local kotlinAliases = {
    main = "kt_main", fun = "kt_fun", class = "kt_class", data = "kt_data",
    when = "kt_when", ["for"] = "kt_for", ["if"] = "kt_if"
}


local csharpAliases = {
    main = "cs_main", class = "cs_class", ["if"] = "cs_if", ["for"] = "cs_for",
    foreach = "cs_foreach", ["while"] = "cs_while", switch = "cs_switch",
    prop = "cs_prop", cw = "cs_cw", struct = "cs_struct", enum = "cs_enum",
    record = "cs_record", ["try"] = "cs_try",
    load = "mg_load", font = "mg_font", sfx = "mg_sfx", dt = "mg_dt",
    rect = "mg_rect", pixel = "mg_pixel", input = "mg_input", mouse = "mg_mouse",
    grid = "mg_grid",
}

local function getMacro(word, mode)
    if mode == "kotlin" then
        word = kotlinAliases[word] or word
        return word:match("^kt_") and macros[word] or nil
    elseif mode == "csharp" then
        word = csharpAliases[word] or word
        return (word:match("^cs_") or word:match("^mg_")) and macros[word] or nil
    end
    return macros[word]
end

return { words = words, macros = macros, getMacro = getMacro }
