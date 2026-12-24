# setup/progress.jq — NIX'S PROGRESS, READ (the "Finishing the installation"
# screen: ../setup-screen.nix, proyectos/pantalla-terminando-de-instalar.md §2.6).
#
# nix writes what it does as one JSON event a line when it is asked for
# `--log-format internal-json` (golem-rebuild does, with GOLEM_REBUILD_LOG).
# These are the events nix's own progress bar reads; read here as the log is
# written, by ONE jq for the whole build — never a process per line:
#
#   tail -n +1 -F nix.log | jq -nrR --unbuffered \
#       --argjson carried 0 --argjson floor 0 -f progress.jq
#
# Out, one line each time what the screen shows changes:
#
#   <pct> <dl_done> <dl_total> <builds_done> <builds_total> <phase> <dl_kept>
#
#   pct       the bar's share of this build, 0 → 97 (97–100 is the
#             orchestrator's, for the last files): the preparation 0 → 50, the
#             downloads 50 → 85, the builds 85 → 97. It NEVER goes back, and
#             never below --argjson floor (the bar a try before this one reached)
#   dl_*      bytes downloaded and expected, with --argjson carried (what the
#             tries before this one downloaded): the total stays stable
#             across a retry, since what is in the store is no longer expected
#   builds_*  derivations built, and expected
#   phase     prepare | download | build | done
#   dl_kept   the bytes of the downloads THIS try finished whole: what the
#             next try passes as --argjson carried (a path cut half-way is
#             downloaded again from its start, so its half is not kept)
#
# THE EVENTS (confirmed on a log recorded on the dev box, 2026-12-22, nix
# 2.34: test/nix-internal.log):
#
#   start  {id, type, parent, fields}   an activity begins
#   result {id, type, fields}           105 progress [done, expected, running, failed]
#                                       106 expected [activity type, amount]
#   stop   {id}                         it ends
#
#   102 realise         its 106 [101, bytes]: the bytes the downloads will take
#   103 copyPaths       its 105: paths substituted, of how many
#   104 builds          its 105: derivations built, of how many
#   100 copyPath        one path from a cache; its own 105 counts UNPACKED bytes,
#                       every 8 KiB (most of the log) — not read
#   101 fileTransfer    a download; under a copyPath it is the path's NAR, and
#                       its 105 [done, total] are the bytes on the wire
#   105 build           one derivation being built
#   0   (unknown)       its text says: "evaluating derivation '…'", "copying
#                       '«github:…»/pkgs/…' to the store", "unpacking …"
#
# THE PREPARATION, BEFORE ANY DOWNLOAD OR BUILD, IS MOST OF THE TIME (the
# candidate ISO's step 5d, 2026-12-24, max-4c's row h3: test/nix-r2-h3.log.gz):
# nix fetches the flake's inputs' sources from github (nixpkgs is 55 MB),
# evaluates nixos-rebuild and realises it, evaluates the system (~1100 files
# of nixpkgs copied to the store), asks the cache which paths it has, and
# schedules the realise (13 700 of its events before the first byte): 3–4
# of the 5 minutes. The bar sat at "10 % — Preparing" through all of it, and nobody
# should watch a frozen bar for four minutes and reach for ESC or the power
# key. Nothing in that stretch says how much of it is left, so the bar moves
# by what nix has done so far — each activity begun, each piece of a source's
# download, and a little for each other event — on a curve that rises fast
# and then slower and slower, towards 50 and never quite there: wherever the
# preparation ends, the first download or build takes the bar to 50.
#
# NIXOS-REBUILD'S OWN REALISE IS PREPARATION TOO: nixos-rebuild first
# evaluates and realises its own new version (`…system.build.nixos-rebuild`),
# and only then the system. When that realise downloads or builds something
# (a newer nixpkgs than the one in the store), its end is not the build's: it
# is told by the evaluation that comes before it, and read as preparation.
#
# The ids are large (the process id shifted 32 bits): kept as their literal
# text (jq 1.7+ keeps a number's literal), never as arithmetic.

def num: if type == "number" then . else 0 end;

# The preparation's share of the bar, which it never quite reaches; the work
# (in steps, below) at which it is 63 % there; and what an event weighs: an
# activity begun, or a piece of a download whose bytes the bar does not
# count (a source's, a narinfo's, nixos-rebuild's own), 1 — any other event,
# 1/20.
def prepBand: 50;
def prepScale: 1200;
def prepLight: 0.05;

