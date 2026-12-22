-- standard/binds/keys.lua: the keyboard's own keys: power, volume, brightness,
-- the keyboard's light, airplane mode, the player, Print Screen.
local ctl = require("standard.lib").ctl

-- The control keys below all carry `submap_universal = true`: they keep working
-- inside any submap, which is what keeps volume/brightness/media alive while
-- Standard's STAGE mode has taken every other bind away (see the "stage" submap).
-- The power key (Max, 2026-11-03): a SHORT press brings the banner's power
-- pills right of the gear (hibernate, and sleep and restart behind it on
-- hover); a LONG one is logind's and powers off (desktop/idle.nix). Sent when
-- the key is let go, so a long press never shows the pills on its way out.
-- Not while locked: the lock screen covers the banner.
hl.bind("XF86PowerOff", hl.dsp.exec_cmd(ctl .. " power"), { release = true, submap_universal = true })

-- Laptop multimedia keys for volume and LCD brightness. Each key runs its own
-- tool, then tells the dock, whose gear says the new level for a moment
-- ("Volume 45%", the level filling the pill; Max, 2026-11-30 — the dock's
-- `moments.rs`). A dock that does not answer changes nothing: the tool ran.
local function then_say(cmd, what)
    return "sh -c '" .. cmd .. "; " .. ctl .. " level " .. what .. "'"
end
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(then_say("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+", "volume")), { locked = true, repeating = true, submap_universal = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(then_say("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", "volume")),      { locked = true, repeating = true, submap_universal = true })
-- No `repeating` on these two: they are TOGGLES, not steps. Key repeat would
-- flip mute on and off at repeat rate while the key is held, so the state you
-- land on is whatever the last repeat happened to set. One press, one flip.
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd(then_say("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", "volume")),   { locked = true, submap_universal = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd(then_say("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", "mic")),    { locked = true, submap_universal = true })
-- brightness picks the backlight driving the CONNECTED panel (adapts to the
-- hybrid-GPU mux) — no hardcoded intel_backlight/nvidia_0. See system/golem-brightness.nix.
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd(then_say("brightness set 5%+", "brightness")),  { locked = true, repeating = true, submap_universal = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd(then_say("brightness set 5%-", "brightness")),  { locked = true, repeating = true, submap_universal = true })

-- Keyboard backlight (MacBook, ThinkPad, most laptops with a lit keyboard). The
-- device is matched by its kernel role, not a name: smc::kbd_backlight on a
-- Mac, tpacpi::kbd_backlight on a ThinkPad, and the same glob covers the rest.
-- Writable by the `video` group, the owner's (golem-brightness.nix: our rule
-- after brightnessctl's, which gives it to `input`, a group the owner left). Before this, the keys did nothing and the light
-- stayed off (macbook, 2026-09-29).
hl.bind("XF86KbdBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -d '*::kbd_backlight' set 10%+"), { locked = true, repeating = true, submap_universal = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("brightnessctl -d '*::kbd_backlight' set 10%-"), { locked = true, repeating = true, submap_universal = true })

-- The airplane key (XF86RFKill; until 2026-12-19 nothing bound it): Wi-Fi and
-- Bluetooth off, and back — through the dock's own Airplane mode switch when
-- the dock answers (`waverunner-ctl airplane on|off`: the switch lights, its
-- Wi-Fi and Bluetooth pages follow), else with the dock's own tools. The
-- Wi-Fi key some keyboards have instead (XF86WLAN; until 2026-12-22 nothing
-- bound it): Wi-Fi alone, off and back. Where the kernel or the firmware
-- already switches the radios for the key, `airplane-key` sees it and adds
-- nothing (only the dock's switch is told): never a second toggle
-- (home/airplane-key.sh). Toggles: no `repeating`.
hl.bind("XF86RFKill", hl.dsp.exec_cmd("airplane-key"), { locked = true, submap_universal = true })
hl.bind("XF86WLAN", hl.dsp.exec_cmd("airplane-key wifi"), { locked = true, submap_universal = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, submap_universal = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, submap_universal = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })

-- PrtSc (Max, 2026-11-16): the screen is taken the moment the key goes
-- down and shown on the card's pill; a click there cuts it to a region or a
-- window, left alone it is kept whole. HELD a second and a half it records
-- the screen instead, and a tap stops a recording. The dock does all of it
-- (capture.rs) and has to know both ends of the press. A dock that does not
-- answer, or one from before this: a plain shot of the screen.
-- Shift: the whole screen, and Alt: the window, at once and with a
-- notification (screenshot, system/home/screenshot.nix).
hl.bind("Print", hl.dsp.exec_cmd("sh -c '" .. ctl .. " capture press || screenshot screen'"), { submap_universal = true })
hl.bind("Print", hl.dsp.exec_cmd(ctl .. " capture release"), { release = true, submap_universal = true })
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("screenshot screen"), { submap_universal = true })
hl.bind("ALT + Print", hl.dsp.exec_cmd("screenshot window"), { submap_universal = true })
-- Ctrl + Print records the screen the keyboard is on (plan F3.3): the first
-- press starts, the next stops and keeps the film in Videos/Screencasts.
-- While it runs it has a pill of its own beside the card's, whose Stop
-- stops it too (the dock's card moments, 2026-12-10).
hl.bind("CTRL + Print", hl.dsp.exec_cmd(ctl .. " record"), { submap_universal = true })
