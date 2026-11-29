# desktop/sound — where the sound goes (the study "Bluetooth in Standard",
# 2026-11-27/28).
#
# follow.lua: headphones or a speaker that connect take the sound (Bluetooth,
# USB, wired headphones in the jack); a screen or the laptop's own speaker
# only if chosen once before; the first headset mic never becomes the default
# mic by itself. WirePlumber's own rules do the rest: the output chosen before
# takes the sound back when headphones leave, and the music plays on there
# (nothing pauses by itself: linking.pause-playback is off, ../audio.nix).
#
# HEADSETS SHOWN AT THEIR MUSIC LINK (pipewire-music-first.patch). A headset
# (music AND calls: A2DP + HFP) has two links, and PipeWire showed it only
# once BOTH were up, or 2 s after the first. AirPods out of their case bring
# up music themselves 1.3 s in and leave calls to the computer, so the sound
# moved 3.4 s after they connected, the calls link 6 s in (dev box,
# 2026-11-28 21:52, spa.bluez5 at debug; Max: "it seems to work but slow").
# Patched: shown as soon as the music link is up; the calls link joins when it
# comes — the very path a late calls link took after the 2 s anyway, so
# nothing new runs, only the wait is gone. (The dock asking for the links
# itself was tried the same evening and taken out: its request crossed the
# AirPods' own and they dropped; BlueZ asks for the calls link.) Only
# WirePlumber's PipeWire is patched (its Bluetooth monitor is the one place
# this code runs): the daemon and every app keep nixpkgs' own.
{ pkgs, ... }:

let
  pipewireMusicFirst = pkgs.pipewire.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./pipewire-music-first.patch ];
  });
in
{
  services.pipewire.wireplumber.package = pkgs.wireplumber.override { pipewire = pipewireMusicFirst; };

  # A Golem update never restarts WirePlumber under the music (the round-2
  # study's R2): a restart dropped Bluetooth speakers as "disconnected here"
  # (the JBL, 2026-11-29 01:24) and cut whatever played. New sound settings
  # take effect at the next login; a sound fix that cannot wait says so in its
  # own commit and restarts it by hand.
  systemd.user.services.wireplumber.restartIfChanged = false;

  services.pipewire.wireplumber.extraScripts."golem/follow.lua" = builtins.readFile ./follow.lua;
  # Two outputs at once (both.lua): the dock asks through the default
  # metadata's golem.both; the round-2 study's I1.
  services.pipewire.wireplumber.extraScripts."golem/both.lua" = builtins.readFile ./both.lua;
  # Calls on the headphones' mic (calls.lua): the round-2 study's I5.
  services.pipewire.wireplumber.extraScripts."golem/calls.lua" = builtins.readFile ./calls.lua;

  services.pipewire.wireplumber.extraConfig."62-golem-follow" = {
    "wireplumber.components" = [
      {
        name = "golem/follow.lua";
        type = "script/lua";
        provides = "golem.follow";
      }
      {
        name = "golem/both.lua";
        type = "script/lua";
        provides = "golem.both";
        # (No `wants`/`requires` here: NixOS writes this file as JSON, and
        # WirePlumber 0.5.14 keeps the quotes of a list's strings — it looked
        # for '"pw.node-factory.adapter"', found none and did not start at all,
        # 2026-11-29 15:48. The adapter and client-node are loaded by
        # WirePlumber's own monitors; combine-stream is only made when the
        # owner clicks +, long after. Never load those two again as
        # context.modules either: WirePlumber's own copy then fails as a
        # duplicate and monitor.bluez is skipped — no Bluetooth sound.)
      }
      {
        name = "golem/calls.lua";
        type = "script/lua";
        provides = "golem.calls";
      }
    ];
    # "required": an "optional" component nothing wants never loads (0.5.14)
    "wireplumber.profiles".main = {
      "golem.follow" = "required";
      "golem.both" = "required";
      "golem.calls" = "required";
    };
  };
}
