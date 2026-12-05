# desktop/greeter — the login, stage 1. greetd launches the owner's Hyprland
# session through uwsm (the same unit programs.hyprland.withUWSM installs, in
# hyprland.nix).
#
# TWO sessions, not one (parity P16, 2026-09-30). The owner's desktop used to
# BE greetd's default_session, so logind classed it `greeter`: every session
# policy treated the desktop as not-a-user — CanSuspend/mount refused whenever
# a second login existed (P5), `loginctl lock-session` refused (P11), a
# session that could never be the display session. Now:
#   initial_session  the owner's desktop, started ONCE per boot with no
#                    password (the single-owner machine as before) — logind
#                    class `user`;
#   default_session  what greetd shows AFTER a logout: tuigreet on tty1, the
#                    owner's name remembered, a password, the same session.
# greetd never restarts on its own with an initial_session (the module's
# `restart` default): a restart would autologin again.
#
# THE SESSION NEVER ENDS UNLESS THE OWNER ASKS (Max, 2026-10-14: "el usuario
# nunca tendría que lidiar con que se le caiga el sistema"; there is no "log
# out" on Standard — lock, suspend, hibernate, power off). The owner's desktop
# runs inside a KEEPER (`golem-session-keeper`, the initial_session's own
# process, so the logind session, the seat and the PAM login all stay as they
# are): when the desktop ends and the machine is not shutting down, the keeper
# starts it again at once — the session bus comes back on demand, the window
# places and the side's column are kept in files, Seam restores its windows —
# and a note on the desktop says it came back on its own. The brake: more than
# three ends in ten minutes and the keeper gives up, so a desktop that cannot
# stay up shows tuigreet with a line saying so, instead of flickering for ever
# (a compositor crash loop never gets this far: start-hyprland's own watchdog
# rolls Standard back first, desktop/crash-recovery.nix). The night it was built
# for: the session bus died of a file-descriptor leak and uwsm tore the whole
# session down — the owner was at the greeter, and rebooted.
{ config, lib, pkgs, ... }:

