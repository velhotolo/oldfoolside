-- =========================================================================
-- MODS.LUA - Ctrl/Shift state that follows the order of the key events
-- =========================================================================
-- love.keyboard.isDown tells how the keyboard is NOW. If the computer is busy
-- and a frame takes long, Ctrl may already be up when Ctrl+S is handled.
local mods = { held = {} }

function mods.press(key)   mods.held[key] = true end
function mods.release(key) mods.held[key] = nil end
function mods.reset()      mods.held = {} end

function mods.ctrl()  return mods.held.lctrl or mods.held.rctrl or false end
function mods.shift() return mods.held.lshift or mods.held.rshift or false end

return mods
