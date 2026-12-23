# FRAGMENT (not a chooser target). PRIME render offload — added by the
# gpu2 nvidia-offload leaves on top of a driver blob. The bus ids are
# pure per-host DATA (like standard.owner or the grub device), read from
# the census facts the installer wrote — the one place this library
# touches standard.hardware, and it is interpolation, not a decision (the
# chooser already decided this is a hybrid with a working nvidia gpu2).
# mkOverride 900 on offload.enable: upstream nvidia.nix config-defines it
# false at 1000, which would tie and conflict — 900 beats that and still
# yields to any plain per-host definition (100). Ported from
# gpu-nvidia.nix's prime block.
{ config, lib, ... }:

let
  cfg = config.standard.hardware;
in
{
  hardware.nvidia.prime = {
    offload = {
      enable = lib.mkOverride 900 true;
      enableOffloadCmd = lib.mkOverride 900 true;
    };
    # The partner is the Intel card or the AMD one (a laptop with an AMD
    # processor): each only where the census wrote its address. A `null`
    # is not a value these options take (2026-12-23: the AMD laptops had no
    # Intel address, and their own system did not evaluate). The chooser
    # points here only with the NVIDIA address and one partner's.
    intelBusId = lib.mkIf (cfg.intelBusId != null) (lib.mkDefault cfg.intelBusId);
    amdgpuBusId = lib.mkIf (cfg.amdBusId != null) (lib.mkDefault cfg.amdBusId);
    nvidiaBusId = lib.mkIf (cfg.nvidiaBusId != null) (lib.mkDefault cfg.nvidiaBusId);
  };
}
