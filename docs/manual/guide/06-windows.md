# Windows and desks

StandardOS places windows for you: each new window takes its share of the screen beside the others (*tiling*), so nothing is hidden behind anything. When you prefer windows you move and size yourself, they can *float* — one window, or all of them.

## Tiling and floating

- **Tiling** is how StandardOS starts. A new window opens beside the window under the pointer, and the windows of a desk share the screen. A desk with a single window uses the whole screen, with no border.
- **Floating** windows can be moved and resized freely, have rounded corners and a title bar, and come forward when you click them.

| To… | Do this |
|---|---|
| Float or tile one window | <kbd>Super</kbd>+<kbd>Z</kbd>, or the window pill's float button |
| Make every window float | Gear → **Floating windows** |
| Keep a window its own size, in its place in the layout | <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>P</kbd> (pseudo-tile) |
| Make a window fill the screen | The window pill's fullscreen button |
| Keep a floating window on top, on every desk | The window pill's **pin** |
| Move a window | Drag its title bar, or <kbd>Super</kbd>+drag anywhere on it |
| Resize a window | Drag its edge, or <kbd>Super</kbd>+arrow keys |
| Close a window | <kbd>Super</kbd>+<kbd>Q</kbd>, <kbd>Alt</kbd>+<kbd>F4</kbd>, or the window pill's × |

Clicking a window gives it the keyboard; moving the pointer over a window does not. A file you drag never raises the windows it passes over: hold it still over a window for a moment to bring that window forward.

## Title bars

Floating windows wear a title bar drawn by StandardOS. On its left, three coloured buttons: red **closes** the window, green puts it **back into the layout** (on a tiled window, it makes it float), and orange **minimizes** it to the dock. At the other end, the **pin** and the **card** button. Files and web apps also get back and forward arrows when there is somewhere to go. The browser draws its own buttons instead.

In **Controls → Tiles** you can choose which windows wear a title bar (floating, tiled), put the buttons on the right, make them grey instead of coloured, and set the space between windows.

## Windows remember their place

When every window floats (gear → **Floating windows**), an app opens its window where you last put one of its windows, at the same size, and a new window never opens exactly on top of another: it steps aside. While windows tile, the layout places them.

## Desks

*Desks* (workspaces) are one grid, the same for every screen: desks 1 to 9 are its first page, 10 to 18 the next, and so on down. A new page appears when the last one fills. Each screen shows one desk of the grid — any one.

| To… | Do this |
|---|---|
| Bring desk 1–9 of the page you are on to this screen | <kbd>Super</kbd>+<kbd>1</kbd>…<kbd>9</kbd> (<kbd>0</kbd>: the first desk of the next page) |
| Send the window to another desk | <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>1</kbd>…<kbd>9</kbd> |
| Go to the next or previous desk | Swipe left or right with three or four fingers |
| Go to the next window | <kbd>Super</kbd>+<kbd>Tab</kbd> or <kbd>Alt</kbd>+<kbd>Tab</kbd> (most used first) |
| Go to the next screen | <kbd>Super</kbd>+<kbd>`</kbd> (the key left of <kbd>1</kbd>) |

If another screen was showing the desk you bring, that screen moves on to the next desk.

## The overview

<kbd>Super</kbd>+<kbd>R</kbd>, or a three-finger swipe up, shows the desks as a grid of three by three, with their windows — the same grid whichever screen you open it on. Click a window to go to it; drag a window to another desk to move it there; a digit jumps to that desk; one turn of the wheel shows the next page of nine; <kbd>Esc</kbd> closes. The desk you pick comes to the screen you picked it on. Pressing <kbd>Super</kbd>+<kbd>R</kbd> again tours to the next desk that has windows.

## The spread

A three-finger swipe up on a desk where windows overlap first *spreads* them side by side, so you can pick one. The next swipe up shows the overview. From an app's row in the box, **Show all windows** spreads the windows of that app. On a Mac keyboard, the Mission Control key goes spread → overview → closed.

## Stage

<kbd>Super</kbd>+<kbd>Return</kbd> (or a four-finger swipe up) puts the window you are working in on a *stage*: alone in the middle, with small pictures of everything else in a row below. Click a picture, or press <kbd>Super</kbd>+<kbd>1</kbd>…<kbd>9</kbd>, to bring it onto the stage. The stage pill on the bar switches between one window and a whole desk. <kbd>Super</kbd>+<kbd>Return</kbd> again puts everything back exactly as it was. If anything goes wrong, <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>Esc</kbd> always leaves the stage.

With several screens the stage is one screen's: the others go on as they were, and their <kbd>Super</kbd>+<kbd>1</kbd>…<kbd>9</kbd> still bring desks. <kbd>Super</kbd>+<kbd>Return</kbd> on another screen moves the stage there.

## Several screens

Plug a screen in and it works, at its highest refresh rate while the computer is on the charger. **Controls → Monitors** shows your screens at their real sizes, and as it opens each screen shows its name in its top left corner, so you know which is which (**Identify** shows them again). There you:

- **arrange** them by dragging, and turn one with its corner arrows;
- choose each one's resolution, refresh rate and scale (click a screen in the drawing first);
- choose how they work together: **Extend** (each its own picture), **Mirror** (the same picture on all), **Isolated** (apart, the pointer does not cross), or **Only** the screen you clicked (the others turn off);
- **Make main** the screen you clicked: the top bar, the desktop and the dock live there;
- choose where the top bar and the dock go (main screen, every screen, or following you), and whether closing the laptop's lid sends everything to the other screen.

<kbd>Super</kbd>+<kbd>P</kbd> opens the same page, and so does a laptop's display key (a screen drawn on it, often F7 or F8; many of them type <kbd>Super</kbd>+<kbd>P</kbd> themselves). Pressed again while the page is open, it goes to the next way: only the laptop, mirror, extend, only the other screen.

Turned a monitor on its stand? Most monitors don't tell the computer, so tell it yourself: <kbd>Super</kbd>+<kbd>Ctrl</kbd> and the arrow the way you turned it, on the screen the pointer is on — → if you turned it clockwise, ← the other way, ↓ upside down, ↑ back upright. The turn stays as you leave it.

A floating window turns only when it goes against its screen: a wide one on a vertical screen, or a tall one on a horizontal screen, switches its width and height, about its centre — whether you turned the screen, sent or dragged the window there, or plugged a screen in or out. A window that is nearly square, full screen, maximized or minimized does not turn. While it is open, a window remembers the size you left it at on each kind of screen and gets it back there, and an app opens where it last was on that kind of screen. A window sent with the keyboard lands wholly on the other screen, its title bar included.

**No desk belongs to a screen.** Unplug a screen, or close the laptop's lid, and nothing is lost: its windows stay on their desks, and the screens that remain show them. A screen you plug in shows a desk of the same grid.

| To… | Do this |
|---|---|
| Send the window to the screen on its left, right, above or below | <kbd>Super</kbd>+<kbd>Shift</kbd>+an arrow key |
| Send the window to the next screen | <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>`</kbd> |
| Go to the next screen | <kbd>Super</kbd>+<kbd>`</kbd> |

With two screens, any of these goes to the other one. If a screen stays dark when three are plugged in, StandardOS lowers the refresh rate of the busiest one until the dark one lights up, and remembers it for those screens.
