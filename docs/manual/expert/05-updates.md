# Updates in depth

An update of StandardOS travels from the developers' repository to your computer through three stops: the **lane**, which builds and tests every version; the **stable** branch, which every installed computer follows; and **Golem's nightly job** on your computer, which merges, builds and stages it. This page follows that road.

## Two branches

| Branch | What it is |
|---|---|
| `main` | Where work lands. It reaches no installed computer by itself. |
| `stable` | What installed computers follow. Only the lane moves it, only forward, and only to a version that built, booted and has its prebuilt pieces published. `stable` never holds a commit that `main` lacks. |

## The lane

The lane runs every day on the build machine. On a publishing day (once a week) it:

1. Starts from a clean clone of `main`.
2. Moves to a new NixOS release when one is due (four weeks after it appears, or when the current one ends within two weeks). `system.stateVersion` never changes.
3. Updates NixOS and home-manager to their newest commits (weekly), in one commit.
4. Runs **the gate**: every flake check, a boot test of the real desktop in a virtual machine, and a build of every kind of computer StandardOS supports (each lab machine, BIOS and UEFI, plus synthetic NVIDIA desktops). Any failure stops here; `stable` is not touched and the developers are told.
5. Publishes **the cache**: every built piece that cache.nixos.org does not have, signed with Standard's key, as release `g-<commit>` of [maxpoww/golem-cache](https://github.com/maxpoww/golem-cache).
6. Moves `stable` to that commit.

On other days it only checks `main` when it moved.

## Golem's nightly job on your computer

`golem-autoupdate.timer` fires once a day at a moment fixed for each computer between 00:00 and 06:00, and soon after power-on if that moment was missed. Then `golem-autoupdate.service`:

1. **Waits for a quiet moment**: the dock must have been up for a minute (fifteen minutes and a calm minute on a weak machine), or five minutes with nobody logged in. Then, while a game or a film fills the owner's screen (`$XDG_RUNTIME_DIR/standard/busy`, fresh within two minutes), it waits for it to end, three days at most, counted from the start of this wait (`golem-wait-busy`); a run the owner asked for does not wait, even if asked in the middle. On battery it waits for the charger in the same way (`golem-wait-busy --charger`), and after those three days goes ahead only on a battery at least half full. A HOLD (`update hold`) makes the nightly run do nothing until it ends.
2. **Waits for the network**; with none, it tries again in an hour.
3. **Runs `update --nightly`** at the lowest priority (nice 19, idle I/O) and in `golem.slice`, a slice at the top of the tree whose share of the processor is idle time only: beside anything the owner does (in `user.slice`) it gets what is left, alone it runs at full speed. A unit's own weights are not enough: `user.slice` and `system.slice` share the processor by their own. See [update](#expert-commands--update).
4. **Makes the new version start at the next boot** — never a live switch, never a forced restart: your session is never touched.
5. Checks that the new version is in the boot menu (if `/boot` is full, it says so and the run fails).
6. Records the result for the notices.

### Waves

Each computer has a wave from 0 to 6, derived from its machine id. A new version waits `wave × 24 h`, counted from its publication or from the first night that found the computer behind. Nothing is reported or asked to decide this: the wave is computed on the computer.

### The published cache

Before building, `update` asks GitHub whether the version's prebuilt pieces exist (`golem-cache-args`):

- **Published**: the build downloads them; nothing heavy is compiled.
- **Not published** (a version cut from work that the lane has not published yet): the build compiles what it needs.
- **No answer** (no network, GitHub down): the nightly job builds nothing and tries again in an hour — it never compiles blind for hours.

A piece is accepted only if it is signed by a key in `standard.update.cache.publicKeys`, so a wrong address can only make a build slower, never different. cache.nixos.org is always asked first.

## Your edits and the merge

The files in `/etc/nixos/standard` are a git checkout. `update` builds a commit of the files exactly as they are on disk (your edits, new files, deletions) on top of the version they came from, and merges the new version into it with `git merge-tree`, in memory:

- Changes that do not touch the same lines are combined: your edit stays.
- Where both changed the same lines, the new version wins, and your copy of that file goes to `/var/lib/golem/local-edits/<date>/`. `/var/lib/golem/local-edits/latest` names the newest such folder, and you get a notice.
- After the update, your edits remain as uncommitted changes on top of the new version: `sudo status` shows them.

## Never backwards, and held versions

`update` never moves to an older version than the one your files came from: a computer ahead of `stable` (installed from a newer medium) waits until `stable` catches up.

When you **go back** from a version, or the desktop crashed with it, that version is written to `/var/lib/golem/held-revisions`; the nightly job never builds it again and waits for a newer one. A manual `update` does not hold back.

## The browser updates on its own

Seam follows Mozilla's releases between versions of Standard: `seam-update.timer` checks every four hours and changes only the browser's pin (`seam/sources.json`). When Standard's next version arrives with an older browser, your newer one stays. It too waits for a game or a film to end, honours a hold, runs in `golem.slice`, and writes what it did in Golem's diary.

## Holding updates

`update hold` (root's half: `golem-update-hold.service`, which the owner may start without a password) writes, in `/var/lib/golem-notices/update-hold-until`, a moment two weeks away; `update hold off` (`golem-update-release.service`) removes it. One hold is one WINDOW of two weeks (`update-hold-until.window`): inside it the hold may be ended and taken up again, to the same end; once it is over, a new window opens only after a nightly run worked (`update-ok` newer than the window's end) or two more weeks passed. Asked while held, it changes nothing. A refused hold is a line in the diary. (The rule exists because anything running as the owner may start the job: asked again every thirteen days, a "two weeks" hold never ended.)

## Notices

Golem tells you, at most once a day each:

- *"Golem has an update ready"* — a new version has waited two days or more for a restart.
- *"Golem could not update for N days"* — seven days without a successful run, and a failure since.

What changed in each version is in **Controls → Updates**, from `/etc/golem/whats-new.json`.

Nothing about your updates is ever sent anywhere. The only network requests are the downloads themselves and the question to GitHub about the published pieces.

## NixOS releases and the kernel

StandardOS follows a NixOS release (`nixos-26.11` today; `nixos-26.05` until December 2026) and the kernel that release defaults to (6.18 LTS); Standard does not choose a kernel of its own. The lane moves to the next NixOS release by itself before the current one stops getting security fixes.

**Standard's own version** is the year and the month it was cut — *StandardOS 26.12* — and is not the NixOS release under it. It is written in one file (`system/version.nix`) and said in one place, `PRETTY_NAME` in `/etc/os-release`, which **Controls → About StandardOS** and **Controls → Updates** show. `VERSION_ID` and `nixos-version` go on saying NixOS's release, for the tools that read them. A version made for testing says so after its number (*StandardOS 26.12 test 1*).
