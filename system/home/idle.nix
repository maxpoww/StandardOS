# The owner's idle behaviour (parity P11, 2026-09-30). Before this a Standard
# laptop left alone never dimmed, locked or slept: the screen stayed on at
# full brightness, unlocked, until the battery ran out.
#
#   5 min   lock (hyprlock, called directly: see `lock` below; unlock with the
#           owner's password)
#   6 min   screen off (the compositor's dpms through Hyprland's Lua dispatch,
#           golem-dpms below; `hyprctl dispatch dpms off` does NOT exist here)
#   15 min  suspend (the lid does suspend-then-hibernate on its own, base/power)
#   any sleep  locks first, and waits for the lock to be on the screen (THE
#              LOCK BEFORE SLEEP below) — under caffeine too, everywhere
#
# A video, a call or anything that takes a systemd idle inhibitor keeps all
# three away (ignore_dbus_inhibit = false). Both daemons are user services tied
# to graphical-session.target. The lock screen's PAM service is the system's
# (system/Modular/desktop/idle.nix).
#
# CAFFEINE (Max, 2026-09-30: "configure a caffeine and toggle it on so they
# stay awake"): `caffeine on|off|status`. On does two things:
#   - hypridle runs without its timed steps (no lock, no screen-off, no idle
#     suspend) while ~/.config/golem/caffeine is there; it still locks before
#     any sleep (until 2026-11-25 it did not run at all, and a sleep under
#     caffeine woke up unlocked);
#   - a systemd inhibitor on the LID SWITCH only, so closing the lid does
#     not sleep it either.
# Never on "sleep": that also refused the low-battery suspend — the dock's
# own "5% and discharging — suspending" (ThinkPad, 2026-10-01 20:00, on
# battery with caffeine on) and logind's/UPower's. Staying awake must never
# mean running the battery flat.
# The inhibitor alone was the first version and it did NOT keep the screen on:
# hypridle reads Wayland and D-Bus (org.freedesktop.ScreenSaver) inhibits, not
# systemd ones, so both laptops kept locking at 5 min and blanking at 6 with
# caffeine "on" (2026-10-01, ThinkPad: locks at 23:57, 00:17, 00:24).
# Nothing is removed; off brings every step back. The choice is a file
# (~/.config/golem/caffeine), so it survives a reboot, a relogin and a
# home-manager switch (which restarts hypridle: golem-hypridle reads the file).
#
# standard.home.idle.enable = false (a machine's own layer) drops the timed
# steps only; hyprlock, Super+L and the lock before sleep stay. The dev box
# sets it: builds and agent sessions run there unattended, and a suspend would
# stop them.
#
# THE LOGIN (Max, 2026-10-28: "tenemos que poner una pantalla de login … ¿se
# puede usar la misma que la pantalla de bloqueo?"): the same lock screen is
# the desktop's first screen (lock --login, the first thing
# hyprland.lua starts). standard.home.loginLock.enable = false opens the desktop
# at once, as before.
{ config, lib, pkgs, ... }:

