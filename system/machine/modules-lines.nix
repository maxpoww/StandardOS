# machine/modules-lines — THE DOCK'S MODULES, from the owner's file to the
# folder's list. The half of apps.nix's door that is the modules', as a
# program of its own so that it is proven alone (checks.machine-modules-lines):
# text in, text out, nothing else read or written.
#
#   standard-modules-lines THEIRS [OURS] > NEW
#
#   THEIRS  the owner's ~/.config/waverunner/modules.list as root took it:
#           a header line, then one module NAME a line (the dock's catalog's:
#           "Gaming", "Music Production"), a final newline.
#   OURS    /etc/nixos/machine/modules.list as it is now (it may not exist).
#   NEW     OURS with the dock's block replaced: what was written by hand
#           above the block stays, and under it one `<id>:chosen` for every
#           line of THEIRS that IS the name of a module Standard has.
#
#   exit 0  NEW is whole.
#   exit 3  THEIRS is cut off (no header, or no final newline — a full disk,
#           a read in the middle of a write): the caller changes nothing.
#
# A line of THEIRS is only ever COMPARED, whole, with the names below. It is
# never part of a path, a pattern, a command or the output.
{ pkgs, lib }:

let
  # `<id><TAB><name>`: the modules there are (lib.nix's `categories`). CLOSED.
  names = pkgs.writeText "standard-module-names"
    (lib.concatStrings (lib.mapAttrsToList (id: name: "${id}\t${name}\n")
      (import ../modules/lib.nix { inherit lib; }).categories));
in
pkgs.writeShellApplication {
  name = "standard-modules-lines";
  bashOptions = [ "nounset" "pipefail" ];
  runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ];
  text = ''
    theirs=$1
    ours=''${2:-}
    mark="# --- Modules switched on in the dock (written by waverunner-apply: the lines below are replaced) ---"

    if ! head -n 1 "$theirs" | grep -q '^# waverunner modules' || [ -n "$(tail -c 1 "$theirs")" ]; then
      exit 3
    fi

    # What was written by hand stays: everything above the dock's block.
    # (A line that cannot be written — a full disk — ends it there, loudly:
    # a list that lost what was written by hand must never look whole.)
    if [ -n "$ours" ] && [ -f "$ours" ]; then
      while IFS= read -r kept || [[ -n "$kept" ]]; do
        [[ "$kept" == "$mark" ]] && break
        printf '%s\n' "$kept" || exit 4
      done < "$ours"
    else
      echo "# The app modules that are on: <module> or <module>.<program> a line." || exit 4
      echo "# By hand: above the dock's block. Data, never code." || exit 4
    fi
    echo "$mark" || exit 4

    # EVERY LINE IS THE NAME OF A MODULE STANDARD HAS, or it is not written.
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="''${line%%#*}"
      line="''${line#"''${line%%[![:space:]]*}"}"
      line="''${line%"''${line##*[![:space:]]}"}"
      [[ -n "$line" ]] || continue
      id=""
      while IFS=$'\t' read -r tid tname; do
        if [[ "$line" == "$tname" ]]; then id="$tid"; break; fi
      done < ${names}
      if [[ -n "$id" ]]; then
        echo "$id:chosen"
      else
        printf 'standard-modules-lines: not a module Standard has, left out: %q\n' "$line" >&2
      fi
    done < "$theirs" | sort -u
  '';
}
