# (A test fixture: an owner replacing one of Standard's modules with their own —
# the journal's size policy here, because it is small and visible.)
{ standardSource, lib, ... }:
{
  disabledModules = [ "${standardSource}/system/Modular/base/journal.nix" ];
} // (if lib.versionAtLeast lib.trivial.release "26.11"
      then { services.journald.settings.Journal.SystemMaxUse = "42M"; }
      else { services.journald.extraConfig = "SystemMaxUse=42M"; })
