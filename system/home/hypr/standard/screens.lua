local G = require("standard.lib")
local mainMod, ctl = G.mainMod, G.ctl

---- SCREENS: ONE GRID OF DESKS FOR EVERY SCREEN ----
-- The desks are ONE grid, whatever screen shows them (Max, 2026-12-05: "es mas
-- fluido si no hay paginas por monitor, sino todas en la misma pagina y que se
-- vayan apilando en nuevas paginas (hacia abajo) sin importar la pantalla").
-- Desks 1..9 are the overview's first page, 10..18 its second, and so on down;
-- a page appears below when the last one fills (waveview >= 2.46).
--
-- So no desk belongs to a screen: there are no workspace rules binding desks
-- to screens. Each screen shows one desk of the grid, any one (the overview
-- brings a desk to the screen you pick it from; a desk another screen was
-- showing sends that screen one desk further). A screen plugged in shows the
-- first free desk (Hyprland's own choice when no rule names one); a screen
-- unplugged leaves its desks in the grid as they are, on the screens still
-- there (no desk is any screen's own, so the dock's settle after a plug or a
-- lid, `monitors_desks_settle`, has nothing to take home).
--
-- Until 2026-12-05 every screen had its own block of 18 (block k = desks
-- 100k+1 .. 100k+18, remembered in ~/.local/state/golem/screens). The desks
-- such a block still holds are moved into the grid's first free desks once,
-- below.
local PAGE   = 9   -- desks on one page of the overview's grid
local LEGACY = 100 -- the first id the old per-screen blocks used beyond the laptop's

-- Desk `id` brought to the screen the keyboard is on (see Super+[0-9] below).
local function bringDesk(id)
    -- (the plugin not loaded: the plain switch, which goes to the desk where it is)
    if hl.plugin and hl.plugin.waveview and hl.plugin.waveview.bring then
        hl.plugin.waveview.bring(id)
    else
        hl.dispatch(hl.dsp.focus({ workspace = id }))
    end
end

-- The windows of the old blocks' desks, into the grid's first free desks: each
-- old desk becomes one new desk ON THE SAME SCREEN, and a screen that was
-- showing it shows the new one. The keyboard stays on the screen it was on.
-- Nothing to do once they are in (every reload after the first finds no such
-- desk). A window moved to a desk that does not exist yet makes it on the
-- screen with the keyboard, so that screen is focused first.
local function foldLegacyDesks()
    local workspaces = hl.get_workspaces and hl.get_workspaces() or {}
    local windows    = hl.get_windows and hl.get_windows() or {}
    if type(workspaces) ~= "table" or type(windows) ~= "table" then
        return
    end
    -- (Hyprland's workspaces and windows are its own objects, not tables:
    -- read their fields, never test their type.)
    local taken, legacy = {}, {}
    for _, ws in ipairs(workspaces) do
        local id = ws.id
        if type(id) == "number" and not ws.special then
            if id > LEGACY then
                local mon = ws.monitor
                legacy[#legacy + 1] = { id = id, monitor = mon and mon.name }
            elseif id >= 1 then
                taken[id] = true
            end
        end
    end
    if #legacy == 0 then
        return
    end
    table.sort(legacy, function(a, b) return a.id < b.id end)
    local shownOn = {}
    for _, m in ipairs(hl.get_monitors() or {}) do
        if m.active_workspace and m.active_workspace.id then
            shownOn[m.active_workspace.id] = m.name
        end
    end
    local here = hl.get_active_monitor()
    local nextFree = 1
    for _, old in ipairs(legacy) do
        while taken[nextFree] do
            nextFree = nextFree + 1
        end
        local new = nextFree
        local screen = shownOn[old.id] or old.monitor
        if screen then
            hl.dispatch(hl.dsp.focus({ monitor = screen }))
        end
        local moved = false
        for _, w in ipairs(windows) do
            local wws = w.workspace
            if wws and wws.id == old.id then
                hl.dispatch(hl.dsp.window.move({ workspace = new, follow = false, window = w }))
                moved = true
            end
        end
        if moved or shownOn[old.id] then
            taken[new] = true
            if shownOn[old.id] then
                hl.dispatch(hl.dsp.focus({ workspace = new }))
            end
        end
    end
    if here then
        hl.dispatch(hl.dsp.focus({ monitor = here.name }))
    end
end
-- A beat after the configuration is in: the old blocks' rules are gone by
-- then, so nothing sends a moved window's desk back to a screen.
hl.timer(foldLegacyDesks, { timeout = 500, type = "oneshot" })

-- Super+[0-9] BRINGS desk 1..10 of the page you are on to the screen you are
-- on (a desk another screen was showing sends that screen one desk further);
-- Super+Shift sends the window there. "The page you are on" is the page of the
-- desk on show: desks 1..9 → 0, 10..18 → 9, and so on (key 0 is the next
-- page's first desk).
local function pageBase()
    local m = hl.get_active_monitor()
    local ws = m and m.active_workspace
    if ws and ws.id and ws.id >= 1 then
        return math.floor((ws.id - 1) / PAGE) * PAGE
    end
    return 0
end
-- STAGE mode is ONE screen's (Max, 2026-12-05): with several screens on, the
-- keyboard is not put in the stage's keymap (standard/binds/shell.lua), so on
-- the stage's screen these same keys pick the deck's N-th, as the keymap's do,
-- and on every other screen they go on bringing desks.
local function stagedHere()
    local wv = hl.plugin and hl.plugin.waveview
    return wv and wv.staged_here and wv.staged_here() == true
end
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key, function()
        if i <= 9 and stagedHere() then
            hl.dispatch(hl.dsp.exec_cmd(ctl .. " stage-pick " .. i))
        else
            bringDesk(pageBase() + i)
        end
    end)
    hl.bind(mainMod .. " + SHIFT + " .. key, function() hl.dispatch(hl.dsp.window.move({ workspace = pageBase() + i })) end)
end

-- Example special workspace (scratchpad)
--hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
--hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))
