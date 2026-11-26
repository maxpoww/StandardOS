# Updates runbook

What to do, situation by situation. How it works: [README.md](README.md).
`golem-lane` runs on the build machine (the dev box) as the maintainer.

## Every day: nothing

The lane runs at 05:00 (or at the next wake). Once a week it publishes;
the other days it only builds and boots `main` when `main` moved. It
notifies when it publishes or fails. To look:

```sh
golem-lane status                 # the last run, as JSON
ls ~/.local/state/golem-lane/logs # one log per run, kept 30 days
systemctl status golem-lane       # the service and its timer
```

## Publish now (an urgent fix: don't wait for the week)

```sh
golem-lane run --now                     # publish main today
golem-lane run --bump                    # also take this week's NixOS fixes now
sudo systemctl start golem-lane          # the scheduled run, now (publishes only if the week is up)
```

## The lane says the gate failed

Nothing was published; every machine stays on the current `stable`.

1. Read the log it names: `grep -E '^error:' ~/.local/state/golem-lane/logs/<run>.log`.
2. A NixOS bump that broke something: fix on `main` (or wait for NixOS's
   fix: the next weekly bump retries). A commit of ours that broke: fix it.
3. `golem-lane run` again, or wait for tomorrow.

## A bad version got out

Machines whose desktop crashes roll back by themselves and hold that
version. For everything else:

1. **Stop the spread** (only machines whose wave has not come yet are
   saved): put `stable` back by hand, the only time it moves backwards:
   `git push --force origin <last good commit>:stable`. The lane never does
   this. Machines already on the bad version stay there until stable passes
   them.
2. **Fix forward**: commit the fix on `main` (a descendant of the bad
   version) and `golem-lane run`. Every machine fast-forwards to the fix.

## One machine, right now

```sh
systemctl start golem-update-now                                             # skip its wave (Controls → Updates → Update now does this)
journalctl -u golem-autoupdate -n 50                                         # what it did
golem-update-wave                                                            # its wave
```

## The lab

- Lab machines are wave 0: they take each version the night it is out.
- Try `main` on a lab machine before the lane publishes it:
  `ssh root@<ip> 'GOLEM_LAB_BRANCH=main sh -s' < tools/deploy/lab-pull.sh`.
  Its nightly update moves it back to `stable` and waits there until
  `stable` has caught up.
- A long deploy (a NixOS move, a slow machine) must not hang on the SSH
  session: a dropped connection kills the rebuild with it (MacBook,
  2026-10-27: 25 min in, saturated wifi, no keepalive answer). Run it
  detached on the machine and follow its journal:

  ```sh
  scp tools/deploy/lab-pull.sh root@<ip>:/run/golem-lab-pull.sh
  ssh root@<ip> 'systemd-run --unit=golem-lab-pull --collect --setenv=PATH=/run/wrappers/bin:/run/current-system/sw/bin --setenv=GOLEM_LAB_BRANCH=main sh /run/golem-lab-pull.sh'
  ssh root@<ip> 'journalctl -fu golem-lab-pull'
  ```
- After a version reaches the lab: `tools/parity/golem-parity max@<ip>`.

## The next NixOS release (twice a year)

Nothing to do when it goes well: the lane makes the jump by itself on the
first weekly publish 28 days after the release branch appeared (or sooner
when the current release ends within 14 days; 26.05 ends 2026-12-31), if
every system builds and boots on it, and notifies "Standard moved to NixOS
YY.MM". Watch the lab laptops that night.

When it says **"NixOS YY.MM not ready yet"**, Standard stays on the current
release and the lane tries again every week. To fix:

1. `golem-lane release 26.11 --push`: branch `release-26.11` with both
   inputs moved, the gate built, the errors listed, the branch on GitHub.
2. Fix on `release-26.11` until `golem-lane release` reports every system
   builds. Read NixOS's release notes for renamed or removed options.
   Never touch `system.stateVersion`.
3. Lab round: `GOLEM_LAB_BRANCH=release-26.11` lab-pull on the lab laptops,
   reboot, golem-parity, use them.
4. Merge into `main` (or land just the fixes on `main` when they work on
   both releases). The lane publishes it like any version; installs take
   it over a week.

The May release usually brings a new LTS kernel series. Check the
out-of-tree drivers first: nvidia (open and legacy), facetimehd,
broadcom-sta. They broke on 7.2/7.3 (2026-10-27, `strncpy`). If one does not
build and nixpkgs has no fix yet, carry a patch the way
`system/Modular/quirks/facetimehd.nix` does, on `linuxPackages`.

## The signing key

