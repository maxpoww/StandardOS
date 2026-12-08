# THE MACHINE'S LISTS, READ AS DATA (docs/system/Layout.md, "one door").
#
# /etc/nixos/machine/*.list are written by Standard's tools — the dock's app
# installer, the Modules page — through one root helper. They are the only
# way a choice made in the session reaches the system, so they are never Nix:
# a list is read as text, every line must be ONE name, and every name is
# looked up, never evaluated. Whatever a program manages to write there, the
# worst it gets is an app from nixpkgs installed for the owner.
#
#   # a comment
#   brave
#   kdePackages.kdenlive      (dots: a path inside nixpkgs)
#
# The same rule system/home/app-list.nix applies to the old layout's generated
# apps.nix; this is its plain-list twin.
{ lib }:

rec {
  # One name: letters, digits, and . _ - after the first character.
  nameLine = ''[[:space:]]*([a-zA-Z0-9_][a-zA-Z0-9._-]*)[[:space:]]*(#.*)?'';
  blankLine = ''[[:space:]]*(#.*)?'';

  # path → { names = [ … ]; refused = [ "line as written" … ]; }
  read = path:
    let
      lines = if path == null then [ ] else lib.splitString "\n" (builtins.readFile path);
      parsed = map (l: { line = l; m = builtins.match nameLine l; }) lines;
    in
    {
      names = lib.unique (map (p: builtins.head p.m) (lib.filter (p: p.m != null) parsed));
      refused = map (p: p.line)
        (lib.filter (p: p.m == null && builtins.match blankLine p.line == null) parsed);
    };

  # The apps list as a home-manager module: each name looked up in nixpkgs;
  # one nixpkgs does not have (renamed, removed, a typo) is skipped with a
  # warning instead of failing the whole system. lowPrio: an app the owner
  # adds never fails the batch by shipping a file Standard already ships.
  appsModule = path: { pkgs, lib, ... }:
    let
      list = read path;
      find = n: lib.attrByPath (lib.splitString "." n) null pkgs;
      # (A name that is there but is not a package — `lib`, `stdenv.cc` — is
      # no app either. Nor is one nixpkgs refuses TODAY — marked insecure or
      # broken upstream (WinBoat, RStudio, Sublime Text… on an old Electron or
      # OpenSSL, 04-Dec): it IS a derivation, and the build would stop the
      # moment it is read, taking every other app and the whole system update
      # with it. Tried here, as system/modules/lib.nix tries the modules'.)
      pkg = n: let p = find n; in
        if lib.isDerivation p && (builtins.tryEval (builtins.seq p.drvPath true)).success then p else null;
      missing = builtins.filter (n: pkg n == null) list.names;
    in
    {
      warnings =
        map (n: "Standard: '${n}' (machine/apps.list) is not a program in nixpkgs, or nixpkgs refuses it today (insecure or broken) — skipped") missing
        ++ map (l: "Standard: machine/apps.list: not a program name, ignored: ${builtins.toJSON l}") list.refused;
      home.packages = map lib.lowPrio (builtins.filter (p: p != null) (map pkg list.names));
      # WHAT WAS LEFT OUT, said to the dock (2026-12-08). The rebuild succeeds
      # with a program skipped, and the dock told the owner it was "ready": the
      # Modules page showed its switch on, and no program had come. The dock
      # reads this list (a name a line; launcher applier.rs, `was_skipped`),
      # says the program could not be installed and takes it off the owner's list.
      xdg.dataFile."golem/apps-skipped".text = lib.concatMapStrings (n: n + "\n") missing;
    };
}
