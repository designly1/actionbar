--[[
    actionbar - FFXIV-style action bar replacement for FFXI's macro system

    Provides 7 modifier-based bars displayed as clickable buttons:
      Ctrl/Alt/Ctrl+Alt/Ctrl+Shift/Alt+Shift (keys 1-0, 10 slots each)
      Ctrl+Shift+F/Alt+F (keys F1-F12, 12 slots each)

    All modifier+key combos are handled via the keyboard event handler
    (no Windower binds), so Ctrl/Alt pass through to the game normally
    for non-macro keys (e.g. Ctrl+A for attack).

    Macro file loading order (later files override earlier, slot-by-slot):
      1. macros.txt                    (common to all players/jobs)
      2. macros.playername.txt         (optional player-specific overlay)
      3. macros.playername.job.txt     (optional main-job overlay)
         e.g. macros.fauxfeld.pld.txt
      4. macros.playername.job_sub.txt (optional job+sub overlay)
         e.g. macros.fauxfeld.pld_war.txt

    Macros are reloaded automatically on login and on job change.
    UI settings (position, size, etc.) are in data/settings.xml.

    Commands:
        //ab show     - Show the action bars
        //ab hide     - Hide the action bars
        //ab toggle   - Toggle visibility
        //ab reload   - Reload macros from file
        //ab help     - Show help
]]

_addon.name     = 'actionbar'
_addon.author   = 'Jay Simons'
_addon.version  = '1.0.0'
_addon.commands = { 'actionbar', 'ab' }

require('tables')
require('functions')
require('coroutine')
config         = require('config')

ab_buttons     = require('ui/buttons')
ab_bar         = require('ui/bar')

-------------------------------------------------------------
-- Settings (UI layout only; macros live in macros[.playername[.job[_sub]]].txt)
-------------------------------------------------------------
local defaults = {
    visible      = true,
    position     = { x = 400, y = 600 },
    font_size    = 9,
    button_chars = 10, -- character width of each button
    button_lines = 2,  -- text lines per button (controls height)
    h_step       = 80, -- horizontal pixel step between buttons
    v_step       = 36, -- vertical pixel step between bars
    click_offset = { x = 0, y = 0 },
    click_scale  = { x = 1.0, y = 1.0 },
}

local settings = config.load(defaults)
config.save(settings)

-- Apply click offset / scale for DPI adjustment
ab_buttons.set_click_offset(tonumber(settings.click_offset.x) or 0, tonumber(settings.click_offset.y) or 0)
ab_buttons.set_click_scale(tonumber(settings.click_scale.x) or 1.0, tonumber(settings.click_scale.y) or 1.0)

-------------------------------------------------------------
-- Logging
-------------------------------------------------------------
local function log(msg)
    windower.add_to_chat(207, '[actionbar] ' .. msg)
end

-------------------------------------------------------------
-- Player name helper
-------------------------------------------------------------
local function get_player_name()
    local info = windower.ffxi.get_info()
    if not info or not info.logged_in then return nil end
    local player = windower.ffxi.get_player()
    return player and player.name or nil
end

-------------------------------------------------------------
-- Job string helpers
-------------------------------------------------------------
-- Main job only  (e.g. "pld")
local function get_main_job_string()
    local player = windower.ffxi.get_player()
    if not player or not player.main_job then return nil end
    return player.main_job:lower()
end

-- Main + sub  (e.g. "pld_war")
local function get_job_string()
    local player = windower.ffxi.get_player()
    if not player or not player.main_job then return nil end
    local main = player.main_job:lower()
    local sub  = player.sub_job and player.sub_job:lower() or 'none'
    return main .. '_' .. sub
end

-------------------------------------------------------------
-- Macro file parsing
--   Common:      macros.txt                    (shared across all players/jobs)
--   Player:      macros.playername.txt         (optional, overrides common)
--   Job overlay: macros.playername.job.txt     (optional, overrides player)
--   Sub overlay: macros.playername.job_sub.txt (optional, overrides job)
-------------------------------------------------------------
local macros = {}                     -- { ctrl = { [1] = {title=str, lines={...}}, ... }, ... }
local macros_common_source = nil      -- track which common file was loaded
local macros_player_source = nil      -- track which player file was loaded
local macros_job_source = nil         -- track which job overlay was loaded
local macros_jobsub_source = nil      -- track which job+sub overlay was loaded

