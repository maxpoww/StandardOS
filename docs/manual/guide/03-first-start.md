# The first start

The first time StandardOS starts, the desktop is ready at once, in your language, with your keyboard and your time zone. While you start using it, Golem quietly finishes setting the computer up for its exact hardware; that takes effect the next time you restart.

## Your first hour

Do these steps in order the first time you use StandardOS. You need the password you chose during the installation and, once, an internet connection.

1. **Unlock.** Start typing your password, and press <kbd>Enter</kbd>. See [The lock screen is the door](#guide-first-start--the-lock-screen-is-the-door).
2. **Connect to the internet.** With a network cable, plugging it in is enough. For Wi-Fi, tap <kbd>Super</kbd> and <kbd>Ctrl</kbd> together (press both, then let go) to open Controls, choose **Wi-Fi**, choose your network, and type its password. <kbd>Super</kbd> is the key with the Windows logo, or the command key (⌘) on a Mac keyboard. The computer needs the internet once, to finish setting itself up.
3. **Keep using it.** About a minute after the computer starts, Golem starts building your computer's own system in the background, at the lowest priority. On slower computers it waits a quarter of an hour first. Work as you like meanwhile. See [What happens in the background](#guide-first-start--what-happens-in-the-background).
4. **Open an app.** Tap <kbd>Super</kbd> alone to open the box, type a few letters of the app's name, and press <kbd>Enter</kbd>.
5. **Pin your apps.** The dock at the bottom starts with three tiles: **Apps**, **Recycle Bin** and **Control panel**. Drag the apps you use onto it to keep them there; drag one off to take it away.
6. **Install what you need.** Tap <kbd>Super</kbd>, type the app's name or what it does, and drag it from the **Install** row to your apps. Before your first restart, Golem may say *"Your apps arrive at the next restart"*: they come with step 8. See [Installing apps](#guide-apps).
7. **Choose how windows behave.** New windows share the screen side by side. To move and size them yourself, as on Windows or a Mac, click the gear at the left end of the top bar, then turn on **Floating windows**. See [Windows and desks](#guide-windows).
8. **Restart once.** When **Controls → Updates** says *Restart to finish updating*, restart (see [Turning off, sleeping, restarting](#guide-first-start--turning-off-sleeping-restarting)). Your computer then starts with its own system: your account carries the name you typed, and the apps you asked for are there.
9. **Bring your files back.** Plug in the USB drive that holds them, open Files with <kbd>Super</kbd>+<kbd>F</kbd>, and click the drive in the sidebar. Select your files, click **Copy**, go to **Documents**, **Pictures**, **Music** or **Videos**, and click **Copy here**. See [Files and the desktop](#guide-files).
10. **Learn five keys.** <kbd>Super</kbd>, tapped alone, opens the box. <kbd>Super</kbd> and <kbd>Ctrl</kbd>, tapped together, open Controls. <kbd>Super</kbd>+<kbd>L</kbd> locks the screen. <kbd>Print</kbd> takes a screenshot. <kbd>Super</kbd>+<kbd>.</kbd> shows what you copied.

Any setting can also be found by its name: press <kbd>Super</kbd>+<kbd>H</kbd>, type it (*wifi*, *wallpaper*, *language*…) and press <kbd>Enter</kbd>. If an update ever gives you trouble later, you can go back to the version before: see [Going back a version](#guide-updates--going-back-a-version).

## The lock screen is the door

Every time the computer starts, the first screen is the lock screen: the clock, the day, and what is playing. Press any key or click, and your picture and the password field come up — or just start typing the password you chose during the installation, and press <kbd>Enter</kbd>. The same password also opens your *keyring*, where apps keep your saved passwords — you will not be asked twice.

## What happens in the background

About a minute after the first start, Golem:

1. waits for the internet,
2. builds your computer's own system — the newest version of StandardOS, with its exact drivers, its name and the account name you typed,
3. sets it to start at the next restart.

On a slower computer (one with less than 6 GB of memory, for example), Golem first leaves the computer to you for a quarter of an hour. Then it starts at the first moment the computer is calm (over the last minute, less than half of its processors at work on average), and it never waits more than an hour in all.

You can use the computer normally meanwhile; Golem works at the lowest priority. If there is no internet, it waits a quarter of an hour for it, then tries again an hour later or at the next start. When it has finished, Golem's diary (**Controls → Golem**) says *Finished setting up this computer*. When you next restart, your computer starts with its own system, and your account carries the name you typed. Apps you installed in the meantime arrive with that restart.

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
