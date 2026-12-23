# When something goes wrong

Most problems in StandardOS fix themselves, and most of the rest take one click. Find your situation below: each entry gives its steps in order, the quickest first. If it is not here, search this documentation (<kbd>/</kbd>). If the steps do not help, the end of this page says [what to write down, and where to ask](#guide-troubleshooting--before-you-ask-for-help).

## The desktop

**The desktop broke after an update.**

1. If it crashes twice in a row, do nothing: StandardOS goes back to the version before by itself, restarts and tells you.
2. If it starts but something no longer works, open **Controls → Updates** and choose **Go back to it**, then **Go back and restart**. Golem will not take that version again; it waits for a fixed one.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**A grey screen says "Golem can't start the desktop right now".**

1. Press **Restart**.
2. If the screen comes back, start an older version from the boot menu. It shows for one second when the computer starts: press an arrow key, choose **Previous Versions**, then a version below the first line (see [The computer does not start](#guide-troubleshooting--starting-the-computer)).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**A message says the desktop came back on its own.**

Something closed your session without you asking. StandardOS opened it again, locked, and kept the reason in the log.

1. Unlock and go on: there is nothing to do.
2. If it happens again and again, the text login says the desktop closed several times in a row. Sign in there with your password.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The lock screen shows "Too many wrong passwords" and a countdown, with no place to type.**

Ten wrong passwords were typed in a row.

1. Wait until the countdown ends. The password field comes back by itself.
2. Type the right password: it clears the count.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Something plugged in does nothing, and a notification says it was plugged in while the screen was locked.**

That is on purpose.

1. Unplug it and plug it in again.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The lock screen is frozen.**

A lock screen that stops is replaced by itself within a second.

1. If one still seems stuck, press <kbd>Super</kbd>+<kbd>L</kbd>: a working lock screen comes back.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The screen looks wrong after changing the resolution.**

1. Do nothing: it goes back by itself after 15 seconds unless you press **Keep**.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The screen flickers.**

1. In **Controls → Monitors**, choose a fixed refresh rate instead of *Dynamic*.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Some apps keep their old colours after I changed them.**

1. Close and reopen them.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Updates

**"Golem has an update ready".**

1. Restart when it suits you: the new version starts then.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**"Golem could not update for N days".**

1. Check that you are connected to the internet. Golem tries every day and needs nothing else.
2. If the message keeps coming back, restart the computer.
3. Open **Controls → Updates**: it shows when the last try was and whether it failed.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**"Golem kept your edits aside".**

You (or someone) changed StandardOS's own files, and the new version changed the same lines.

1. Your copy is kept in the folder the notice names. See [Updates](#guide-updates).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Apps

**"Golem couldn't install the app".**

Nothing was half-installed.

1. Read the rest of the notice: it says why.
    - The disk is full: empty the Bin, and remove apps you do not use.
    - There is no internet: connect, then try again.
    - Something else went wrong: try again later.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The first start stays on "Finishing the installation".**

It is still working: the bar moves when there is something to measure, and the line under it says what it is waiting for.

1. Read that line. *No internet*: connect a network cable, or choose your Wi-Fi in the list. *On battery* or *Battery low*: plug the charger in.
2. *It is taking longer than usual*: let it go on; a slow connection or a slow disk can take an hour.
3. No internet you can reach: after two minutes, press <kbd>Esc</kbd> to use the computer now. It finishes by itself the next time it is online.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**"Your apps arrive at the next restart".**

A new version of StandardOS is waiting for the next restart (an update, or a first setup that finished in the background), and the apps come with it.

1. When **Controls → Updates** says *Restart to finish updating*, restart. The apps are there.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**I can't find an app I installed.**

1. Tap <kbd>Super</kbd> and type its name. Apps installed with a module are in the Apps grid too.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**An app does not open.**

1. If you asked for the app while a new version was waiting for a restart, it arrives with that restart (see *"Your apps arrive at the next restart"* above).
2. It may have started without a window and still be running, which keeps it from opening again. **Controls → Processor** cannot close it: there an app without a window counts as the system's own (listed only with **Show system tasks** on, as *Part of the system*), with no **Force quit**. If you are at ease typing commands, open a terminal (<kbd>Super</kbd>+<kbd>E</kbd>), type `pkill` and the app's name, for example `pkill gimp`, and open the app again.
3. Otherwise, restart the computer.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**An app stops responding.**

1. Wait a moment: a busy app often comes back by itself.
2. Close its window: the **×** at the left of the window pill, or <kbd>Super</kbd>+<kbd>Q</kbd>.
3. If it does not close, open **Controls → Processor**, click the app, click the lightning bolt at the top (**Force quit**), then click it again to confirm. What you had not saved in that app is lost.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Disk and memory

**"The disk is almost full".**

1. Open **Controls → Storage → Free up space**: empty the Bin, clean caches, remove old system versions.
2. Then look at your biggest folders (Downloads and Videos, often).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The computer is slow.**

1. Open **Controls → Memory** and **Controls → Processor**. They show what uses them, with a button to close each app or force it to quit.
2. On older computers, choose **Controls → Graphics → Effects → Light** (no blur).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Power

**The computer locks or sleeps during a long task.**

1. Turn on **Keep awake** in the gear.
2. Or change the times in **Controls → Lock screen** and **Controls → Sleep**.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**A game dims or sleeps while I play with a controller.**

With the Gaming module, a fullscreen game keeps the computer awake.

1. Otherwise, turn on **Keep awake** in the gear.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The battery is very low.**

1. Plug in.

If you cannot, StandardOS steps in by itself as the battery runs down, so that a flat battery never loses your work.

!!! warning "Never hold the power button while the computer hibernates"
    To hibernate, the computer writes what you had open to the disk, then turns off. Holding the power button cuts the writing off, and what you had open is lost.

| Battery | What happens | What to do |
|---|---|---|
| 10 % | The battery's pill comes out beside the gear, yellow, and a notification says *Battery at 10% — plug in soon.* | Plug in soon. |
| 7 % | The pill turns red and beats, and the computer goes to sleep, once. That is the sign to plug in. | Plug in, then wake it: you can go on working. |
| 5 % | A minute's warning. The lock screen says **Battery empty — connect the charger** and counts the seconds; on the desktop, the gear says *Battery 5% · sleeping soon*. Then the computer hibernates. Each time you wake it or unlock it, you get the whole minute again. | Plug in during that minute: nothing else happens. |
| Asleep on the battery, at 7 % or less | After 20 minutes it wakes by itself and hibernates, unless it is charging by then. | Nothing: your work is kept. |
| Asleep on the battery, from 8 to 12 % | After an hour it wakes by itself and hibernates. | Nothing: your work is kept. |
| Asleep for two hours, at any charge | It hibernates, on the charger too. | Nothing: your work is kept. |
| Plugged in, and still going down | A charger too weak for what the computer is doing (a USB-C hub, a phone charger) counts as no charger: the same steps happen, and the first warning says *the charger is not keeping up*. | Use the computer's own charger. |

A computer that cannot hibernate goes to sleep at 5 % instead. Asleep on the battery, it wakes by itself at the same times as in the rows above, but only to look at the battery: at 5 % or less it turns itself off, cleanly, before the battery runs out — what you had open is lost — and at the next start a notification says *Golem turned the computer off*; above 5 % it goes back to sleep. Asleep on the charger, it is left asleep.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The screen went black on an empty battery.**

It is hibernating: writing what you had open to the disk, then turning off.

1. Plug in.
2. Wait for it to turn off. Do not hold the power button meanwhile.
3. Press the power button once. On an encrypted drive, type the drive's password when it is asked for; then everything comes back.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Network

**My Wi-Fi network is not in the list.**

1. Open **Controls → Wi-Fi**. If it shows **Airplane mode**, turn airplane mode off.
2. If it says *Wi-Fi is off*, turn Wi-Fi on there. Wi-Fi turned off some other way shows this way too — such as the laptop's airplane key (a plane drawn on it), which turns Wi-Fi and Bluetooth off together: press it again to bring them back.
3. If it says *The hotspot is using the Wi-Fi radio*, turn the hotspot off: while the computer shares its connection, its Wi-Fi is busy with that.
4. Click the round arrows at the bottom of the page (**Search again**).
5. A network that hides its name is never in the list. Click the **+** at the bottom of the page (**Join a hidden network…**) and type its name.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Wi-Fi says the password is wrong.**

1. Type it again in **Controls → Wi-Fi**.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Hotel or airport Wi-Fi connects, but nothing loads.**

These networks want you to sign in on a web page first.

1. Open a web page in Seam: the network's sign-in page appears, or Seam offers to open it.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**No internet through the phone.**

1. Plug the phone in, and choose **Use phone's internet** in its menu.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Devices

**There is no sound.**

1. Click the gear at the top left. If the volume says *Muted*, click its symbol.
2. Click the output's name under the volume, and choose the speakers or headphones you want. Headphones take the sound the moment they connect, so it may be going to a pair you forgot was on.
3. Open **Controls → Volume**: each app that is playing has its own volume there.
4. If the gear shows no volume and no output at all, open **Controls → Sound output**. If it says *Nothing to play sound through.*, restart the computer.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Bluetooth headphones will not connect.**

1. Open **Controls → Bluetooth**. If it shows **Airplane mode**, turn airplane mode off. If it says *Bluetooth is off*, turn Bluetooth on there.
2. If the headphones are connected to a phone or another computer, disconnect them there first.
3. If they say *Could not connect. Try again*, click them again.
4. Put them in pairing mode and click the round arrows at the bottom of the page (**Search again**). While other headphones or a speaker are connected, the page does not search by itself.
5. Still refused: click **›** beside them, click the bin at the top (**Forget**), then click it again to confirm. Pair them again as new: see [Connect Bluetooth headphones or a speaker](#guide-controls--connect-bluetooth-headphones-or-a-speaker).
6. If the page says *The Bluetooth service is not running*, restart the computer.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**A second screen stays dark.**

1. Check that the screen is switched on and set to the input its cable is in. Then unplug the cable and plug it in again.
2. Open **Controls → Monitors**. If the screen is not among the screens shown there, the computer does not see it: try another cable or another port.
3. Under **Screens**, if **Only …** is chosen, choose **Extend** (or **Mirror**).
4. Press <kbd>Super</kbd>+<kbd>P</kbd>, or the laptop's display key (a screen drawn on it, often <kbd>F7</kbd> or <kbd>F8</kbd>): the first press opens **Controls → Monitors**; each press after that, while it is open, goes to the next way of using the screens — only the laptop, mirror, extend, only the other screen.

With three screens, see also [Several screens](#guide-windows--several-screens).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**My phone shows no files.**

1. Unlock it, and choose **File transfer** (or MTP) when it asks. See [Your phone](#guide-phone).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Mirror or camera asks for USB debugging.**

1. Follow the steps in the phone pill's box. See [Your phone](#guide-phone).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**A printer was plugged in but nothing happened.**

1. Wait for *"Printer ready"*.
2. If it does not come, use **Controls → Printers → Add a printer by its address**.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**A print is stuck.**

1. Cancel it on the task pill, or in **Controls → Printers**.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The keyboard types the wrong letters.**

1. Check **Controls → Keyboard layout**. With two layouts, the keys you chose there switch between them.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**Dictation says nothing was heard.**

1. Unmute the microphone (in the gear) and try again.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Files

**I deleted or moved something by mistake.**

1. Press <kbd>Ctrl</kbd>+<kbd>Z</kbd> (or the ↶ button in Files).
2. Deleted files are in the Bin: **Put back** returns them.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Passwords

**I forgot my login password.**

StandardOS cannot reset it for you. **Controls → Your account** changes the password only after you type the current one, and the computer has no other account to change it from.

1. Try once more, slowly, with Caps Lock off. After ten wrong passwords the lock screen stops asking for ten minutes.
2. If you are at ease typing commands, you can set a new password from the installation USB stick. Start the computer from it and choose **Start** (not Install). Its keyboard is set to US English: if yours is another, first type `sudo loadkeys` and your layout, for example `sudo loadkeys la-latin1` (Latin America) or `sudo loadkeys es` (Spain), so that the passwords you type come out as you mean them. Then follow the Expert part's [When nothing starts](#expert-recovery--when-nothing-starts) as far as `sudo nixos-enter --root /mnt`; an encrypted drive asks for its own password on the way. There, type `passwd` and your user name, for example `passwd ana`, and choose the new password twice. Type `exit`, then `sudo reboot`, and take the stick out while the computer restarts.
3. Otherwise, the only way left is to install StandardOS again, which erases the drive.

After a new password is set this way, the passwords that apps kept in your keyring stay locked with the old one.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**I forgot my drive's encryption password.**

There is no way to recover it. This is what keeps the drive safe. The drive can only be erased and StandardOS installed again.

**I need the boot menu's password.**

1. Type `sudo boot-password` in a terminal.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Starting the computer

**The computer does not start.**

1. If nothing happens when you press the power button, plug in the charger, wait a minute, and press it once. A computer that hibernated on an empty battery comes back with everything you had open.
2. If it asks for a password before anything else, that is your drive's encryption password: type it and press <kbd>Enter</kbd>. The screen says "Password" in English, whatever your language, and waits as long as you need.
3. If it stops on the way, or the desktop never comes, start an older version. Restart; the boot menu shows for one second. Press an arrow key to hold it, and choose **Previous Versions**. Its first line is the newest version, the one that failed: choose one below it. Each line says its number and date. Starting an older version changes none of your files, and lasts for that one start.
4. If the older version works, choose it the same way at each start until a fixed version arrives, and report the problem ([Where to ask](#guide-troubleshooting--where-to-ask)). **Go back** in **Controls → Updates** cannot help here: it leaves the version that is running, so it works only from a newest version that still reaches the desktop. On computers that start with UEFI, as most do, the boot menu keeps only the three newest versions, and each new one pushes the oldest off the list.
5. If no version starts, the last resort is the installation USB stick, with commands to type: see the Expert part's [When nothing starts](#expert-recovery--when-nothing-starts).

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

**The computer does not start from the USB stick.**

1. Turn Secure Boot off in the computer's firmware settings (its own setup screen). Nothing in StandardOS is signed for Secure Boot, so with it on the stick does not start.
2. Turn the computer on while pressing its boot-menu key, then choose the USB stick. The key depends on the maker: often <kbd>F12</kbd>, <kbd>F9</kbd>, <kbd>F11</kbd> or <kbd>Esc</kbd>; on a Mac, hold <kbd>Option</kbd>.
3. Write the stick again with a USB-writing app, such as balenaEtcher. A copy of the `.iso` file dropped onto the stick does not start.
4. In a virtual machine, attach the `.iso` file as a USB disk, not as a CD.

When the stick starts, it shows two choices: **Install** and **Start**. Macs with Apple's own chips (M1 and later) cannot start it.

Still not working? See [Before you ask for help](#guide-troubleshooting--before-you-ask-for-help).

## Still stuck?

If the trouble came with an update, start an older version from the boot menu (**Previous Versions**): it changes none of your files, and lasts for that one start. If the older version works and the newest still reaches the desktop, start normally again, open **Controls → Updates** and choose **Go back to it**, then **Go back and restart**: StandardOS returns to the version before and stays there. Go back always leaves the version that is running, so it is no help from the older one; if the newest never reaches the desktop, see [The computer does not start](#guide-troubleshooting--starting-the-computer). The Expert part's [Recovery](#expert-recovery) explains every tool, down to repairing a computer that does not start at all.

If nothing here helps, ask for help.

## Before you ask for help

Whoever helps you needs a few facts. Collect them first:

1. Write down what you did, what you expected, and what happened instead.
2. Note the version. **Controls → About StandardOS** shows it under the computer's name, for example *StandardOS 26.12 test 6*. In a terminal (<kbd>Super</kbd>+<kbd>E</kbd> opens one), `status` gives its exact code: the twelve letters and digits after *Standard* on its first line. When an update is waiting for a restart, that first line is the next version, and the one running is on the line that starts *Running now:*.
3. Type `diary` in a terminal and copy what it shows: the last twenty things done on this computer, by Golem, by you or by the AI, oldest first, with when and why. **Controls → Golem** shows the same diary, newest first.
4. Take a photo of any message on the screen.

Nothing of this leaves your computer by itself: you choose what you send.

## Where to ask

- First look at the **Known problems** page on StandardOS's website. It lists what does not work yet, with a way around it where there is one.
- If your problem is not there, report it on GitHub, at [github.com/maxpoww/StandardOS/issues](https://github.com/maxpoww/StandardOS/issues) (you need a GitHub account). Include what you collected above.
- A security weakness is different: do not post it in public. Follow [Reporting a weakness](#expert-security--reporting-a-weakness) instead.
