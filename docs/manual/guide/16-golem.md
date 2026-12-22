# Golem

Golem is the one who works behind StandardOS. It keeps your computer up to date, repairs it when something goes wrong, cleans up after itself, and tells you what it did. Golem is not a chat or an assistant you talk to: it is quiet, it works mostly while you are away, and its worth shows when you look.

## What Golem does for you

| Golem's job | When | What you see |
|---|---|---|
| Gets each new version of StandardOS ready | Once a night, in your computer's turn | The new version starts at the next restart; after two days a reminder, *"Golem has an update ready"* |
| Goes back when the desktop fails | When the desktop crashes twice in a row right after starting | A restart on the version before, and a notice saying so |
| Skips a version that broke your desktop | Until a newer one is out | *"Golem went back to the previous version"*; that version is not taken again |
| Keeps your own changes through an update | At each update | *"Golem kept your edits aside"* when both changed the same lines |
| Builds your computer's own system after the install | Once, at the first start, before the desktop opens | The *Finishing the installation* screen, then a restart by itself (see [Finishing the installation](#guide-first-start--finishing-the-installation)) |
| Keeps the browser up to date | Every four hours | A notice asking you to restart the browser |
| Waits while you play or watch | While a game or a film fills the screen | Nothing: updates wait for you to finish (see [Updates](#guide-updates)) |
| Keeps the disk tidy | Every day | A notice when the disk is nearly full |
| Starts the desktop again if it closes by itself | Right away | *"The desktop came back on its own"* |

## Golem's page

Open **Controls → Golem** to see Golem at work:

- **Needs you** — the few things Golem does not decide alone: a new version waiting for you to restart, or updates that have failed for a week.
- **Doing** — what Golem is doing right now (updating, tidying the disk, changing your apps).
- **Diary** — what Golem did, newest first: what happened, when, who asked for it and why. Point at a line you can undo, such as an app installed or removed or updates held, and its undo shows; click once and Golem asks, click again and it is done. Undoing is itself a new line: the diary only grows.
- **Its jobs** — what Golem does by itself on this computer, and when.
- **Its laws** — the seven rules below.

In a terminal, `diary` shows the last twenty lines, `diary 50` the last fifty and `diary all` everything. The diary stays on your computer, like everything Golem writes.

## Golem's laws

Golem follows seven rules. They are not promises: each one is how the system is built.

1. **It works only for you.** Nothing leaves your machines unless you decide it does. There is no telemetry, no account, no report sent anywhere; what you choose to send — a question to Claude, a file you share — goes only where you sent it, and you can take that choice back.
2. **It does what the configuration says, no more and no less.** Your computer is described by its files; Golem makes the computer match them.
3. **It never breaks what works.** It builds the new version aside, changes over only when that worked, and goes back by itself when it did not.
4. **It does not interrupt.** It waits for a quiet moment — at night, once the desktop has settled — and works at the lowest priority. A new version waits for you to restart.
5. **It does not talk, it tells.** Short notices, in your language, signed Golem.
6. **It never chooses for you.** When something is your decision, it asks once and waits.
7. **You can do more than it can.** Its tools are yours: you can stop it, do what it does yourself, and undo what it did.

## One Golem, many computers

Golem is one and the same in every StandardOS computer: the same name, the same rules, the same way of telling you things. On each of your computers, it works only for you.

## Ask Golem: AI, off unless you turn it on

StandardOS can answer questions about your computer and about itself with an AI model that runs **on your computer** — or, if you choose it, with Claude. It is off, and nothing of it runs, until you turn it on.

- **Turn it on:** your computer must have it installed (`standard.ai.enable = true;` in `/etc/nixos`). Then **Controls → AI** → turn on **Ask Golem**, and **Download** the model (Qwen3.5 4B, about 2.7 GB, from Hugging Face, once). In a terminal: `ai on`, then `ai download`; `ai` alone says how it stands.
- **Ask:** press **Super+G**, type a question, press Enter; the answer comes in under it. In a terminal: `ai "How do I take a screenshot?"`. The first question after a while takes a few seconds more: the model is woken.
- **What it can do: only read.** To answer, it may search and read this manual, look at the computer's state (version, updates, disk, battery, network), read a setting, Golem's diary, Golem's notices, the hardware, and search the apps. It cannot change a setting, install, delete or send anything.
- **Nothing leaves your computer.** The model runs as a service of its own with no network at all and no access to your home folder; only you can talk to it. After two minutes without a question it lets go of the memory it used, and wakes on the next one.
- **Or Claude, if you choose it.** **Controls → AI** → **Where it thinks** → **Claude**, or `ai use claude` in a terminal (`ai use local` goes back). The answers are then made by Claude, **at Anthropic**: your question, what you hand it with the question (a selection, a session on the card), and what Golem's tools read to answer it go there, through your own Claude Code (install it and sign in with `claude` first). Claude gets only Golem's reading tools — none of its own, none of your Claude Code settings — and keeps no conversation. The model on your computer is not needed for it.
- **What you asked is kept for you alone:** the questions and which tools answered them, in `~/.local/state/golem/ai-activity.jsonl`. Delete the file whenever you like.
- **Turn it off:** **Controls → AI**, or `ai off`. The model stops at once.

An AI can be wrong. When an answer matters, check it in this manual.

## What Golem is not

Golem is not a chatbot and does not read what you do. It does not decide what you should install, watch or write. It does not show you advertising, and it does not need the internet to exist: it lives on your computer and does its work there.

!!! tip "See what Golem did"
    Open **Controls → Golem**, or type `diary` in a terminal. Golem's notices also stay in the notification list (the bell in the top bar). For the full detail of an update, open **Controls → Updates**; experts can read the journal — see [Updates in depth](#expert-updates).
