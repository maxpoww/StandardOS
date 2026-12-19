# Privacy and security

StandardOS does not watch you. There is no account to create, no advertising, and no telemetry: nothing about you, your files or how you use the computer is collected or sent anywhere. What happens on your computer stays on it.

## What does go on the internet

A computer has to reach the internet for some things. This is what StandardOS itself reaches it for:

| What | Why |
|---|---|
| StandardOS's updates | Golem downloads each new version from GitHub, and asks whether its prebuilt pieces exist |
| NixOS's packages | The pieces of the system and of the apps you install, from cache.nixos.org (also asked, before an update, to check that the internet works) |
| Icons of apps the box finds | When a search in the box finds an app to install whose picture is not on your computer, the box fetches its icon from Flathub's icon catalogue, or out of the app's package on cache.nixos.org, and keeps it. Those servers see which apps' icons are asked for, not what you typed |
| The time | The clock is set from the internet's time servers (pool.ntp.org) |
| The browser's updates | Seam asks Mozilla for new Firefox releases, every four hours |
| Firmware updates | Device firmware, from the Linux firmware service, once a day |
| The AI model (only if you ask for it) | Downloaded once from Hugging Face when you press Download in **Controls → AI**; the model itself has no network (see [Ask Golem](#guide-golem--ask-golem-ai-off-unless-you-turn-it-on)) |
| Ask Golem with Claude (only if you choose it) | Your question, what you hand it with the question (a selection, a session on the card), and what Golem's tools read to answer it go to Anthropic through your own Claude Code, while **Where it thinks** in **Controls → AI** says Claude |
| The browser's safety checks | Seam keeps Firefox's Safe Browsing (dangerous sites), certificate checks and the hotel Wi-Fi check, and uBlock Origin updates its block lists |
| The browser's video component (Widevine) | Seam downloads Google's Widevine module by itself, and keeps it up to date, the way Firefox does, so protected films and music (Netflix, Spotify, Disney+) can play. It is on as Seam comes. To turn it off, untick **Play DRM-controlled content** in Seam's settings: it stays off, and Seam no longer downloads the module |

None of these carries anything about you, except two: the icons, which tell the servers that hold them which apps a search found, and Ask Golem with Claude, which carries what you ask it and only while you choose it. The waves that spread updates over a week are worked out on your computer, not asked from anyone. Apps you install, and the websites you visit, are their own business; Seam blocks ads and trackers, and has Firefox's telemetry turned off.

## The lock screen and your password

- The lock screen is the first screen at every start, and it comes back after 5 minutes away (change that in **Controls → Lock screen**). <kbd>Super</kbd>+<kbd>L</kbd> locks at once.
- **What it shows:** the clock and the day; along the top, the readings of the top bar — the network, the battery, Bluetooth while something is connected — and the bell, lit when notifications came while you were away; what is playing, with buttons to go back, pause and skip; which apps wrote to you and how many times, never what they wrote; and **Sleep**, at the bottom right. Its background, and whether the music and the notifications show, are yours to choose in **Controls → Lock screen**.
- If the desktop ever has to restart by itself, it always comes back locked.
- Every sleep locks the screen first — closing the lid, the power key's pills, a nearly empty battery — even with **Keep awake** on. Waking up never shows your desktop.
- If the lock screen itself ever stops, a new one takes its place at once: the screen stays locked.
- While the screen is locked, only a keyboard or a mouse plugged in works. A memory stick, a network adapter or anything else waits until you plug it in again with the screen open.
- After ten wrong passwords the lock screen stops asking for ten minutes, and shows how long is left. Whoever is guessing gets nowhere faster by restarting the computer or switching to another screen: the count is the same everywhere and is kept.
- Your password also opens your **keyring**, where apps keep the passwords you save in them. It opens only after the lock screen accepted your password.
- Change your password in **Controls → Your account**.

## Administrator tasks

Changes to the system — installing an app from the terminal, editing the system's files — ask for your password (`sudo`). An app that needs the administrator for one task (a disk tool formatting a drive, for instance) asks in a small window of its own: your password, for that task only. Installing and removing apps from the dock does not need it: the system checks every request itself. The system's own folders can be read but not changed from Files.

## Encrypting your drive

At installation you can encrypt the whole drive (**Drive → Advanced → Full-Drive encryption**). Then nobody can read your files without the drive's password, even with the disk in their hands. There is no way to recover a forgotten drive password. See [Installing StandardOS](#guide-install).

## The boot menu's password

The boot menu has a password of its own, made at installation. You never need it to start the computer or an older version; it only protects *editing* the boot menu, which would otherwise let anyone at the keyboard get into the system without a password. `sudo boot-password` shows it.

## Wi-Fi and Bluetooth

- On each Wi-Fi network your computer uses a private address of its own, so it cannot be followed from one network to another (**Controls → Wi-Fi** → a network → **Private address**).
- Over Bluetooth, other devices can find your computer only for three minutes from the moment you open **Controls → Bluetooth** — or at any time, if you turn **Always visible** on there. Either way, a device that wants to pair is asked about here first.
- **Home networks.** Some apps only work when other devices can reach your computer: the phone link (KDE Connect), files shared across the room (LocalSend, Syncthing), a game streamed to the television (Steam, Sunshine). Their doors open only on a network you mark as home: **Controls → Wi-Fi** → your network → **Home network**. In a café or an airport they stay shut. For a cable, the switch is **Home network** on the cable's page, and then every cable counts as home.

## Apps and your camera and microphone

**Controls → Privacy** shows what is using your microphone or camera right now, and mutes the microphone with one click. Voice-to-text, dictation, the dictionary and the translator all work on your computer: nothing you say or write is sent anywhere. While two outputs play at once, StandardOS itself listens for a few seconds now and then to hear whether they play in step ([Two outputs at once](#guide-controls--two-outputs-at-once)): it compares, keeps nothing and sends nothing, never listens with the microphone muted, and is not listed there as an app.

## The browser

Seam has telemetry, studies, sponsored content and Firefox accounts turned off, and its AI chat and page summaries too; uBlock Origin blocks ads and trackers; saved passwords stay on your computer. Firefox's own crash reports are never sent.
