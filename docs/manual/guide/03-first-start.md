# The first start

If the computer had the internet during the installation, the installer already built your computer's own system: the first start opens on the lock screen, with your account, your language and your time zone, and an encrypted drive asks its password once.

Otherwise, the first time StandardOS starts, it finishes installing itself before the desktop opens. A screen like the installer's, white on black, says **Finishing the installation**: StandardOS builds your computer's own system and then restarts by itself. After that restart the lock screen greets you, and the desktop is yours from the first moment: your account's name, the computer's name, your language, your keyboard, your time zone.

## Finishing the installation

The screen shows four steps, **connection**, **download**, **building** and **done**, and a bar that never goes back. It usually takes 5 to 30 minutes. Do not turn the computer off; when it is done it says *Done. Restarting…* and restarts by itself.

- **The internet.** It needs the internet once. With a network cable, plugging it in is enough. For Wi-Fi, the screen lists the networks it finds: type a few letters of yours, or move with the arrow keys, press <kbd>Enter</kbd>, and type its password. If it finds no Wi-Fi, connect a cable, or your phone by USB with its internet sharing on (*USB tethering* or *Share internet*). The network you chose is kept for later.
- **No internet at all.** After two minutes the screen offers <kbd>Esc</kbd>: *Use the computer now — it finishes the next time there is internet*. Press it to go to the desktop. The setup then finishes in the background the next time the computer is online, and **Controls → Updates** asks you to restart once.
- **The battery.** On the battery, the screen asks you to plug the charger in. At 7 % the building waits for the charger; at 5 % the computer turns itself off cleanly. Nothing is lost.
- **The lid.** On the charger, closing the lid does not stop it. On the battery, the computer sleeps and goes on when you open it.
- **A power cut, or the computer turned off.** At the next start the screen comes back, says *Continuing where it left off*, and goes on from there.
- **A wrong clock.** If the computer's clock is far behind (an old laptop with a flat clock battery), the screen says *Setting the clock* and sets it.
- **The USB stick still in.** At the end the screen asks you to remove it, and restarts once it is out.
- **An encrypted drive.** The drive's password is asked once more at the restart; the screen says so before it restarts.

If the newest version of StandardOS cannot be downloaded, the screen builds the version you installed, and the nightly update brings the newest later. If even that cannot be built (it is rare), the screen says *It could not finish installing now. It finishes by itself later.* and opens the desktop; restart once when **Controls → Updates** says *Restart to finish updating*.

## Your first hour

Do these steps in order the first time you use StandardOS. You need the password you chose during the installation.

1. **Let it finish installing.** If the screen asks for a network, connect a cable or choose your Wi-Fi. See [Finishing the installation](#guide-first-start--finishing-the-installation).
2. **Unlock.** Start typing your password, and press <kbd>Enter</kbd>. See [The lock screen is the door](#guide-first-start--the-lock-screen-is-the-door).
3. **Open an app.** Tap <kbd>Super</kbd> alone to open the box, type a few letters of the app's name, and press <kbd>Enter</kbd>. <kbd>Super</kbd> is the key with the Windows logo, or the command key (⌘) on a Mac keyboard.
4. **Pin your apps.** The dock at the bottom starts with three tiles: **Apps**, **Recycle Bin** and **Control panel**. Drag the apps you use onto it to keep them there; drag one off to take it away.
5. **Install what you need.** Tap <kbd>Super</kbd>, type the app's name or what it does, and drag it from the **Install** row to your apps. See [Installing apps](#guide-apps).
6. **Choose how windows behave.** New windows share the screen side by side. To move and size them yourself, as on Windows or a Mac, click the gear at the left end of the top bar, then turn on **Floating windows**. See [Windows and desks](#guide-windows).
7. **Bring your files back.** Plug in the USB drive that holds them, open Files with <kbd>Super</kbd>+<kbd>F</kbd>, and click the drive in the sidebar. Select your files, click **Copy**, go to **Documents**, **Pictures**, **Music** or **Videos**, and click **Copy here**. See [Files and the desktop](#guide-files).
8. **Learn five keys.** <kbd>Super</kbd>, tapped alone, opens the box. <kbd>Super</kbd> and <kbd>Ctrl</kbd>, tapped together, open Controls. <kbd>Super</kbd>+<kbd>L</kbd> locks the screen. <kbd>Print</kbd> takes a screenshot. <kbd>Super</kbd>+<kbd>.</kbd> shows what you copied.

Any setting can also be found by its name: press <kbd>Super</kbd>+<kbd>H</kbd>, type it (*wifi*, *wallpaper*, *language*…) and press <kbd>Enter</kbd>. If an update ever gives you trouble later, you can go back to the version before: see [Going back a version](#guide-updates--going-back-a-version).

## The lock screen is the door

Every time the computer starts, the first screen is the lock screen: the clock, the day, and what is playing. Press any key or click, and your picture and the password field come up — or just start typing the password you chose during the installation, and press <kbd>Enter</kbd>. The same password also opens your *keyring*, where apps keep your saved passwords — you will not be asked twice.

## What happens while it finishes installing

While the screen is up, Golem:

1. connects, or waits for you to connect,
2. downloads what your computer needs of the newest version of StandardOS,
3. builds your computer's own system — with its exact drivers, its name, your account's name, your language and your time zone,
4. restarts into it.

Nothing else runs meanwhile: no desktop, no update, no cleaning. When your own system has started, Golem's diary (**Controls → Golem**) says *Finished setting up this computer*.

!!! note "A question about graphics"
    On a few laptops with two graphics cards, the second card does not wake up properly during the installation. Then a small window asks you once whether to keep it available (it uses a little more power) or to turn it off (it saves battery, but that card cannot be used). If you are unsure, keep it available.

## The screen at a glance

| | Where | What it is |
|---|---|---|
| **The top bar** | The top edge | The open window's name, the clock, and small round buttons ("pills") for the gear (quick settings), notifications, and whatever is happening now. See [The top bar](#guide-top-bar). |
| **The dock** | The bottom edge | Your apps. It stays out of your way when a window covers its place, and comes back when you touch the bottom edge with the pointer. See [Apps and the dock](#guide-dock). |
| **The box** | A tap of <kbd>Super</kbd> | Every app, a search, your files and the settings, in one place. |
| **The desktop** | Behind the windows | The files of your `Desktop` folder. A click on the bare background hides or shows them. |

To choose a wallpaper, put pictures in your **Pictures → Wallpapers** folder, then open **Controls → Wallpaper**. Until you choose one, the background is a picture of your palette's colours: Morandi, as it comes.

## Turning off, sleeping, restarting

There is no "log out" in StandardOS: you lock, sleep, hibernate, restart or turn off.

- **Lock:** <kbd>Super</kbd>+<kbd>L</kbd>.
- **Sleep, hibernate or restart:** press the power key briefly: a round **Hibernate** pill appears at the top, and **Sleep** and **Restart** come out of it when the pointer reaches it. Click one. The gear's box has them too, at the bottom.
- **Turn off:** hold the power key for about five seconds.
- **Close the laptop's lid, or choose Sleep:** it sleeps, and after two hours asleep it hibernates, so the battery is never drained with your work in memory.

Hibernating saves everything you have open to the disk and turns the computer off; when you turn it on, everything comes back as it was.

Next: [The top bar](#guide-top-bar) · [Keyboard shortcuts](#guide-shortcuts) · [Glossary](#guide-glossary), which also gives the Windows and Mac names for StandardOS's words.