let
  golemSay = pkgs.callPackage ../../i18n/golem-say.nix { };
  ownerSettings = "${config.users.users.${config.standard.owner}.home}/.config/golem/settings.json";

  # tuigreet's own command line, with its line about why it is there in the
  # owner's language. The greeter is a user of its own: with the owner's home
  # closed to it, golem-say goes by the system's language (LANG, the one the
  # machine was installed in).
  greet = pkgs.writeShellScript "golem-greet" ''
    exec "$@" --greeting "$(GOLEM_SETTINGS=${lib.escapeShellArg ownerSettings} ${golemSay}/bin/golem-say "Golem: the desktop closed several times in a row. Sign in with your password to start it again.")"
  '';

  # A new session must not race the old one's teardown. uwsm refuses to start
  # while the previous session's graphical-session*/wayland-session* targets
  # are still active ("A compositor or graphical-session* target is already
  # active!"), and they stay active for as long as the old compositor takes to
  # die. Hyprland 0.55.4 SEGVs on exit (parity.md P6), so that includes a
  # core dump: ~13 s on the macbook. greetd retried five times in six seconds,
  # hit its start limit, and left a black screen (macbook, 2026-09-29, a
  # session restart). So: wait (up to 30 s) for the old targets to go down,
  # then start.
  # A wrapper, not `wait; uwsm …`: greetd runs the command as `sh -c "exec
  # <command>"`, so the wait must exec the real command itself.
  #
  # A question that gets NO answer is not "it is gone": after the session bus
  # dies the user manager does not answer for up to 90 s (it waits on its own
  # bus connection), and reading that silence as "inactive" started the new
  # session into the old one's teardown — "Transaction order is cyclic", a
  # failed start, two of the keeper's three tries spent on one incident (the
  # Acer, 2026-10-14). Only an answer of inactive/failed lets it go; up to
  # 150 s in all.
  waitForOldSession = pkgs.writeShellScript "golem-session-wait" ''
    deadline=$(( $(${pkgs.coreutils}/bin/date +%s) + 150 ))
    while [ "$(${pkgs.coreutils}/bin/date +%s)" -lt "$deadline" ]; do
      s=$(${pkgs.coreutils}/bin/timeout 20 ${config.systemd.package}/bin/systemctl --user is-active \
        graphical-session.target graphical-session-pre.target 2>/dev/null)
      # Gone = an answer, and every line of it inactive or failed.
      if [ -n "$s" ] && ! printf '%s\n' "$s" | ${pkgs.gnugrep}/bin/grep -qvxE 'inactive|failed'; then break; fi
      ${pkgs.coreutils}/bin/sleep 0.5
    done
    exec "$@" # after 150 s, start anyway and let uwsm say what is wrong
  '';
  # uwsm narrates its start on stdout/stderr ("Entry "hyprland-uwsm.desktop"
  # uses uwsm, reparsing args...", "Starting ... and waiting while it is
  # running..."), which the login tty painted on screen until Hyprland took
  # over (Max, 2026-09-30, on every boot of both laptops). systemd-cat sends
  # it to the journal (tag uwsm): still there for debugging, never on the
  # console. stdin stays the tty.
  #
  # -g -1: uwsm does not wait for graphical.target to leave the queue before it
  # starts the compositor (its default waits up to 60 s). What the session needs
  # it orders for itself; the desktop should not wait on the end of the boot
  # (Omarchy's "-g -1", their "about 3 s", measured here in docs/omarchy.md).
  #
  # UWSM_WAIT_VARNAMES_TIMEOUT=90: uwsm gives the compositor 30 s to put
  # WAYLAND_DISPLAY and HYPRLAND_INSTANCE_SIGNATURE in the session's
  # environment, then stops the whole session (wayland-session-waitenv's
  # TimeoutStartSec) — and the keeper starts it again into the same wait. A
  # loaded machine missed it every time: the session test's VM, its host
  # compiling Hyprland, ran three Hyprlands of exactly 30 s each and never got
  # a desktop (2026-11-18). A cold start on a spinning disk is the same race.
  # Waiting longer costs nothing when the compositor is quick.
  session = "${waitForOldSession} ${pkgs.coreutils}/bin/env UWSM_WAIT_VARNAMES_TIMEOUT=90 ${config.systemd.package}/bin/systemd-cat -t uwsm uwsm start -g -1 hyprland-uwsm.desktop";

  # The keeper: runs its arguments (the session) again and again. The counter
  # lives in the runtime dir, which logind keeps for as long as the session
  # does. A marker there has golem-return-notice say so once the desktop is
  # up.
  #
  # IS THE MACHINE GOING DOWN? Then the desktop that just ended is not
  # started again. `is-system-running` says `stopping` through a power-off
  # or a restart, but at a restart the question itself can fail: the session
  # is ended in the second systemd begins to stop, and the `systemctl` the
  # keeper has just started is ended with it. The keeper took that silence
  # for "not stopping", started the desktop again, and the shutdown then
  # waited 90 s to kill it (2026-11-20: two of six restarts of a first
  # session in the layout's VM tests; the journal shows the dock coming up
  # one second into the shutdown). Now: asked three times, and no answer
  # three times is going down. /run/nologin (written as a shutdown closes
  # the logins) and a scheduled shutdown say so without a question.
  # (desktop/keeper-test.sh, checks.session-keeper, runs it against a
  # made-up systemctl; the two settings named GOLEM_KEEPER_* are that test's.)
  keeper = pkgs.writeShellScript "golem-session-keeper" ''
    run="''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}/golem"
    ${pkgs.coreutils}/bin/mkdir -p "$run"
    sc=''${GOLEM_KEEPER_SYSTEMCTL:-${config.systemd.package}/bin/systemctl}
    root=''${GOLEM_KEEPER_ROOT:-}
    going_down() {
      local state
      [ -e "$root/run/nologin" ] && return 0
      [ -e "$root/run/systemd/shutdown/scheduled" ] && return 0
      for _ in 1 2 3; do
        state=$(${pkgs.coreutils}/bin/timeout 5 "$sc" is-system-running 2>/dev/null)
        case "$state" in
          stopping) return 0 ;;
          "") ${pkgs.coreutils}/bin/sleep 1 ;;   # could not ask: once more
          *) if [ -e "$root/run/nologin" ]; then return 0; fi; return 1 ;;
        esac
      done
      return 0
    }
    # The brake counts INCIDENTS, not attempts: a desktop that ran (60 s or
    # more) and then ended is one; a start that fails at once is a retry of
    # the same incident, with a growing pause (2, 4, 8… 30 s), and only six
    # of those in a row give up. More than three incidents in ten minutes
    # give up too: a desktop that cannot stay up.
    ends=0; since=$(${pkgs.coreutils}/bin/date +%s); quick=0
    log() { echo "golem-session-keeper: $2" | ${config.systemd.package}/bin/systemd-cat -t golem-session-keeper -p "$1"; }
    while :; do
      started=$(${pkgs.coreutils}/bin/date +%s)
      "$@"; rc=$?
      if going_down; then
        exit $rc
      fi
      now=$(${pkgs.coreutils}/bin/date +%s)
      if [ $((now - started)) -lt 60 ]; then
        quick=$((quick + 1))
        if [ $quick -gt 6 ]; then
          log err "the desktop failed to start $quick times in a row (last rc $rc); giving up"
          exit $rc
        fi
        pause=$(( 1 << quick )); [ $pause -gt 30 ] && pause=30
        log warning "the desktop did not stay up (rc $rc after $((now - started)) s); trying again in $pause s ($quick/6)"
        ${pkgs.coreutils}/bin/date +%s > "$run/session-returned"
        ${pkgs.coreutils}/bin/sleep $pause
        continue
      fi
      quick=0
      if [ $((now - since)) -gt 600 ]; then ends=0; since=$now; fi
      ends=$((ends + 1))
      if [ $ends -gt 3 ]; then
        log err "the desktop ended $ends times in ten minutes (last rc $rc); giving up"
        exit $rc
      fi
      log warning "the desktop ended (rc $rc) without being asked; starting it again ($ends/3)"
      ${pkgs.coreutils}/bin/date +%s > "$run/session-returned"
    done
  '';

  returnNotice = pkgs.writeShellScript "golem-return-notice" ''
    run="''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}/golem"
    [ -f "$run/session-returned" ] || exit 0
    # Said only once someone is there to show it: the dock's notification
    # server comes up after the session does (the Acer, 2026-10-14: the
    # notice went out 13 s before it, to nobody). Up to a minute.
    for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
      ${config.systemd.package}/bin/busctl --user status org.freedesktop.Notifications >/dev/null 2>&1 && break
      ${pkgs.coreutils}/bin/sleep 1
    done
    ${pkgs.libnotify}/bin/notify-send -a Golem "$(${golemSay}/bin/golem-say "The desktop came back on its own")" \
      "$(${golemSay}/bin/golem-say "Something closed the session without you asking. Golem opened it again and kept the reason in the log.")"
    ${pkgs.coreutils}/bin/rm -f "$run/session-returned"
  '';