let
  # The dock's command: on the PATH on an install, the live checkout's on
  # the dev box (as the Hyprland binds' — hyprland.nix's `ctl` fact).
  dockCtl =
    if config.standard.home.devCheckout then "/home/max/launcher/target/debug/waverunner-ctl" else "waverunner-ctl";
  # The display's power by ACTION: Standard's Hyprland takes
  # hl.dsp.dpms({ action = "on" | "off" | "toggle" }). A bare string is IGNORED
  # and the call TOGGLES: after a wake-up the screen was already on, the "on"
  # turned it off, and both laptops woke to a dark screen with the keyboard
  # alive (2026-09-30; the first test, off then on, could not tell the two
  # apart). A script, not an inline command: hypridle's config language
  # would read the braces.
  # And the dock is told: a wallpaper that MOVES holds still while the
  # screen is off and goes on when it is back (it cost a tenth of a core
  # with nobody to see it; launcher `App::wallpaper_hold`). Never in the
  # way: no dock, or one that does not know the word, changes nothing.
  golemDpms = pkgs.writeShellScript "golem-dpms" ''
    case "$1" in
      off) ${dockCtl} wallpaper hold screen >/dev/null 2>&1 || true ;;
      on)  ${dockCtl} wallpaper go screen >/dev/null 2>&1 || true ;;
    esac
    exec hyprctl dispatch "hl.dsp.dpms({ action = \"$1\" })"
  '';
  dpms = state: "${golemDpms} ${state}";
  # hyprlock DIRECTLY, never `loginctl lock-session`: Standard's session is
  # greeter-class (greetd's default_session) and logind answers "Session does
  # not support lock screen" (seen live on the MacBook, 2026-09-30: the 5-min
  # lock never happened, the 6-min screen-off did). hyprlock locks through
  # the compositor's own session-lock protocol, which needs no logind.
  # The lock screen is the COMPOSITOR's child, never hypridle's. Started from
  # hypridle it lived in hypridle.service's cgroup, so a home-manager switch
  # that restarted hypridle while the screen was locked killed hyprlock with
  # it; Hyprland keeps a session locked when its lock client dies, so both
  # laptops froze on the lock screen's last frame, clock and all, and no
  # input could unlock them (2026-09-30). Super+L launches it the same way.
  # (No look for a running one here: `lock` knows which is this desktop's.
  # `pidof hyprlock` missed a wrapped one, and counted one a crashed desktop
  # had left behind.)
  golemLock = pkgs.writeShellScript "golem-lock" ''
    exec hyprctl dispatch 'hl.dsp.exec_cmd("${golemLockScreen}/bin/lock")'
  '';
  lock = "${golemLock}";
  # THE LOCK BEFORE A SLEEP takes no picture of the desktop (2026-12-03, the
  # lock's security review of 2026-11-29, (d)): logind waits for the lock
  # only so long (InhibitDelayMaxSec, desktop/idle.nix), and the pictures were
  # up to 2 s of it — on a slow machine the sleep could come first and the
  # wake show the desktop for a moment. The card stands on the wallpaper
  # then, as at the login.
  golemLockSleep = pkgs.writeShellScript "golem-lock-sleep" ''
    exec hyprctl dispatch 'hl.dsp.exec_cmd("${golemLockScreen}/bin/lock --sleep")'
  '';
  # AFTER A SLEEP: the screen on, and a lock screen that may no longer offer
  # the fingerprint goes (`lock --after-sleep`: a hibernation forgot the
  # password typed since the start).
  golemAfterSleep = pkgs.writeShellScript "golem-after-sleep" ''
    ${golemDpms} on
    exec ${golemLockScreen}/bin/lock --after-sleep
  '';
  hyprlockPkg = config.programs.hyprlock.package;
  # THE PLAIN LOCK SCREEN: the same screen without anything the owner's side
  # writes (the palette file, the word in their language). `lock` falls back
  # to it when the lock screen will not stay up with the owner's: a plain
  # lock beats a session frozen locked.
  plainLockConf = pkgs.writeText "hyprlock-plain.conf" (lib.hm.generators.toHyprconf {
    attrs = removeAttrs lockSettings [ "source" ];
    inherit (config.programs.hyprlock) importantPrefixes;
  });
  # THE COUNTDOWN LOCK SCREEN (desktop/lockout.nix): the same screen, and in
  # the field's place why there is none and how long is left. (Its look is
  # for later; 2026-11-25.)
  # (With the curtain and the card: the countdown is on the card, in the
  # field's place, and the card stays — nothing to type, nothing to hide.)
  countdownOf = base: removeAttrs base [ "input-field" ] // lib.optionalAttrs (base ? stages) {
    stages = base.stages // { start = "auth"; rest_after = 0; click_away = 0; };
  } // {
    label = base.label ++ [
      {
        monitor = "";
        show = "auth";
        text = "cmd[update:60000] ${golemLockCountdown}/bin/golem-lock-countdown --why";
        font_size = 14;
        color = "$golem_ink";
        position = "0, -36";
        halign = "center";
        valign = "center";
      }
      {
        monitor = "";
        show = "auth";
        text = "cmd[update:1000] ${golemLockCountdown}/bin/golem-lock-countdown";
        font_size = 20;
        color = "$golem_danger";
        position = "0, -70";
        halign = "center";
        valign = "center";
      }
    ];
  };
  countdownSettings = countdownOf standardSettings;
  countdownConf = pkgs.writeText "hyprlock-countdown.conf" (lib.hm.generators.toHyprconf {
    attrs = countdownSettings;
    # (The palette file first, as the field's own config has it.)
    importantPrefixes = config.programs.hyprlock.importantPrefixes ++ [ "source" ];
  });
  # (And plain, for a countdown that keeps dying with the owner's look.)
  countdownPlainConf = pkgs.writeText "hyprlock-countdown-plain.conf" (lib.hm.generators.toHyprconf {
    attrs = removeAttrs (countdownOf lockSettings) [ "source" ];
    inherit (config.programs.hyprlock) importantPrefixes;
  });
  # How long the lockout has left, read the way pam_faillock decides it
  # (Linux-PAM 1.7 check_tally): the owner's count file (/etc/golem/lockout
  # says where and the numbers), 64-byte records — status at byte 54, time at
  # 56 —; of the valid ones, those less than fail_interval older than the
  # newest; `deny` of them or more and the newest + unlock_time still ahead:
  # that many seconds. No file, no numbers: nothing is locked.
  #   golem-lock-countdown          "Try again in 9:41", in the owner's language
  #   golem-lock-countdown --why    "Too many wrong passwords"
  #   golem-lock-countdown --left   the seconds (0: not locked out)
  #   golem-lock-countdown --file   the count's file
  # The words are asked of golem-say once a lockout (cached in the runtime
  # dir; `lock` clears it as the countdown starts): the label asks every second.
  golemSay = pkgs.callPackage ../i18n/golem-say.nix { };
  golemLockCountdown = pkgs.writeShellScriptBin "golem-lock-countdown" ''
    conf=/etc/golem/lockout
    dir= deny= unlock_time= fail_interval=
    if [ -r "$conf" ]; then
      while IFS='=' read -r k v; do
        case $k in
          dir) dir=$v ;;
          deny) deny=$v ;;
          unlock_time) unlock_time=$v ;;
          fail_interval) fail_interval=$v ;;
        esac
      done < "$conf"
    fi
    file=
    [ -n "$dir" ] && file=$dir/$(${pkgs.coreutils}/bin/id -un)
    left() {
      local now latest=0 n=0 failures=0 w t
      local -a times=()
      [ -n "$file" ] && [ -n "$deny" ] && [ -r "$file" ] && [ -s "$file" ] || { echo 0; return; }
      now=$(${pkgs.coreutils}/bin/date +%s)
      while read -r -a w; do
        [ "''${#w[@]}" -eq 8 ] || continue
        (( (w[6] >> 48) & 1 )) || continue
        t=''${w[7]}
        times+=("$t")
        (( t > latest )) && latest=$t
      done < <(${pkgs.coreutils}/bin/od -An -v -t u8 -w64 "$file")
      for t in "''${times[@]}"; do
        (( latest - t < fail_interval )) && failures=$((failures + 1))
      done
      if (( failures >= deny && latest + unlock_time > now )); then
        echo $((latest + unlock_time - now))
      else
        echo 0
      fi
    }
    words() {
      local run cache
      run="''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}/golem"
      cache=$run/lockout-words
      if [ ! -s "$cache" ]; then
        ${pkgs.coreutils}/bin/mkdir -p "$run"
        { ${golemSay}/bin/golem-say "Too many wrong passwords"
          ${golemSay}/bin/golem-say "Try again in {0}"; } > "$cache.$$" && ${pkgs.coreutils}/bin/mv -f "$cache.$$" "$cache"
      fi
      { read -r why; read -r again; } < "$cache"
    }
    case "''${1:-}" in
      --file) echo "$file" ;;
      --left) left ;;
      --why) words; echo "$why" ;;
      *)
        s=$(left)
        if [ "$s" -gt 0 ]; then
          words
          printf '%s\n' "''${again//\{0\}/$(printf '%d:%02d' $((s / 60)) $((s % 60)))}"
        fi ;;
    esac
  '';
  # WHAT THE LOCK SCREEN SHOWS THAT CHANGES (the Standard lock screen, Max
  # 2026-11-27: "build the standard"): golem-lock-feed.sh, run by `lock` while
  # the screen is locked, writes each part into $XDG_RUNTIME_DIR/golem/lock;
  # hyprlock's labels read those files themselves (Golem's hyprlock patch,
  # desktop/hyprlock-patches/hyprlock-file-labels.patch).
  golemLockFeed = pkgs.writeShellScript "golem-lock-feed" (''
    export PATH=${lib.makeBinPath (with pkgs; [ coreutils util-linux playerctl ])}''${PATH:+:$PATH}
  '' + builtins.readFile ./golem-lock-feed.sh);
  # Its parts' files, as hyprlock names them (relative: the runtime dir's).
  feedPart = part: "golem/lock/${part}";
  icons = "JetBrainsMono Nerd Font Propo";
  # THE STANDARD'S PARTS (the study's nine; what every desktop's lock screen
  # shows): the day, whose computer, Caps Lock, the fingerprint's words, the
  # notifications that came, the network and the battery, what plays with
  # its three buttons, and sleep (the weather was one, then gone: Max,
  # 2026-11-28, "get rid of the weather"). Laid out round the clock and the
  # field (the clock up, the field under the picture; the corners for the
  # machine's state; what plays at the foot). Not on the plain lock screen.
  # THE CURTAIN AND THE CARD (Max, 2026-11-27: "show the desktop behind the
  # blur … clock high on resting (and clicking) and go to card when a key is
  # pressed"; lab "E", Standard Lock Looks). Two screens in one lock screen
  # (Golem's hyprlock patch hyprlock-stages.patch: a widget's `show`):
  #   rest  the curtain — the wallpaper, the day and a big thin clock high up,
  #         what plays with its buttons, what came while away,
  #         "Press any key to unlock". Clicks work here.
  #   auth  the card — the desktop as it was, blurred and dimmed, one card with
  #         the picture, the name, the field, Caps Lock, the fingerprint's line;
  #         a small clock above. The first key brings it and is typed there;
  #         Escape, or 10 s with nothing typed, the curtain again. At once,
  #         no fade.
  #   always  the network and the battery, Sleep.
  # The curtain hangs from the top edge (px down), so it fits a short screen;
  # the card stands in the middle.
  standardLabels = [
    # rest
    { show = "rest"; text = "file[update:5000] ${feedPart "date"}"; font_size = 17; position = "0, -200"; valign = "top"; }
    { show = "rest"; text = "<span font_features='tnum'>$golem_time</span>"; font_size = 112; font_family = "Inter ExtraLight"; position = "0, -228"; valign = "top"; shadow_size = 5; }
    { show = "rest"; text = "file[update:1000] ${feedPart "media"}"; font_size = 14; position = "0, -410"; valign = "top"; }
    { show = "rest"; text = "file[update:1000] ${feedPart "prev"}"; font_size = 16; position = "-56, -446"; valign = "top"; onclick = "${pkgs.playerctl}/bin/playerctl previous"; }
    { show = "rest"; text = "file[update:1000] ${feedPart "play"}"; font_size = 16; position = "0, -446"; valign = "top"; onclick = "${pkgs.playerctl}/bin/playerctl play-pause"; }
    { show = "rest"; text = "file[update:1000] ${feedPart "next"}"; font_size = 16; position = "56, -446"; valign = "top"; onclick = "${pkgs.playerctl}/bin/playerctl next"; }
    { show = "rest"; text = "file[update:2000] ${feedPart "notes"}"; font_size = 13; position = "0, -500"; valign = "top"; text_align = "center"; }
    { show = "rest"; text = "<span alpha='55%'>$golem_hint</span>"; font_size = 13; position = "0, 60"; valign = "bottom"; }
    # auth
    { show = "auth"; text = "<span font_features='tnum'>$golem_time</span>"; font_size = 40; font_family = "Inter ExtraLight"; position = "0, -90"; valign = "top"; }
    { show = "auth"; text = "file[update:60000] ${feedPart "name"}"; font_size = 18; position = "0, 28"; }
    { show = "auth"; text = "file[update:250] ${feedPart "caps"}"; font_size = 13; color = "$golem_warn"; position = "0, -86"; }
    { show = "auth"; text = "<span alpha='55%'>$FPRINTPROMPT</span>"; font_size = 12; position = "0, -158"; }
    # THE BATTERY'S COUNTDOWN before a hibernate (2026-11-30: at 5 % every
    # wake hibernated again seconds later, and the lock screen said nothing —
    # three wakes of lock screen then black). The dock writes it while the
    # countdown runs (waverunner's battery.rs: "Battery empty — connect the
    # charger" and the seconds left, the alert symbol red); no file, no words.
    # Under the clock (Max, 2026-12-01, seeing it at the foot: "it should be
    # under the clock"): on the curtain in the music's place — what plays
    # steps aside while it counts (golem-lock-feed.sh) — and on the card
    # under its small clock, over the glass, at the design's size whatever
    # size the card was made (`zoom = screen`, Golem's hyprlock patch; Max,
    # 2026-12-01, on his half-size card: "twice as bigger on the card page"):
    # between the clock and the card at every size, 0.5 to 1.2.
    { show = "rest"; text = "file[update:1000] ${feedPart "battery"}"; font_size = 16; position = "0, -410"; valign = "top"; text_align = "center"; }
    { show = "auth"; zoom = "screen"; text = "file[update:1000] ${feedPart "battery"}"; font_size = 16; position = "0, -158"; valign = "top"; text_align = "center"; }
    # always — Sleep bottom right (the banner: a shape and a picture, below).
    # (Sleep, not restart: a restart from here would end the owner's open work.)
    { text = "<span font_family='${icons}'>󰤄</span>  $golem_sleep"; font_size = 13; position = "-28, 22"; halign = "right"; valign = "bottom"; onclick = "systemctl suspend"; }
  ];
  # A soft dark halo under every word, the shape of its letters: thin words
  # stay readable on a bright picture (the sun of a wallpaper, measured on the
  # dev box 2026-11-27), and on a dark one it is not seen.
  halo = { shadow_passes = 2; shadow_size = 4; shadow_color = "rgba(00000080)"; shadow_boost = 1.0; };
  standardLabel = l: { monitor = ""; color = "$golem_ink"; halign = "center"; valign = "center"; } // halo // l;
  # The account's picture: `~/.face` (what Controls → Users sets), else a
  # quiet figure (every desktop shows one; the MacBook had a hole there),
  # through a link `lock` makes before each lock screen.
  defaultFace = pkgs.runCommand "golem-lock-face.png" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
    rsvg-convert -w 152 -h 152 ${./lock-face.svg} -o $out
  '';
  lockFace = "${config.home.homeDirectory}/.cache/golem/lock-face";
  standardImages = [
  # THE BANNER (Max, 2026-11-29: "i want the actual pills on the lock
  # screen", the strip with every slot open): the gear's strip of readings —
  # the network, the battery, Bluetooth (while connected), each slot open —
  # drawn by the dock's own renderer into a picture while the screen is
  # locked (waverunner's stats.rs, lock_pills_tick), reloaded as it changes;
  # over the system bar's strip (a shape), at its left where the gear's
  # readings come out on the system. No dock, no picture: nothing there.
  {
    monitor = "";
    path = "golem/lock/pills.png";
    size = 34;
    rounding = 0;
    border_size = 0;
    reload_time = 1;
    position = "0, 3";
    halign = "left";
    valign = "top";
  }
  # …and on its other side the bar's bell (Max, 2026-11-29: "also show on
  # the other side the notification pill only the pill with the color"):
  # the pill alone, amber while notifications came unread (red with the
  # battery's alarm), drawn by the dock the same way.
  {
    monitor = "";
    path = "golem/lock/bell.png";
    size = 34;
    rounding = 0;
    border_size = 0;
    reload_time = 1;
    position = "0, 3";
    halign = "right";
    valign = "top";
  }
  {
    monitor = "";
    show = "auth";
    # Round, a hair of a ring.
    path = lockFace;
    size = 96;
    rounding = -1;
    border_size = 1;
    border_color = "rgba(ffffff4d)";
    position = "0, 100";
    halign = "center";
    valign = "center";
  }];
  # THE LOCK SCREEN, as the compositor runs it (every lock: the idle one
  # above, Super+L, and the login at the desktop's start). After the unlock
  # it completes the keyring's start: hyprlock's PAM started GNOME Keyring
  # with the password just typed (desktop/keyring.nix) and `--start` puts its
  # Secret Service on the bus, and its certificates (pkcs11) where apps look;
  # one started that way that hears nothing for two minutes exits. Already
  # running: a no-op.
  # THE LOGIN (`--login`): greetd starts the owner's desktop with no
  # password typed (desktop/greeter.nix), so the lock screen comes first.
  # A DESKTOP THAT COMES BACK: one that starts a SECOND time in a boot is
  # coming back after a crash (the session keeper starting it again, or
  # Hyprland's own watchdog), and it comes back LOCKED whatever loginLock
  # says: a crash, maybe caused on purpose at the lock screen, must not hand
  # whoever is at the keyboard an open desktop (the privacy study,
  # 2026-11-12; Max: "fix it"). The marker lives in the runtime dir, which
  # logind keeps for as long as the session (the keeper holds it) and empties
  # at every boot.
  # Whether the first start asks is the OWNER's (Controls → Lock screen, "Ask
  # the password when the computer starts": `lock_at_start` in
  # settings.json), else this machine's (standard.home.loginLock). Read with
  # the shell alone: nothing slow between the desktop's start and its lock.
  #
  # IT STAYS UP (2026-11-25, Max: "as reliable and secure as possible"). A
  # lock screen that dies — killed, out of memory, a crash — leaves the
  # session locked with nothing to type into (the 2026-09-30 freeze), so the
  # lock screen is started again, at once, for as long as the session is
  # locked: Hyprland lets a new one take over (misc.allow_session_lock_restore,
  # standard/misc.lua). How it ended is in its own log (line by line, stdbuf:
  # written whole at the end, a crash lost all of it):
  #   exit 0                     unlocked (the password, or SIGUSR1), or
  #                              another lock screen holds the session
  #   "Unlocked, exiting!"       unlocked, then fell over on its way out
  #   anything else              died locked, or never locked: start again
  # After two quick deaths in a row the next one is the plain lock screen
  # (the owner's look may be what kills it, or a missing config). Never
  # given up while its desktop lives: a desktop that crashed takes the
  # loop with it (the compositor's lock file names its pid).
  # Which lock screen is THIS desktop's: the one Hyprland started for this
  # instance (its environment's HYPRLAND_INSTANCE_SIGNATURE). One a crashed
  # desktop left behind, still on its way out, must not keep the desktop that
  # comes back open.
  # The hyprlock on the PATH first (the newest system's, after a switch), then
  # this generation's.
  golemLockScreen = pkgs.writeShellScriptBin "lock" ''
    # golem-lock-relaunches (golem-lock-refresh looks for this word)
    uid=$(${pkgs.coreutils}/bin/id -u)
    run="''${XDG_RUNTIME_DIR:-/run/user/$uid}/golem"
    ${pkgs.coreutils}/bin/mkdir -p "$run"
    sig=''${HYPRLAND_INSTANCE_SIGNATURE:-}

    # THE POINTER AS ALWAYS once the owner is in (Max, 2026-12-17): until then
    # it waited for a hand (standard/misc.lua hides it the moment it stops
    # while $run/pointer-free is not there). Once a session.
    pointer_free() {
      [ -e "$run/pointer-free" ] && return 0
      : > "$run/pointer-free"
      hyprctl eval 'hl.config({ cursor = { inactive_timeout = 0 } })' >/dev/null 2>&1 || true
    }

    # THE OWNER'S TIME ZONE, on the lock screen's clock and date (the
    # rehearsal install of 2026-12-09: the first lock screen of a new
    # computer said 14:50, UTC, and the bar an unlock later 11:50). The
    # SYSTEM takes the owner's zone only at the restart after its first-boot
    # build; the choice itself is in settings.json from the installer's last
    # step, and from Controls ever after. Read with the shell alone, and
    # only a zone this system has. (TZDIR: without it glibc on NixOS finds
    # no zone by its name, and the hour is UTC again.)
    if [ -z "''${TZ:-}" ] && [ -r "$HOME/.config/golem/settings.json" ]; then
      zone_re='"time_zone"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_+/-]+)"'
      if [[ $(< "$HOME/.config/golem/settings.json") =~ $zone_re ]] && [ -f "/etc/zoneinfo/''${BASH_REMATCH[1]}" ]; then
        export TZ="''${BASH_REMATCH[1]}" TZDIR=/etc/zoneinfo
      fi
    fi

    # BEFORE A SLEEP, WHAT PLAYS PAUSES (Max, 2026-12-09: "when I'm playing
    # something the first thing that should happen is that all goes to
    # pause"). It played on through the sleep's last moments — the sound broke
    # up — and the wake came back playing on the lock screen. Every player
    # that answers MPRIS (Seam's videos, mpv, Spotify…) is PAUSED, not
    # stopped: the lock screen shows it paused, and its button there, or the
    # player, goes on. First of all, before any lock screen is looked for: a
    # computer already locked and playing (a plain lock keeps the music on)
    # sleeps paused too. At most a second, so a player that does not answer
    # never holds up the lock the sleep is waiting for.
    if [ "''${1:-}" = --sleep ]; then
      ${pkgs.coreutils}/bin/timeout 1 ${pkgs.playerctl}/bin/playerctl --all-players pause >/dev/null 2>&1 || true
    fi

    if [ "''${1:-}" = --login ]; then
      # The desktop started in the login's keymap (no key works until the
      # lock is up: standard/binds/shell.lua); whichever way this ends, the
      # ordinary one comes back (once the session is locked, the compositor
      # ignores the keys anyway).
      keys_back() {
        [ "$(hyprctl submap 2>/dev/null)" = login ] && hyprctl dispatch 'hl.dsp.submap("reset")' >/dev/null 2>&1
        return 0
      }
      trap keys_back EXIT
      returning=
      [ -e "$run/desktop-started" ] && returning=1
      : > "$run/desktop-started"
      # A desktop coming back starts hypridle again (the idle lock, the lock
      # before sleep): hypridle 0.1.7 outlives a compositor that crashed only
      # in name — it hangs in its own exit after losing it ("Disconnected
      # from pollfd"), systemd sees it running and never restarts it, and
      # nothing locked on idle or before a sleep until the next login (found
      # by updates/lock-test.nix, 2026-11-25).
      [ -n "$returning" ] && systemctl --user restart --no-block hypridle.service 2>/dev/null
      if [ -z "$returning" ]; then
        asks=${if config.standard.home.loginLock.enable then "1" else ""}
        settings=
        [ -r "$HOME/.config/golem/settings.json" ] && settings=$(< "$HOME/.config/golem/settings.json")
        re='"lock_at_start"[[:space:]]*:[[:space:]]*(true|false)'
        if [[ $settings =~ $re ]]; then
          [ "''${BASH_REMATCH[1]}" = true ] && asks=1 || asks=
        fi
        [ -n "$asks" ] || { pointer_free; exit 0; }
      fi
    fi

    # The lock screens of this desktop (their pids).
    ours_pids() {
      local p kv
      for p in $(${pkgs.procps}/bin/pgrep -u "$uid" -x 'hyprlock|\.hyprlock-wrapp'); do
        if [ -z "$sig" ]; then echo "$p"; continue; fi
        while IFS= read -r -d "" kv; do
          [ "$kv" = "HYPRLAND_INSTANCE_SIGNATURE=$sig" ] && { echo "$p"; break; }
        done 2>/dev/null < "/proc/$p/environ"
      done
    }
    # A lock screen of this desktop is up.
    ours() { [ -n "$(ours_pids)" ]; }
    # This desktop is still there: the pid in its lock file lives. (Hyprland
    # writes that file a moment AFTER its first frame, which is when it starts
    # this: until then its socket stands for it.)
    # A compositor that crashed is a ZOMBIE for a moment (kill -0 still
    # says yes): a lock screen started then reaches the NEXT desktop, which
    # takes the same Wayland socket name (the lock test caught it: two lock
    # loops, and the dead one's end cleared the session's locked hint).
    alive() {
      local pid st dir="''${XDG_RUNTIME_DIR:-/run/user/$uid}/hypr/$sig"
      [ -n "$sig" ] || return 0
      if read -r pid 2>/dev/null < "$dir/hyprland.lock"; then
        st=$(< "/proc/$pid/stat") 2>/dev/null || return 1
        st=''${st##*) }
        case "''${st%% *}" in Z | X) return 1 ;; esac
        return 0
      fi
      [ -S "$dir/.socket.sock" ]
    }

    # UNLOCK WITH YOUR PHONE (Controls → Lock screen, a phone at a time; the
    # phone's KDE Connect runs this: its "Unlock this computer" command).
    # Only once the password has been typed since the computer started: a
    # computer taken switched off, with the phone, still asks for it. The
    # unlock is the lock screen's own signal (SIGUSR1).
    if [ "''${1:-}" = --phone ]; then
      if [ ! -e "$run/password-since-start" ]; then
        echo "lock: the phone opens the screen only once the password has been typed since the start" >&2
        exit 1
      fi
      # Every lock screen of the owner's, whatever desktop: KDE Connect is a
      # user service that keeps the desktop it started with, and after a
      # desktop crash that one is gone.
      sig=
      for p in $(ours_pids); do kill -USR1 "$p" 2>/dev/null; done
      exit 0
    fi

    # AFTER A SLEEP (hypridle's after_sleep_cmd). A hibernation forgets the
    # password typed since the start (desktop/idle.nix: the system's sleep
    # hook), as a restart does: a laptop taken hibernated opens with the
    # password only, never the phone or a finger (2026-12-03, the lock's
    # security review of 2026-11-29, (a)). The lock screen that went down with
    # it was started with the fingerprint beside its field: it goes (KILL
    # leaves the session locked, never open), and its loop below starts the
    # field again — now without the finger. A suspend keeps the password:
    # nothing to do.
    if [ "''${1:-}" = --after-sleep ]; then
      [ -e "$run/password-since-start" ] && exit 0
      sig=
      for p in $(ours_pids); do
        if ${pkgs.coreutils}/bin/tr '\0' '\n' < "/proc/$p/cmdline" 2>/dev/null | ${pkgs.gnugrep}/bin/grep -qxF ${fingerLockConf}; then
          echo "lock: the password since the start was forgotten (a hibernation): the lock screen comes back without the fingerprint" >&2
          kill -KILL "$p" 2>/dev/null
        fi
      done
      exit 0
    fi

    # ONE AT A TIME, per desktop. Hyprland lets a second lock client take the
    # session over from a LIVE one (allow_session_lock_restore: it only
    # refuses while the first has not locked yet), and the first then waits
    # for ever, unseen, and still counts as "a lock screen is up" — nothing
    # would lock again. Two `lock`s at one moment (the idle lock and the lid,
    # Super+L pressed again and again on a dying one) are one: the second
    # finds this held and leaves (it is held for as long as the loop below
    # runs, and by its hyprlock).
    exec 9>> "$run/lock-''${sig:-none}.flock"
    ${pkgs.util-linux}/bin/flock -n 9 || exit 0
    ours && exit 0

    # THE LOCKOUT (desktop/lockout.nix: ten wrong passwords, ten minutes).
    # While it lasts the lock screen is the COUNTDOWN one — no field, how long
    # is left — and the one with the field comes back when it ends (Max,
    # 2026-11-25). hyprlock cannot hide its field, so they are two lock
    # screens: the new one takes the session over from the one up (Hyprland
    # lets a lock screen replace a live one; the desktop stays hidden in
    # between: hyprland-session-relock-hidden.patch), then the old one goes.
    # What can change it is watched, never polled: the count's file (written at
    # each wrong password) while the field is up, the lockout's end while the
    # countdown is.
    countdown=${golemLockCountdown}/bin/golem-lock-countdown
    tally=$($countdown --file)
    lockedout() { [ "$($countdown --left)" -gt 0 ]; }
    log="$run/lock.log"            # the field's
    cdlog="$run/lock-countdown.log"
    quick=0 hl= wpid= mode=field
    lockedout && mode=countdown

    # Start the lock screen of a mode: $hl, its log in $hlog. It locks once its
    # pictures are in (the wallpaper, the desktop's, the face; 2 s at most),
    # so its first frame is whole — with --immediate-render it locked on a
    # black frame and the pictures came after (Max, 2026-11-27: the lock's
    # comings and goings were "no good"). It no longer waits for a picture of
    # the screen to fade in from: there is no fade (animations off), which was
    # what --immediate-render had skipped (2 s; the start's open window, 3.4 s
    # in the test VM).
    start() {
      local bin conf=()
      bin=$(command -v hyprlock) || bin=${hyprlockPkg}/bin/hyprlock
      if [ "$1" = countdown ]; then
        conf=(-c ${countdownConf}); hlog=$cdlog
        [ "$quick" -ge 2 ] && conf=(-c ${countdownPlainConf})
        ${pkgs.coreutils}/bin/rm -f "$run/lockout-words"
      else
        # The fingerprint beside the field: where fprintd is, once the
        # password has been typed since the start, and not while this lock
        # screen keeps dying (then the plain one, below).
        if [ "$quick" -eq 0 ] && [ -e "$run/password-since-start" ] && [ -x /run/current-system/sw/bin/fprintd-list ]; then
          conf=(-c ${fingerLockConf})
        fi
        [ "$quick" -ge 2 ] && conf=(-c ${plainLockConf})
        hlog=$log
      fi
      ${pkgs.coreutils}/bin/stdbuf -oL -eL "$bin" "''${conf[@]}" > "$hlog" 2>&1 &
      hl=$!
      started=$SECONDS
    }
    # (The watchers must not hold the one-at-a-time lock: 9>&-.)
    watch() {
      wpid=
      if [ "$mode" = countdown ]; then
        ${pkgs.coreutils}/bin/sleep "$(( $($countdown --left) + 1 ))" 9>&- &
        wpid=$!
      elif [ -n "$tally" ] && [ -e "$tally" ]; then
        # (Every 10 s at the latest too: a change between the last look and
        # this watch would be missed — the lockout's countdown did not come,
        # once in a lock-test run, 2026-11-27.)
        ${pkgs.inotify-tools}/bin/inotifywait -qq -t 10 -e modify,close_write,attrib "$tally" 9>&- &
        wpid=$!
      fi
    }
    unwatch() {
      [ -n "$wpid" ] || return 0
      kill "$wpid" 2>/dev/null
      wait "$wpid" 2>/dev/null
      wpid=
    }
    # The other mode's lock screen takes over; if it cannot within ten
    # seconds, the one up stays.
    swap() {
      local old=$hl oldmode=$mode oldlog=$hlog i=0
      mode=$1
      start "$mode"
      while [ "$i" -lt 50 ] && kill -0 "$hl" 2>/dev/null && ! ${pkgs.gnugrep}/bin/grep -qF 'onLockLocked called' "$hlog"; do
        ${pkgs.coreutils}/bin/sleep 0.2
        i=$((i + 1))
      done
      if ${pkgs.gnugrep}/bin/grep -qF 'onLockLocked called' "$hlog"; then
        kill -KILL "$old" 2>/dev/null
        wait "$old" 2>/dev/null
      else
        echo "lock: the $mode lock screen did not take over; the $oldmode one stays" >&2
        kill -KILL "$hl" 2>/dev/null
        wait "$hl" 2>/dev/null
        hl=$old mode=$oldmode hlog=$oldlog
      fi
    }

    # The session says it is locked, to logind (its LockedHint, which its
    # owner may set): desktop/usb-lock.nix follows it — while it is true, a
    # USB device plugged in other than a keyboard, a mouse or a hub waits.
    hint() {
      local sid path
      sid=$(loginctl show-user "$(${pkgs.coreutils}/bin/id -un)" -p Display --value 2>/dev/null) || return 0
      [ -n "$sid" ] || return 0
      path=$(busctl --system call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager GetSession s "$sid" 2>/dev/null) || return 0
      path=''${path#o \"}; path=''${path%\"}
      busctl --system call org.freedesktop.login1 "$path" org.freedesktop.login1.Session SetLockedHint b "$1" >/dev/null 2>&1 \
        || echo "lock: logind did not take the session's locked hint ($1)" >&2
    }

    # The account's picture, or the quiet figure (standardImages above).
    ${pkgs.coreutils}/bin/mkdir -p "$HOME/.cache/golem"
    if [ -s "$HOME/.face" ]; then
      ${pkgs.coreutils}/bin/ln -sfn "$HOME/.face" "${lockFace}"
    else
      ${pkgs.coreutils}/bin/ln -sfn ${defaultFace} "${lockFace}"
    fi
    # THE DESKTOP BEHIND THE CARD: a picture of each screen as it is (a
    # rough JPEG: it is blurred anyway; 77 ms for a 3200 × 2000 screen on the
    # dev box, where grim's own scaling took 260–430 ms), taken just before
    # the lock comes up (hyprlock
    # cannot: once locked the
    # desktop can no longer be captured). Not at the login (no desktop yet),
    # not when the session is locked already (a lock screen started again
    # would picture itself): the card stands on the wallpaper then. Kept in
    # the runtime dir only, and gone at the unlock.
    ${pkgs.coreutils}/bin/mkdir -p "$run/lock"
    ${pkgs.coreutils}/bin/rm -f "$run"/lock/desktop-*.jpg "$run"/lock/pills.png "$run"/lock/bell.png "$run"/lock/battery
    # Not before a sleep either (`lock --sleep`, golemLockSleep above): the
    # sleep waits for the lock, not for the pictures.
    if [ "''${1:-}" != --login ] && [ "''${1:-}" != --sleep ] && [ "$(hyprctl locked 2>/dev/null)" != true ]; then
      shots=()
      for o in $(hyprctl monitors -j 2>/dev/null | ${pkgs.jq}/bin/jq -r '.[].name' 2>/dev/null); do
        case $o in *[!A-Za-z0-9_.-]*) continue ;; esac
        ${pkgs.coreutils}/bin/timeout 2 ${pkgs.grim}/bin/grim -t jpeg -q 30 -o "$o" "$run/lock/desktop-$o.jpg" 9>&- 2>/dev/null &
        shots+=($!)
      done
      [ ''${#shots[@]} -gt 0 ] && wait "''${shots[@]}"
    fi
    # (Gone on every way out, the keymap's hand-back kept: exec below does not
    # run this, the end removes them itself.)
    trap '${pkgs.coreutils}/bin/rm -f "$run"/lock/desktop-*.jpg "$run"/lock/pills.png "$run"/lock/bell.png "$run"/lock/battery; [ "$(type -t keys_back)" = function ] && keys_back' EXIT
    # What the lock screen shows that changes (golem-lock-feed above), for as
    # long as this runs; it empties its files as it ends.
    ${pkgs.util-linux}/bin/setpriv --pdeathsig TERM -- ${golemLockFeed} 9>&- 2>> "$run/lock-feed.log" &
    feed=$!
    start "$mode"
    hint true
    while :; do
      watch
      # (One more look now that it watches: a wrong password counted in
      # between is acted on at once.)
      if [ "$mode" = field ] && [ -n "$wpid" ] && lockedout; then
        unwatch
        swap countdown
        continue
      fi
      if [ -n "$wpid" ]; then
        wait -n -p ended "$hl" "$wpid"
        rc=$?
      else
        wait "$hl"
        rc=$? ended=$hl
      fi
      if [ "$ended" != "$hl" ]; then
        # The count changed, or the lockout ended: the lock screen it wants.
        wpid=
        want=field
        lockedout && want=countdown
        [ "$want" = "$mode" ] || swap "$want"
        continue
      fi
      unwatch
      [ "$rc" -eq 0 ] && break
      # It died. The compositor says whether the session is still locked:
      # locked → start one again; open, after it had locked → it unlocked and
      # fell over on its way out (done); open before it ever locked → a lock
      # was asked for: start one. No answer: its own log says.
      state=$(hyprctl locked 2>/dev/null)
      case "$state" in
        false) ${pkgs.gnugrep}/bin/grep -qF 'Locking session' "$hlog" && break ;;
        true) ;;
        *) ${pkgs.gnugrep}/bin/grep -qF 'Unlocked, exiting!' "$hlog" && break ;;
      esac
      # Another lock screen holds the session (hyprlock: "Seems we got yeeten").
      ${pkgs.gnugrep}/bin/grep -qF 'onLockFinished called' "$hlog" && break
      alive || exit 0
      ours && exit 0
      echo "lock: the lock screen ended ($rc) with the session locked; starting it again" >&2
      ${pkgs.coreutils}/bin/cp -f "$hlog" "$run/lock.died.log" 2>/dev/null
      if [ $((SECONDS - started)) -lt 30 ]; then quick=$((quick + 1)); else quick=0; fi
      ${pkgs.coreutils}/bin/sleep "$([ "$quick" -le 3 ] && echo 0.3 || echo 3)"
      alive || exit 0     # (gone meanwhile: the next desktop locks itself)
      mode=field
      lockedout && mode=countdown
      start "$mode"
    done
    kill "$feed" 2>/dev/null
    wait "$feed" 2>/dev/null
    ${pkgs.coreutils}/bin/rm -f "$run"/lock/desktop-*.jpg "$run"/lock/pills.png "$run"/lock/bell.png "$run"/lock/battery
    # (exec ends the script without its EXIT trap: the keys first. And the
    # one-at-a-time lock let go: the keyring's daemon would hold it for ever.)
    # (Not when another lock screen took the session over and holds it: the
    # USB lock follows this hint.)
    if ! { ${pkgs.gnugrep}/bin/grep -qF 'onLockFinished called' "$hlog" && [ "$(hyprctl locked 2>/dev/null)" = true ]; }; then
      hint false
    fi
    # Opened with the password (not the signal): from now on a phone may
    # open it too (--phone above).
    ${pkgs.gnugrep}/bin/grep -qF 'auth: authenticated' "$hlog" 2>/dev/null && : > "$run/password-since-start"
    pointer_free
    [ "$(type -t keys_back)" = function ] && keys_back
    exec 9>&-
    if command -v gnome-keyring-daemon >/dev/null; then
      exec gnome-keyring-daemon --start --components=pkcs11,secrets >/dev/null 2>&1
    fi
  '';
  # A SWITCH UNDER A LOCKED SCREEN (home-manager's activation, below). The
  # running lock screen keeps the PAM it loaded; a newer system's /etc/pam.d
  # names newer modules (another glibc, another libpam) that may not load
  # into it, and then no password opens it. So a lock screen that is not
  # this generation's hyprlock is ended (KILL: never SIGUSR1, which unlocks;
  # KILL leaves the session locked) and `lock` starts the new one at once.
  # Only one whose `lock` knows how to start it again (the word above): an
  # older `lock` would leave the session frozen.
  # $1 = the hyprlock that is current (a test hands another).
  golemLockRefresh = pkgs.writeShellScript "golem-lock-refresh" ''
    want=''${1:-${hyprlockPkg}}
    uid=$(${pkgs.coreutils}/bin/id -u)
    for p in $(${pkgs.procps}/bin/pgrep -u "$uid" -x 'hyprlock|\.hyprlock-wrapp'); do
      exe=$(${pkgs.coreutils}/bin/readlink "/proc/$p/exe") || continue
      case "$exe" in "$want"/*) continue ;; esac
      parent=$(${pkgs.procps}/bin/ps -o ppid= -p "$p" | ${pkgs.coreutils}/bin/tr -d ' ') || continue
      script=$(${pkgs.coreutils}/bin/tr '\0' '\n' < "/proc/$parent/cmdline" 2>/dev/null | ${pkgs.gnugrep}/bin/grep -m1 '/bin/lock$') || continue
      ${pkgs.gnugrep}/bin/grep -q golem-lock-relaunches "$script" 2>/dev/null || continue
      echo "golem-lock-refresh: the lock screen $p is an older system's ($exe); a new one takes its place"
      kill -KILL "$p"
    done
  '';
  # The idle suspend waits for a running install or system update: an app
  # from the dock can take longer than the 15 minutes (DaVinci Resolve, 25
  # min on the ThinkPad), a weak machine's first-boot build opens at that
  # very 15th minute, and a suspend in the middle stalls the download or the
  # switch. Only the IDLE suspend: closing the lid still suspends.
  #
  # (2026-11-20) It never did wait. These are one-shot units, "activating"
  # for as long as they run, and `systemctl is-active` says no to that: a
  # VM installed for the layout's test went to sleep at its 15th idle
  # minute, the moment its first-boot build began. And a suspend that was
  # held would never have been asked for again (hypridle fires a listener
  # once per idle spell): the laptop would have stayed awake until touched.
  # Now the script itself waits for the job, two hours at most, and
  # suspends when it is over; if the owner comes back meanwhile, hypridle's
  # on-resume calls the waiting one off (--cancel, by its own pid).
  # (home/idle-test.sh, checks.idle-suspend, runs it against a made-up
  # systemctl; the two settings named GOLEM_IDLE_* are that test's.)
  golemIdleSuspend = pkgs.writeShellScript "golem-idle-suspend" ''
    run="''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}/golem"
    pidfile="$run/idle-suspend.pid"
    if [ "''${1:-}" = --cancel ]; then
      pid=$(${pkgs.coreutils}/bin/cat "$pidfile" 2>/dev/null) || exit 0
      case "$pid" in "" | *[!0-9]*) exit 0 ;; esac
      if ${pkgs.gnugrep}/bin/grep -qa golem-idle-suspend "/proc/$pid/cmdline" 2>/dev/null; then
        echo "golem-idle-suspend: the owner is back — the waiting suspend is called off"
        kill "$pid" 2>/dev/null
      fi
      ${pkgs.coreutils}/bin/rm -f "$pidfile"
      exit 0
    fi
    busy() {
      for u in waverunner-apply golem-postinstall-apply golem-autoupdate seam-update golem-first-boot golem-store-check; do
        case "$(systemctl is-active "$u.service" 2>/dev/null)" in
          active | activating | reloading | deactivating)
            # The nightly update only WAITING (for the charger: base/
            # update-wait.nix leaves this mark while it does) is no update
            # running: the sleep goes ahead, or a laptop would stay awake on
            # the battery that update is sparing (2026-12-04).
            # (GOLEM_IDLE_WAIT_MARK: home/idle-test.sh's.)
            if [ "$u" = golem-autoupdate ] && [ -e "''${GOLEM_IDLE_WAIT_MARK:-/run/golem-update-waits}" ]; then continue; fi
            # Nor the store check on a spinning disk WAITING for nobody to be
            # at the computer (base/store-check.nix): only while it reads.
            # (GOLEM_IDLE_CHECK_MARK: home/idle-test.sh's.)
            if [ "$u" = golem-store-check ] && [ -e "''${GOLEM_IDLE_CHECK_MARK:-/run/golem-store-check-waits}" ]; then continue; fi
            echo "$u"; return 0 ;;
        esac
      done
      return 1
    }
    if u=$(busy); then
      echo "golem-idle-suspend: $u is running — the suspend waits for it"
      ${pkgs.coreutils}/bin/mkdir -p "$run"
      echo $$ > "$pidfile"
      step=''${GOLEM_IDLE_STEP:-20}; most=''${GOLEM_IDLE_MOST:-7200}; waited=0
      while [ "$waited" -lt "$most" ] && busy > /dev/null; do
        ${pkgs.coreutils}/bin/sleep "$step"
        waited=$((waited + step))
      done
      ${pkgs.coreutils}/bin/rm -f "$pidfile"
      echo "golem-idle-suspend: waited ''${waited}s — suspending now"
    fi
    exec systemctl suspend
  '';
  idleSuspend = "${golemIdleSuspend}";
  golemCaffeine = pkgs.writeShellScriptBin "caffeine" ''
    state="$HOME/.config/golem/caffeine"
    case "''${1:-status}" in
      on)
        mkdir -p "$(dirname "$state")" && touch "$state"
        systemctl --user restart hypridle.service 2>/dev/null
        systemctl --user start golem-caffeine.service
        echo "caffeine ON: no lock, no screen-off, no idle sleep, the lid does not sleep (a nearly flat battery still does; any sleep still locks the screen first). Undo: caffeine off" ;;
      off)
        rm -f "$state"
        systemctl --user stop golem-caffeine.service
        systemctl --user restart hypridle.service 2>/dev/null
        echo "caffeine OFF: lock, screen-off and sleep are back" ;;
      status)
        if systemctl --user is-active --quiet golem-caffeine.service; then echo on; else echo off; fi ;;
      *) echo "usage: caffeine on|off|status" >&2; exit 2 ;;
    esac
  '';
  # THE LOCK BEFORE SLEEP IS ALWAYS THERE (2026-11-25). hypridle is what
  # locks before any sleep (the lid, the power pills, the battery's own
  # suspend, `systemctl suspend`): under caffeine it used not to run at all,
  # and on a machine without idle steps (the dev box) it was not there, so
  # those slept and woke up OPEN. Now it always runs; caffeine and a machine
  # without idle steps take only its timed steps away (the config with no
  # listener below). And the sleep WAITS for the lock to be on the screen
  # (inhibit_sleep = 3: hypridle holds logind's delay until the compositor
  # says the session is locked, five seconds at most): hypridle's own "auto"
  # waits only when the command names hyprlock, ours is golem-lock, so the
  # machine went to sleep with the lock screen still starting and woke up
  # with the desktop on the screen until it came.
  idleSteps = config.standard.home.idle.enable;
  hypridleGeneral = {
    lock_cmd = lock;
    before_sleep_cmd = "${golemLockSleep}";
    after_sleep_cmd = "${golemAfterSleep}";
    ignore_dbus_inhibit = false;
    inhibit_sleep = 3;
  };
  sleepOnlyConf = pkgs.writeText "hypridle-sleep-only.conf" (lib.hm.generators.toHyprconf {
    attrs.general = hypridleGeneral;
  });
  # hypridle 0.1.7 looks for its DEFAULT file even when it is given `-c`
  # (CConfigManager::init) and aborts when there is none anywhere: on a
  # machine with no idle steps (no ~/.config/hypr/hypridle.conf, the dev
  # box) the lock before sleep crash-looped every 10 s (found live,
  # 2026-11-26). The sleep-only runs give it one to find, the same file.
  sleepOnlyDir = pkgs.runCommand "hypridle-sleep-only-dir" { } ''
    mkdir -p $out/hypr
    ln -s ${sleepOnlyConf} $out/hypr/hypridle.conf
  '';
  sleepOnly = ''
    export XDG_CONFIG_DIRS=${sleepOnlyDir}''${XDG_CONFIG_DIRS:+:$XDG_CONFIG_DIRS}
    exec ${hypridleBin} -c ${sleepOnlyConf}
  '';
  hypridleBin = "${config.services.hypridle.package}/bin/hypridle";
  # The unit's command. Its arguments are the dock's (Controls → Lock screen
  # and Sleep: `-c` the owner's copy with their times; launcher gear_pages.rs
  # `apply_idle` reads this command from the unit file).
  golemHypridle = pkgs.writeShellScript "golem-hypridle" (
    if idleSteps then ''
      if [ -e "$HOME/.config/golem/caffeine" ]; then
        ${sleepOnly}
      fi
      exec ${hypridleBin} "$@"
    '' else sleepOnly);
  lockSettings = {
    # THE PALETTE (Controls → Colours): Standard's own colours first, then the
    # dock's file redefines them (hyprlock reads it at every lock). The
    # file is seeded empty (look.nix), so a lock before the dock's first
    # write still has every colour.
    # (THE STANDARD, D8: the one fallback is the palette's own — Standard's
    # dark ground, surface, ink, accent and danger.)
    "$golem_bg" = "rgb(22, 23, 26)";
    "$golem_surface" = "rgb(29, 32, 38)";
    "$golem_ink" = "rgb(255, 255, 255)";
    "$golem_accent" = "rgb(255, 190, 152)";
    "$golem_danger" = "rgb(224, 82, 82)";
    # The field's word, in the owner's language: the dock writes it into
    # the same file (tr("Password")); English until it has.
    "$golem_password" = "Password";
    # The Standard's words and signs (the dock's file says them in the
    # owner's language): Caps Lock's colour, the sleep button, the keyboard
    # layout after the field's word while there are two or more ("  ·
    # $LAYOUT"), the fingerprint's line.
    "$golem_warn" = "rgb(245, 207, 122)";
    # The clock: hyprlock's own 24-hour time, or its 12-hour one where the
    # owner chose that (Controls → Date and time).
    "$golem_time" = "$TIME";
    "$golem_sleep" = "Sleep";
    "$golem_layout" = "";
    "$golem_fp" = "Or touch the fingerprint reader";
    "$golem_hint" = "Press any key to unlock";
    # A wrong password's line, in the owner's language (the dock's
    # tr("Wrong password")). hyprlock's own is "Authentication failed", built
    # into it in English: a computer installed in Spanish said that, under
    # the field, until 2026-12-10 (the clean ISO's VM install).
    "$golem_fail" = "Wrong password";
    # The card (glass): its fill and edge, its field's, for the look (the dock
    # writes them), and its corners (0 with every corner square).
    "$golem_glass" = "rgba(ffffff14)";
    "$golem_glass_edge" = "rgba(ffffff2e)";
    # The banner's: its strip (the system bar's over a wallpaper, black at
    # 10 %), a pill's ground (the bar's resting wash, white at 11 %) and its
    # soft glow (the bar's neumorph, white at 11 %) — options.rs.
    "$golem_banner" = "rgba(0000001a)";
    "$golem_pill" = "rgba(ffffff1c)";
    "$golem_pill_glow" = "rgba(ffffff1c)";
    # THE STANDARD (D1): the card is large and free, so it wears the windows'
    # curve — 21, its size (hyprlock draws circles; the windows' is a
    # superellipse of 21). The dock's file says the same.
    "$golem_glass_rounding" = "21";
    "$golem_field_fill" = "rgba(0000002e)";
    "$golem_field_edge" = "rgba(ffffff38)";
    # THE CORNERS (Controls → Rounded corners): the field and its dots are
    # hyprlock's own pill (-1); the dock's file says 0 while every corner
    # is off (2026-11-19, Max: "hacé los casos de golem").
    "$golem_rounding" = "-1";
    # THE BACKGROUND (Controls → Lock screen; Max, 2026-11-26: "the same BG
    # as on the desktop"): the dock writes the picture the desktop shows and
    # the veil the desktop lays over it. None here: the palette's ground (and
    # hyprlock draws that colour by itself for a picture it cannot read, so a
    # bad file never stops a lock; the plain screen below never has one).
    "$golem_wallpaper" = "";
    # A MOVING one (a GIF, a film; Max, 2026-11-26): played over the still by
    # hyprlock itself (Golem's hyprlock patch, desktop/hyprlock-patches);
    # none here.
    "$golem_wallpaper_live" = "";
    "$golem_veil" = "rgba(00000000)";
    source = [ "${config.home.homeDirectory}/.local/state/golem/theme/hyprlock.conf" ];
    general = {
      hide_cursor = true;
      ignore_empty_input = true;
    };
    # NO ANIMATION (Max, 2026-11-27: "i dont like the animations when the lock
    # changes to card, when the lock gets on and off"): hyprlock's own fade
    # in and out, and its field's (colours, width, dots), are off; the lock
    # screen is there or not, at once. (Off too, it no longer pictures the
    # screen for a fade: nothing to capture.)
    animations = { enabled = false; };
    background = [{
      monitor = "";
      path = "$golem_wallpaper";
      video = "$golem_wallpaper_live";
      color = "$golem_bg";
      zindex = -2;
    }];
    # The desktop's veil over the picture (Lighting), under every word.
    shape = [{
      monitor = "";
      size = "100%, 100%";
      position = "0, 0";
      color = "$golem_veil";
      halign = "center";
      valign = "center";
      zindex = -1;
    }];
    label = [{
      monitor = "";
      text = "<span font_features='tnum'>$golem_time</span>";   # THE STANDARD: digits that change in place keep one width
      font_size = 64;
      shadow_passes = 2;
      shadow_size = 5;
      shadow_color = "rgba(00000080)";
      shadow_boost = 1.0;
      color = "$golem_ink";
      position = "0, 190";
      halign = "center";
      valign = "center";
    }];
    input-field = [{
      monitor = "";
      size = "260, 44";
      position = "0, -48";
      outline_thickness = 2;
      rounding = "$golem_rounding";
      dots_size = 0.25;
      dots_rounding = "$golem_rounding";
      fade_on_empty = true;
      placeholder_text = "<i>$golem_password</i>$golem_layout";
      capslock_color = "$golem_warn";
      outer_color = "$golem_accent";
      inner_color = "$golem_surface";
      font_color = "$golem_ink";
      check_color = "$golem_accent";
      fail_color = "$golem_danger";
      fail_text = "<i>$golem_fail</i>";
      halign = "center";
      valign = "center";
    }];
  };
  # The lock screen as the owner sees it: the base and the Standard's parts.
  standardSettings = lockSettings // {
    # A click off the card (not on a button) brings the curtain back, as
    # Escape does (Max, 2026-11-28: "click outside the card to go back to
    # the lockscreen").
    stages = { enabled = 1; start = "rest"; rest_after = 10; click_away = 1; };
    label = map standardLabel standardLabels;
    image = standardImages;
    background = [
      ((builtins.head lockSettings.background) // { zindex = -3; })
      {
        # The desktop as it was a moment before the lock (`lock` takes it
        # into the runtime dir; gone at the unlock).
        # None (the login, a lock screen started again while locked): no
        # picture, nothing drawn — the wallpaper under the dim shows.
        monitor = "";
        show = "auth";
        path = "golem/lock/desktop-{output}.jpg";
        color = "rgba(00000000)";
        blur_passes = 3;
        blur_size = 10;
        brightness = 0.84;
        vibrancy = 0.12;
        noise = 0.01;
        zindex = -2;
      }
    ];
    shape = lockSettings.shape ++ [
      # The banner's strip, the system bar's height on a 1440×900 screen.
      { monitor = ""; size = "100%, 28"; position = "0, 0"; color = "$golem_banner"; halign = "center"; valign = "top"; zindex = -1; }
      # The card's ground a little dimmer, whatever is under it.
      { monitor = ""; show = "auth"; size = "100%, 100%"; position = "0, 0"; color = "rgba(00000020)"; halign = "center"; valign = "center"; zindex = -1; }
      # THE CARD: GLASS (Max, 2026-11-27, "2, the glass, with rise"; lab
      # Lock Card Options): an upright pane of frosted glass — white, nearly
      # clear on the dark look, milky on the light (the dock writes both), a
      # hair of an edge, round corners (square with every corner square), a
      # soft shadow.
      {
        monitor = "";
        show = "auth";
        size = "330, 400";
        position = "0, 0";
        color = "$golem_glass";
        rounding = "$golem_glass_rounding";
        border_size = 1;
        border_color = "$golem_glass_edge";
        shadow_passes = 2;
        shadow_size = 10;
        shadow_color = "rgba(00000038)";
        shadow_boost = 1.0;
        halign = "center";
        valign = "center";
      }
    ];
    input-field = [((builtins.head lockSettings.input-field) // {
      show = "auth";
      # A soft well in the glass: a faint fill, a hair of an edge that takes
      # the accent while something is typed (Golem's hyprlock patch:
      # typing_color), the palette's danger when it was wrong.
      size = "250, 40";
      position = "0, -40";
      rounding = 6;   # THE STANDARD (D1): a field is a control
      outline_thickness = 1;
      inner_color = "$golem_field_fill";
      outer_color = "$golem_field_edge";
      typing_color = "$golem_accent";
      placeholder_text = "<span alpha='45%'>$golem_password</span>$golem_layout";
      # (In the card it is always there: the card IS the place to type.)
      fade_on_empty = false;
    })];
    # The pointer shows: the music's buttons and Sleep are clicked here (every
    # desktop's lock screen shows it).
    # Every length here is for a 1440×900 screen (Golem's hyprlock patch,
    # general:design_height): any other shows the same look at its own size
    # (2026-11-28, Max: on his 3200×2000 laptop it was all less than half as
    # big as on the MacBook).
    general = lockSettings.general // { hide_cursor = false; design_height = 900; };
  };
  # THE FINGERPRINT (the Standard's "other ways in"): hyprlock's own, beside
  # the field (not PAM's, which asks for a finger BEFORE the password:
  # desktop/keyring.nix turns that off for the lock screen). `lock` takes this
  # one where fprintd is and the password has been typed since the start, as
  # the phone (a computer taken switched off still asks for the password).
  fingerLockConf = pkgs.writeText "hyprlock-fingerprint.conf" (lib.hm.generators.toHyprconf {
    attrs = standardSettings // {
      auth.fingerprint = {
        enabled = true;
        ready_message = "$golem_fp";
        present_message = "$golem_fp";
      };
    };
    importantPrefixes = config.programs.hyprlock.importantPrefixes ++ [ "source" ];
  });
in
{
  standard.home.idleSuspend = golemIdleSuspend;
  standard.home.lockRefresh = golemLockRefresh;
  # (hiPrio: caffeine-ng brings a `caffeine` of its own; this one wins.)
  home.packages = map lib.hiPrio [ golemCaffeine golemLockScreen ] ++ [ golemLockCountdown ];
  systemd.user.services.golem-caffeine = {
    Unit = {
      Description = "Golem caffeine: stay awake (caffeine on|off)";
      ConditionPathExists = "%h/.config/golem/caffeine";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=handle-lid-switch --who=Standard --why=Caffeine --mode=block ${pkgs.coreutils}/bin/sleep infinity";
      # The inhibitor IS the setting: if it dies (killed, or the session bus
      # going away under it), "stay awake" was silently off and closing the
      # lid suspended against the owner's choice — it stayed dead (the
      # Acer, 2026-10-14). While caffeine is on, it is always there.
      Restart = "always";
      RestartSec = 1;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Always there (THE LOCK BEFORE SLEEP above): the timed steps are the only
  # part caffeine or this machine take away.
  systemd.user.services.hypridle.Service.ExecStart = lib.mkForce "${golemHypridle}";
  # (A hung one — see `lock --login` — goes at once: SIGTERM kills it, and no
  # stop should wait the default 90 s.)
  systemd.user.services.hypridle.Service.TimeoutStopSec = 5;

  services.hypridle = {
    enable = true;
    # (No file without idle steps: the dock reads this one as the system's
    # times, and with none it says nothing locks on its own.)
    settings = lib.mkIf idleSteps {
      general = hypridleGeneral;
      listener = [
        { timeout = 300; on-timeout = lock; }
        { timeout = 360; on-timeout = dpms "off"; on-resume = dpms "on"; }
        { timeout = 900; on-timeout = idleSuspend; on-resume = "${idleSuspend} --cancel"; }
      ];
    };
  };

  programs.hyprlock = {
    enable = true;
    settings = standardSettings;
  };

  # A switch under a locked screen (golem-lock-refresh above).
  home.activation.golemLockRefresh = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${golemLockRefresh} || true
  '';
}
