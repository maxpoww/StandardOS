# Security

StandardOS is a computer for one owner. Its security model is short: **nothing a program running as you can do may silently become root**, nothing about you leaves the computer, and every protection is checked by a test, not just promised.

## No telemetry

There is no telemetry, no crash reporting, no usage statistics and no account. The update waves are computed from the local `machine-id`; notices are local files. The network calls StandardOS makes are listed in [Privacy and security](#guide-privacy). By itself: the update (`git fetch` from GitHub, the release cache), NixOS's binary cache, the icons of apps a search in the box finds (Flathub's icon catalogue, or the app's package on cache.nixos.org), the clock, firmware metadata (fwupd, daily), the browser's update check (Mozilla), its safety checks (Safe Browsing, certificate checks, the captive-portal check, uBlock Origin's lists) and, while protected video is on (as it comes; Seam's settings turn it off for good), its Widevine module (Google). Only when you ask for them: the AI model's download (Hugging Face) and Ask Golem with Claude (Anthropic). That table leaves out one more, off as it comes: a machine that turns on `standard.home.linkPreviews` asks the pages of links you copy for a title and a picture (see [Copied links](#guide-card--copied-links) and [Home options](#expert-configuration--home-options)).

StandardOS is free software under the GPL-3.0-or-later, so that nobody can take it, add telemetry or ads, and ship it closed.

## One door to root

The system is built only from root-owned files in `/etc/nixos`. The owner's account has no way to change what root builds, except through **data** that root checks:

| You do | Your account writes | A root helper |
|---|---|---|
| Install or remove an app in the dock | `~/.config/waverunner/packages.list` | Looks up every name, writes `/etc/nixos/machine/apps.list`, builds in a root-only copy first |
| Answer a post-install question | `~/.config/golem/postinstall-answers.json` | Checks the answer against `questions.json`, writes `machine/answers.list` |

The `.list` files are read by the build as text, one name per line, each one looked up — never imported as code. Everything else in `/etc/nixos` needs `sudo`.

## Accounts and sudo

- **root has no password.** Administration goes through `sudo`, for members of `wheel` only (`execWheelOnly`), with a password, never `NOPASSWD`. A password stays valid for 15 minutes.
- **The owner's password hash never enters the Nix store**: the system reads it from `/var/lib/golem/secrets/owner-password-hash`, which mirrors `/etc/shadow`. A `hashedPassword` left in a machine file triggers a build warning.
- **The owner's groups:** `wheel`, `networkmanager`, `video`, `uinput`, `adbusers`, `lp`, `scanner` — and `kvm` or `dialout` only when a module's program needs them. Not `input`, which would let any program read every keyboard.
- **Polkit** lets the owner *start* (only start) a few services without a password: the update, Update now, Go back, the rollback, Clean up, and `fstrim`.
- **An app that asks for the administrator** (through polkit: `pkexec`, a disk tool, a printer's set-up) gets a password window from the desktop's own agent (`hyprpolkitagent`, a service of the session). The password is the owner's, asked for that one task. `pkexec` stays available as a set-user-ID program on NixOS 26.11 too, where it is no longer installed by default (`security.polkit.enablePkexecWrapper`): apps written for it would otherwise fail without a word.

## The network

- The firewall is on. Open by default: mDNS (UDP 5353), so network printers and scanners are found. The ports of apps that other devices must reach (KDE Connect, LocalSend, Syncthing, a game streamed by Steam or Sunshine) open only on a network marked as home (**Controls → Wi-Fi** → the network → **Home network**), and only where the module that needs them is installed (`standard.homePorts`); anywhere else they stay shut. Sharing your connection opens DNS and DHCP only where it is shared: on wireless interfaces for the hotspot, on the Bluetooth link for Bluetooth sharing.
- Wi-Fi uses a private address per network (`wifi.macAddress = "stable"`): the same on each return to a network, different from one network to the next.
- **SSH** is off: nothing listens on port 22. To let yourself in from another computer, add to `configuration.nix`:

```nix
services.openssh.enable = true;
users.users."ana".openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA… ana@other-computer" ];   # your account, your key
```

  Turned on, it takes keys only (password and keyboard-interactive login stay off), its port opens in the firewall, and `sshguard` blocks addresses that keep trying.

## The kernel

Standard sets `kernel.dmesg_restrict`, `kernel.kexec_load_disabled`, `net.core.bpf_jit_harden = 2`, `dev.tty.ldisc_autoload = 0`, `fs.protected_fifos = 2`, `fs.protected_regular = 2`, `vm.unprivileged_userfaultfd = 0`, reverse-path filtering, SYN cookies, no ICMP redirects or source routing, and the kernel parameters `slab_nomerge` and `page_alloc.shuffle=1`. Rarely used network protocols and old file systems (DCCP, SCTP, RDS, TIPC, AX.25, cramfs, HFS…) are blacklisted. `/tmp` is emptied at every start.

Deliberately not done, because they break debugging tools or apps people use: `ptrace_scope`, disabling core dumps, a kernel lockdown beyond the above.

## Start-up and disk

- **The boot menu** starts any entry without a password, but editing an entry or opening GRUB's command line asks for one (user `golem`, 16 random letters made at the first bootloader install, stored root-only). `sudo boot-password` shows it.
- **Disk encryption** (LUKS2, UEFI only) is an installer option, off by default. See [Installation in depth](#expert-install--encryption).
- **The lock screen is the login**: the desktop starts behind it, and the keyring opens only with the password the lock screen accepted. A desktop that restarts by itself always comes back locked. Until the lock screen is up, no keyboard shortcut of the desktop works.
- **Ten wrong passwords** within fifteen minutes and the password is not asked for ten minutes (`pam_faillock`). It is one count for every place a password can be typed — the lock screen, the text login on another console (<kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>F2</kbd>…), the greeter — and it survives a restart (`/var/lib/faillock`). During those minutes the lock screen shows a countdown instead of its field. The right password clears the count. To clear it by hand: `sudo faillock --dir /var/lib/faillock --user <you> --reset`.
- **USB while locked**: a keyboard, a mouse or a hub plugged in works at once (you can always type your password); anything else — a stick, a network adapter, a phone — is not connected, and does not connect by itself after you unlock: a notification says so, and plugging it in again connects it. What was plugged in before the lock stays, and comes back if it reconnects as the computer wakes up. (`desktop/usb-lock.nix`: the session's `LockedHint`, the kernel's `authorized_default`, a udev rule. Not covered: Thunderbolt/USB4.)
- **Unlock with your phone** (off unless you turn it on, a phone at a time, in **Controls → Lock screen**): a phone paired in KDE Connect gets an "Unlock this computer" command. It opens the lock screen only once your password has been typed since the computer started — and a hibernation counts as a start: after one, the password first (a fingerprint too). While it is on, your unlocked phone is a key to this computer.
- **The lock screen cannot be left frozen**: if it stops, a new one takes over at once, and the screen shows black — never the desktop — in between (Standard's Hyprland patch `session-relock-hidden`). Every sleep waits for the lock screen before the computer sleeps, under `caffeine` too (up to 15 seconds; the lock before a sleep takes no picture of the desktop, so it comes up sooner).

## Updates you can trust

- Installed machines follow `stable`, which moves only after every class of Standard machine has been built and the desktop has started in a virtual machine.
- Prebuilt pieces are accepted only with the cache's signature or NixOS's.
- Seam's updates are taken from Mozilla only when Mozilla's `SHA256SUMS` carries a valid signature from Mozilla's release key, whose fingerprint is pinned: `14F2 6682 D091 6CDD 81E3 7B6D 61B7 B526 D98F 0353`.

## Reporting a weakness

If you find a security problem in StandardOS, please do not post its details in a public issue. On the project's page on GitHub, open **Security → Report a vulnerability**: only the maintainers see what you send, so it can be fixed for everyone first.
