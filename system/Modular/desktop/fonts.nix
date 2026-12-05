# desktop/fonts — THE STANDARD's letters (design standard 0.1, D2, 2026-12-05;
# https://claude.ai/artifact/13wvkHTYp8FCWVAFPuipQB). Inter for the interface:
# GNOME's own Adwaita Sans is Inter, and Apple's and Microsoft's letters
# cannot be shipped. Two weights in use, 400 and 600. JetBrains Mono for code
# and the terminal; the Nerd Font for the OPTIONS bar's glyphs; Noto Color
# Emoji declared (the dock asks for it by name). DejaVu stays as the fallback
# for what Inter lacks. "sans-serif" is the standard's letter on purpose: the
# dock, GTK and the lock all ask for the generic family.
#
# CJK / Indic coverage for the global languages (Phase C) is NOT here yet —
# this is the Latin base every desktop needs. The IME + its fonts land with
# desktop/ime.nix.
{ pkgs, ... }:

{
  fonts.packages = with pkgs; [
    inter
    jetbrains-mono
    nerd-fonts.jetbrains-mono
    noto-fonts-color-emoji
    dejavu_fonts
  ];
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Inter" "DejaVu Sans" ];
    monospace = [ "JetBrains Mono" "DejaVu Sans Mono" ];
    emoji = [ "Noto Color Emoji" ];
  };
}
