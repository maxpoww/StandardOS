# The owner's app list, READ AS DATA (18-Nov), never imported as a module.
#
# waverunner-apply turns the list the dock keeps (packages.list) into a
# generated file in the checkout: hosts/target/apps.nix on the modular
# desktop, system/home/waverunner-packages.nix on the old profile. That file
# is the owner's and outside the seal (golem-seal.nix), so whatever is in it
# may have been written by any program running as the owner. Imported as a
# home module it was code in root's builds, and a home module can even rename
# the user its activation runs as (home.username = "root"): the next nightly
# update then ran it as root (checked by evaluation, 18-Nov). Now only lines
# that are one app name, indented, count:
#     "android-studio"        (the generator's shape since 2026-10-02)
#     android-studio          (older lists)
# every other line is ignored, and each name is looked up in nixpkgs, never
# evaluated. The generated file keeps its module shape, so an older Standard
# (going back a version) still reads it.
#
#   path: the generated file (a path in the flake's source), or null.
path:
{ pkgs, lib, ... }:
let
  nameLine = ''[[:space:]]+"?([a-zA-Z0-9][a-zA-Z0-9._-]*)"?[[:space:]]*'';
  wanted = if path == null then [ ] else
    map builtins.head (lib.filter (m: m != null)
      (map (builtins.match nameLine) (lib.splitString "\n" (builtins.readFile path))));
  # LOOKED UP, not referenced: a name nixpkgs does not have (a bad entry, an
  # app a nixpkgs update renamed or removed) is skipped with a warning instead
  # of failing the whole system (ASUS dogfood, 2026-10-02).
  # Nor one nixpkgs refuses today (insecure or broken upstream: it is there,
  # and the build would stop the moment it is read — every app with it,
  # 04-Dec). Tried, as system/modules/lib.nix tries the modules'.
  find = n:
    let p = lib.attrByPath (lib.splitString "." n) null pkgs; in
    if p != null && (!lib.isDerivation p || (builtins.tryEval (builtins.seq p.drvPath true)).success) then p else null;
  missing = builtins.filter (n: find n == null) wanted;
in
{
  warnings = map (n: "waverunner: '${n}' is not in nixpkgs (renamed or removed?), or nixpkgs refuses it today (insecure or broken) — skipped") missing;
  # WHAT WAS LEFT OUT, said to the dock (2026-12-08). The rebuild succeeds
  # with a program skipped, and the dock told the owner it was "ready": the
  # Modules page showed its switch on, and no program had come. The dock
  # reads this list (a name a line; launcher applier.rs, `was_skipped`),
  # says the program could not be installed and takes it off the owner's list.
  xdg.dataFile."golem/apps-skipped".text = lib.concatMapStrings (n: n + "\n") missing;
  # lowPrio: an app the owner adds must never fail the whole batch by shipping
  # a file Standard already ships; Standard's copy wins the shared paths (mpv,
  # 2026-09-29).
  home.packages = map lib.lowPrio (builtins.filter (p: p != null) (map find wanted));
}