def summary:
  (.ftDone + ([.ft[][0]] | add // 0)) as $got
  | (if .dlExp > $got then .dlExp else $got end) as $exp
  | ($got + $carried) as $done
  | ($exp + $carried) as $total
  | (.builds[0] | num) as $bd
  | ([(.builds[1] | num), $bd] | max) as $bt
  | (if .realiseDone then "done"
     elif .building and ($exp == 0 or $got >= $exp) then "build"
     elif .realise and $exp > 0 then "download"
     elif .building then "build"
     else "prepare" end) as $phase
  | (if $exp > 0 then [($done / $total), 1] | min
     elif .building or .realiseDone then 1
     else 0 end) as $dl
  | (if $bt > 0 then [($bd / $bt), 1] | min
     elif .realiseDone then 1
     else 0 end) as $b
  | (if .realiseDone then 97
     elif $phase != "prepare" then (prepBand + (85 - prepBand) * $dl + 12 * $b | floor)
     else (prepBand * (1 - ((0 - .prep / prepScale) | exp)) | floor) end) as $raw
  | ([$raw, .pct, $floor] | max | if . > 97 then 97 else . end) as $pct
  | { pct: $pct, line: "\($pct) \($done) \($total) \($bd) \($bt) \($phase) \(.kept)" };

def step($e):
  ($e.id | tostring) as $id
  | if $e.action == "start" then
      .types[$id] = $e.type
      | .prep += 1
      | if $e.type == 0 and (($e.text // "") | startswith("evaluating derivation ")) then
          .prelude = ($e.text | endswith(".system.build.nixos-rebuild'"))
        # (nixos-rebuild's own realise, and all that happens in it: preparation.)
        elif .preId != null then .
        elif $e.type == 102 and .prelude then .preId = $id
        elif $e.type == 101 and (.types[($e.parent // 0) | tostring] == 100) then .ft[$id] = [0, 0]
        # (A new realise is under way: "done" is the last one's word, not this one's.)
        elif $e.type == 102 then .realise = true | .realiseDone = false
        elif $e.type == 105 then .building = true
        else . end
    elif $e.action == "result" then
      (.types[$id]) as $t
      | .prep += (if $e.type == 105 and $t == 101 and (.ft | has($id) | not) then 1 else prepLight end)
      | if .preId != null then .
        elif $e.type == 105 then
          if $t == 101 and (.ft | has($id)) then .ft[$id] = [($e.fields[0] | num), ($e.fields[1] | num)]
          elif $t == 104 then .builds = $e.fields
          elif $t == 103 then .subs = $e.fields
          else . end
        elif $e.type == 106 and $t == 102 and ($e.fields[0] == 101) then .dlExp = ($e.fields[1] | num)
        else . end
    elif $e.action == "stop" and $id == .preId then
      .preId = null | del(.types[$id])
    elif $e.action == "stop" then
      # A REALISE THAT DID NOTHING IS NOT THE BUILD'S END (the candidate ISO's
      # r2, 2026-12-24, test/nix-r2.log): nixos-rebuild's evaluation realises
      # first — nothing to download, nothing built — and its stop pinned the
      # bar at 97 for the whole build that followed (377 derivations, 6 min).
      # Only a realise that downloaded or built something ends the bar.
      (if .types[$id] == 102 and (.dlExp > 0 or .ftDone > 0 or ((.builds[0] | num) > 0))
       then .realiseDone = true else . end)
      | (if .ft | has($id) then
           .ftDone += .ft[$id][0]
           | (if .ft[$id][1] > 0 and .ft[$id][0] >= .ft[$id][1] then .kept += .ft[$id][1] else . end)
           | del(.ft[$id])
         else . end)
      | del(.types[$id])
    else . end;

foreach (inputs
         | select(startswith("@nix "))
         | .[5:]
         | try fromjson catch empty
         | select(type == "object")) as $e
  ( { types: {}, ft: {}, ftDone: 0, kept: 0, dlExp: 0, builds: [0, 0, 0, 0], subs: [0, 0, 0, 0],
      realise: false, realiseDone: false, building: false, prep: 0, prelude: false, preId: null,
      pct: 0, last: "", out: null };
    step($e)
    | summary as $s
    | .pct = $s.pct
    | if $s.line != .last then .last = $s.line | .out = $s.line else .out = null end;
    select(.out != null) | .out )
