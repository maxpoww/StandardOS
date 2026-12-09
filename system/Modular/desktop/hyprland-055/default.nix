# desktop/hyprland-055 — THE HYPRLAND FAMILY, PINNED (2026-12-04).
#
# Standard's Hyprland is 0.55.4 under its own patches (../hyprland-overlay.nix),
# and the lock screen is hyprlock 0.9.5 under its own. A NixOS release moves
# both whenever it likes: NixOS 26.11 ships Hyprland 0.57.2, a reorganised
# tree where 24 of the 27 patches no longer apply, and hyprlock 0.9.7, where
# one of the lock's does not. So the versions the patches and the tests were
# made for are named HERE, not by the NixOS release underneath.
#
# These are nixpkgs' own recipes (MIT), copied unchanged from nixpkgs
# f1e5c356f35d07e7b71a6b5e6c9338e0b029e0c0 (nixos-26.05, 2026-11-13), built
# by whatever nixpkgs the system is on: the sources are pinned, the toolchain
# and every other library are the current release's. One scope, so the whole
# family links ONE hyprutils (two in a process is a crash waiting).
#
# On nixos-26.05 this builds exactly what nixpkgs built (the same store
# paths); on nixos-26.11 it is what keeps the desktop the tested one.
#
# To move Hyprland on purpose: port the patches, copy the new recipes here,
# run the lock's and the session's tests. Never by a NixOS jump alone.
final:
final.lib.makeScope final.newScope (self:
  let by = n: self.callPackage (./. + "/${n}/package.nix") { }; in
  {
    hyprutils = by "hyprutils";
    hyprlang = by "hyprlang";
    hyprcursor = by "hyprcursor";
    hyprgraphics = by "hyprgraphics";
    hyprwire = by "hyprwire";
    hyprwayland-scanner = by "hyprwayland-scanner";
    hyprland-protocols = by "hyprland-protocols";
    aquamarine = by "aquamarine";
    glaze = by "glaze";
    hyprland-qt-support = by "hyprland-qt-support";
    hyprland-qtutils = by "hyprland-qtutils";
    # The window that asks for the administrator's password, 0.1.3 (Qt).
    # NixOS 26.11's is 0.2.0, made with hyprtoolkit: it needs a GPU buffer for
    # its window and CRASHED where there is none (a virtual machine without
    # 3D: "GBM: Failed to allocate", a segfault, no window; the session test
    # on 26.11, 2026-12-08). This one draws anywhere, and is the one tested.
    hyprpolkitagent = by "hyprpolkitagent";
    # Stock: ../hyprland-overlay.nix lays Standard's patches on these two.
    hyprland = by "hyprland";
    hyprlock = by "hyprlock";
    # The portal is made against the PATCHED compositor (its hyprctl), as
    # nixpkgs makes it: the overlay passes that one in.
    xdg-desktop-portal-hyprland = self.callPackage ./xdg-desktop-portal-hyprland/package.nix {
      stdenv = final.gcc15Stdenv;
      inherit (final.qt6) qtbase qttools qtwayland wrapQtAppsHook;
      hyprland = final.hyprland;
    };
  })
