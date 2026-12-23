# Standard's boot bar — Plymouth, styled as the OPTIONS status bar.
#
# Max, 2026-09-23: "can we add the same bar as the status bar loading on boot?
# … lets show our bar everywhere." The quiet boot (base/core.nix) gives a black
# screen from kernel handoff to the compositor; this fills that screen with the
# one thing Standard already speaks in — the accent bar — filling as the machine
# comes up, with the service that is starting flying past underneath (the boot
# echo of the installer's flying filenames).
#
# THE #65 TAX, PAID DELIBERATELY. base/core.nix drops `splash` and
# `fbcon=map:1` because the acer (first metal) has only fb0 and `fbcon=map:1`
# pointed the console at a fb1 that does not exist → a DEAD screen. Plymouth
# needs `splash`, so this re-adds `splash` ONLY (never fbcon=map:1): Plymouth
# renders through DRM/KMS and falls back to text if a GPU can't, so `splash`
# alone does not take the console away the way the mapping did. The oldest lab
# GPUs (GM45 GMA) are the ones to watch on metal — if one comes up dark, this
# module is the lever to pull.
{ config, lib, pkgs, ... }:

let
  # THE ONE WORD THE BAR SAYS, IN THE MACHINE'S LANGUAGE (2026-12-23): under
  # the bar an encrypted disk's password is asked with one dim word, and it
  # said "Password" in every language (seen on a Spanish install, test 5).
  # The splash runs before any catalogue can be read, so the word is put
  # into the theme when the system is built: a machine's own system says it
  # in its language. The medium's baked systems are English, so the very
  # first start of an encrypted install still says "Password".
  passwordWords = {
    de = "Passwort";
    es = "Contraseña";
    fr = "Mot de passe";
    it = "Password";
    pt = "Senha";
    pt_PT = "Palavra-passe";
  };
  localeTag = builtins.head (lib.splitString "." config.standard.locale.defaultLocale);   # pt_PT
  passwordWord = passwordWords.${localeTag}
    or passwordWords.${builtins.head (lib.splitString "_" localeTag)}
    or "Password";

  # The theme: a script module drawing the bar. Two 1px colour tiles the script
  # scales — the bar (white) and a dim track.
  # (Named golem until 2026-11-22; the bar itself is the same.)
  standardPlymouth = pkgs.runCommand "standard-plymouth-theme"
    { nativeBuildInputs = [ pkgs.imagemagick ]; }
    ''
      d=$out/share/plymouth/themes/standard
      mkdir -p "$d"
      substitute ${./golem-plymouth/golem.script} "$d/standard.script" \
        --subst-var-by passwordWord ${lib.escapeShellArg passwordWord}
      # (The word really went in: a script that still holds the placeholder
      # would ask for "@passwordWord@".)
      if grep -q '@passwordWord@' "$d/standard.script"; then
        echo "the password word did not go into the theme" >&2; exit 1
      fi
      # WHITE ON BLACK (THE STANDARD, D6, 2026-12-05): before a person has
      # chosen anything there is no colour — macOS and Windows start with a
      # white mark on black. The installer's bar is white too, so the boot bar
      # and the installer bar are still one colour (Max, 2026-09-23). The bar
      # keeps its thickness (his own ask).
      magick -size 1x1 xc:'#ffffff' "$d/accent.png"
      magick -size 1x1 xc:'#3a3a3a' "$d/track.png"     # dim track
      {
        echo "[Plymouth Theme]"
        echo "Name=Standard"
        echo "Description=StandardOS boot bar"
        echo "ModuleName=script"
        echo ""
        echo "[script]"
        echo "ImageDir=$d"
        echo "ScriptFile=$d/standard.script"
      } > "$d/standard.plymouth"
    '';

  # THE MENU THAT CAME BACK (Max, 2026-12-16, both lab laptops: "menu → barra →
  # menu → lockscreen"). The kernel's console framebuffer (/dev/fb0, i915drmfb on
  # Intel) is made over the firmware's screen as it was when the kernel took it —
  # GRUB's menu, "Start Standard / Previous Versions" (read back from /dev/fb0 on
  # the ASUS) — and with the console's takeover deferred nothing ever draws over
  # it. Plymouth's bar covers it while Plymouth is the screen's master; when it
  # quits, the kernel puts its console back on the screen until the desktop takes
  # it: on the ASUS 7 s of the menu again (24.9 → 32 s), then the desktop.
  # So the console's picture is made black just before Plymouth quits: between
  # the bar and the desktop the screen is black, as it was always meant to be.
  # (Writing to the framebuffer while Plymouth holds the screen changes nothing
  # on it; every framebuffer the machine has is blanked, whatever its driver.)
  blankConsoles = pkgs.writeShellScript "standard-blank-console" ''
    for d in /sys/class/graphics/fb[0-9]*; do
      [ -e "$d" ] || continue
      n=''${d##*/}
      [ -c "/dev/$n" ] || continue
      stride=$(< "$d/stride") || continue
      size=$(< "$d/virtual_size") || continue
      if ${pkgs.coreutils}/bin/head -c "$(( stride * ''${size#*,} ))" /dev/zero > "/dev/$n" 2>/dev/null; then
        echo "the console's picture made black: /dev/$n"
      else
        echo "could not make /dev/$n black: its old picture may show" >&2
      fi
    done
  '';

  ply = "${config.boot.plymouth.package}/bin/plymouth";
  # (See THE BAR UNTIL THE DESKTOP below.) The bar runs to its end (~0.3 s, the
  # theme's refresh), then Plymouth lets the screen go without leaving.
  letGo = pkgs.writeShellScript "golem-plymouth-let-go" ''
    ${ply} --ping 2>/dev/null || exit 0        # no Plymouth: nothing to hand over
    ${ply} update --status=golem:full || echo "let-go: Plymouth took no status: the bar stays where it stood" >&2
    ${pkgs.coreutils}/bin/sleep 0.45
    if ! ${ply} deactivate; then
      echo "let-go: Plymouth would not let the screen go" >&2
      exit 1
    fi
    echo "the screen let go: the desktop takes it"
  '';
  # Plymouth leaves once the desktop has drawn its own first screen: the lock
  # (a machine that asks for the password at start), else the dock — 90 s at
  # most. The console made black first, in case the kernel puts it back.
  handoff = pkgs.writeShellScript "golem-plymouth-handoff" ''
    ${ply} --ping 2>/dev/null || exit 0
    for _ in $(${pkgs.coreutils}/bin/seq 1 360); do
      ${pkgs.procps}/bin/pgrep -x 'hyprlock|\.hyprlock-wrapp|\.waverunner-wra|waverunner' >/dev/null && break
      ${pkgs.coreutils}/bin/sleep 0.25
    done
    ${pkgs.coreutils}/bin/sleep 1
    ${blankConsoles}
    if ! ${ply} quit --retain-splash; then
      echo "handoff: Plymouth would not quit" >&2
      exit 1
    fi
    # The kernel's own messages back on the consoles. Plymouth's text splash (a
    # serial console, a text-only screen) turned them off as it showed
    # (klogctl CONSOLE_OFF) and turns them on only when it HIDES — a quit that
    # retains the splash never hides it, so every kernel message after the
    # start, a panic's included, went nowhere (the release checks' lock test
    # waited for one on the console for good, 2026-12-19). CONSOLE_ON puts back
    # the level that was saved; where nothing turned them off it changes nothing.
    if ! ${pkgs.util-linux}/bin/dmesg --console-on; then
      echo "handoff: the kernel's messages could not be put back on the consoles" >&2
    fi
    echo "plymouth gone: the desktop is on the screen"
  '';
  owner = config.standard.owner;
in
{
options.standard.plymouth.blankConsoles = lib.mkOption {
  type = lib.types.package;
  internal = true;
  readOnly = true;
  default = blankConsoles;
  description = "Makes every console framebuffer black (the menu that came back): for whoever takes the screen from Plymouth — the desktop's handoff, the first start's screen (machine/setup-screen.nix).";
};
config = lib.mkMerge [
{
  boot.plymouth = {
    enable = true;
    themePackages = [ standardPlymouth ];
    theme = "standard";
    # THE STANDARD's letter (D2): the one font the splash has, so the
    # script's "Sans" (the disk password's words) is Inter.
    font = "${pkgs.inter}/share/fonts/truetype/InterVariable.ttf";
  };

  # Plymouth needs `splash` (and only splash — never fbcon=map:1, see the #65
  # note). The bar is just progress now (Max dropped the flying service line),
  # so we no longer re-enable systemd.show_status — base's quiet stays quiet.
  #
  # And the console's terminal type: systemd 257 and later ask the terminal for
  # its size at "Starting Switch Root", and with Plymouth holding the screen the
  # answer never comes: black until a key is pressed, about one boot in ten on
  # Omarchy's machines (their note, 2026-10; taken on their word, the hang we saw
  # on the MacBook was at a different stage). A dumb terminal is not asked.
  boot.kernelParams = lib.mkAfter [ "splash" "systemd.tty.term.console=dumb" ];

  # #117 — THE GPU DRM MUST BE IN THE INITRD, or the bar never paints on an
  # INSTALLED system (the I2-close VM gate, 2026-09-23: the install booted to
  # `Standard login:` with a black screen the whole way — Max's "no bar on installed
  # Standard"). The minimal installed initrd carries storage + input modules but no
  # display driver, so Plymouth has no DRM device in early boot; it only gets one
  # once the main system loads the module, by which time getty already owns the
  # console. (The installer MEDIUM never hit this — installation-cd ships a fat
  # initrd.) Force-load the lab's display drivers early: `bochs` (the VM's std
  # VGA), `i915` (every intel machine incl. the GMA/Arrandale ones and the
  # nvidia-offload intel primary), `amdgpu` (the Renoir thinkpad), `virtio_gpu`
  # (other VMs). A module with no matching device probes, finds nothing, and
  # no-ops — harmless. nouveau/radeon are left out on purpose (nouveau fights the
  # proprietary nvidia bind; the failing-radeon machine displays on its intel).
  # ...but AVAILABLE, not force-loaded (#124). `boot.initrd.kernelModules`
  # force-loads via systemd-modules-load.service, which is WantedBy=sysinit.target
  # — and switch-root waits for sysinit, so a slow GPU probe (the HP's Radeon
  # ~9 s) would STILL gate the boot even under the systemd initrd. As
  # availableKernelModules they ride udev instead: udev coldplugs the GPU and
  # loads its driver IN PARALLEL with storage, gating nothing, and Plymouth (under
  # the systemd initrd) waits for the DRM device before it paints. So the disk
  # appears immediately and the bar still comes up, on whatever GPU the box has.
  boot.initrd.availableKernelModules = [ "bochs" "i915" "amdgpu" "virtio_gpu" ];

  # The menu that came back (see blankConsoles above): the console made black
  # right before Plymouth leaves the screen to it. ("-": a machine with no
  # framebuffer, or a write refused, never keeps Plymouth on the screen.)
  systemd.services.plymouth-quit.serviceConfig.ExecStartPre = [ "-${blankConsoles}" ];

  # #124 — the SYSTEMD INITRD, or #117 above SLOWS the boot badly. The classic
  # (script) initrd modprobes those GPU drivers SYNCHRONOUSLY, IN ORDER, BEFORE
  # udev coldplugs storage — so on the HP (SSH into the installed box, 2026-09-24)
  # the heavy amdgpu/Radeon vga_switcheroo probe blocked the initrd ~13 s before
  # AHCI even loaded; the root disk appeared at ~15 s and the whole boot took 48 s,
  # with systemd's device-wait "A start job is running for …" text leaking to the
  # bare console (no bar was covering it — Plymouth had raced ahead of i915). The
  # systemd initrd loads modules through udev IN PARALLEL, so GPU init no longer
  # blocks the disk (fast boot AND the bar), and it orders plymouth-start AFTER a
  # DRM device appears, so the bar stops racing the GPU (the boot-1-paints /
  # boot-2-black flake). The quiet-boot rd.systemd.* params (base/core.nix) are
  # already the systemd-initrd spelling.
  boot.initrd.systemd.enable = lib.mkIf (lib.versionOlder lib.trivial.release "26.11") true;   # always so from NixOS 26.11

  # BOOT ONLY (Max, 2026-09-23: "i want it only on the installed golem boot …
  # for example i[t] happen[s] also on shutdown, or reboot. that should not
  # happen"). Plymouth ships shutdown-side units that re-show the splash on
  # poweroff / reboot / halt / kexec; mask them so the bar appears on the way
  # UP and nowhere else. The way DOWN stays the base's quiet black screen.
  systemd.suppressedSystemUnits = [
    "plymouth-poweroff.service"
    "plymouth-reboot.service"
    "plymouth-halt.service"
    "plymouth-kexec.service"
  ];
}

# THE BAR UNTIL THE DESKTOP (Max, 2026-12-17, on the ASUS: the menu once, then
# "the bar went to the middle and stayed there, then a black screen for 4, 5 s
# and the lock screen … fix it"). Plymouth used to quit as soon as the
# machine's services were up (plymouth-quit, ~23 s on the ASUS) and greetd waited
# for that; the desktop took the screen 13 s later, black in between. Now
# Plymouth goes on drawing while the session starts and lets go of the screen
# only when the compositor is about to take it: the compositor's own unit
# (uwsm's wayland-wm@) first starts golem-plymouth-let-go, which fills the bar
# and DEACTIVATES Plymouth — it stops drawing and lets the screen go without
# leaving, so its last picture (the full bar) stays until the compositor's
# first frame, and the kernel does not put its console back (Plymouth still
# holds the device). The compositor then draws that same picture until the lock
# screen is drawn (misc:golem_boot_bar, Golem's hyprland-boot-bar.patch, on in
# standard/misc.lua): bar, bar, lock — no dark screen in between. Once the
# desktop has drawn, golem-plymouth-handoff lets Plymouth leave without clearing. The way GDM hands Plymouth's screen to a display
# server; the session starts ~5 s sooner too (greetd no longer waits). Only
# where there is a desktop to hand the screen to (greetd): the installer's
# console and a machine with no desktop keep Plymouth's own quit.
(lib.mkIf (config.services.greetd.enable or false) {
  systemd.services.plymouth-quit.serviceConfig.ExecStart = lib.mkForce [ "" "${pkgs.coreutils}/bin/true" ];
  systemd.services.plymouth-quit-wait.serviceConfig.ExecStart = lib.mkForce [ "" "${pkgs.coreutils}/bin/true" ];

  systemd.services.golem-plymouth-let-go = {
    description = "Plymouth lets the screen go, the bar full, for the desktop to take it";
    serviceConfig = { Type = "oneshot"; ExecStart = letGo; };
  };
  # The owner's session starts it (the compositor's unit, below): only the
  # owner, and only this unit.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "golem-plymouth-let-go.service" &&
          action.lookup("verb") == "start" &&
          subject.user == "${owner}") {
        return polkit.Result.YES;
      }
    });
  '';
  # ("-": nothing it can say keeps the desktop from starting.)
  systemd.user.services."wayland-wm@".serviceConfig.ExecStartPre =
    [ "-${config.systemd.package}/bin/systemctl start golem-plymouth-let-go.service" ];

  systemd.services.golem-plymouth-handoff = {
    description = "Plymouth leaves once the desktop has drawn its first screen";
    after = [ "greetd.service" ];
    wantedBy = [ "graphical.target" ];
    serviceConfig = { Type = "oneshot"; ExecStart = handoff; };
  };
})
];
}
