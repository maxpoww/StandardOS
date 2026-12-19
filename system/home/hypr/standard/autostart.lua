local M = require("standard.lib").machine

---- AUTOSTART ----
hl.on("hyprland.start", function()
-- The lock screen first: it is the login (home/idle.nix, lock). Until it has
-- locked, the login's keymap (binds/shell.lua): no key of the desktop works.
-- `lock --login` gives the keys back; and if it never could (killed), they
-- come back after a minute here — a locked session ignores them anyway.
hl.dispatch(hl.dsp.submap("login"))
hl.exec_cmd("lock --login")
-- A last-resort screen masks the dock for its boot (desktop/crash-recovery.nix);
-- a normal start after it without a restart takes the mask away and starts it.
hl.exec_cmd("sh -c '[ \"$(systemctl --user is-enabled waverunner.service 2>/dev/null)\" = masked-runtime ] && systemctl --user unmask --runtime waverunner.service && systemctl --user start waverunner.service'")
hl.timer(function()
    if hl.get_current_submap() == "login" then
        hl.dispatch(hl.dsp.submap("reset"))
    end
    -- (And the boot bar, misc.lua, if no lock screen ever came.)
    hl.config({ misc = { golem_boot_bar = false } })
end, { timeout = 60000, type = "oneshot" })
-- The overview plugin: an install loads the one this system was built with,
-- the dev box its live build (machine.plugin).
if M.plugin then
    hl.exec_cmd("hyprctl plugin load " .. M.plugin)
end
hl.exec_cmd("hyprctl setcursor phinger-cursors-light 24")
-- The dock is a systemd user service (programs.waverunner); only the dev box
-- starts its live checkout from here (machine.dock).
if M.dock then
    hl.exec_cmd(M.dock)
end
-- The wallpaper is a placeholder until it is designed (Max, 2026-09-30: "for
-- now keep it quiet"). awww-daemon aborts (a Rust panic) the instant the
-- compositor goes away, so every session that ended by itself left a core
-- dump and an error in the journal. Core limit 1 is the kernel's "do not dump"
-- value for a piped handler: no core, no coredumpctl entry, no error line
-- (limit 0 still records the crash; measured).
-- It starts EMPTY (`--no-cache`: not with the last picture it showed, which
-- came up at every start before the owner's own — Max, 2026-10-13: "cuando
-- recargás aparece el fondo viejo"). Until the dock puts the chosen
-- wallpaper up (controls.rs `reassert`), and whenever none can be shown,
-- the screen is the compositor's bare grey (misc.background_color, standard/misc.lua).
-- waypaper is gone: the wallpaper is chosen in the dock's own box.
hl.exec_cmd("prlimit --core=1 awww-daemon --no-cache")
-- Bluetooth starts nothing here. BlueZ powers the radio at boot
-- (desktop/bluetooth.nix: powerOnBoot, AutoEnable), and the dock reconnects
-- the headphones and speakers that were connected when you left
-- (launcher bt_reach.rs). This used to dial EVERY trusted device at each
-- login — phones and computers included — and power the radio on over an
-- owner who had turned it off (the study "Bluetooth in Standard", 2026-11-28).
end)
