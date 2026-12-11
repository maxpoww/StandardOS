# desktop/audio — pipewire: pulseaudio off, rtkit, pipewire (alsa/pulse/jack)
# and Standard's sound rules (./sound: what connects takes the sound). The per-laptop
# TAS2781 keepalive is deliberately NOT here (it lives host-side — see the note
# in the original file; it bloats every other machine).
#
# The "never suspend" rule that used to sit here held EVERY output of EVERY
# machine awake once it had played a sound (the 2013 MacBook Air: pipewire at 0
# wakeups/s before the first sound, 23/s forever after, the codec never powered
# down; 2026-11-10). It was there for the Slim Pro 9i's TAS2781 amp, which
# now reloads its program at every sound start instead (speakers/tas2781.nix).
{ ... }:

{
  imports = [
    ./speakers     # per-model speaker tunings + the jack-aware profile choice
    ./equalizer    # the owner's equalizer, one per output (the dock's pages)
    ./sound        # headphones that connect take the sound; the mic stays put
  ];

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;

    # No X11 bell. PipeWire's module for it holds a connection to Xwayland,
    # and when Xwayland goes — at every log-out and shutdown, or mid-session
    # if an X11 app takes it down — the module's I/O error handler crashed the
    # whole sound server (segfault in libspa-support, 4 of 4 shutdowns on the
    # dev box, 2026-12-06 → 12-11; mid-session it would be every sound gone).
    # A Wayland desktop has no X11 bell to play.
    extraConfig.pipewire."10-no-x11-bell" = {
      "context.properties"."module.x11.bell" = false;
    };

    # Bluetooth (the study "Bluetooth in Standard", 2026-11-28). The lines
    # that were here came verbatim from the dev box's first /etc/nixos and
    # were never chosen as policy:
    #   • "linking.pause-playback = false" — KEPT, now as policy (Max,
    #     2026-11-28, after trying WirePlumber's default for a day: "i want
    #     the music to be always playing if i dont pause manually"). Nothing
    #     pauses by itself: headphones that leave hand the music on to the
    #     output before them (the JBL that was still on, else the speaker),
    #     and wired headphones plugged in no longer pause either (this
    #     laptop's card swaps its speaker output for a headphones output,
    #     and the default paused on ANY output that went away).
    #   • "bluez5.roles" without the call roles (hfp_ag/hfp_hf) took away the
    #     headset's microphone AND its battery reading: headsets (AirPods with
    #     Apple's AT+IPHONEACCEV) send the battery over the call link. The
    #     default roles are back. Music stays in high quality: the laptop's mic
    #     stays the default mic (sound/follow.lua) until the headset's is picked.
    #   • "bluez5.codecs" listed four music codecs and none of the call
    #     codecs (mSBC, LC3-SWB) nor LE Audio's LC3; PipeWire's own order
    #     (LDAC, aptX HD, aptX, AAC, SBC-XQ, SBC…) already prefers the best a
    #     device has, so the list is gone.
    #   • "bluez5.autoswitch-profile" is read by nothing in WirePlumber 0.5
    #     (the setting is bluetooth.autoswitch-to-headset-profile); gone.
    wireplumber.extraConfig = {
      "52-bluez-codecs" = {
        "monitor.bluez.properties" = {
          "bluez5.enable-sbc-xq" = true;
          "bluez5.enable-msbc" = true;
          "bluez5.enable-hw-volume" = true;
        };
      };
      "54-no-pause-on-idle" = {
        "wireplumber.settings" = {
          "node.pause-on-idle" = false;
          # The music never pauses by itself (above).
          "linking.pause-playback" = false;
        };
      };
    };
  };
}
