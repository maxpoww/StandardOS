# When something goes wrong

Most problems in StandardOS fix themselves, and most of the rest take one click. Find your situation below. If it is not here, search this documentation (<kbd>/</kbd>), or look in the Expert part's [Recovery](#expert-recovery).

## The desktop

**The desktop broke after an update.** If it crashes twice in a row, StandardOS goes back to the version before by itself, restarts and tells you. If it starts but something no longer works, use **Controls → Updates → Go back**. Golem will not take that version again; it waits for a fixed one.

**A grey screen says "Golem can't start the desktop right now".** Press **Restart**. If the screen comes back, start an older version from the boot menu (it shows for one second when the computer starts: press an arrow key, then choose **Previous Versions**).

**A message says the desktop came back on its own.** Something closed your session without you asking; StandardOS opened it again, locked, and kept the reason in the log. Nothing to do. If it happens again and again, the text login says the desktop closed several times in a row: sign in with your password.

**The lock screen shows "Too many wrong passwords" and a countdown, with no place to type.** Ten wrong passwords were typed in a row. Wait until the countdown ends: the password field comes back by itself, and the right password clears the count.

**Something plugged in does nothing, and a notification says it was plugged in while the screen was locked.** That is on purpose: unplug it and plug it in again.

**The lock screen is frozen.** A lock screen that stops is replaced by itself within a second. If one still seems stuck, press <kbd>Super</kbd>+<kbd>L</kbd>: a working lock screen comes back.

**The screen looks wrong after changing the resolution.** Do nothing: it goes back by itself after 15 seconds unless you press **Keep**.

**The screen flickers.** In **Controls → Monitors**, choose a fixed refresh rate instead of *Dynamic*.

**Some apps keep their old colours after I changed them.** Close and reopen them.

## Updates

**"Golem has an update ready".** Restart when it suits you: the new version starts then.

**"Golem could not update for N days".** Check that you are connected to the internet. Golem tries every day and needs nothing else; if the message keeps coming back, restart the computer. **Controls → Updates** shows when the last try was and whether it failed.

**"Golem kept your edits aside".** You (or someone) changed StandardOS's own files, and the new version changed the same lines. Your copy is kept in the folder the notice names. See [Updates](#guide-updates).

## Apps

**"Golem couldn't install the app".** Read the rest of the notice: the disk is full (empty the Bin, remove apps you do not use), there is no internet (connect, then try again), or something else went wrong (try again later). Nothing was half-installed.

**"Your apps arrive at the next restart".** The computer is still finishing its first setup. When **Controls → Updates** says *Restart to finish updating*, restart, and they are there.

**I can't find an app I installed.** Tap <kbd>Super</kbd> and type its name. Apps installed with a module are in the Apps grid too.

## Disk and memory

**"The disk is almost full".** Open **Controls → Storage → Free up space**: empty the Bin, clean caches, remove old system versions. Then look at your biggest folders (Downloads and Videos, often).

**The computer is slow.** **Controls → Memory** and **Controls → Processor** show what uses them, with a button to close or quit it. On older computers, **Controls → Graphics → Effects → No blur** helps.

## Power

**The computer locks or sleeps during a long task.** Turn on **Keep awake** in the gear, or change the times in **Controls → Lock screen** and **Controls → Sleep**.

**A game dims or sleeps while I play with a controller.** With the Gaming module, a fullscreen game keeps the computer awake. Otherwise, turn on **Keep awake**.

**The battery is very low.** Plug in. At 7 % the computer goes to sleep: that is the sign to plug in. Wake it and you can go on working. At 5 % it hibernates, keeping everything you had open — after a minute's warning: the lock screen says **Battery empty — connect the charger** and counts the seconds, and the battery's pill beside the gear turns red with a warning sign. Plug in during that minute and nothing happens; unlock and you get the whole minute again. Each time you wake it on an empty battery, you get that minute. Left asleep on the battery, it wakes by itself and hibernates — after 20 minutes when nearly empty, after an hour under 13 % — so a flat battery never loses your work. A charger too weak for what the computer is doing — a USB-C hub, a phone charger — counts as no charger: when the battery keeps going down while it is plugged in, the same happens, and the first warning says **the charger is not keeping up**. And any sleep that lasts two hours ends in a hibernate, whatever the battery and the charger: a computer left asleep never loses your work.

**The screen went black on an empty battery.** It is hibernating: writing what you had open to the disk, then turning off. Don't hold the power button while it does — that cuts the writing off and loses your session. Plug in, wait for it to turn off, then press the power button once: everything comes back.

## Network

**Wi-Fi says the password is wrong.** Type it again in **Controls → Wi-Fi**.

**Hotel or airport Wi-Fi connects, but nothing loads.** These networks want you to sign in on a web page first. Open a web page in Seam: the network's sign-in page appears, or Seam offers to open it.

**No internet through the phone.** Plug the phone in, and choose **Use phone's internet** in its menu.

## Devices

**My phone shows no files.** Unlock it and choose **File transfer** (or MTP) when it asks. See [Your phone](#guide-phone).

**Mirror or camera asks for USB debugging.** The phone pill's box shows the steps; see [Your phone](#guide-phone).

**A printer was plugged in but nothing happened.** Wait for *"Printer ready"*. If it does not come, use **Controls → Printers → Add a printer by its address**.

**A print is stuck.** Cancel it on the task pill, or in **Controls → Printers**.

**The keyboard types the wrong letters.** Check **Controls → Keyboard layout**. With two layouts, the keys you chose switch between them.

**Dictation says nothing was heard.** Unmute the microphone (gear) and try again.

## Files

**I deleted or moved something by mistake.** Press <kbd>Ctrl</kbd>+<kbd>Z</kbd> (or the ↶ button in Files). Deleted files are in the Bin: **Put back** returns them.

## Passwords

**I forgot my drive's encryption password.** There is no way to recover it. This is what keeps the drive safe.

**I need the boot menu's password.** Type `sudo boot-password` in a terminal.

## Still stuck?

Start an older version from the boot menu (**Previous Versions**): it changes nothing on disk, and lasts for that one start. If the older version works, start normally again and use **Controls → Updates → Go back**: StandardOS returns to the version before and stays there. The Expert part's [Recovery](#expert-recovery) explains every tool, down to repairing a computer that does not start at all.
