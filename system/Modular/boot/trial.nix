# boot/trial — A NEW VERSION STARTS ONCE ON TRIAL (IN-3; Max, 2026-12-18: "try
# once, go back alone", like phones and Chromebooks).
#
# Before: a version that did not start (a blank screen during boot) was the
# boot default as soon as it was built, and the way out was catching the
# version menu, which is up for one second. Now:
#
#   1. a rebuild that changes what the next start boots arms a trial
#      (golem-rebuild → `golem-trial arm`): GRUB's environment says
#      golem_trial=new and golem_back=<the version running now in the menu>;
#   2. GRUB, as it starts, makes it `tried` and boots the new version (the
#      menu's default, as before);
#   3. once the owner's desktop has been up a minute, golem-trial.service
#      ends the trial: the version stays;
#   4. a start that finds golem_trial still `tried` (the new one never got
#      that far: a hang, a panic, a power cut, a restart from the last-resort
#      screen) boots golem_back instead, and golem-trial.service there holds
#      the new version (desktop/crash-recovery.nix's list, released after a
#      week by the update), makes the running one the default for good, and
#      the owner is told why (the rolled-back notice, why=trial).
#
# Only where GRUB is the boot menu and something can see the desktop come up
# (desktop/crash-recovery.nix turns it on); a system without it never arms.
{ config, lib, pkgs, ... }:

let
  cfg = config.standard.trialBoot;
  on = cfg.enable && config.boot.loader.grub.enable;
in
{
  options.standard.trialBoot = {
    enable = lib.mkEnableOption "the trial of a new version at its first start";
    command = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "golem-trial (boot/trial-command.nix), as this system has it.";
    };
  };

  config = lib.mkMerge [
    {
      standard.trialBoot.command = import ./trial-command.nix {
        inherit pkgs lib;
        owner = config.standard.owner;
        recover = if config.standard ? recover then config.standard.recover else null;
        diary = if config.standard ? diary then config.standard.diary.command else null;
        nixEnv = "${config.nix.package}/bin/nix-env";
        # (grub-editenv: pkgs.grub2's, the command's own default; the
        # environment block's format is GRUB's, whichever build writes it.)
      };
    }
    (lib.mkIf on {
      environment.systemPackages = [ cfg.command ];

      # GRUB's half (after NixOS's own header, so `default` is ours to set).
      # Nothing here acts until a trial is armed: with no environment, or no
      # golem_trial in it, the menu is as it always was.
      boot.loader.grub.extraConfig = lib.mkAfter ''
        # THE TRIAL OF A NEW VERSION (boot/trial.nix)
        if [ "''${golem_trial}" = new ]; then
          set golem_trial=tried
          save_env golem_trial
        elif [ "''${golem_trial}" = tried ]; then
          if [ -n "''${golem_back}" ]; then
            set default="''${golem_back}"
          fi
        fi
      '';

      # Every start with a trial standing: kept, let go, or left waiting.
      systemd.services.golem-trial = {
        description = "Standard: a new version on trial, kept once its desktop is up";
        wantedBy = [ "multi-user.target" ];
        after = [ "local-fs.target" ];
        unitConfig.ConditionPathExists = "/var/lib/golem/trial";
        restartIfChanged = false;
        serviceConfig = {
          Type = "simple";
          ExecStart = "${cfg.command}/bin/golem-trial watch";
        };
      };
    })
  ];
}
