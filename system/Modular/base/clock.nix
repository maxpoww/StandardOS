# base/clock — THE CALENDAR JOBS WAIT FOR THE NETWORK'S TIME (never forever).
#
# WHY (the ASUS, installed from the USB on 2026-12-13): a computer whose
# clock battery is dead starts on the date its firmware falls back to (2009
# on the ASUS; 2020 on the Acer, 2026-10-03, see base/quiet-login.nix).
# systemd raises it only as far as its own release date or the last time
# systemd-timesyncd saved one, and a new install has saved nothing yet. The
# date jumps to the real one when the network's time arrives. A calendar
# timer started before that measures from the wrong day: it throws its
# Persistent stamp away ("in the future"), sets its next run in the past of
# the real date, and runs the moment the clock jumps — every one of them at
# once. On the ASUS the week's store check (base/store-check.nix: 45 min of
# reading a spinning disk) and the store's collection ran together, on top of
# the first boot's build; the nightly update (both layouts) and the browser's
# are timers of the same kind.
#
# systemd already orders every OnCalendar= timer after time-sync.target
# (systemd.timer(5), "Implicit Dependencies") — but that target waits for
# nothing unless a unit makes it wait, and systemd-time-wait-sync is that
# unit: it ends when timesyncd has the network's time. So it is on, and
# every calendar timer, Golem's and NixOS's alike, starts on the real date:
# a run that was missed while the computer was off is run (spread by its
# RandomizedDelaySec, as at any boot), and one that is not due waits for its
# day. With a working clock battery it costs the few seconds the network
# takes; nothing the desktop needs waits for time-sync.target.
#
# NEVER FOREVER. Upstream's unit waits without end (TimeoutStartSec=infinity):
# a computer with no network would never start its calendar jobs, and its
# start would never be "finished". Here it gives up after 5 minutes, quietly
# (an exit that counts as success, not a failed unit), and the timers then
# start on the clock as it is — the date timesyncd saved last — as they did
# before this file. (NixOS's test VMs take their clock from the host and have
# no timesyncd: they never wait. A Standard installed in a VM has timesyncd,
# and waits like any computer.)
#
# THE COMPUTER'S OWN CLOCK IS READ EARLY, ONCE (rtc_cmos in the initrd).
#
# WHY (measured on the ASUS, 2026-12-16, its clock battery dead and its clock
# set to the year 2000 for the test): the kernel takes the date from the
# computer's clock as it starts; systemd then raises it to the last date
# timesyncd saved (12 s into the start: 2026-12-16, right to the minute). But
# NixOS's kernel has the clock's driver as a module (RTC_DRV_CMOS=m) with
# "set the system's date from it when it appears" on (RTC_HCTOSYS=y), and
# with a systemd initrd nothing loads it early: udev loaded it 15-17 s into
# the start, in the real system, and the kernel then put the date BACK to the
# computer's clock — the year 2000, after timesyncd had repaired it. With a
# network the right date arrived ten seconds later; without one the computer
# stayed in 2000 until it had one (the ASUS's first install, 2026-12-15: three
# and a half hours in August 2000), its saved date never used, every file it
# wrote dated 2000, and no certificate valid yet when a network did come.
#
# Loaded in the initrd, the driver sets the date before timesyncd starts, and
# timesyncd's repair is the last word until the network's time: the date is
# never older than the last one saved. (A computer without such a clock:
# systemd-modules-load takes "no such device" as a note, not a failure.)
#
# NOT THE OWNER'S TIMERS. The home's daily clean-up (desktop/disk-care.nix)
# runs in the owner's own systemd, which cannot wait for a system target; and
# there a timer ordered after anything slow would hold the whole session (its
# basic.target waits for its timers). It is a light job, and stays as it was.
{ config, lib, pkgs, ... }:

let
  wait = "${config.systemd.package}/lib/systemd/systemd-time-wait-sync";
in
lib.mkIf config.services.timesyncd.enable {
  boot.initrd.kernelModules = lib.optional pkgs.stdenv.hostPlatform.isx86 "rtc_cmos";

  systemd.additionalUpstreamSystemUnits = [ "systemd-time-wait-sync.service" ];
  systemd.services.systemd-time-wait-sync = {
    wantedBy = [ "sysinit.target" ];
    serviceConfig = {
      ExecStart = [ "" "${pkgs.coreutils}/bin/timeout 300 ${wait}" ];
      # (timeout's own word for "the 5 minutes are up": not a failure)
      SuccessExitStatus = "124";
      TimeoutStartSec = "6min";
    };
  };
}
