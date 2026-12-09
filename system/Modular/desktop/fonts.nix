# desktop/fonts — THE STANDARD's letters (design standard 0.1, D2, 2026-12-05;
# https://claude.ai/artifact/13wvkHTYp8FCWVAFPuipQB). Inter for the interface:
# GNOME's own Adwaita Sans is Inter, and Apple's and Microsoft's letters
# cannot be shipped. Two weights in use, 400 and 600. JetBrains Mono for code
# and the terminal; the Nerd Font for the OPTIONS bar's glyphs; Noto Color
# Emoji declared (the dock asks for it by name). DejaVu stays as the fallback
# for what Inter lacks. "sans-serif" is the standard's letter on purpose: the
# dock, GTK and the lock all ask for the generic family.
#
#
# EVERY SCRIPT HAS ITS LETTERS (2026-12-09). Inter and DejaVu cover Latin,
# Greek, Cyrillic and a little more. Chinese, Japanese and Korean had theirs
# already (Noto CJK, from NixOS's default set, `fonts.enableDefaultPackages`);
# everything else — Hindi, Bengali, Tamil, Thai, Arabic, Hebrew, Amharic…, on
# a system whose installer offers most of those languages — fell to that
# set's last resort, Unifont: a bitmap font that draws each letter alone, so
# scripts whose letters join or stack (Devanagari, Arabic, Thai) came out
# rough or wrong. Noto (noto-fonts, 49 MB) has them all, made properly.
# Nothing asks for it by name: fontconfig reaches for it when the letter
# asked for is in no font before it. Noto Sans CJK is named here too, so it
# does not hang on a NixOS default. WRITING Chinese, Japanese or Korean still
# needs an input method (not here yet: desktop/ime.nix, when it lands), which
# is why the installer does not offer those three.
{ pkgs, ... }:

{
  fonts.packages = with pkgs; [
    inter
    jetbrains-mono
    nerd-fonts.jetbrains-mono
    noto-fonts-color-emoji
    dejavu_fonts
    noto-fonts
    noto-fonts-cjk-sans
  ];
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Inter" "DejaVu Sans" ];
    monospace = [ "JetBrains Mono" "DejaVu Sans Mono" ];
    emoji = [ "Noto Color Emoji" ];
  };
}
