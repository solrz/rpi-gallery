-- overlay.lua — Startup help overlay for RPi Gallery
-- Shows a semi-transparent control legend on startup, toggleable with 'h'.

local mp = require("mp")
local assdraw = require("mp.assdraw")

local visible = false
local timer = nil

-- ASS preamble: bottom-center, semi-transparent background box
local function render()
    if not visible then
        mp.set_osd_ass(0, 0, "")
        return
    end

    local a = assdraw.ass_new()

    -- Position at bottom center, ~40 px above the very bottom
    -- {\an2}        = bottom-center alignment
    -- {\pos(...)}   = explicit position (we let \an2 + margins handle it)
    -- {\bord0}      = no text border
    -- {\1a&H00&}    = fully opaque primary fill
    -- {\3a&H60&}    = semi-transparent border (used as bg with \bord)
    -- {\4a&H80&}    = semi-transparent shadow
    -- {\fs28}       = font size comfortable on a TV
    -- {\fnmonospace}= monospace for tidy columns

    a:new_event()
    a:an(2) -- bottom-center

    -- Semi-transparent rounded-box behind text via border trick
    a:append("{\\fs28\\fnmonospace\\bord4\\3c&H000000&\\3a&H90&"
          .. "\\1c&HFFFFFF&\\1a&H10&"
          .. "\\4c&H000000&\\4a&HA0&\\shad2"
          .. "\\fsp1}")

    a:append("[<<] Prev   [←] Bright−   [→] Bright −100/0   [>>] Next")

    mp.set_osd_ass(0, 0, a.text)
end

local function show()
    visible = true
    render()
end

local function hide()
    visible = false
    render()
end

local function toggle()
    if visible then
        hide()
    else
        show()
        -- Auto-hide after 5 s when toggled on
        if timer then timer:kill() end
        timer = mp.add_timeout(5, hide)
    end
end

-- On file-loaded (startup of each file), show overlay for 5 seconds
mp.register_event("file-loaded", function()
    show()
    if timer then timer:kill() end
    timer = mp.add_timeout(5, hide)
end)

-- Register 'h' toggle via script-binding so input.conf can reference it
mp.add_key_binding(nil, "toggle-help", toggle)