in
{
  # (The keeper, where its test finds it: checks.session-keeper.)
  imports = [
    {
      options.standard.sessionKeeper = lib.mkOption {
        type = lib.types.package;
        internal = true;
        readOnly = true;
        default = keeper;
        description = "golem-session-keeper, what starts the desktop again when it ends on its own.";
      };
    }
  ];

  # THE GREETER'S OWN PASSWORD STACK, ON EVERY NIXOS RELEASE. Up to 26.05
  # NixOS gave the greeter a stack of its own (the default rules: its own
  # `unix` check); 26.11 made it a substack of the text login's. The lockout
  # (desktop/lockout.nix), the keyring (desktop/keyring.nix: never opened by
  # the greeter) and their tests are made for the first, so Standard keeps
  # it: the default rules back, the new `login` substack off, and the two
  # settings NixOS used to make for it. On 26.05 this changes nothing.
  security.pam.services.greetd = {
    allowNullPassword = true;
    startSession = true;
  } // lib.optionalAttrs (lib.versionAtLeast lib.trivial.release "26.11") {
    useDefaultRules = lib.mkForce true;
    rules = lib.genAttrs [ "auth" "account" "password" "session" ]
      (_: { login.enable = false; });
  };

  services.greetd = {
    enable = true;
    useTextGreeter = true; # tuigreet draws on tty1
    settings = {
      initial_session = {
        # The keeper around the session: the command still reads "… systemd-cat
        # -t uwsm uwsm start -g -1 hyprland-uwsm.desktop" (desktop-matrix checks it).
        command = "${keeper} ${session}";
        user = config.standard.owner;
      };
      # After a logout. --remember keeps the owner's name (the module owns
      # /var/cache/tuigreet); --cmd is what greetd runs for the user once the
      # password checks out — the same wrapped session.
      default_session.command =
        "${greet} ${pkgs.tuigreet}/bin/tuigreet --time --remember --asterisks --cmd ${lib.escapeShellArg "${keeper} ${session}"}";
    };
  };

  # "The desktop came back on its own", once the desktop is up again.
  systemd.user.services.golem-return-notice = {
    description = "Golem: say so after the desktop came back on its own";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    unitConfig.ConditionPathExists = "%t/golem/session-returned";
    serviceConfig = { Type = "oneshot"; ExecStartPre = "${pkgs.coreutils}/bin/sleep 12"; ExecStart = "${returnNotice}"; };
  };

  # The backstop, should the wait still lose: NixOS's greetd retries after
  # 100 ms and gives up after 5 tries in 10 s, which is shorter than a slow
  # teardown. Retry every 2 s, up to 20 times a minute.
  systemd.services.greetd = {
    serviceConfig.RestartSec = lib.mkForce "2s";
    unitConfig = {
      StartLimitIntervalSec = lib.mkForce 60;
      StartLimitBurst = lib.mkForce 20;
    };
  };
}
