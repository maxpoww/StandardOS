# The manual — StandardOS's documentation on every machine, offline
# (docs/manual: the Guide and the Expert parts, Markdown made into ONE
# self-contained HTML page by docs/manual/build.py; the website carries the
# same page).
#
#   manual            opens it in the default browser (on a console: says where it is)
#   manual <section>  opens it at a section: `manual guide-updates`
#
# The dock's Controls → Documentation runs `manual`; the box finds it as
# "Manual", in the owner's language (help, manual, guide…). (It was "StandardOS
# Documentation", in English in every language, until 2026-12-13 — Max: the
# names say what a thing is, not "Standard".)
{ config, lib, pkgs, ... }:

let
  python = pkgs.python3.withPackages (ps: [ ps.markdown ]);
  rev = config.system.configurationRevision;
  version = if rev == null then "unknown" else builtins.substring 0 12 rev;

  page = pkgs.runCommand "standardos-manual" { nativeBuildInputs = [ python ]; } ''
    cp -r ${../../../docs/manual} src
    chmod -R u+w src
    mkdir -p $out/share/doc/standardos
    python3 src/build.py $out/share/doc/standardos/index.html --version ${lib.escapeShellArg version}
  '';

  manual = pkgs.writeShellScriptBin "manual" ''
    page=${page}/share/doc/standardos/index.html
    # The short path that does not move (below), where it is this page: the
    # browser's address bar showed file:///nix/store/<hash>-standardos-manual/…
    # (the manual's own pictures, 23-Nov). The page is one file: nothing in it
    # is found relative to its folder.
    if [ "$(readlink -f /etc/golem/manual.html 2>/dev/null)" = "$(readlink -f "$page")" ]; then
      page=/etc/golem/manual.html
    fi
    anchor=''${1:+#$1}
    if [ -n "''${WAYLAND_DISPLAY:-}''${DISPLAY:-}" ] && command -v xdg-open >/dev/null 2>&1; then
      exec xdg-open "file://$page$anchor"
    fi
    echo "The StandardOS documentation is in: $page"
    echo "Open that file in a web browser."
  '';

  entry = pkgs.makeDesktopItem {
    name = "standardos-manual";
    desktopName = "Manual";
    genericName = "Help";
    comment = "How to use your computer, fix a problem, and go further";
    exec = "manual";
    icon = "help-browser";
    categories = [ "Documentation" ];
    keywords = [ "help" "manual" "documentation" "guide" "docs" ];
    extraConfig = {
      "Name[es]" = "Manual";
      "Name[fr]" = "Manuel";
      "Name[de]" = "Handbuch";
      "Name[it]" = "Manuale";
      "Name[pt]" = "Manual";
      "Name[pt_PT]" = "Manual";
      "Comment[es]" = "Cómo usar tu computadora, resolver un problema e ir más allá";
      "Comment[fr]" = "Comment utiliser votre ordinateur, régler un problème et aller plus loin";
      "Comment[de]" = "Wie du deinen Computer benutzt, ein Problem löst und weiterkommst";
      "Comment[it]" = "Come usare il tuo computer, risolvere un problema e andare oltre";
      "Comment[pt]" = "Como usar seu computador, resolver um problema e ir além";
      "Comment[pt_PT]" = "Como usar o seu computador, resolver um problema e ir mais longe";
    };
  };
in
{
  # (hiPrio: Standard's `manual` wins over an app's of the same name.)
  environment.systemPackages = [ (lib.hiPrio manual) entry ];
  # …and at a place that does not move, for Ask Golem's gate (its
  # search_manual / read_manual tools read the page's own search index).
  environment.etc."golem/manual.html".source = "${page}/share/doc/standardos/index.html";
}
