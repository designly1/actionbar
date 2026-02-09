# actionbar

An FFXIV-style action bar replacement for FFXI's macro system. Displays clickable square buttons on screen and responds to keyboard shortcuts.

## Features

- 7 modifier-based bars: **Ctrl**, **Alt**, **Ctrl+Alt**, **Ctrl+Shift**, **Alt+Shift**, **Ctrl+Shift+F**, **Alt+F**
- Number-key bars have 10 slots (keys **1** through **0**); F-key bars have 12 slots (**F1** through **F12**)
- Up to 74 macros total
- Click any button to execute its macro
- Visual flash on activation
- Overrides FFXI's native Ctrl/Alt macro system so both don't fire
- Multi-line macros with `/wait` support (up to 6 lines per slot)
- Per-character macro files with optional job-specific overlays
- Automatic macro reload on login and job change

## Installation

1. Copy the `actionbar` folder to your Windower `addons` directory
2. Load the addon in-game with: `//lua load actionbar`
3. Copy `settings.example.xml` to `data/settings.xml` if you want to customize settings (or let Windower auto-generate it)

## Updating

The addon includes an automatic update script (`autoupdate.ps1`) that checks for and downloads the latest version.

### Automatic Update (Recommended)

1. Right-click `autoupdate.ps1` and select "Run with PowerShell"
2. The script will:
   - Check your current version
   - Compare it with the latest version available
   - Prompt you to confirm the update (unless using `-Force`)
   - Download and update all files
   - Preserve your `data/settings.xml` and custom macro files

### Command Line Options

```powershell
# Check and update (with confirmation prompt)
.\autoupdate.ps1

# Force update without confirmation
.\autoupdate.ps1 -Force

# Verbose output
.\autoupdate.ps1 -Verbose
```

### What Gets Updated

- All files listed in `manifest.json` are updated
- Your `data/settings.xml` file is preserved (not overwritten)
- Your custom macro files (`data/macros.txt`, `data/macros.*.txt`) are preserved
- Only the example files (`macros.example.txt`) are updated

### Manual Update

If you prefer to update manually:
1. Download the latest version
2. Replace files in the `actionbar` folder
3. Keep your `data/settings.xml` and custom macro files if you have them

## Loading

```
//lua load actionbar
```

## Commands

| Command | Description |
|---|---|
| `//ab show` | Show the action bars |
| `//ab hide` | Hide the action bars |
| `//ab toggle` | Toggle visibility |
| `//ab reload` | Reload macros from file(s) |
| `//ab help` | Show available commands |

## Files

| File | Purpose |
|---|---|
| `actionbar.lua` | Main addon |
| `ui/bar.lua` | Bar rendering (grid of square buttons) |
| `ui/buttons.lua` | Button primitive (click/hover detection) |
| `data/macros.txt` | Common macros shared across all players and jobs |
| `data/macros.playername.txt` | Per-character overlay (optional, overrides common) |
| `data/macros.playername.job.txt` | Main-job overlay (optional, overrides player) |
| `data/macros.playername.job_sub.txt` | Job+sub overlay (optional, overrides job) |
| `data/settings.xml` | UI layout settings (auto-generated) |
| `data/macros.example.txt` | Example macros for reference |

## Macro Files

Macros are loaded in layers. `macros.txt` provides macros common to all players and jobs. Each subsequent layer is optional and overrides individual slots from the layers below it.

### Loading Order

```
1. macros.txt                       <- common to all players/jobs
2. macros.playername.txt            <- optional player-specific overlay
3. macros.playername.job.txt        <- optional main-job overlay
4. macros.playername.job_sub.txt    <- optional job+sub overlay
```

Each layer merges slot-by-slot on top of the previous one. The player name and job abbreviations are lowercased. For example, a character named **Fauxfeld** playing **PLD/BLU** loads:

```
data/macros.txt                     <- common macros (always loaded)
data/macros.fauxfeld.txt            <- Fauxfeld-specific (if it exists)
data/macros.fauxfeld.pld.txt        <- PLD overlay (if it exists)
data/macros.fauxfeld.pld_blu.txt    <- PLD/BLU overlay (if it exists)
```

Each overlay file only needs to contain the slots you want to override -- any slot not defined in an overlay keeps its value from the previous layer. Use `macros.txt` for macros shared by all characters (e.g. mount, follow, warp). Use the player file for character-specific macros. Use the main-job file for macros common to a main job regardless of subjob, and the job+sub file for macros specific to a particular subjob combination.

When you change jobs, the addon automatically reloads and picks up the overlays for your new job combination.

### When Macros Reload

Macros reload automatically on:

- **Login** -- picks up the player-specific file
- **Job change** -- picks up the new job overlay
- **`//ab reload`** -- manual reload

### Macro Format

Macros are defined in plain text files (both base and overlay use the same format). Each macro starts with a header line and is followed by command lines. A blank line ends the macro.

```
[modifier:slot] Title
command line 1
command line 2
...up to 6 lines
```

### Modifiers

