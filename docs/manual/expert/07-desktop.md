# The desktop inside

The desktop is four programs working together: **Hyprland**, the compositor that draws the windows; the **dock** (*waverunner*), which draws the dock, the top bar, the boxes, Files and the desktop icons; the **overview plugin** (*waveview*), which draws the overview, the spread and the windows' title bars; and **Seam**, the browser. This page explains how they are put together and where you can change them.

## Hyprland, Standard's build

StandardOS runs Hyprland 0.55.4 configured in **Lua**, with 30 patches of its own. They fix crashes upstream has not fixed yet and add behaviour the desktop needs, for example:

- a crash restarts the normal desktop (never Hyprland's "safe mode"); two quick crashes start the rollback;
- the boot bar stays on the screen until the lock screen is drawn, and the pointer is hidden until you move it;
- a drag held over a window for 650 ms raises it; drags never raise the windows they pass over;
- a new tile splits beside the window under the pointer, on that window's own screen;
- each screen keeps its own focused look; a workspace swipe stays on its own screen's desks;
- floating windows stay on their screen across unplugging and plugging back in.

The overview plugin is compiled against this same patched Hyprland.

## The configuration, as Lua

Standard's configuration is a folder of Lua modules, the same on every computer, plus one generated file of this machine's facts. A build copies them into the store; your home holds a single link, `~/.config/hypr/hyprland.lua`, that points at it. A rebuild replaces that link, and Hyprland reloads once into the whole new configuration.

The order is the contract — what loads later wins:

1. **Standard's modules**: monitors, layers, autostart, environment, compat, gestures, look, animations, layout, misc, input, the key bindings, screens, rules, effects.
2. **The app modules' Lua**, for the modules that are on (for example, Gaming keeps the screen awake while a game is fullscreen).
3. **This machine's own Lua**, from the home option `standard.home.hyprlandExtra`.
4. **Your own Lua**: `~/.config/hypr/user.lua`. Saving it reloads (a brand-new file is picked up at the next `hyprctl reload`); a mistake is shown as a configuration error and stops nothing else.
5. **Your live settings**: `~/.config/golem/settings.lua`, written by the dock from Controls.

```lua
-- ~/.config/hypr/user.lua — examples
hl.bind("SUPER + B", hl.dsp.exec_cmd("seam"))       -- a key of your own

hl.window_rule({                                     -- the calculator always floats
    name  = "my-calculator-floats",                  -- every rule needs a name of its own
    match = { class = "^(org.gnome.Calculator)$" },
    float = true,
})
```

### This machine's facts

`standard/machine.lua` is generated at each build from the system's options: the keyboard, the panel's density (which sets the laptop screen's scale: 2.0 from 280 dpi, 1.6 from 210, 1.25 from 170), whether Bluetooth exists, the effects tier, the active app modules. It is never edited by hand.

### Screens and desks

The workspaces ("desks") are one grid for every screen: no workspace rule binds a desk to a screen. Desks 1–9 are the overview's first page, 10–18 the second, down to six pages (54 desks); a page appears when the last one fills. Each screen shows any one desk, and a screen plugged in takes the first free one. <kbd>Super</kbd>+<kbd>1</kbd>…<kbd>9</kbd> count within the page of the desk on show (`standard/screens.lua`). Until December 2026 each screen had a block of 18 of its own; windows left on a desk of an old block are moved into the grid once, at the first start after the update.

## The session

- **Login.** greetd starts your desktop once per boot with no password, and the first thing the desktop runs is `lock --login`: the lock screen *is* the login. Your password opens the desktop and the keyring together (GNOME Keyring, unlocked only after hyprlock accepted the password). Turning off **Controls → Lock screen → Ask the password when the computer starts** opens the desktop at once at the start; a desktop that restarts by itself is locked anyway.
- **No log out.** There is no "log out" on StandardOS: you lock, sleep, hibernate, restart or power off. If the desktop ends without being asked to, the session keeper starts it again at once, locked. A desktop that keeps failing to start stops after a few tries and says so on the text login.
- **Idle.** After 5 minutes the screen locks, after 6 it turns off, after 15 the computer sleeps — but sleep waits while an update, an app install or the first-boot build is running. `caffeine on` holds all three.
- **Sleep always locks.** Every sleep — the lid, the power pills, a nearly empty battery, `systemctl suspend` — locks the screen first, and the computer goes to sleep only once the lock screen is up (`hypridle`, `inhibit_sleep = 3`), so waking never shows the desktop. Under caffeine too.
- **Lid and power key.** Closing the lid sleeps, then hibernates after two hours. A short press of the power key shows the power pills (hibernate, sleep, restart); a long press powers off.

## The dock (waverunner)

The dock is a single program, `waverunner`, running as your user service (`systemctl --user status waverunner`). It draws the dock, the top bar and its pills, the boxes, Controls, the card, Files, the desktop's icons, the notifications and the capture tool, all on the GPU.

| What | Where |
|---|---|
| Its configuration (written by the system) | `~/.config/waverunner/config.toml` |
| Its log | `journalctl --user -u waverunner` |
| Your apps installed from it | requested in `~/.config/waverunner/packages.list`, recorded in `/etc/nixos/machine/apps.list` |
| Talking to it from a script | `waverunner-ctl` (see [Commands](#expert-commands--waverunner-ctl)) |

On weak computers (light effects, or less than 6 GB of memory) the system builds the dock with smaller icon tiles, a quarter of the memory per icon; with light effects the dock is solid, since nothing blurs behind it.

### AirPods, inside

AirPods speak Apple's accessory protocol, AAP, on a Bluetooth L2CAP channel of its own (PSM `0x1001`, sequenced packets) beside the music and the calls. The dock opens one to each Apple headset (vendor `004C` in BlueZ's `Modalias`) that BlueZ reports as connected, as your user (no root, no service), and never to one that is not: a connect to a device that is away would page it and pull it from your phone. It waits 2 s after the link comes (out of the way of the music link's own setup), tries again after 2, 3, 5, 8 and 13 s while the device stays connected, and waits 6 s after a channel that broke, long enough for BlueZ to say the device left. Closing the channel never disconnects the device. The thread sleeps until the AirPods say something or you change something: nothing at rest.

| Packet (opcode) | What it is |
|---|---|
| handshake, `0x4d` host features, `0x0f` notifications | sent at the start; nothing answers before the handshake |
| `0x04` | battery: each bud and the case, level and charging; the bud named first carries the link |
| `0x06` | where each bud is: in an ear, out, in the case |
| `0x09` | a setting, both ways: `0x0d` noise control (1 off, 2 cancelling, 3 transparency, 4 adaptive), `0x28` conversation awareness, `0x26` personalized volume, `0x1b` noise cancelling with one AirPod, `0x2e` Adaptive's strength (0–100) |
| `0x4b` | conversation awareness's level while you speak (1–2 speaking … 8–9 normal) |
| `0x1d` | name and firmware (the serial numbers in it are never kept) |

The AirPods apply every setting they are sent but echo only the noise control mode, so a setting sent is taken as done and anything they say later wins; they report everything again when a new channel opens. Don't open a second channel to them while the dock holds one: on 29 November one seemed to make the link drop. THE EARS MOVE THE SOUND. With the case's lid open the AirPods stay connected, so before this the sound went on into the case until the lid closed (about 5 s in a test). The ear report (`0x06`) says it at once: both buds in the case → the dock moves the default output with `wpctl set-default` to where WirePlumber would send it if the AirPods left — the newest entry of its history (`~/.local/state/wireplumber/default-nodes`, `default.configured.audio.sink.N`) that exists now, never the AirPods or `golem_both`, else the computer's speakers; a bud in an ear again, while that output is still the default, sets the AirPods back. Out of the ears but not in the case moves nothing. Measured 29 November: the second bud in the case at 21:55:21.555, the sound on the speakers in tens of milliseconds, the lid closed 5 s later.

PAUSE WHILE SWITCHING (`switch_pause.rs`): around a switch the dock makes — the ears' and an output picked in the gear box or the playing box — the MPRIS players that are *Playing* (asked with `busctl --user`) are paused, the output changed, and played again 500 ms after the new one is the default; the log says `switch: <why>: moved in N ms, M player(s) paused and played again`. Switches WirePlumber makes by itself (a device connecting or dropping) are not paused: when a device drops, the sound is already cut by the time anyone knows. **Controls → Bluetooth → Pause while switching** turns it off (`switch_pause_off` in the dock's settings).

Conversation awareness's lowering is done by the dock with `wpctl` on the default output, and only while that output is these AirPods (`bluez_output.<address>`): 25 % of the volume while you speak, rising back in steps, then the exact volume it had, which is also put back if the channel ends meanwhile.

The log (`journalctl --user -u waverunner`) says `channel open`, each value the AirPods report (once), the first battery report and each setting sent. `waverunner-ctl debug-gear pods <hex id> <value>` sends one setting as the page would (`debug-gear pods 0d 3` = Transparency). The protocol's facts come from the LibrePods project's notes; the code is Standard's own (`crates/daemon/src/airpods.rs`).

### Installing an app, inside

When you install an app from the dock, nothing runs as root in your session. The dock writes the app's name to `~/.config/waverunner/packages.list`; a root service watching that file (`waverunner-apply`) reads it as plain data, accepts only valid package names, builds the new system in a copy only root can read, switches to it, and only then records the app in `/etc/nixos/machine/apps.list`. A failed download is retried (up to six times); a failure ends in a notice, *"Golem couldn't install the app"*, with the reason.

## The overview (waveview)

The plugin is loaded into Hyprland at the start of the session. It draws:

- **the overview** (<kbd>Super</kbd>+<kbd>R</kbd>): the desks as pages of a 3 × 3 grid, the same for every screen; a digit jumps to a desk, <kbd>Esc</kbd> closes;
- **the spread**: every window of the desk side by side;
- **the windows' title bars**, with their buttons;
- **minimizing** a window to the dock.

## Seam

Seam is Mozilla's own Firefox build at a pinned version, with Standard's settings (telemetry, studies, sponsored content, accounts and AI features off; uBlock Origin on), its colours and its title bar. Its profile is `~/.local/share/seam`. Web apps are Firefox web-app windows of the same browser, so you sign in once. It updates itself to each Mozilla release between versions of Standard (see [Updates in depth](#expert-updates)).
