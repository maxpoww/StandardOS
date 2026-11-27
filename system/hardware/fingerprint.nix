# Fingerprint stack — the `fingerprint` fact's consumer (spec §4's "15
# hours to get the fingerprint reader going", ended). fprintd + its PAM
# wiring come up when detection saw a reader; enrollment stays the
# owner's explicit act (fprintd-enroll), so a false positive is an idle
# daemon, never surprise biometrics.
#
# What a finger opens (the lock screen only, and only once the password
# was typed since the start): desktop/keyring.nix.
{ config, lib, ... }:

{
  config = lib.mkIf config.standard.hardware.fingerprint {
    services.fprintd.enable = lib.mkDefault true;
  };
}