| Modifier | Keys | Slots |
|---|---|---|
| `ctrl` | Ctrl + 1-0 | 1-10 |
| `alt` | Alt + 1-0 | 1-10 |
| `ctrl_alt` | Ctrl + Alt + 1-0 | 1-10 |
| `ctrl_shift` | Ctrl + Shift + 1-0 | 1-10 |
| `alt_shift` | Alt + Shift + 1-0 | 1-10 |
| `ctrl_shift_f` | Ctrl + Shift + F1-F12 | 1-12 |
| `alt_f` | Alt + F1-F12 | 1-12 |

### Slots

For number-key bars, slots `1`-`10` map to keys `1` through `0`.
For F-key bars, slots `1`-`12` map to keys `F1` through `F12`.

> **Note:** Some F-key combinations may be reserved by FFXI (e.g. Ctrl+F1-F8 for party targeting). If a slot doesn't respond to its keyboard shortcut, clicking the button still works.

### Command Rules

| Prefix | Behavior |
|---|---|
| `/command` | Sent as game input (auto-prefixed with `input`) |
| `/wait N` | Pauses N seconds before the next line |
| anything else | Sent as a raw Windower command |

FFXI placeholders like `<t>`, `<me>`, `<st>`, `<stpc>` work normally -- no escaping needed.

### Example

```
[ctrl:1] bash
/ja "Shield Bash" <t>

[alt:5] flash
/ma "Flash" <t>

[ctrl_alt:1] SC Cure
/equipset 1
/wait 1
/ma "Cure IV" <t>

[ctrl_shift:1] GS Toggle
gs c toggle
```

Lines starting with `#` are comments.

## Settings (`data/settings.xml`)

UI layout settings are stored in `data/settings.xml`. This file is auto-generated on first load with default values. Edit it while the addon is unloaded, or reload the addon after changes.

### Settings Reference

| Setting | Default | Description |
|---|---|---|
| `visible` | `true` | Whether the action bars are shown on startup |
| `position > x` | `400` | X pixel position of the top-left corner of the bar grid |
| `position > y` | `600` | Y pixel position of the top-left corner of the bar grid |
| `font_size` | `9` | Font size for button text (Consolas) |
| `button_chars` | `10` | Character width of each button (controls button width) |
| `button_lines` | `2` | Number of text lines per button (controls button height) |
| `h_step` | `80` | Horizontal pixel spacing between button positions |
| `v_step` | `36` | Vertical pixel spacing between bar rows |
| `click_offset > x` | `0` | Fixed X offset for click/hover detection (DPI adjustment) |
| `click_offset > y` | `0` | Fixed Y offset for click/hover detection (DPI adjustment) |
| `click_scale > x` | `1.0` | X scale multiplier for click/hover detection |
| `click_scale > y` | `1.0` | Y scale multiplier for click/hover detection |

### Adjusting Position

Change `position` to move the entire bar grid:

```xml
<position>
    <x>100</x>
    <y>700</y>
</position>
```

### Adjusting Button Size

To make buttons wider, increase `button_chars`. To make them taller, increase `button_lines`. Adjust `h_step` and `v_step` accordingly so buttons don't overlap:

```xml
<button_chars>12</button_chars>
<button_lines>3</button_lines>
<h_step>94</h_step>
<v_step>48</v_step>
```

### DPI / Resolution Scaling

If clicks don't line up with buttons (common at non-native resolutions), adjust `click_offset` and `click_scale`:

```xml
<click_offset>
    <x>0</x>
    <y>0</y>
</click_offset>
<click_scale>
    <x>1.0</x>
    <y>1.05</y>
</click_scale>
```

### Per-Character Settings

Windower's config system supports per-character overrides. Add a section with your character name to use different settings on different characters:

```xml
<settings>
    <global>
        <!-- defaults for all characters -->
        <visible>true</visible>
        <position>
            <x>400</x>
            <y>600</y>
        </position>
        ...
    </global>
    <CharacterName>
        <!-- overrides for this character only -->
        <position>
            <x>200</x>
            <y>500</y>
        </position>
    </CharacterName>
</settings>
```

## Button Layout

The bars are rendered as a grid. Each row corresponds to a modifier, top to bottom:

```
Row 1: Ctrl      (C+1  C+2  C+3  ... C+0)        10 slots
Row 2: Alt       (A+1  A+2  A+3  ... A+0)        10 slots
Row 3: Ctrl+Alt  (CA+1 CA+2 CA+3 ... CA+0)       10 slots
Row 4: Ctrl+Shft (CS+1 CS+2 CS+3 ... CS+0)       10 slots
Row 5: Alt+Shft  (AS+1 AS+2 AS+3 ... AS+0)       10 slots
Row 6: CS+F      (CS+F1 CS+F2 CS+F3 ... CS+F12)   12 slots
Row 7: Alt+F     (A+F1 A+F2 A+F3 ... A+F12)      12 slots
```

Each button displays the modifier+key in the upper-left and the macro title below it. Configured slots have a blue background; empty slots are dimmed gray. The text flashes bright blue briefly when a macro is activated.

## License

Copyright (c) 2025, Jay Simons. All rights reserved.

See `LICENSE.md` for full terms.
