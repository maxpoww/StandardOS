# Files, logs and services

Where StandardOS keeps things, and where to look when you want to know what happened. Golem's own pieces keep the name **golem** — `/var/lib/golem`, `golem-autoupdate.service` — because they are its jobs; the tools you type have plain names.

## The machine

| Path | What |
|---|---|
| `/etc/nixos/flake.nix` | The machine's entry point (no inputs) |
| `/etc/nixos/configuration.nix` | This computer — yours to edit |
| `/etc/nixos/hardware-configuration.nix` | File systems, swap, kernel modules, as measured |
| `/etc/nixos/modules/*.nix` | Your own modules, imported automatically |
| `/etc/nixos/machine/facts.json` | The hardware facts the chooser reads (data) |
| `/etc/nixos/machine/install.json` | Profile and hostname from the installation |
| `/etc/nixos/machine/apps.list` | Apps installed from the dock (data) |
| `/etc/nixos/machine/modules.list` | App modules that are on (data). Yours, by hand, at the top: `module` or `module.program`. Under them, the block the dock's Modules page writes: `module:chosen` |
| `/etc/nixos/machine/questions.json`, `answers.list` | Post-install questions and their answers |
| `/etc/nixos/standard/` | Standard's files: root's editable checkout (`.golem-rev` = its commit) |

## Golem's state

| Path | What |
|---|---|
| `/var/lib/golem/golem.git` | The git data of `/etc/nixos/standard` |
| `/var/lib/golem/local-edits/<when>/` (and `latest`) | Your edits an update set aside |
| `/var/lib/golem/held-revisions` | Versions Golem went back from and will not take again |
| `/var/lib/golem/update-behind-since` | When this machine first saw a newer version (the wave's clock) |
| `/var/lib/golem/first-boot.pending` | Left by the installer until the first-boot build has run |
| `/var/lib/golem/first-boot.built` | That build finished: the system it made, and the one running then (`golem-setup-finished` reads it at the next start) |
| `/var/lib/golem/setup.handed-over`, `setup.deferred` | The first start's screen gave the machine to the desktop (for good / until there is internet) |
| `/var/lib/golem/setup/nix.log`, `setup.tries`, `setup.progress` | The first start's build: nix's log of the last try, how many tries, how far the bar got |
| `/run/golem-setup/` | The first start's screen while it runs: `state` (what it shows), `request` (what the person chose), `active` (holds the background jobs) |
| `/var/lib/golem/owner` | The last owner name activated (for renames) |
| `/var/lib/golem/secrets/` | The owner's password hash and the boot menu's password (root only) |
| `/var/lib/golem-notices/` | `update-ok`, `update-failed`, `rolled-back`, `battery-off` (a computer that cannot hibernate, turned off asleep on an empty battery): what the owner's notices read; `update-hold-until` (while updates are held) and `update-hold-until.window` (when the last hold's two weeks end) |
| `/var/lib/golem-diary/diary.jsonl` (and `diary.1.jsonl`) | Golem's diary, one JSON line a thing it did; root writes it, the owner may read it (`diary`, Controls → Golem) |
| `/run/golem-rebuild.lock` | The one rebuild lock: updates, dock installs and `rebuild` never run at once (root's alone) |
| `/run/golem-diary.lock` | The diary's writers take turns (root's alone) |
| `/run/golem-update-now` | "Skip the wave once" (Controls → Updates → Update now) |

## What each generation records

| Path | What |
|---|---|
| `/etc/golem/machine` | The machine folder this generation was built from |
| `/etc/golem/layout.json` | The layout, the profile, and the hardware leaves chosen, each with why |
| `/etc/golem/owner` | This system's owner |
| `/etc/golem/whats-new.json` | The release notes shown in Controls → Updates |
| `/etc/golem/lab-door` | Present only on the developers' lab machines |

## Your home

