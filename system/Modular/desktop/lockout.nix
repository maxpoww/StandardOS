# desktop/lockout — too many wrong passwords and the password is not asked for
# a while (Max, 2026-11-25: "as Windows 11 does: ten tries, ten minutes";
# during those minutes the lock screen shows a countdown instead of its field).
#
# One count, wherever a password can be typed at this computer — the lock
# screen (hyprlock), the text login on another console (Ctrl+Alt+F2: `login`),
# the greeter a desktop that keeps failing falls back to (greetd). Counted on
# one of them only, the others were a way round it: whoever cannot get past
# the lock screen switches console and goes on guessing there.
#
# pam_faillock, Linux-PAM's own:
#   preauth   before the password is asked: locked out → the attempt ends
#             there (requisite): the password is not even checked;
#   authfail  after a wrong one: it is written down (and the attempt ends);
#   authsucc  after the right one: the count goes back to nothing.
# hyprlock only authenticates (no account phase), so the reset is authsucc's,
# the man page's own example for that case. Ten wrong ones within fifteen
# minutes (fail_interval), counted from the newest, lock for ten minutes from
# the newest; the first wrong one after that starts again from one.
#
# THE COUNT SURVIVES A RESTART (/var/lib, not pam_faillock's /run): a
# restart would otherwise give ten more tries a minute. The file is the
# owner's (pam_faillock hands it to the user it counts, so a lock screen that
# runs as that user can write it; root's services can anyway), made at every
# start so the lock screen never has to create it in a folder that is root's.
# A file that cannot be opened counts nothing and locks nothing: pam_faillock
# lets the attempt through (it never shuts the owner out over its own file).
#
# The lock screen reads the same numbers from /etc/golem/lockout to show how
# long is left (home/idle.nix: `lock` and its countdown).
{ config, lib, pkgs, ... }:

let
  cfg = config.standard.lockout;
  owner = config.standard.owner;
  dir = "/var/lib/faillock";
  faillock = "${pkgs.pam}/lib/security/pam_faillock.so";
  settings = {
    inherit dir;
    deny = cfg.tries;
    unlock_time = cfg.seconds;
    fail_interval = 900;
  };
  # The steps around a service's own password check (`unix`, at order `at`):
  # preauth at `pre` (before anything that asks or keeps the password),
  # authfail just after the check; authsucc (`succ`) where the success path
  # ends.
  around = pre: at: {
    faillock-preauth = {
      order = pre;
      control = "requisite";
      modulePath = faillock;
      args = [ "preauth" ];
      inherit settings;
    };
    unix.control = lib.mkForce "[success=1 default=bad]";
    faillock-authfail = {
      order = at + 25;
      control = "[default=die]";
      modulePath = faillock;
      args = [ "authfail" ];
      inherit settings;
    };
  };
  succ = at: {
    faillock-authsucc = {
      order = at;
      control = "sufficient";
      modulePath = faillock;
      args = [ "authsucc" ];
      inherit settings;
    };
  };
  # Where a service's own password check sits is READ, never written down:
  # NixOS numbers its rules itself and moves them between releases. 26.11 put
  # two new rules before the text login's check (12900 → 13100); authfail,
  # written down as 12925, would have come BEFORE the check and refused every
  # text login, counting each one (found by the matrix on the jump, 2026-12-04).
  unixAt = svc: config.security.pam.services.${svc}.rules.auth.unix.order;
in
{
  options.standard.lockout = {
    tries = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = "Wrong passwords in a row (within fifteen minutes) before the password is not asked for a while.";
    };
    seconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 600;
      description = "How long the password is not asked for after that.";
    };
  };

  config = {
    # The lock screen: its check is `unix` at 12100 (desktop/keyring.nix);
    # the keyring (12200) sits between authfail and authsucc, so it only ever
    # sees a password the system accepted.
    # (No pam_deny after it: should authsucc ever fail, the accepted password
    # still opens the screen — never the owner shut out by the counter.)
    security.pam.services.hyprlock.rules.auth = around 12050 12100 // succ 12300;
    # The greeter: its own stack on every release (desktop/greeter.nix), the
    # check is `unix` (11700 on NixOS 26.05), pam_deny after it.
    security.pam.services.greetd.rules.auth =
      around 11650 (unixAt "greetd") // succ (unixAt "greetd" + 50);
    # The text login: the real check is `unix` (12900 on NixOS 26.05, 13100 on
    # 26.11); `unix-early` (11700) and the keyring (12200) before it only fetch
    # and keep the password, so preauth goes before them. pam_deny after it.
    security.pam.services.login.rules.auth =
      around 11650 (unixAt "login") // succ (unixAt "login" + 50);

    systemd.tmpfiles.rules = [
      "d ${dir} 0755 root root -"
      "f ${dir}/${owner} 0600 ${owner} root -"
    ];

    environment.etc."golem/lockout".text = ''
      dir=${dir}
      deny=${toString cfg.tries}
      unlock_time=${toString cfg.seconds}
      fail_interval=900
    '';
  };
}
