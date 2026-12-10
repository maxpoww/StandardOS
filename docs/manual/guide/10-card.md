# The card, the clipboard and emoji

The card is a small shelf that rides beside a window. Keep on it what you need for that piece of work — text, files, pictures, voice notes — and click any item to paste it into the window. It also holds your clipboard's history, a dictionary, a translator, emoji and voice-to-text.

## Opening the card

- Click the **card** button at the right end of a window's title bar, or the card's pill on the top bar: the card opens for the window you are in.
- <kbd>Super</kbd>+<kbd>.</kbd> opens it on the clipboard, <kbd>Super</kbd>+<kbd>,</kbd> on emoji, <kbd>Super</kbd>+<kbd>/</kbd> on your sessions.

The card sits inside its window, on the right, and hides while you work in another window. Slide it sideways by scrolling over the title bar; a quick flick puts it away; its edges resize it. With the pointer on it, <kbd>Ctrl</kbd>+<kbd>+</kbd> / <kbd>−</kbd> / <kbd>0</kbd> change its size.

## What you keep on it

- **Drag anything in**: text, files, pictures, from any app. Files are kept as links to where they are, never copied.
- **Click an item** to paste it into the window. **Drag it out** to drop a copy somewhere.
- **Write** in the card's writing box: <kbd>Enter</kbd> keeps what you wrote on the card, <kbd>Ctrl</kbd>+<kbd>Enter</kbd> sends it straight into the window, <kbd>Shift</kbd>+<kbd>Enter</kbd> starts a new line.
- **Hold <kbd>Space</kbd>** on the card to record a voice note for as long as you hold it.

## Sessions and pins

What you keep for a window is a **session**, named after the window's title. When you open a window with the same title another day, its session comes back. **Sessions** lists them all, like chats; the pencil renames one, the × forgets it (click twice; *Undo* brings it back). **Pinned** keeps copies of items for good, whatever session they came from.

## A whole session at once

Two buttons sit beside an open session's name.

- **Paste all**, at its left, pastes the whole session into the window in one go — everything the card shows of it, or what your search found. It is made for handing a piece of work to an AI assistant in a terminal: the text arrives marked as information, each item with whose it is and when, so the assistant knows the task without you telling it again.
- **Ask Golem**, at its right, asks about the session. What you wrote in the writing box is the question; with nothing written, it asks *"where was I?"*. The answer is kept in the session as an item of Golem's. It needs Ask Golem turned on, and the answer is made where you chose in **Controls → AI**: on your computer, or by Claude (see [Ask Golem](#guide-golem--ask-golem-ai-off-unless-you-turn-it-on)).

## Projects

A session can be a **project**: the place where work done with an AI assistant is followed. A project shows its **status** first — a few lines its assistant rewrites as the work moves — then your own requests as you typed them and the assistant's notes, oldest first. Whatever an assistant wrote carries its name, so you always see whose words are whose. In **Sessions**, a project's line shows the first line of its status; and while you are in the terminal where that work happens, the card opens on its project and the card's pill on the top bar says how it stands.

An assistant writes to a project only through `waverunner-ctl card project` (`new`, `status`, `note`, `list`, `show`…), and only when you set it up to: nothing lands on the card by itself.

## The pages

The symbols along the card's top are its pages, the same strip that slides out of the card's pill: rest the pointer on one to see its name, click it to go there.

| Page | What it does |
|---|---|
| **Clipboard** | Everything you copied, newest first. Click to paste, × to delete, + to keep it in a session. |
| **Dictionary** | Type a word; every language that has it answers (English and Spanish, with etymology). Offline. |
| **Translator** | Type text; it is kept with its translation. English, Spanish, French, German, Portuguese, Italian. Offline. |
| **Emoji** | Every emoji, with a search (in Spanish too when the desktop is in Spanish), your recent ones first. A click types it into the window. |
| **Voice to text** | Talk; your words are written into the window. |
| **Captures** | Buttons for a screenshot and a screen recording. |

## Dictation

Hold <kbd>Super</kbd>+<kbd>Space</kbd> and talk; let go, and your words are typed into the window. A short tap of <kbd>Super</kbd>+<kbd>Space</kbd> opens the card on Voice to text instead. <kbd>Esc</kbd> cancels while the words are being written. Everything is done on your computer: your voice never leaves it.

## Voice notes

A voice note shows its length and a play button; click its line to play from there, change the speed (×1, ×1.5, ×0.75), give it a title, or **Transcribe** it into text. A recording of only silence, or with the microphone muted, is not kept — the card tells you.

## Copied links

When you copy a link, the clipboard shows it as a card with the page's title and, if you copied it in the browser, a picture of the page as it was on your screen. Nothing is asked from the internet for it: as StandardOS comes, copying an address does not make your computer visit it. (A setting for those who want it, `standard.home.linkPreviews`, has the computer ask the page for its title and a picture instead.)

!!! tip "Pasting in a terminal"
    Terminals paste with <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>V</kbd> instead of <kbd>Ctrl</kbd>+<kbd>V</kbd>.