| Path | What |
|---|---|
| `~/.config/golem/settings.json` | Every choice made in Controls (live settings) |
| `~/.config/hypr/hyprland.lua` | A link to Standard's Hyprland configuration |
| `~/.config/hypr/user.lua` | Your own Hyprland configuration, loaded last |
| `~/.config/waverunner/packages.list` | The dock's install requests (data, read by a root helper) |
| `~/.config/waverunner/apply-status.json` | How the last install request ended |
| `~/.config/waverunner/modules.list` | The modules switched on in the dock (data, read by the same root helper) |
| `$XDG_RUNTIME_DIR/standard/busy` | Touched while a game or a film fills the screen: the system's updates wait (three days at most) |
| `$XDG_RUNTIME_DIR/standard/boost.json` | While a game has the boost: what is to be put back if the dock ends meanwhile |
| `~/.config/webapps.list` | The web apps catalogue the box offers |
| `~/.local/share/seam/` | The browser's profile |
| `~/.local/share/golem/versions/` | Originals of pictures you edited in Quick Look |
| `~/.local/state/golem/` | The desktop's working state: generated theme files, screens, notices already shown… |
| `*.before-golem` | Files the desktop's configuration had to move aside |

## Logs

| To see | Run |
|---|---|
| Last night's update | `journalctl -u golem-autoupdate --since yesterday` |
| An "Update now" | `journalctl -u golem-update-now -u golem-autoupdate` (Update now starts `golem-update-now.service`, which marks `/run/golem-update-now` and starts `golem-autoupdate`) |
| The first-boot build | `journalctl -u golem-setup -u golem-setup-build` (the screen), `journalctl -u golem-first-boot` (in the background) |
| A dock install | `journalctl -u waverunner-apply` |
| A rollback | `journalctl -u golem-rollback -u golem-go-back` |
| The dock itself | `journalctl --user -u waverunner` |
| The browser's updates | `journalctl -u seam-update` |
| The installation | `sudo ls /var/log/golem-install/` |
| An account rename | `journalctl -b \| grep golem-owner` |

## System services

| Unit | What it does |
|---|---|
| `golem-autoupdate.service` / `.timer` | The nightly update (`update --nightly`) |
| `golem-update-now.service` | One update that skips the wave |
| `golem-setup.service`, `golem-setup-build.service` | The first start's screen and its build (the medium's systems only) |
| `golem-setup-finished.service` | At the start after it: the diary's line, or the trial gone back |
| `golem-first-boot.service` / `.timer` | The first build in the background: after the screen hands over (no timer then), or where there is no screen |
| `waverunner-apply.path` / `.service` | Dock installs → `machine/apps.list` → rebuild |
| `golem-postinstall-apply.path` / `.service` | Post-install answers → `machine/answers.list` → rebuild |
| `golem-rollback.service` | The crash-loop rollback |
| `golem-go-back.service` | Controls → Updates → Go back |
| `golem-clean-system.service` | Controls → Storage → Clean up: keeps two system versions, collects garbage, trims the journal to 7 days |
| `golem-store-check.service` / `.timer` | Weekly check and repair of the Nix store |
| `nix-gc.service` | Daily garbage collection, when you are not busy |
| `seam-update.service` / `.timer` | The browser's security updates |
| `golem-power-key.service` | The power key → the top bar's power pills |
| `golem-printers.service` | The default printer, and the list the desktop shows |
| `golem-prochot.service`, `golem-gpu-floor.service` | Processor and graphics speed fixes for some laptops on the charger |
| `sshguard.service` | Blocks addresses that keep failing to log in over SSH (only where SSH was turned on) |

User services (`journalctl --user -u <unit>`): `waverunner` (the dock and the whole shell), `golem-update-notice`, `golem-rollback-notice`, `golem-return-notice` (the desktop came back on its own), `golem-disk-care` (daily: Bin items older than 30 days, stale build caches), `golem-disk-warn` (every 30 minutes: the disk is almost full), `golem-printer-notice`, `golem-home-heal`, `golem-bus-guard`, `golem-autobrightness`, `golem-caffeine`, `golem-user-dirs`, `golem-postinstall-ask`.
