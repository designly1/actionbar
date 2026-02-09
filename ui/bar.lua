-- Bar rendering module for actionbar
-- Renders 5 modifier-based rows of 10 square buttons each
local texts          = require('texts')
local buttons        = require('ui/buttons')

local bar            = {}

-- Internal state
local state          = {
    visible = false,
    button_elements = {},   -- all button references for cleanup
    button_lookup = {},     -- [bar_name][slot] = btn  (for flash lookup)
    button_info = {},       -- [bar_name][slot] = { btn, has_macro }  (for highlights)
    highlighted_bars = {},  -- set of bar_name keys currently highlighted
    settings_ref = nil,
    macros_ref = nil,
    execute_callback = nil,
}

-- Flash color (bright blue) and duration
local FLASH_COLOR    = { r = 60, g = 140, b = 255 }
local FLASH_DURATION = 0.3 -- seconds

-- Key label sets
local NUM_KEYS       = { '1', '2', '3', '4', '5', '6', '7', '8', '9', '0' }
local F_KEYS         = { 'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12' }

-- Bar definitions in display order
local BAR_ORDER      = {
    { key = 'ctrl',       prefix = 'C',  keys = NUM_KEYS },
    { key = 'alt',        prefix = 'A',  keys = NUM_KEYS },
    { key = 'ctrl_alt',   prefix = 'CA', keys = NUM_KEYS },
    { key = 'ctrl_shift', prefix = 'CS', keys = NUM_KEYS },
    { key = 'alt_shift',  prefix = 'AS', keys = NUM_KEYS },
    { key = 'ctrl_shift_f', prefix = 'CS', keys = F_KEYS },
    { key = 'alt_f',      prefix = 'A',  keys = F_KEYS },
}

-----------------------------------------------------------
-- Helpers
-----------------------------------------------------------

