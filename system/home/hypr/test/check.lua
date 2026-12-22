-- test/check.lua <root> <layers root> <gaming root> [<home>]: what must hold
-- of Standard's Hyprland configuration, checked with the recording mock
-- (mock.lua) and no compositor. Run through check.sh, which makes the roots:
--   <root>         the tree with a machine's real generated facts;
--   <layers root>  the tree with the sample facts, an app module's file
--                  (standard/modules/demo.lua), a machine's own tail
--                  (standard/extra.lua) and an owner's file (user.lua), each
--                  setting general.gaps_in to a number of its own;
--   <gaming root>  the first root with the Gaming module on (facts.modules);
--   <home>         ~/.config/hypr as a machine has it: the generated entry
--                  (it points at <root>, the built tree), the owner's
--                  user.lua (gaps_in 23) and a stray standard/look.lua (24).
-- XDG_CONFIG_HOME/golem/settings.lua (the live settings) sets it to 7.

local here = arg[0]:match("^(.*)/[^/]*$") or "."
MOCK_LIBRARY = true
local run = dofile(here .. "/mock.lua")
local failed = 0
local function check(what, ok, detail)
    if ok then
        print("ok   " .. what)
    else
        failed = failed + 1
        print("FAIL " .. what .. (detail and (": " .. tostring(detail)) or ""))
    end
end
local function index_of(lines, pattern, from)
    for i = from or 1, #lines do
        if lines[i]:find(pattern, 1, true) then
            return i
        end
    end
end

