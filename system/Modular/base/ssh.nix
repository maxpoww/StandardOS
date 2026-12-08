# base/ssh — closed unless the machine asks; key-only when it does.
#
# Max, 08-Dec-2026 (decision 6 of the six-day plan: "SSH cerrado por defecto.
# Queda abierto solo en el ISO de laboratorio"). Until then every install ran
# sshd with port 22 open and no key authorized: nobody could log in, and a
# scan of the network still found a listening port on a computer whose owner
# never asked for one. Now nothing listens.
#
#  - A machine opens it in its own layer: `services.openssh.enable = true;`
#    in its configuration.nix, with its key.
#  - The lab's machines get it with their door (lab/lab-door.nix), and a lab
#    install writes it there (golem-install --lab-ssh).
#  - Whoever turns it on gets it key-only: the two settings below stay.
#    GolemSecurity phase 3's "no lab keys on shipped images" holds as before.
{ lib, ... }:

{
  services.openssh = {
    enable = lib.mkDefault false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
}
