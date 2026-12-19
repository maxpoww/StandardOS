{ ... }:

# Seam (Standard's browser) — the system half: the Firefox build, enterprise policies and
# the chrome script. Moved here from /etc/nixos/standard-browser.nix (2026-09-25) so the
# Standard flake and the dev box share ONE Seam. Part of ./default.nix.
#
# Standard's browser: privacy defaults.
#
# Two halves, deliberately:
#   * POLICIES (here) — things that must be true before the first launch and
#     that the user should not have to install by hand: the content blocker,
#     telemetry off. Delivered as Firefox enterprise policies baked into the
#     package, so a fresh Standard install has them on boot.
#   * PREFS (home.nix) — the tracking-protection settings themselves, which
#     live alongside the rest of the browser's user.js.
#
# Done as an OVERLAY rather than `programs.firefox` on purpose: the firefox
# package comes from ~/.config/waverunner/packages.list (generated into
# waverunner-packages.nix). `programs.firefox` would wrap firefox into a
# SECOND, different derivation and collide with that one. An overlay replaces
# the single `firefox` attribute, so the generated package list transparently
# picks up the hardened build.

{
  nixpkgs.overlays = [
    (final: prev: {
      # Base = Mozilla's own build pinned by the Seam update lane
      # (~/Golem/seam: sources.json + seam-update.timer), NOT the channel's
      # firefox, which lags Mozilla's security releases by days.
      # (Until 2026-09-27 this overrode `firefox` itself, so "install Firefox" gave Beam.
      # Seam is its own package now; `pkgs.firefox` is plain Firefox again, side by side.)
      # The extensions come WITH the package (./extensions.json: version, url, sha256) and are
      # installed from it at first start — a fresh Standard gets its blocker and bar colour with
      # no network and no "whatever AMO serves today" (2026-10-07, the ISO cut). Firefox keeps
      # updating them from AMO afterwards, as it does for any installed add-on.
      # LANGUAGES (2026-11-10): Mozilla's language packs come with the package too, pinned in
      # ./sources.json "langpacks" BESIDE the tarball (seam-update moves both at once; a pack of
      # another Firefox version is refused, and Seam would silently speak English). They go in
      # distribution/extensions/locale-<loc>/, Firefox's own place for them: at first start (and
      # when the Firefox version changes) it installs, BEFORE the first window, only the pack(s)
      # matching the requested language — ./language.js sets that from the session (README
      # "Languages"). Measured on 159.0.1: the first window is already Spanish; installed by
      # policy instead (like the extensions) it opened English and switched seconds later.
      golem-seam-wrapped = let
        ext = builtins.fromJSON (builtins.readFile ./extensions.json);
        xpi = id: final.fetchurl { inherit (ext.${id}) url sha256; name = ext.${id}.file; };
        pin = builtins.fromJSON (builtins.readFile ./sources.json);
        fxVersion = final.golem-seam-unwrapped.version;
        langpack = loc: lp:
          assert final.lib.assertMsg
            (lp.url == "https://archive.mozilla.org/pub/firefox/releases/${fxVersion}/linux-x86_64/xpi/${loc}.xpi")
            "seam/sources.json: the ${loc} language pack (${lp.url}) is not Firefox ${fxVersion}'s; Firefox refuses a pack of another version (Seam would fall back to English). seam-update pins both together.";
          final.fetchurl { inherit (lp) url sha256; name = "firefox-${fxVersion}-langpack-${loc}.xpi"; };
        langpacks = final.lib.mapAttrs langpack (pin.langpacks or { });
      in (final.golem-seam-base.override {
        # The Standard chrome script — privileged UI foundation. extraPrefs
        # is appended verbatim into mozilla.cfg (the autoconfig file);
        # the sandbox pref below is what elevates it from pref-setting to
        # full chrome JS. Ships with the package, survives FF updates.
        # See golem-chrome.js for the feature set and the hard-won facts.
        extraAutoConfig = ''
          pref("general.config.sandbox_enabled", false);
        '';
        # The session's language (./language.js: intl.locale.requested as a DEFAULT pref, at
        # every start) and Dark Reader's own "already dark" list (DW_DARK_SITES, DARK WEBSITES
        # enables it on all of them) go in ahead of the script, in that order (selftest.sh keeps
        # everything above the dark-sites line). The first line stays a comment: autoconfig eats
        # it. (This text lands in an unquoted shell heredoc in nixpkgs' wrapper: no $, backtick
        # or backslash in language.js.)
        # Protected video (DRM, below) goes in between: DEFAULT prefs, so the owner's
        # choice in Seam's settings is theirs and stays (home.nix's user.js wrote
        # them at every start until 2026-12-19, and an "off" came back on).
        extraPrefs = let
          darkSites = builtins.filter (l: l != "" && builtins.substring 0 1 l != "#")
            (final.lib.splitString "\n" (builtins.readFile ./dark-sites.txt));
        in builtins.readFile ./language.js
          + ''
            // Standard: protected video (Widevine) on as Seam comes, as DEFAULTS: turned off in Seam's settings, it stays off (seam/browser.nix "DRM").
            defaultPref("media.eme.enabled", true);
            defaultPref("media.gmp-widevinecdm.enabled", true);
            defaultPref("media.gmp-widevinecdm.visible", true);
          ''
          + "// Standard: Dark Reader's dark-sites list (seam/dark-sites.txt)\nvar DW_DARK_SITES = ${builtins.toJSON darkSites};\n"
          + builtins.readFile ./golem-chrome.js;

        extraPolicies = {
          # ---- the content blocker -------------------------------------
          #
          # uBlock Origin, force-installed. This is the FULL uBO, not uBO
          # Lite — it still exists on Firefox because Firefox kept Manifest
          # V2. On Chromium (152 here) MV2 is long gone and only the weaker
          # Lite build survives; that asymmetry is a large part of why this
          # browser is Firefox at all.
          #
          # ONE blocker, on purpose. Stacking Privacy Badger / Ghostery /
          # AdGuard on top buys almost nothing over uBO + strict tracking
          # protection, and multiple blockers racing on the same request
          # cause breakage that is miserable to diagnose.
          ExtensionSettings = {
            "uBlock0@raymondhill.net" = {
              install_url = "file://${xpi "uBlock0@raymondhill.net"}";   # pinned, in the package (./extensions.json)
              installation_mode = "force_installed";
              private_browsing = true;
              # On the toolbar itself — the extensions puzzle-menu is
              # hidden, and the uBO popup is the only un-break-this-site
              # escape hatch, so it must stay reachable.
              default_area = "navbar";
            };

            # Adaptive Tab Bar Colour (ATBC) — RESTORED (2026-09-25). A built-in
            # pixel-sampling replacement was tried and rejected live ("it sucks…
            # wrong color"): one sampled pixel lands on text/images/edges, while
            # ATBC reads the page's element colours. Don't replace it with pixel
            # sampling again. Earlier note: its content script coincided with a
            # measured scroll regression on this machine.
            "ATBC@EasonWong" = {
              install_url = "file://${xpi "ATBC@EasonWong"}";   # pinned, in the package (./extensions.json)
              installation_mode = "force_installed";
              private_browsing = true;
            };

            # Dark Reader — DARK WEBSITES (2026-10-14, Max: "dark mode everywhere,
            # with the option ... activate on websites (darkreader on)"). Off
            # unless the owner turns "Dark websites" on in Controls → Colours
            # AND the look is dark: golem-chrome.js (DARK WEBSITES) enables and
            # disables it from the dock's theme file. normal_installed, not
            # force_installed: a force-installed extension cannot be disabled,
            # and disabled is its resting state. Out of the toolbar: Standard's
            # switch is the one way to it.
            "addon@darkreader.org" = {
              install_url = "file://${xpi "addon@darkreader.org"}";   # pinned, in the package (./extensions.json)
              installation_mode = "normal_installed";
              private_browsing = true;
              default_area = "menupanel";
            };
          };

          # ---- debloat: windows, tabs, search — nothing else -----------
          # (2026-09-12, Max's spec.) Killed at the FEATURE level so no
          # shortcut or hidden path resurrects them; the visible chrome
          # cuts live in userChrome.css + browser.uiCustomization.state.
          DisableDeveloperTools = true;
          DisableFirefoxAccounts = true;
          # Password saving ON (Max, 2026-09-26: "turn on saving passwords").
          # Local only: Firefox accounts/sync are disabled below, so logins
          # never leave the machine (logins.json, encrypted with key4.db).
          PasswordManagerEnabled = true;
          OfferToSaveLogins = true;
          DisableProfileImport = true;
          DontCheckDefaultBrowser = true;
          DisableSetDesktopBackground = true;
          DisableFirefoxScreenshots = true;
          DisableProfileRefresh = true;
          # No menu bar, not even on Alt (userChrome.css hid it; Alt+F still opened it, 2026-10-06).
          DisplayMenuBar = "never";
          # No Mozilla starter bookmarks in Favorites.
          NoDefaultBookmarks = true;
          # Profile backup/restore, Mozilla VPN, image search by a third party: not Seam.
          BrowserDataBackup = { AllowBackup = false; AllowRestore = false; };
          IPProtectionAvailable = false;
          VisualSearchEnabled = false;

          # ---- no AI ---------------------------------------------------
          # Chatbot sidebar, link-preview summaries, smart tab groups, the "smart
          # window", speech, PDF alt-text: all off and locked, so none of their
          # models, menus or onboarding ever load. Page TRANSLATION stays: it runs
          # locally, on demand, and is something people need to read the web.
          AIControls = {
            Default = { Value = "blocked"; Locked = true; };
            Translations = { Value = "available"; };
          };

          # ---- the new-tab page is blank -------------------------------
          # (home.nix turns the page off; this keeps its feeds from being offered.)
          FirefoxHome = {
            Search = false; TopSites = false; SponsoredTopSites = false;
            Highlights = false; Pocket = false; Stories = false;
            SponsoredPocket = false; SponsoredStories = false; Snippets = false;
            Locked = true;
          };
          # The address bar suggests from history, bookmarks, open tabs and the search
          # engine — not from Mozilla's suggestion service or its sponsors.
          FirefoxSuggest = {
            WebSuggestions = false; SponsoredSuggestions = false; ImproveSuggest = false;
            Locked = true;
          };

          # uBO managed settings. (Managed-storage format: [name, value].)
          "3rdparty" = {
            Extensions = {
              "uBlock0@raymondhill.net" = {
                # (A showIconBadge=false setting sat inside adminSettings, where
                # uBO ignores it, so the blocked-count badge always showed. Max
                # likes the number (2026-09-26): removed, badge stays. Don't
                # "fix" it back.)
                # Top-level userSettings — uBO's managed-storage key (inside
                # adminSettings it is NOT applied; measured 2026-09-26).
                # prefetchingDisabled=false (Max's call, 2026-09-26): uBO's
                # default turns off ALL of Firefox's connection warming
                # (network.http.speculative-parallel-limit=0, DNS prefetch off)
                # — no preconnect on link hover, from the address bar, or for
                # Early Hints. Measured on a link click with a 150ms handshake:
                # 221 -> 58ms (hovered link), 223 -> 102ms (instant click), i.e.
                # stock Firefox's speed. Privacy cost: a bare connection (no
                # request, no cookies) may open before the click; uBO still
                # blocks every actual request.
                userSettings = [ [ "prefetchingDisabled" "false" ] ];
                # uBO's list refresh is the biggest recurring CPU cost of the browser
                # on weak hardware (profiled on the Acer E5-573, 2026-10-06, uBO 1.75):
                # every default list carries "Diff-Expires: 317 minutes", so any start
                # more than ~5 h after the last one patches ALL nine lists, and each
                # patched list is re-compiled (~0.5 s each) and written twice (raw +
                # compiled, LZ4 via the s14e serializer), then the 10 MB start-up
                # snapshot ("selfie") is serialized again (1.5 s + the write, on an HDD).
                # That is 5-10 s of extension-process CPU in the first minute of the
                # day's first start, when the user is loading their first pages. (An
                # earlier note here blamed a missing snapshot for "compiling at every
                # start"; the recompiles were this update batch.)
                #   differentialUpdate=false -> lists refresh by their own Expires
                #   (EasyList/EasyPrivacy 6 days, uBO lists 5 days, uBO quick fixes —
                #   the anti-adblock one — and URLhaus 12 hours), i.e. how uBO worked
                #   before 2023's differential updates; a bigger download every few
                #   days instead of nine patches + nine compiles + a snapshot per start.
                #   selfieDelayInSeconds=20 -> one snapshot per update batch (uBO spaces
                #   list fetches 5 s apart, so a 5 s delay rebuilt the snapshot after
                #   EVERY list), still written within a short first session.
                advancedSettings = [
                  [ "selfieDelayInSeconds" "20" ]
                  [ "differentialUpdate" "false" ]
                ];
                # YOUTUBE INPUT LAG (2026-10-06, MacBook Air 6,2 and Acer E5-573; the exception
                # below was TAKEN BACK 2026-10-30, see there): uBO's quick-fixes
                # list carries six `trusted-edit-inbound-object, JSON.stringify, …` filters for
                # www.youtube.com. Each wraps JSON.stringify and deep-clones the argument
                # (JSON.parse(JSON.stringify(obj))) on EVERY call before testing whether it
                # applies; YouTube calls JSON.stringify constantly. Profiled: 28% of the YouTube
                # tab's main thread; a real 'k' press took 470–720 ms to pause with them, ~310 ms
                # without (Chrome: ~120–200 ms). They are anti-bot-check tweaks of the player
                # request, not the ad blocking itself: a monetized music video played without
                # them showed no ad, no overlay, no "ad blockers violate" nag (json-prune and the
                # fetch/XHR response filters still do that work). So Standard excepts exactly these
                # six (uBO's "My filters", written at every start — a user's own My filters are
                # replaced; the whole rest of uBO is untouched). Exact text from the live list;
                # when uBO changes them the exceptions stop matching and the cost returns — the
                # real fix is upstream (a cheap pre-check before the clone). Kill: remove toOverwrite.
                toOverwrite = {
                  filters = [
                    # (2026-10-06 → 2026-10-30: six `trusted-edit-inbound-object, JSON.stringify`
                    # quick-fixes filters for www.youtube.com were EXCEPTED here — a quarter of
                    # YouTube's main thread on weak hardware. They are the attestationRequest
                    # tweaks: YouTube's anti-adblock handshake. On a signed-in profile on the
                    # MacBook Air the player then armed and dropped its MediaSource every 1.5 s,
                    # "Experiencing interruptions?", two minutes to start (Max, 2026-10-30;
                    # reproduced with the lab rig on a copy of his profile: endless with the
                    # exceptions, ~10 s and six retries without them, instant with ads with no
                    # uBO; a fresh, signed-out profile never showed it). The exceptions are
                    # gone; the input-lag cost is back until uBO pre-checks before cloning.)
                    # YOUTUBE'S SERVICE WORKER (2026-10-07, dev box): youtube.com's front page is
                    # served through YouTube's service worker, and in Firefox that fetch path costs
                    # 150–520 ms on a fresh profile and 570–830 ms on an aged one before the request
                    # even starts (navigation timing: fetchStart == responseStart, no protocol);
                    # without the worker the request starts at ~100 ms over HTTP/3 and the page
                    # loads 0.5–1 s sooner. uBlock off changes nothing — it is Firefox's SW path.
                    # YouTube works without its worker (offline/app-shell helper only), so Seam
                    # keeps it from installing; golem-chrome.js removes an already-installed one
                    # once (golem.seam.youtubeSw). Other sites' workers are untouched.
                    "||www.youtube.com/sw.js$script,domain=youtube.com"
                  ];
                };
              };
            };
          };

          # ---- DRM: complete out of the box ----------------------------
          # Netflix / Spotify / Disney+ need the Widevine CDM. Enabled=true
          # pre-consents EME so Firefox provisions the CDM on its own —
          # no "enable DRM?" bar on a fresh Standard install (on Linux,
          # Firefox's own default is off). Like the defaultPref lines in
          # extraPrefs above, it sets the DEFAULT, unlocked: Settings →
          # "Play DRM-controlled content" turned off stays off. Nothing may
          # write these prefs as the user's own (user.js did until 2026-12-19).
          EncryptedMediaExtensions = {
            Enabled = true;
            Locked = false;
          };

          # ---- tracking protection -------------------------------------
          # The policy switch; the detailed prefs are in home.nix. Left
          # unlocked so it can still be turned off per-site from the UI.
          EnableTrackingProtection = {
            Value = true;
            Locked = false;
            Cryptomining = true;
            Fingerprinting = true;
            EmailTracking = true;
          };

          # ---- nothing phones home -------------------------------------
          DisableTelemetry = true;
          DisableFirefoxStudies = true;
          DisablePocket = true;
          # The "feature recommendation" surfaces that fetch remote content.
          UserMessaging = {
            ExtensionRecommendations = false;
            FeatureRecommendations = false;
            UrlbarInterventions = false;
            SkipOnboarding = true;
            MoreFromMozilla = false;
            FirefoxLabs = false;
            Locked = true;
          };
          # A fresh Standard install opened Seam on "Welcome to Firefox — by continuing
          # you agree to the Firefox Terms of Use" (2026-10-04, MacBook, new profile):
          # the terms-of-use modal is its own gate, none of the switches above cover
          # it. Seam sends Mozilla nothing (telemetry is off above), so there is
          # nothing to consent to.
          SkipTermsOfUse = true;
          # No remotely delivered experiments or "rollouts" changing the browser.
          DisableRemoteImprovements = true;

          # Crash reports carry URLs and memory contents.
          DisableFeedbackCommands = true;
          # No first-run / post-update pages phoning out.
          OverrideFirstRunPage = "";
          OverridePostUpdatePage = "";
        };
      }).overrideAttrs (old: {
        # The language packs, as Firefox's distribution expects them: locale-<loc>/<add-on id>.xpi.
        # Store links are enough: Firefox copies the pack's bytes into the profile (checked
        # 2026-11-10, a symlinked pack landed as a plain file), so a later GC breaks nothing.
        buildCommand = old.buildCommand + ''
          d="$out/lib/${final.golem-seam-unwrapped.libName}/distribution/extensions"
        '' + final.lib.concatStrings (final.lib.mapAttrsToList (loc: f: ''
          mkdir -p "$d/locale-${loc}"
          ln -s ${f} "$d/locale-${loc}/langpack-${loc}@firefox.mozilla.org.xpi"
        '') langpacks);
      });

      # THE Seam package: the wrapped browser plus (1) a launcher that gives it its OWN
      # profile — ~/.local/share/seam, never ~/.mozilla, so a plain Firefox beside it is
      # untouched and unaware — (2) its own desktop entry (Name=Seam, class seam, the
      # web-browser MIME types, so it can be the default browser) and (3) its own icon.
      golem-seam = final.symlinkJoin {
        name = "seam-${final.golem-seam-unwrapped.version}";
        paths = [ final.golem-seam-wrapped ];
        passthru = { version = final.golem-seam-unwrapped.version; wrapped = final.golem-seam-wrapped; };
        postBuild = ''
          rm -f "$out/bin/firefox" "$out/bin/seam"   # only `seam` on the PATH: a plain Firefox's `firefox` stays its own
          cat > "$out/bin/seam" <<'EOF'
          #!${final.runtimeShell}
          # Seam — Standard's browser. Its own profile; --name sets the window class.
          p="''${XDG_DATA_HOME:-$HOME/.local/share}/seam"
          mkdir -p "$p"
          # ONE-TIME REPAIR (2026-10-30): a profile whose uBlock Origin storage had gone stale
          # looped on YouTube — the player armed and dropped its MediaSource every 1.5 s,
          # "Experiencing interruptions?", minutes to start (the 2013 MacBook Air, Max's lab
          # profile; a copy of it with uBO's storage reset played, every other piece of the
          # profile cleared alone did not). uBO's stored state goes once; the lists bundled in
          # the pinned xpi load and update from there. Standard writes every uBO setting itself at
          # each start (managed storage, My filters), so nothing of the owner's is lost.
          if [ ! -e "$p/golem-ubo-reset-2026-10-30" ]; then
            u=$(grep -oE '\\"uBlock0@raymondhill.net\\":\\"[0-9a-f-]+' "$p/prefs.js" 2>/dev/null | grep -oE '[0-9a-f-]{36}' | head -1)
            if [ -n "$u" ]; then rm -rf "$p/storage/default/moz-extension+++$u"* "$p/browser-extension-data/uBlock0@raymondhill.net"; fi
            touch "$p/golem-ubo-reset-2026-10-30"
          fi
          # no crash-report helper process beside the browser: reports are never sent
          # (a crash still restores the session; that is the session store's job)
          export MOZ_CRASHREPORTER_DISABLE=1
          exec "${final.golem-seam-wrapped}/bin/firefox" --name seam -profile "$p" "$@"
          EOF
          chmod +x "$out/bin/seam"
          rm -rf "$out/share/applications" "$out/share/icons"
          mkdir -p "$out/share/applications" "$out/share/icons/hicolor/scalable/apps"
          cp ${./seam.svg} "$out/share/icons/hicolor/scalable/apps/seam.svg"
          cat > "$out/share/applications/seam.desktop" <<'EOF'
          [Desktop Entry]
          Type=Application
          Version=1.5
          Name=Seam
          GenericName=Web Browser
          Comment=Standard's browser
          Exec=seam %U
          Icon=seam
          Terminal=false
          StartupNotify=true
          StartupWMClass=seam
          Categories=Network;WebBrowser;
          Keywords=web;browser;internet;
          MimeType=text/html;text/xml;application/xhtml+xml;application/xml;x-scheme-handler/http;x-scheme-handler/https;
          Actions=new-window;new-private-window;

          [Desktop Action new-window]
          Name=New Window
          Exec=seam --new-window %U

          [Desktop Action new-private-window]
          Name=New Private Window
          Exec=seam --private-window %U
          EOF
        '';
      };
    })
  ];
}