`~/.local/share/golem-lane/cache-key.sec` on the build machine (mode 600).
Its public half is in `client.nix` (`standard.update.cache.publicKeys`) and in
golem-cache's README.

- **The backup** is the private repo github.com/maxpoww/golem-keys
  (`golem-cache-1.sec`; its README says how to restore it). Anyone who
  controls that GitHub account can already push `stable`, so the copy adds
  no new risk. Never make that repo public.
- **Rotate** (lost, or as hygiene): `nix key generate-secret --key-name
  golem-cache-2 > …/cache-key.sec`, add the new public key to
  `publicKeys` next to the old one, publish. When every machine runs that
  version, remove the old key.
- **Leaked**: remove the old key from `publicKeys` at once, and publish
  with the new one. Machines compile that one update, then use the cache.

## A new build machine

1. Its NixOS configuration imports `<Standard>/updates/builder.nix` and sets
   `standard.lane = { enable = true; user = "<maintainer>"; };`.
2. Copy the key to `~/.local/share/golem-lane/cache-key.sec` (600).
3. `gh auth login` as that user (push to Standard and golem-cache).
4. `golem-lane run --no-publish` once and read `golem-lane status`.

## First run ever (bootstrap)

`stable` and the first cache come from a version that is not on GitHub yet:

```sh
GOLEM_LANE_LOCAL=/home/max/Golem golem-lane run --base local/updates --no-publish   # build, test, cache
GOLEM_LANE_LOCAL=/home/max/Golem golem-lane run --base local/updates                # + publish main, stable
```

## Moving the cache off GitHub

Change the release URL in `client.nix` (`golem-cache-args`) and the upload
in `golem-lane.sh` (`cache()`), keep the key, publish. Machines on older
versions keep using GitHub until they update.

## Disk on the build machine

The gate's gc root (`~/.local/state/golem-lane/gcroots/gate`) keeps the last
published version's closure, so the next build reuses it. Logs go after 30
days. `export/` holds the last upload and is replaced each run.

## An update under way while the owner plays (measured 2026-11-25)

A running update is never frozen. It runs, with Golem's other background
jobs, in a slice of its own at the top of the tree (`golem.slice`,
`system/Modular/base/update-wait.nix`) whose share of the processor is idle
time only: alone it runs at full speed, beside a game it gets what the game
leaves. What was measured, in NixOS VMs with a real `nix-build` run by root
inside a one-shot unit, as the nightly update runs:

**Freezing.** `systemctl freeze` on the unit is refused: "Unit has a pending
job" (a one-shot has its start job pending for as long as it runs). The
kernel's own freezer (`cgroup.freeze`, behind systemd's back) does stop it,
and thawed it finishes; meanwhile another build, a store add, a build
through the daemon and a garbage collection all ran. But a frozen build
keeps what it holds — the rebuild lock (a dock install would wait for the end
of the game), a download's connection — and systemd does not know it is
stopped. Not used.

**Giving way.** A "game" (one counting thread a core) in `user.slice`, where
the owner's session lives, beside a build that burns every core
(`updates/experiments/yield-topology.nix`; four cores, each figure the
median of three 8-second rounds):

| The build runs… | The game keeps | The build keeps |
|---|---|---|
| in a unit with nothing set | 48 % | 52 % |
| as the update ran until now: `Nice=19`, `CPUWeight=20` | 48 % | 51 % |
| …with `CPUWeight=idle` set on the unit | 52 % | 46 % |
| in a slice of its own at the top, weights on the unit only | 48–49 % | 48–50 % |
| in that slice, `CPUWeight=idle` on the SLICE | **97 %** | **4 %** |

After the game the build was back at 100 % of its own speed, with the slice
still on idle time. The same on TWO cores (a stand-in for the lab's small
laptops; a two-thread game): 48 % in every row but the last, and **95 %**
there (the build 3 %), back to 100 % after. Why the unit's weights did nothing: `user.slice` and
`system.slice` share the processor between them by their own weights (100
each), so whatever ranks a job among system services is not seen by the
owner's session. A first helper that set `CPUWeight=idle` on the running unit
while the dock said "busy" (`golem-yield`, one night old) was measured at the
third row and taken out. Not measured yet: the lab's small computers, and
memory and disk (the build's I/O is in the idle class already; the run that
has not started still waits for the game to end, `golem-wait-busy`).

Run it again: `nix build --impure -L --expr 'let f = builtins.getFlake
(toString ./.); pkgs = import f.inputs.nixpkgs { system = "x86_64-linux"; };
in import ./updates/experiments/yield-topology.nix { inherit pkgs; }'` and
read the lines that begin with YIELD. It is an experiment, not a check: its
numbers move with the machine it runs on.
