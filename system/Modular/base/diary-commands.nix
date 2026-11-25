# base/diary-commands — the two programs of Golem's diary (./diary.nix says
# what it is), in a file of their own so that the check builds them alone
# (checks.diary: ./diary-test.nix).
{ pkgs, lib, golemSay }:

rec {
  # THE WRITER. Root's jobs call it where they used to be silent:
  #
  #   golem-diary "Installed {0}" "$name" -- job=apps who=you undo=app-remove:"$attr"
  #
  # The message first, as golem-say takes one (English, holes {0} {1} …; it
  # is the key the reader translates, so every literal said here is checked
  # against the catalogues by system/i18n/check.sh), then its values, then
  # `--` and what the line is:
  #   job=   which of Golem's jobs (a closed list; anything else is "other")
  #   who=   golem (by itself) · you (the owner asked) · ai
  #   ok=no  it did not work (a line is written for that too)
  #   why=   a second message, said under the first
  #   undo=  how it can be undone: a KIND of a closed list, and for an app
  #          its name. Never a command: the reader has its own way for each.
  #
  # IT ONLY ADDS. There is no word here to change a line or to take one out.
  # It never fails its caller, as golem-say never does: a diary that cannot
  # be written must not stop an install.
  write = pkgs.writeShellApplication {
    name = "golem-diary";
    bashOptions = [ "nounset" "pipefail" ];
    runtimeInputs = [ pkgs.coreutils pkgs.jq pkgs.util-linux ];
    text = ''
      # (GOLEM_DIARY_DIR: the check's own folder.)
      dir="''${GOLEM_DIARY_DIR:-/var/lib/golem-diary}"
      file="$dir/diary.jsonl"
      if [ "$#" -eq 0 ]; then
        echo "usage: golem-diary MESSAGE [VALUE…] [-- job=… who=… ok=no why=MESSAGE undo=KIND[:NAME]]" >&2
        exit 2
      fi
      what=$1
      shift
      exec < /dev/null   # a caller's `while read` loop keeps all of its own

      values=()
      meta=0
      job=other; who=golem; ok=true; why=""; undo=none; name=""
      for a in "$@"; do
        if [ "$meta" = 0 ]; then
          if [ "$a" = -- ]; then meta=1; else values+=("$a"); fi
          continue
        fi
        case "$a" in
          job=*) job=''${a#job=} ;;
          who=*) who=''${a#who=} ;;
          ok=no) ok=false ;;
          ok=yes) ok=true ;;
          why=*) why=''${a#why=} ;;
          undo=*)
            undo=''${a#undo=}
            case "$undo" in *:*) name=''${undo#*:}; undo=''${undo%%:*} ;; esac
            ;;
          *) echo "golem-diary: not a word it knows, left out: $a" >&2 ;;
        esac
      done

      # CLOSED LISTS: what is not on one is written as the plainest of it.
      case "$job" in apps | modules | update | browser | clean | back | hold | network | setup) ;; *) job=other ;; esac
      case "$who" in golem | you | ai) ;; *) who=golem ;; esac
      case "$undo" in
        app-remove | app-install)
          # (A package's name and nothing else, as the app list takes one.)
          if ! [[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then undo=none; name=""; fi
          ;;
        hold-off | go-back) name="" ;;
        *) undo=none; name="" ;;
      esac
      if [ -z "$what" ]; then exit 0; fi

      # The values reach jq as named strings v0 v1 …, never as its own
      # arguments (a value may start with "-"): golem-say's way.
      named=()
      i=0
      for v in "''${values[@]}"; do
        named+=(--arg "v$i" "$v")
        i=$((i + 1))
      done
      line=$(jq -cn --arg what "$what" --arg job "$job" --arg who "$who" --arg why "$why" \
        --arg undo "$undo" --arg name "$name" --argjson ok "$ok" --argjson at "$(date +%s)" \
        --argjson n "$i" "''${named[@]}" '
          { v: 1, at: $at, job: $job, who: $who, ok: $ok, what: $what,
            values: [ range(0; $n) | $ARGS.named["v\(.)"] ] }
          + (if $why == "" then {} else { why: $why } end)
          + (if $undo == "none" then {} else { undo: ({ kind: $undo } + (if $name == "" then {} else { name: $name } end)) } end)
        ') || exit 0

      # One writer at a time. The folder is root's; who may READ is said on
      # the folder (./diary.nix: the owner, by name, for every file made in
      # it) and is not this program's to decide. Past 4 MB the file becomes
      # the one older file kept beside it.
      cannot() { echo "golem-diary: $dir cannot be written here (only root's jobs keep the diary)" >&2; exit 0; }
      if [ ! -d "$dir" ]; then
        mkdir -p "$dir" 2> /dev/null || cannot
        chmod 750 "$dir" 2> /dev/null || true
      fi
      # THE LOCK IS ROOT'S ALONE, outside the folder, and is never waited for
      # without end (review, 2026-11-25). In the folder the owner could open
      # it — the folder hands every file in it to the owner to read — and a
      # lock held on it stopped every job of root's that writes a line, with
      # the rebuild lock in its hand. Ten seconds; then the line is added
      # without it (one short line added to a file's end is whole by itself)
      # and only the turning over of a full file is left for the next writer.
      # (GOLEM_DIARY_LOCK: the check's own. The redirection is in braces so
      # that only ITS error is thrown away, not every later one.)
      lock="''${GOLEM_DIARY_LOCK:-/run/golem-diary.lock}"
      [ -w "$dir" ] || cannot
      ( umask 077; : >> "$lock" ) 2> /dev/null || true
      locked=0
      if { exec 9>> "$lock"; } 2> /dev/null && flock -w 10 9; then locked=1; fi
      if [ "$locked" = 1 ] && [ -f "$file" ] && [ "$(stat -c %s "$file" 2> /dev/null || echo 0)" -gt $(( 4 * 1024 * 1024 )) ]; then
        mv -f "$file" "$dir/diary.1.jsonl" || true
      fi
      printf '%s\n' "$line" >> "$file" || echo "golem-diary: could not write $file" >&2
      chmod 640 "$file" 2> /dev/null || true
      exit 0
    '';
  };

  # THE READER, in plain words: `diary` (the last twenty lines), `diary 50`,
  # `diary all`. Each line in the owner's language, as golem-say says it.
  read = pkgs.writeShellApplication {
    name = "diary";
    bashOptions = [ "nounset" "pipefail" ];
    runtimeInputs = [ pkgs.coreutils pkgs.jq golemSay ];
    text = ''
      dir="''${GOLEM_DIARY_DIR:-/var/lib/golem-diary}"
      many="''${1:-20}"
      case "$many" in
        all) many=1000000 ;;
        *[!0-9]* | "") echo "diary: a number of lines, or all" >&2; exit 2 ;;
      esac
      files=()
      for f in "$dir/diary.1.jsonl" "$dir/diary.jsonl"; do
        if [ -f "$f" ]; then
          if [ ! -r "$f" ]; then
            golem-say "Golem's diary can be read after the next restart."
            exit 0
          fi
          files+=("$f")
        fi
      done
      if [ "''${#files[@]}" -eq 0 ]; then
        golem-say "Golem has written nothing in its diary yet."
        exit 0
      fi
      # Each entry's parts, one a line (as JSON where a part may hold
      # anything: a line break in a value stays inside its own part).
      cat "''${files[@]}" | tail -n "$many" | while IFS= read -r line; do
        mapfile -t part < <(jq -r 'select(type == "object" and (.what | type) == "string")
          | (.at // 0 | tostring), (.who // "golem"), (if .ok == false then "no" else "yes" end),
            (.undo.kind // "none"), (.what | @json), ((.why // "") | tostring | @json),
            ((.values // []) | map(tostring) | @json)' <<< "$line" 2> /dev/null)
        [ "''${#part[@]}" -eq 7 ] || continue
        at=''${part[0]}; who=''${part[1]}; ok=''${part[2]}; undo=''${part[3]}
        what=$(jq -r . <<< "''${part[4]}" 2> /dev/null) || continue
        why=$(jq -r . <<< "''${part[5]}" 2> /dev/null) || why=""
        vals=()
        while IFS= read -r -d "" v; do vals+=("$v"); done < <(jq --raw-output0 '.[]' <<< "''${part[6]}" 2> /dev/null)
        said=$(golem-say "$what" "''${vals[@]}")
        case "$who" in
          you) by=$(golem-say "You") ;;
          ai) by=$(golem-say "AI") ;;
          *) by="Golem" ;;
        esac
        mark=""
        if [ "$ok" = no ]; then mark=" ✗"; fi
        printf '%s  %-6s %s%s\n' "$(date -d "@$at" '+%F %H:%M' 2> /dev/null || echo "$at")" "$by" "$said" "$mark"
        if [ -n "$why" ]; then printf '%*s%s\n' 25 "" "$(golem-say "$why")"; fi
        if [ "$undo" != none ]; then printf '%*s%s\n' 25 "" "$(golem-say "It can be undone from the Golem page.")"; fi
      done
    '';
  };
}
