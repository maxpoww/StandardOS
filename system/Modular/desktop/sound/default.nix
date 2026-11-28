# desktop/sound — where the sound goes (the study "Bluetooth in Standard",
# 2026-11-27/28).
#
# follow.lua: headphones or a speaker that connect take the sound (Bluetooth,
# USB, wired headphones in the jack); a screen or the laptop's own speaker
# only if chosen once before; the first headset mic never becomes the default
# mic by itself. WirePlumber's own rules do the rest: players pause when the
# output they play on leaves (linking.pause-playback, its default), and the
# output chosen before takes the sound back.
{ ... }:

{
  services.pipewire.wireplumber.extraScripts."golem/follow.lua" = builtins.readFile ./follow.lua;

  services.pipewire.wireplumber.extraConfig."62-golem-follow" = {
    "wireplumber.components" = [{
      name = "golem/follow.lua";
      type = "script/lua";
      provides = "golem.follow";
    }];
    # "required": an "optional" component nothing wants never loads (0.5.14)
    "wireplumber.profiles".main."golem.follow" = "required";
  };
}