-- Parse a single macro file at `path`; returns table or nil if file missing
local function parse_single_file(path)
    local f = io.open(path, 'r')
    if not f then return nil end

    local result = {}
    local current_macro = nil

    for line in f:lines() do
        -- Strip trailing whitespace / carriage return
        line = line:gsub('%s+$', '')

        -- Skip comments
        if line:match('^#') then
            -- ignore

            -- Header: [modifier:slot] Title
        elseif line:match('^%[(.-)%]') then
            local header, title = line:match('^%[(.-)%]%s*(.*)')
            if header then
                local bar_name, slot_str = header:match('^(.+):(%d+)$')
                local slot_num = tonumber(slot_str)
                if bar_name and slot_num and slot_num >= 1 and slot_num <= 12 then
                    if not result[bar_name] then
                        result[bar_name] = {}
                    end
                    current_macro = { title = title or '', lines = {} }
                    result[bar_name][slot_num] = current_macro
                else
                    log('Invalid macro header: ' .. line)
                    current_macro = nil
                end
            end

            -- Blank line ends current macro
        elseif line == '' then
            current_macro = nil

            -- Command line (part of current macro, max 6 lines)
        elseif current_macro then
            if #current_macro.lines < 6 then
                current_macro.lines[#current_macro.lines + 1] = line
            end
        end
    end

    f:close()
    return result
end

-- Merge overlay entries over base in-place (bar-by-bar, slot-by-slot)
local function merge_overlay(base, overlay)
    for bar_name, bar in pairs(overlay) do
        if not base[bar_name] then base[bar_name] = {} end
        for slot, macro in pairs(bar) do
            base[bar_name][slot] = macro
        end
    end
end

-- Load macros from up to 4 layers, each overriding the previous
local function load_macros()
    local name     = get_player_name()
    local main_job = get_main_job_string()
    local job_sub  = get_job_string()
    local base_dir = windower.addon_path .. 'data/'

    macros_common_source = nil
    macros_player_source = nil
    macros_job_source    = nil
    macros_jobsub_source = nil

    -------------------------------------------------------
    -- 1. Common macros (macros.txt) -- shared across all players/jobs
    -------------------------------------------------------
    local common_path = base_dir .. 'macros.txt'
    local result = parse_single_file(common_path)

    if result then
        macros_common_source = common_path
    else
        result = {}
    end

    -------------------------------------------------------
    -- 2. Player-specific overlay (macros.playername.txt)
    -------------------------------------------------------
    if name then
        local player_path = base_dir .. 'macros.' .. name:lower() .. '.txt'
        local player_overlay = parse_single_file(player_path)
        if player_overlay then
            merge_overlay(result, player_overlay)
            macros_player_source = player_path
        end
    end

    -------------------------------------------------------
    -- 3. Main-job overlay (e.g. macros.fauxfeld.pld.txt)
    -------------------------------------------------------
    if name and main_job then
        local job_path = base_dir .. 'macros.' .. name:lower() .. '.' .. main_job .. '.txt'
        local job_overlay = parse_single_file(job_path)
        if job_overlay then
            merge_overlay(result, job_overlay)
            macros_job_source = job_path
        end
    end

    -------------------------------------------------------
    -- 4. Job+sub overlay (e.g. macros.fauxfeld.pld_blu.txt)
    -------------------------------------------------------
    if name and job_sub then
        local jobsub_path = base_dir .. 'macros.' .. name:lower() .. '.' .. job_sub .. '.txt'
        local jobsub_overlay = parse_single_file(jobsub_path)
        if jobsub_overlay then
            merge_overlay(result, jobsub_overlay)
            macros_jobsub_source = jobsub_path
        end
    end

    if not macros_common_source and not macros_player_source then
        if name then
            log('No macro files found. Create macros.txt or macros.' .. name:lower() .. '.txt in: ' .. base_dir)
        else
            log('macros.txt not found. Create it at: ' .. base_dir .. 'macros.txt')
        end
    end

    return result
end

macros = load_macros()

-------------------------------------------------------------
-- Macro execution
-------------------------------------------------------------

-- Execute command lines in a coroutine (supports /wait)
local function execute_macro_lines(lines)
    for _, cmd_line in ipairs(lines) do
        -- /wait N  ->  pause N seconds
        local wait_time = cmd_line:match('^/wait%s+([%d%.]+)')
        if wait_time then
            coroutine.sleep(tonumber(wait_time) or 1)
        elseif cmd_line:match('^/') then
            -- Game command: prefix with 'input'
            windower.send_command('input ' .. cmd_line)
        elseif cmd_line ~= '' then
            -- Windower command: send as-is
            windower.send_command(cmd_line)
        end
    end
end

local function execute_macro(bar_name, slot)
    local bar_macros = macros[bar_name]
    if not bar_macros then return end
    local macro = bar_macros[slot]
    if not macro or not macro.lines or #macro.lines == 0 then return end

    -- Flash the button bright blue
    ab_bar.flash(bar_name, slot)

    -- Schedule in a coroutine so /wait works without blocking
    execute_macro_lines:schedule(0, macro.lines)
end

-- Reload macros (re-parse files, refresh UI)
local function reload_macros()
    macros = load_macros()
    if ab_bar.is_visible() then
        ab_bar.render(settings, macros, execute_macro)
    end
    local layers = {}
    if macros_common_source then
        layers[#layers + 1] = macros_common_source:match('[/\\]([^/\\]+)$')
    end
    if macros_player_source then
        layers[#layers + 1] = macros_player_source:match('[/\\]([^/\\]+)$')
    end
    if macros_job_source then
        layers[#layers + 1] = macros_job_source:match('[/\\]([^/\\]+)$')
    end
    if macros_jobsub_source then
        layers[#layers + 1] = macros_jobsub_source:match('[/\\]([^/\\]+)$')
    end
    log('Macros reloaded from ' .. (#layers > 0 and table.concat(layers, ' + ') or '(none)'))
end

-------------------------------------------------------------
-- Keyboard handling
-- All modifier+key combos are handled here (no Windower binds).
-- This avoids the bind system consuming modifier keys, which
-- was preventing non-macro Ctrl/Alt combos (e.g. Ctrl+A) from
-- reaching the game.
-------------------------------------------------------------

-- DirectInput key codes for modifier keys
local DIK_LCTRL   = 0x1D
local DIK_RCTRL   = 0x9D
local DIK_LALT    = 0x38
local DIK_RALT    = 0xB8
local DIK_LSHIFT  = 0x2A
local DIK_RSHIFT  = 0x36

local mod_state   = {
    ctrl  = false,
    alt   = false,
    shift = false,
}

-- Map number key DIK codes to slot indices (1-10)
local dik_to_num_slot = {
    [0x02] = 1,  -- 1
    [0x03] = 2,  -- 2
    [0x04] = 3,  -- 3
    [0x05] = 4,  -- 4
    [0x06] = 5,  -- 5
    [0x07] = 6,  -- 6
    [0x08] = 7,  -- 7
    [0x09] = 8,  -- 8
    [0x0A] = 9,  -- 9
    [0x0B] = 10, -- 0
}

-- Map F-key DIK codes to slot indices (1-12)
local dik_to_f_slot = {
    [0x3B] = 1,  -- F1
    [0x3C] = 2,  -- F2
    [0x3D] = 3,  -- F3
    [0x3E] = 4,  -- F4
    [0x3F] = 5,  -- F5
    [0x40] = 6,  -- F6
    [0x41] = 7,  -- F7
    [0x42] = 8,  -- F8
    [0x43] = 9,  -- F9
    [0x44] = 10, -- F10
    [0x57] = 11, -- F11
    [0x58] = 12, -- F12
}

-- Map a modifier + key-type combination to a bar name (or nil)
local function get_bar_name(ctrl, alt, shift, is_fkey)
    if is_fkey then
        if ctrl and shift and not alt then return 'ctrl_shift_f' end
        if alt and not ctrl and not shift then return 'alt_f' end
        return nil
    end
    if ctrl and alt and not shift then return 'ctrl_alt' end
    if ctrl and shift and not alt then return 'ctrl_shift' end
    if alt and shift and not ctrl then return 'alt_shift' end
    if ctrl and not alt and not shift then return 'ctrl' end
    if alt and not ctrl and not shift then return 'alt' end
    return nil
end

-- Map a modifier combination to the set of bars that should highlight
-- (Ctrl+Shift activates ctrl_shift + ctrl_shift_f, Alt activates alt + alt_f)
local function get_modifier_bars(ctrl, alt, shift)
    local bars = {}
    if ctrl and alt and not shift then
        bars.ctrl_alt = true
    elseif ctrl and shift and not alt then
        bars.ctrl_shift = true
        bars.ctrl_shift_f = true
    elseif alt and shift and not ctrl then
        bars.alt_shift = true
    elseif ctrl and not alt and not shift then
        bars.ctrl = true
    elseif alt and not ctrl and not shift then
        bars.alt = true
        bars.alt_f = true
    end
    return bars
end

-- Push current modifier highlight state to the bar UI
local function update_bar_highlights()
    ab_bar.set_highlights(get_modifier_bars(mod_state.ctrl, mod_state.alt, mod_state.shift))
end

windower.register_event('keyboard', function(dik, down, flags, blocked)
    -- Always track modifier key state (even when blocked by another addon,
    -- otherwise we miss key-up events and highlights get stuck)
    if dik == DIK_LCTRL or dik == DIK_RCTRL then
        mod_state.ctrl = down
        update_bar_highlights()
        return false
    end
    if dik == DIK_LALT or dik == DIK_RALT then
        mod_state.alt = down
        update_bar_highlights()
        return false
    end
    if dik == DIK_LSHIFT or dik == DIK_RSHIFT then
        mod_state.shift = down
        update_bar_highlights()
        return false
    end

    if blocked then return end
    if not down then return end

    -- Determine slot from key type (number key or F-key)
    local slot = dik_to_num_slot[dik]
    local is_fkey = false
    if not slot then
        slot = dik_to_f_slot[dik]
        is_fkey = true
    end
    if not slot then return end

    -- Determine which bar this modifier+key combo maps to
    local bar_name = get_bar_name(mod_state.ctrl, mod_state.alt, mod_state.shift, is_fkey)
    if not bar_name then return end

    -- Only intercept if a macro is actually configured for this slot
    local bar_macros = macros[bar_name]
    if not bar_macros then return end
    local macro = bar_macros[slot]
    if not macro or not macro.lines or #macro.lines == 0 then return end

    -- Execute and block the key from reaching the game
    execute_macro(bar_name, slot)
    return true
end)

-------------------------------------------------------------
-- Highlight watchdog
-- Clears stuck modifier highlights when the window loses focus
-- (key-up events are not delivered when FFXI isn't focused)
-------------------------------------------------------------
local WATCHDOG_INTERVAL = 0.5 -- seconds

local function highlight_watchdog()
    if mod_state.ctrl or mod_state.alt or mod_state.shift then
        if not windower.has_focus() then
            mod_state.ctrl  = false
            mod_state.alt   = false
            mod_state.shift = false
            update_bar_highlights()
        end
    end
    highlight_watchdog:schedule(WATCHDOG_INTERVAL)
end

highlight_watchdog:schedule(WATCHDOG_INTERVAL)

-------------------------------------------------------------
-- Command interface
-------------------------------------------------------------
windower.register_event('addon command', function(cmd, ...)
    cmd = (cmd or ''):lower()

    if cmd == '' or cmd == 'help' then
        log('Commands:')
        log('  //ab show     - Show action bars')
        log('  //ab hide     - Hide action bars')
        log('  //ab toggle   - Toggle visibility')
        log('  //ab reload   - Reload macros from file')
        log('  //ab help     - Show this help')
        return
    end

    if cmd == 'show' then
        settings.visible = true
        config.save(settings)
        ab_bar.show(settings, macros, execute_macro)
        log('Action bars shown.')
        return
    end

    if cmd == 'hide' then
        settings.visible = false
        config.save(settings)
        ab_bar.close()
        log('Action bars hidden.')
        return
    end

    if cmd == 'toggle' then
        if ab_bar.is_visible() then
            settings.visible = false
            config.save(settings)
            ab_bar.close()
            log('Action bars hidden.')
        else
            settings.visible = true
            config.save(settings)
            ab_bar.show(settings, macros, execute_macro)
            log('Action bars shown.')
        end
        return
    end

    if cmd == 'reload' then
        reload_macros()
        return
    end

    -- Internal command used by Windower binds: //ab exec <bar> <slot>
    if cmd == 'exec' then
        local args = T { ... }
        local bar_name = args[1]
        local slot = tonumber(args[2])
        if bar_name and slot then
            execute_macro(bar_name, slot)
        end
        return
    end

    log('Unknown command. Try: //ab help')
end)

-------------------------------------------------------------
-- Startup
-------------------------------------------------------------
if settings.visible then
    ab_bar.show(settings, macros, execute_macro)
end

-------------------------------------------------------------
-- Auto-reload macros on login and job change
-------------------------------------------------------------
windower.register_event('login', function()
    reload_macros:schedule(2) -- short delay to let player info populate
end)

windower.register_event('job change', function()
    reload_macros:schedule(2) -- short delay to let player info update
end)

-------------------------------------------------------------
-- Cleanup
-------------------------------------------------------------
windower.register_event('unload', function()
    ab_bar.close()
end)
