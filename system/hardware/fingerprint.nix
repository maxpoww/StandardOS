# Fingerprint stack — the `fingerprint` fact's consumer (spec §4's "15
# hours to get the fingerprint reader going", ended). fprintd + its PAM
# wiring come up when detection saw a reader; enrollment stays the
# owner's explicit act (fprintd-enroll), so a false positive is an idle
# daemon, never surprise biometrics.
{ config, lib, ... }:

#
# WHAT A FINGER OPENS (the Standard lock screen, 2026-11-27): the lock screen,
# and only once the password has been typed since the computer started —
# hyprlock's own fingerprint beside the field (home/idle.nix, fingerLockConf),
# as the phone (a computer taken switched off still asks for the password).
# Not through PAM anywhere a session is opened: NixOS puts pam_fprintd first
# in every service once fprintd runs, and then
#   - the lock screen held its field until no finger came (30 s);
#   - a text login (Ctrl+Alt+F2) asked for a finger BEFORE the lockout's
#     count (desktop/lockout.nix): a finger opened it during a lockout, and
#     right after the start (found by updates/lock-test, libfprint's virtual
#     reader).
# Inside an open session (sudo, polkit's questions) the finger still answers.
{
  config = lib.mkMerge [
    (lib.mkIf config.standard.hardware.fingerprint {
      services.fprintd.enable = lib.mkDefault true;
    })
    (lib.mkIf config.services.fprintd.enable {
      security.pam.services.hyprlock.fprintAuth = false;
      security.pam.services.login.fprintAuth = false;
      security.pam.services.greetd.fprintAuth = false;
    })
  ];
}