-- Pad or truncate a string to a fixed width
local function pad_right(text, width)
    if not text then text = '' end
    if #text > width then return text:sub(1, width) end
    return text .. string.rep(' ', width - #text)
end

-- Build text content for one button
-- Line 1: modifier+key   Line 2: title   Lines 3+: optional padding
local function build_button_text(prefix, key, title, chars, lines)
    local result = {}
    -- Line 1: modifier + key label
    result[1] = pad_right(prefix .. '+' .. key, chars)
    -- Line 2: macro title (truncated)
    result[2] = pad_right(title or '', chars)
    -- Remaining lines: empty padding for square height
    for i = 3, lines do
        result[i] = string.rep(' ', chars)
    end
    return table.concat(result, '\n')
end

-----------------------------------------------------------
-- Button styles
-----------------------------------------------------------

local ACTIVE_TEXT_COLOR    = { r = 255, g = 255, b = 0 }

-- Background colors: normal / highlighted (modifier held) / hover
local ACTIVE_BG           = { r = 30,  g = 50,  b = 80 }
local ACTIVE_BG_HIGHLIGHT = { r = 50,  g = 75,  b = 115 }
local ACTIVE_BG_HOVER     = { r = 60,  g = 90,  b = 130 }

local EMPTY_BG            = { r = 30,  g = 30,  b = 40 }
local EMPTY_BG_HIGHLIGHT  = { r = 42,  g = 42,  b = 58 }
local EMPTY_BG_HOVER      = { r = 48,  g = 48,  b = 65 }

local function make_active_style(font_size)
    return {
        text = {
            size = font_size,
            font = 'Consolas',
            red = ACTIVE_TEXT_COLOR.r,
            green = ACTIVE_TEXT_COLOR.g,
            blue = ACTIVE_TEXT_COLOR.b,
            stroke = { width = 1, alpha = 200, red = 0, green = 0, blue = 0 },
        },
        bg = { alpha = 200, red = 30, green = 50, blue = 80, visible = true },
        padding = 5,
        flags = { draggable = false },
    }
end

local function make_empty_style(font_size)
    return {
        text = {
            size = font_size,
            font = 'Consolas',
            red = 150,
            green = 150,
            blue = 150,
            stroke = { width = 1, alpha = 150, red = 0, green = 0, blue = 0 },
        },
        bg = { alpha = 120, red = 30, green = 30, blue = 40, visible = true },
        padding = 5,
        flags = { draggable = false },
    }
end

-----------------------------------------------------------
-- Clear all rendered UI elements
-----------------------------------------------------------
local function clear_ui()
    for _, btn in pairs(state.button_elements) do
        btn.destroy()
    end
    state.button_elements = {}
    state.button_lookup = {}
    state.button_info = {}
end

-----------------------------------------------------------
-- Render all bars
-----------------------------------------------------------
function bar.render(settings, macros, execute_callback)
    state.settings_ref = settings or state.settings_ref
    state.macros_ref = macros or state.macros_ref
    state.execute_callback = execute_callback or state.execute_callback

    clear_ui()

    if not state.visible then return end

    local cfg        = state.settings_ref or {}
    local pos_x      = (cfg.position and tonumber(cfg.position.x)) or 400
    local pos_y      = (cfg.position and tonumber(cfg.position.y)) or 600
    local font_size  = tonumber(cfg.font_size) or 9
    local btn_chars  = tonumber(cfg.button_chars) or 8
    local btn_lines  = tonumber(cfg.button_lines) or 4
    local h_step     = tonumber(cfg.h_step) or 68
    local v_step     = tonumber(cfg.v_step) or 62

    local all_macros = state.macros_ref or {}

    for bar_idx, bar_info in ipairs(BAR_ORDER) do
        local bar_macros = all_macros[bar_info.key] or {}
        local slot_keys = bar_info.keys

        for slot = 1, #slot_keys do
            local macro = bar_macros[slot]
            local has_macro = macro and macro.title and macro.title ~= ''
            local title = has_macro and macro.title or ''
            local key_label = slot_keys[slot]

            local label = build_button_text(bar_info.prefix, key_label, title, btn_chars, btn_lines)
            local style = has_macro and make_active_style(font_size) or make_empty_style(font_size)

            local btn = buttons.new(label, style)
            local bx = pos_x + (slot - 1) * h_step
            local by = pos_y + (bar_idx - 1) * v_step
            btn.pos(bx, by)
            btn.show()

            -- Capture values for closures
            local captured_bar       = bar_info.key
            local captured_slot      = slot
            local captured_has_macro = has_macro

            -- Click handler
            if has_macro then
                btn.left_click = function()
                    if state.execute_callback then
                        state.execute_callback(captured_bar, captured_slot)
                    end
                end
            end

            -- Hover handlers (highlight-aware)
            if has_macro then
                btn.hover_on = function()
                    btn.bg_color(ACTIVE_BG_HOVER.r, ACTIVE_BG_HOVER.g, ACTIVE_BG_HOVER.b)
                end
                btn.hover_off = function()
                    if state.highlighted_bars[captured_bar] then
                        btn.bg_color(ACTIVE_BG_HIGHLIGHT.r, ACTIVE_BG_HIGHLIGHT.g, ACTIVE_BG_HIGHLIGHT.b)
                    else
                        btn.bg_color(ACTIVE_BG.r, ACTIVE_BG.g, ACTIVE_BG.b)
                    end
                end
            else
                btn.hover_on = function()
                    btn.bg_color(EMPTY_BG_HOVER.r, EMPTY_BG_HOVER.g, EMPTY_BG_HOVER.b)
                end
                btn.hover_off = function()
                    if state.highlighted_bars[captured_bar] then
                        btn.bg_color(EMPTY_BG_HIGHLIGHT.r, EMPTY_BG_HIGHLIGHT.g, EMPTY_BG_HIGHLIGHT.b)
                    else
                        btn.bg_color(EMPTY_BG.r, EMPTY_BG.g, EMPTY_BG.b)
                    end
                end
            end

            state.button_elements[#state.button_elements + 1] = btn

            -- Store in lookup for flash
            if not state.button_lookup[bar_info.key] then
                state.button_lookup[bar_info.key] = {}
            end
            state.button_lookup[bar_info.key][slot] = btn

            -- Store info for highlight updates
            if not state.button_info[bar_info.key] then
                state.button_info[bar_info.key] = {}
            end
            state.button_info[bar_info.key][slot] = { btn = btn, has_macro = has_macro }
        end
    end

    -- Apply any active highlights (in case modifiers were held during re-render)
    for bname in pairs(state.highlighted_bars) do
        local slots = state.button_info[bname]
        if slots then
            for _, info in pairs(slots) do
                if info.has_macro then
                    info.btn.bg_color(ACTIVE_BG_HIGHLIGHT.r, ACTIVE_BG_HIGHLIGHT.g, ACTIVE_BG_HIGHLIGHT.b)
                else
                    info.btn.bg_color(EMPTY_BG_HIGHLIGHT.r, EMPTY_BG_HIGHLIGHT.g, EMPTY_BG_HIGHLIGHT.b)
                end
            end
        end
    end
end

-----------------------------------------------------------
-- Flash effect (bright text color on activation, then revert)
-----------------------------------------------------------

local function revert_button(bar_name, slot)
    local bar_btns = state.button_lookup[bar_name]
    if not bar_btns then return end
    local btn = bar_btns[slot]
    if not btn then return end
    -- Revert to normal text color
    btn.color(ACTIVE_TEXT_COLOR.r, ACTIVE_TEXT_COLOR.g, ACTIVE_TEXT_COLOR.b)
end

function bar.flash(bar_name, slot)
    if not state.visible then return end
    local bar_btns = state.button_lookup[bar_name]
    if not bar_btns then return end
    local btn = bar_btns[slot]
    if not btn then return end

    -- Set text to bright blue
    btn.color(FLASH_COLOR.r, FLASH_COLOR.g, FLASH_COLOR.b)

    -- Revert after delay
    revert_button:schedule(FLASH_DURATION, bar_name, slot)
end

-----------------------------------------------------------
-- Modifier highlight (brighten bar backgrounds while held)
-----------------------------------------------------------

function bar.set_highlights(bars_set)
    -- bars_set: table of { bar_name = true, ... } for bars to highlight
    local old = state.highlighted_bars
    state.highlighted_bars = bars_set or {}

    if not state.visible then return end

    -- Update backgrounds only for bars whose highlight state changed
    for bar_name, slots in pairs(state.button_info) do
        local was = old[bar_name]
        local now = state.highlighted_bars[bar_name]
        if was ~= now then
            for _, info in pairs(slots) do
                if info.has_macro then
                    if now then
                        info.btn.bg_color(ACTIVE_BG_HIGHLIGHT.r, ACTIVE_BG_HIGHLIGHT.g, ACTIVE_BG_HIGHLIGHT.b)
                    else
                        info.btn.bg_color(ACTIVE_BG.r, ACTIVE_BG.g, ACTIVE_BG.b)
                    end
                else
                    if now then
                        info.btn.bg_color(EMPTY_BG_HIGHLIGHT.r, EMPTY_BG_HIGHLIGHT.g, EMPTY_BG_HIGHLIGHT.b)
                    else
                        info.btn.bg_color(EMPTY_BG.r, EMPTY_BG.g, EMPTY_BG.b)
                    end
                end
            end
        end
    end
end

-----------------------------------------------------------
-- Public API
-----------------------------------------------------------

function bar.show(settings, macros, execute_callback)
    state.visible = true
    bar.render(settings, macros, execute_callback)
end

function bar.close()
    state.visible = false
    clear_ui()
end

function bar.is_visible()
    return state.visible
end

return bar