---- 1. a machine's real facts ----
local lines, binds = run(arg[1], true)
local facts = dofile(arg[1] .. "/standard/machine.lua")
check("the configuration loads and says what it does", #lines > 200, #lines)

local names, twice = {}, {}
for _, line in ipairs(lines) do
    if line:sub(1, 12) == "window_rule(" then
        local name = line:match('name = "([^"]*)"')
        if name then
            if names[name] then twice[#twice + 1] = name end
            names[name] = true
        end
    end
end
check("every window rule has a name of its own (a second one REPLACES the first)", #twice == 0, table.concat(twice, ", "))

-- Two binds on one key, one way (press or release), in one keymap both
-- fire: Super+Return bound twice toggled the stage twice (2026-09-12).
local seen, doubled = {}, {}
for _, b in ipairs(binds) do
    local release = type(b.opts) == "table" and b.opts.release and "release" or "press"
    local id = b.scope .. " | " .. b.keys .. " | " .. release
    if seen[id] then doubled[#doubled + 1] = id end
    seen[id] = true
end
check("no key is bound twice the same way in one keymap", #doubled == 0, table.concat(doubled, "; "))
check("the binds are there", #binds >= 90, #binds)
for _, want in ipairs({
    " | SUPER + Q | press", " | SUPER + L | press", " | SUPER + RETURN | press", " | Print | press", " | Print | release",
    " | XF86AudioRaiseVolume | press", " | XF86PowerOff | release", " | SUPER + mouse:272 | press",
    " | SUPER + F11 | press", -- Game Mode
    -- the stage's keymap always carries its own way out (compositor only)
    "stage | SUPER + RETURN | press", "stage | SUPER + SHIFT + ESCAPE | press",
    -- the login's keymap holds Super+L and nothing else (binds/shell.lua)
    "login | SUPER + L | press",
}) do
    check("bound: " .. want, seen[want])
end
-- What a key of the ordinary keymap runs, when it runs a command.
local function runs(keys)
    for _, b in ipairs(binds) do
        if b.scope == "" and b.keys == keys and type(b.action) == "table" and rawget(b.action, "__dsp") == "exec_cmd" then
            return b.action.args[1]
        end
    end
end
-- Many laptops' display key types Win+P: Super+P is the display key's, and
-- pseudo-tiling moved to Super+Shift+P (2026-12-19).
check("Super+P does what the display key does (Controls → Monitors, then the next way)",
    runs("SUPER + P") ~= nil and runs("SUPER + P") == runs("XF86Display")
    and runs("XF86Display"):find(" display switch$") ~= nil, runs("SUPER + P"))
check("pseudo-tiling is Super+Shift+P", (runs("SUPER + SHIFT + P") or ""):find(" pseudo%-toggle$") ~= nil,
    runs("SUPER + SHIFT + P"))
-- The airplane key and the Wi-Fi key: their command, which never toggles
-- twice (home/airplane-key.sh); toggles, so never repeating.
check("the airplane key is bound to airplane-key", runs("XF86RFKill") == "airplane-key", runs("XF86RFKill"))
check("the Wi-Fi key is bound to airplane-key wifi", runs("XF86WLAN") == "airplane-key wifi", runs("XF86WLAN"))
for _, b in ipairs(binds) do
    if b.scope == "" and (b.keys == "XF86RFKill" or b.keys == "XF86WLAN") then
        check(b.keys .. " works on the lock screen, in every keymap, and never repeats",
            type(b.opts) == "table" and b.opts.locked == true and b.opts.submap_universal == true and not b.opts.repeating)
    end
end

local start = index_of(lines, "-- hyprland.start")
check("the login's keymap comes before anything else at the start (no key works before the lock)",
    start and lines[start + 1] == 'dispatch(dsp.submap("login"))', start and lines[start + 1])
check("the lock screen is the first thing the session starts (it is the login)",
    start and lines[start + 2] == 'exec_cmd("lock --login")', start and lines[start + 2])
if not facts.dev then
    local leaked
    for _, line in ipairs(lines) do
        if line:find("/home/max", 1, true) then leaked = line break end
    end
    check("an install runs nothing from /home/max", leaked == nil, leaked)
    check("an install calls the dock's tool from PATH",
        index_of(lines, [[dsp.exec_cmd("sh -c 'waverunner-ctl capture press || screenshot screen'")]]) ~= nil)
    check("an install does not start the dock from here (it is a systemd unit)", index_of(lines, "waverunner-dev") == nil)
end
if facts.plugin then
    check("the overview plugin is loaded at start", index_of(lines, 'exec_cmd("hyprctl plugin load ' .. facts.plugin, start) ~= nil)
end
check("the session dials no Bluetooth device at start (the dock reconnects only what was connected)",
    index_of(lines, "bluetoothctl", start) == nil)
check("the keyboard is the machine's",
    index_of(lines, 'kb_layout = "' .. facts.keyboard.layout .. '"') ~= nil)

---- 2. the layers, each after the one before ----
local layers = run(arg[2], false)
local function gaps(n)
    return index_of(layers, "config({ general = { gaps_in = " .. n .. " } })")
end
local golem = index_of(layers, 'name = "move-hyprland-run"') -- the last rule Standard declares
local module, extra, user, live = gaps(21), gaps(22), gaps(23), gaps(7)
check("an app module's own Lua is loaded for a module that is on", module ~= nil)
check("this machine's own Lua is loaded", extra ~= nil)
check("the owner's user.lua is loaded", user ~= nil)
check("the live settings are run", live ~= nil)
check("in order: Standard's modules, the app modules', the machine's, the owner's, the live settings last",
    golem and module and extra and user and live and golem < module and module < extra and extra < user and user < live
    and live == #layers)

---- 3. an app module's own Lua: Gaming ----
local function rule(list, name)
    local found, count
    for i, line in ipairs(list) do
        if line:sub(1, 12) == "window_rule(" and line:find('name = "' .. name .. '"', 1, true) then
            found, count = found or i, (count or 0) + 1
        end
    end
    return found, count or 0
end
local on = false
for _, name in ipairs(facts.modules or {}) do
    if name == "gaming" then on = true end
end
check("Gaming's rule is there on this machine only if the module is on", (rule(lines, "golem-gaming-awake") ~= nil) == on)
check("a module that is off brings nothing (the sample machine has no Gaming)", rule(layers, "golem-gaming-awake") == nil)
local gaming = run(arg[3], false)
local awake, times = rule(gaming, "golem-gaming-awake")
check("Gaming on: a game that fills the screen keeps the computer awake",
    awake ~= nil and times == 1 and gaming[awake]:find('idle_inhibit = "fullscreen"', 1, true) ~= nil
    and gaming[awake]:find("steam_app_", 1, true) ~= nil, awake and gaming[awake])
check("Gaming's rule comes after every rule Standard declares",
    awake ~= nil and (index_of(gaming, 'name = "move-hyprland-run"') or math.huge) < awake)

---- 4. the home as a machine has it: one generated entry ----
if arg[4] then
    local direct, deployed = run(arg[1], false), run(arg[4], false)
    local own = index_of(deployed, "config({ general = { gaps_in = 23 } })")
    check("the owner's user.lua, beside the entry, is loaded", own ~= nil)
    check("a file under standard/ beside the entry does not shadow Standard's module",
        index_of(deployed, "config({ general = { gaps_in = 24 } })") == nil)
    local same = own ~= nil and #deployed == #direct + 1
    if same then
        table.remove(deployed, own)
        for i = 1, #direct do
            if deployed[i] ~= direct[i] then same = false break end
        end
    end
    check("the generated entry loads this build's tree: every call, in order (" .. #direct .. " lines)", same,
        #deployed .. " lines through the entry")
    check("the owner's file comes after everything Standard declares, before the live settings",
        own ~= nil and (index_of(direct, 'name = "move-hyprland-run"') or math.huge) < own and own == #direct)
end

print(failed == 0 and "hypr-config: all good" or ("hypr-config: " .. failed .. " FAILED"))
os.exit(failed == 0 and 0 or 1)
