# Standard's Hyprland: stock 0.55.4 plus thirty patches, the same build Max's dev box
# runs (/etc/nixos/configuration.nix). One overlay, used in TWO places that
# must agree: the system's Hyprland (desktop/hyprland.nix) and the `pkgs`
# the waveview plugin is compiled against (flake.nix). A plugin built against
# different Hyprland headers than the compositor it loads into reads memory at
# the wrong offsets: vfr-hold adds a CMonitor member and square-top changes
# render-data layouts.
#
# Shipped 2026-09-30: without it, the laptops ran stock Hyprland and the
# titlebar's straight top edge never applied (Max: "we had fixed the top of
# the windows to be flat when the titlebars are on… not applying on the
# thinkpad and macbook"); parity.md P3.
#
#   crash-restart-normal  start-hyprland (the watchdog) restarted EVERY unclean
#                         exit in stock safe mode — Hyprland's config, wallpaper
#                         and "your session crashed" dialog, not Standard (MacBook,
#                         2026-10-02). Now: a crash restarts the desktop; two in
#                         a row, each within a minute of starting, run
#                         golem-crash-loop (back to the previous version, see
#                         desktop/crash-recovery.nix) and show Standard's
#                         last-resort screen (/etc/golem/last-resort.lua) —
#                         never the stock safe mode. Standard's own; keep.
#   floating-resize-limits  a floating window's box never goes below its own
#                         min (or past its max): a scripted resize (the resize
#                         dispatcher, the OPTIONS pill's pinch) and every placement
#                         of the box (a drag frame, a move) clamp, as a hand
#                         resize always did. Below its minimum the client and the
#                         layout fought: the pinch threw YouTube off-screen, and
#                         on the laptops (float size 704 < YouTube's 804) a drag
#                         narrowed the window and shook it (Max, 2026-09-30).
#   gesture-null-deref    upstream SEGV when libinput morphs a swipe into a
#                         pinch (ITrackpadGesture::distance). Drop once fixed
#                         upstream.
#   keep-work-buffers     debug:invalidate_work_buffers (default OFF, baked into the
#                         patch; on = stock). Stock invalidates its render work
#                         buffers after every frame, and an invalidated buffer is
#                         cleared WHOLE at its next use: the frame's buffer and
#                         the two the blur works in, every frame, whatever the
#                         damage. On a GPU that cannot sample a fast-cleared
#                         surface (Intel before gen 9) each is a clear plus a
#                         full-screen resolve: ~4 ms of GPU per frame on the Acer
#                         (HD 5500, 1366x768), for the whole desktop and not just
#                         the shell. Without it the buffers keep what the last
#                         frames drew, and every reader only reads what this
#                         frame drew. The real screen was compared with a full
#                         redraw after runs of partial frames: identical.
#   layer-commit-damage   a layer surface's commit damages what the client said
#                         changed, not the layer's whole box. Stock damaged the
#                         box on EVERY commit: the dock and the OPTIONS bar are
#                         surfaces far larger than what they draw, so each of
#                         their frames had Hyprland redraw, and blur again, about
#                         half the screen. The box is still damaged whole on a
#                         layer-shell state change, a viewport/opaque-region
#                         change, a size change, and a buffer that arrives with
#                         no damage at all (a client that never posts any); a
#                         commit that draws nothing (an input region, a frame
#                         request) damages nothing. Pairs with waverunner
#                         presenting real damage (VK_KHR_incremental_present).
#   screenshare-exit      upstream SEGV on EVERY logout/shutdown with a live
#                         capture (the dock samples the screen): the screenshare
#                         manager dies in a static destructor after cleanup()
#                         freed the event manager, and a session's stop event
#                         went through the null pointer (parity P6 stack 1,
#                         core from the MacBook 2026-09-29). Drop once fixed
#                         upstream.
#   session-relock-hidden  a lock that comes to a session that is ALREADY
#                         locked (one restoring a lock screen that died, or
#                         taking over from a live one: Golem's `lock` and its
#                         lockout countdown) keeps the desktop hidden until it
#                         draws; stock drew the workspaces under it for up to
#                         a second, to whoever was at the keyboard then.
#                         Standard's own; keep.
#   screenshare-region-session  upstream bug, any monitor whose scale is not 1: a
#                         region capture's session keeps its box in pixels and
#                         is looked up by the client's logical box, so it is
#                         never found again and EVERY captured frame makes a new
#                         session that is never freed. Each one redraws the whole
#                         monitor ("first frame"), announces a screencast start
#                         and stop on the event socket, and stays in the list
#                         every texture draw walks. wf-recorder captures by
#                         region, always: on the Acer one 11 s recording left
#                         Hyprland 12 % dearer per frame for the rest of its
#                         life, eight left it 2-3x (round 3, 2026-10-05). Drop
#                         once fixed upstream.
#   subsurface-orphan     upstream SEGV when a client dies with its subsurface
#                         tree mapped (CWLSubsurfaceResource::posRelativeToParent
#                         walked a dead parent): SIGKILL a Seam webapp window
#                         and the whole session went with it (2026-09-30). The
#                         walk stops at the first dead link. Drop once fixed
#                         upstream.
#   swipe-end-focus       the end of a workspace SWIPE gave the keyboard to the
#                         window under the pointer — with follow_mouse = 2 often
#                         one BEHIND the workspace's own focused window, which
#                         lit up until waverunner gave the focus back ~100 ms
#                         later: the covered window "blinked" (Max, 2026-10-21).
#                         With follow_mouse != 1 and a window already focused on
#                         the workspace arrived at, only the pointer's focus is
#                         updated. Standard's own; keep.
#   vfr-hold              misc:vfr_hold_ms (default 2000, baked into the
#                         patch): keeps the frame clock alive after damage on
#                         VRR outputs, the episodic VRR brightness flicker.
#                         Inert without VRR.
#   vfr-hold-share        a screen share's own damage is not the screen
#                         changing: every copy a client asked for (the dock
#                         samples the screen every 0.8 s) began the hold again,
#                         and the panel never left its full rate — the dev box
#                         at rest: Hyprland 12 % of a core, a page flip every
#                         0.4 s (2026-10-22). A global set, not a CMonitor
#                         member: no layout change for the plugin.
#   visible-region-damage  hyprland-surface-v1's visible region (the shell tells
#                         Hyprland where each of its surfaces has anything to
#                         show, so nothing is drawn or blurred behind the rest:
#                         waverunner's visible.rs). Upstream never resets its
#                         "region changed" flag: after a client's first
#                         set_visible_region EVERY commit of that surface
#                         damaged its whole box; and a change of region damaged
#                         the whole box although it can only matter where
#                         something was, or now is, visible. The flag is reset;
#                         a change damages the old and the new region. Drop
#                         the first half once fixed upstream.
#   window-square-top     a window tagged `square-top` renders its top two
#                         corners square (surface, border, blur). The waveview
#                         titlebar sets the tag while a floating window wears
#                         its bar, so content meets the strip on a straight
#                         seam. Untagged windows are stock.
#   dnd-hold-raise        a drag held still over a window (650 ms) focuses and
#                         raises it; focus does not follow a drag otherwise
#                         (hyprland.lua: misc.always_follow_on_dnd = false).
#   snap-reserved-edge    general:snap (hyprland.lua turns it on): a side that
#                         reserves space has ONE magnet, the reserved edge.
#                         Stock fell back to the raw monitor edge once a
#                         window was pushed past it, so a window thrown at
#                         the top stuck under the bar (Max, 2026-10-14: "the
#                         magnets at the top have to be the bottom edge of
#                         the banner, not the top edge of the screen").
#   workspace-swipe-one-empty  gestures:workspace_swipe_one_empty (opt-in):
#                         swipe steps onto ONE empty workspace, then jumps to
#                         the next occupied one.
#   workspace-swipe-screen  gestures:workspace_swipe_bound (opt-in): a swipe
#                         stays among the workspaces bound by workspace rules
#                         to the same screen as the one it began on. Standard
#                         gives every screen its own workspaces (hyprland.lua,
#                         SCREENS); without this a swipe walked off the end of
#                         one screen's into the next block, or into another
#                         screen's. Made on top of workspace-swipe-one-empty.
#   unfocused-look-per-screen  every screen keeps its own focus look. The
#                         unfocused look (inactive border, and the waveview
#                         title bar drawn from it; dim_inactive; inactive
#                         opacity; inactive shadow) is for the windows beside
#                         the focused one on ITS screen; a window on another
#                         screen keeps the focused look (CWindow::looksActive).
#                         Stock darkened the TV's window the moment the laptop
#                         took focus (Max, 2026-11-10). When the focus changes
#                         screen, or a workspace does, every look is redone.
#   screen-focus-catch-up  the keyboard follows the pointer onto a screen.
#                         With click-to-focus (follow_mouse 2) it stayed with
#                         the other screen's window until something was
#                         clicked (Max, 2026-11-11: "i dont want to come back
#                         to my monitor and have to click a window"). Now,
#                         when the pointer crosses onto another screen, that
#                         screen's window gets the keyboard, picked as on
#                         coming back to a workspace: fullscreen, else last
#                         focused, else the first; none on an empty desk.
#                         Only on the crossing: a focus given to the other
#                         screen by a key or an app stays put while the
#                         pointer does. Never during a drag, a held button,
#                         a lock, or a shell surface holding the keyboard.
#   monitor-move-floating  a screen unplugged or plugged back keeps its floating
#                         windows ON a screen. Two upstream misses: (1) a
#                         workspace moving to another screen shifted each
#                         window's box but not the floating layout's own copy
#                         (lastBox), which leaving fullscreen restores, so a
#                         video made fullscreen on the TV, then the TV
#                         unplugged, came out of fullscreen where the TV had
#                         been; (2) a screen with an `auto` position connects
#                         at the (-1,-1) placeholder, its workspaces come back
#                         to it then, and the move to its real place skipped
#                         the windows for that placeholder, leaving them at
#                         the other screen's coordinates (Max, 2026-11-07:
#                         "la ventana ... no esta en un WS"). Windows now move
#                         through the layout, and from the placeholder too.
#   preferred-top-rate    a screen with no mode of its own ("preferred", Standard's
#                         default for every screen) runs at the preferred
#                         SIZE's top refresh rate. Many fast screens flag a
#                         60 Hz mode as preferred for compatibility: the Slim
#                         Pro 9i's panel flags 3200x2000@60 and lists 165 only
#                         in a DisplayID block, so on a fresh install it came
#                         up at 60 (Max, 2026-11-15: "if a user have a 240hz
#                         monitor, they dont want 120hz… they want their 240").
#                         KWin picks the same way. The flagged mode stays the
#                         fallback when the faster one fails its test (a link
#                         short of bandwidth); never another size. On the
#                         battery the dock still brings a screen down
#                         (waverunner's refresh.rs). Standard's own; keep.
#   monitors-vrr-capable  `hyprctl monitors -j` says whether each screen CAN do
#                         adaptive sync (`vrrCapable`: the kernel's word, the
#                         connector's vrr_capable). The Monitors page offers
#                         Dynamic only there; the EDID alone also claims it
#                         for screens whose range is not adaptive sync. Only
#                         `hyprctl systeminfo` said it, and that runs lspci,
#                         which wakes a sleeping NVIDIA card. Standard's own; keep.
#   dwindle-split-pointer-screen  with dwindle:use_active_for_splits off (Standard:
#                         a new tile opens beside the window under the
#                         pointer, Max 2026-11-17), stock counts the pointer
#                         only when the new window's workspace is the one the
#                         FOCUSED screen shows, and otherwise splits the
#                         workspace's FIRST tile (also with the pointer over
#                         no tile): a window that maps on a desk you left, or
#                         on one screen while the pointer is on the other,
#                         kept halving the oldest window. Now the pointer
#                         counts on the workspace's own screen while it shows
#                         it (the tile under it, else the nearest); elsewhere
#                         the new tile splits the window last used on that
#                         workspace, right or below. The new window is never
#                         its own split target (one brought back from the
#                         minimized workspace kept its old box under the
#                         pointer, and stock fell to the first tile again).
#                         Standard's own; keep.
#   hdr-blur-symmetric    upstream 7d90874c9 (#15371, July 2026, in 0.56+): on an
#                         HDR screen blur leaves the screen's colours for an
#                         sRGB buffer with the 203-nit HDR reference as its
#                         white and comes back with the SDR white, so every
#                         blurred surface came out darker than the rest (about
#                         3x with the SDR white at the panel's peak), and each
#                         small re-blur around the pointer showed as a trail
#                         (Max, 2026-12-03: "issues with the transparencys …
#                         patterns follow the pointer"). Both ways now use one
#                         range. Drop at the bump to 0.56 or later.
#   hdr-default           Monitors at their best by default, from an HDR
#                         screen to the cheapest panel (Max, 2026-12-03: "from
#                         this monitors to the cheapest have to work on its
#                         best"). CMonitorRule's own defaults (hl.monitor applies
#                         only the fields it is given):
#                         - cm "auto" = HDR on a REAL HDR panel (EDID peak >= 600
#                           nits, or >= 400 with blacks <= 0.05: DisplayHDR 600+,
#                           OLED), sRGB elsewhere (a cheap HDR400 panel looks worse
#                           in HDR); cm "hdr" forces it on any HDR-capable screen.
#                         - 10-bit comes WITH HDR (or bitdepth = 10): on an SDR
#                           screen it shows nothing and costs Intel laptops their
#                           framebuffer compression and every snapshot all but 2
#                           bits of alpha (fades, the overview's tiles).
#                         - sdr_max_luminance -1 = everyday white at the panel's
#                           peak, or its full-screen average where that is under
#                           60 % of the peak (an OLED's ABL); sdr_min 0 = the
#                           panel's own black (0.2 was grey on OLED / local dimming).
#                         HDR needs 10-bit to have taken; a screen that falls back
#                         is compared by what its rule resolves to, so a config
#                         read never sets it up again (nor an ICC one).
#                         HDR, made right: the screen WORKS in the SDR signal
#                         like an SDR one and turns HDR on the way out (stock
#                         blended in linear light: glass twice as light), and
#                         that way out is THE PANEL AS IT IS WITH HDR OFF: gamma
#                         2.2 and the screen's own primaries (its EDID's, white
#                         kept at D65). Stock showed exact sRGB with the sRGB
#                         piecewise curve: on a wide-gamut panel paler and
#                         hazier than HDR off ("nublado", "los colores se ven
#                         lavados" — Max, 2026-12-04, the TCL at 138 % of sRGB's
#                         gamut, the laptop at 134 %; of three bands side by
#                         side he picked this on both). Live knobs:
#                         render:cm_hdr_sdr_gamut (1 = the panel's gamut, 0 =
#                         exact sRGB), render:cm_hdr_sdr_gamma22, and
#                         debug:cm_hdr_sdr_primaries (a screen whose EDID lies;
#                         the test rig). Content that says it is not sRGB (HDR
#                         video, P3) is converted into that space exactly;
#                         HDR content (video, games) keeps its own nits: what is
#                         brighter than the SDR white goes above 1.0 in the float
#                         buffer, up to the screen's peak, and only content whose
#                         SAID peak (maxCLL, else its mastering display's, else
#                         1000 nits) is over the screen's is tone-mapped, on a
#                         curve that bends at the screen's peak. Stock took every
#                         PQ surface for 10 000 nits and squeezed it all: with mpv
#                         on a 1000-nit screen a 1000-nit highlight came out at
#                         235 nits, a 203-nit white at 110 (measured, work/hdr-rig); a fullscreen SDR app never turns an
#                         HDR screen to SDR (stock: washed out, blanking); night
#                         light (the CTM) is drawn in the final pass in linear
#                         light, the hardware neutral (on the PQ signal it was far
#                         too dark and orange); no half-drawn "unmodified copy"
#                         for captures unless render:keep_unmodified_copy = 1 (the
#                         dock tinted its glass from it: trails, blinking), the
#                         frame is copied with the screen's SDR white as sRGB's;
#                         the FP16 "used before" is kept per screen (stock: one for
#                         all, the blur recomputed every frame with an HDR and an
#                         SDR screen). `hdrCapable` in hyprctl monitors -j.
#                         Standard's own; keep.
#
#   modeless-monitor-buffers  a screen with no mode yet (0x0) got 0x0
#                         framebuffers: an assert, the session down. 1x1 until
#                         it has a size. (Omarchy carries the upstream fix for
#                         one caller, 0.57's blur refresh; this is every caller.)
#
#   boot-bar              misc:golem_boot_bar (Golem's config turns it on): until
#                         the first lock screen with a picture is drawn, Hyprland
#                         draws the boot bar as Plymouth left it (black, the bar
#                         full) instead of the desktop and over the lock's black
#                         primer. Max, 2026-12-17, the ASUS: "a black screen for
#                         4, 5 s and the lock screen"; on its spinning disk the
#                         compositor's first frame came at 41 s, the lock at 50 s.
#                         Over for good once a lock is drawn or the option goes
#                         off (boot/plymouth.nix has the whole handoff).
#
#   hide-until-moved      cursor:hide_until_moved (Golem's config turns it on): no
#                         pointer from the start until a hand moves it or presses
#                         a button (a warp or a simulated move does not count).
#                         Max, 2026-12-17: "the pointer shows before the lock
#                         screen". Once per Hyprland process.
#
# Alphabetical on purpose, like the dev box's list: the same patch list in the
# same order gives the same Hyprland derivation, so the plugin and the system
# share one compile. The two HDR patches come LAST: they were written on top
# of all the others (hdr-default touches the lines vfr-hold-share adds). If a
# Hyprland bump rejects a patch, the build fails loudly and the running system
# is untouched: rebase the hunks.
final: prev:
let
  # The Hyprland family at the versions the patches below were made for and
  # the tests ran on (./hyprland-055: Hyprland 0.55.4, hyprlock 0.9.5, the
  # portal 1.3.12 and their libraries) — never the NixOS release's own, which
  # moves under them (NixOS 26.11: Hyprland 0.57.2, 24 of the 27 patches no
  # longer apply). On NixOS 26.05 these are the very same builds as before.
  hypr055 = (import ./hyprland-055 final).overrideScope (self: super: {
    # The display backend Hyprland is built on (patched inside the family, so
    # the Hyprland built from it carries the patches).
    #   reconnect-gained-modes  (from Omarchy's aquamarine) a screen whose connector
    #                         reported no modes at first (behind a dock, waking from
    #                         deep sleep) and reports them on a later hotplug is
    #                         connected again, instead of staying black until unplugged.
    #   busy-retry            a frame the kernel refuses as "busy" is sent again a
    #                         moment later with its GPU fence (i915 joined pipes: the
    #                         TCL at 4K 165 Hz, 10 634 refusals a day); 2 ms at most,
    #                         then no waiting on that screen for a second.
    aquamarine = super.aquamarine.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        ./aquamarine-patches/aquamarine-reconnect-gained-modes.patch
        ./aquamarine-patches/aquamarine-busy-retry.patch
      ];
    });
  });
in
{
  # The compositor's own dialog tool (crash-recovery.nix shows the last-resort
  # dialog with it; NixOS 26.11 dropped the package), its portal and the
  # window that asks for the administrator's password (polkit-agent.nix; the
  # family's default.nix says why not the release's), from the same family.
  # (Its display backend: at the end of this file.)
  inherit (hypr055) hyprland-qtutils xdg-desktop-portal-hyprland hyprpolkitagent;

  hyprland = hypr055.hyprland.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./hyprland-patches/hyprland-crash-restart-normal.patch
      ./hyprland-patches/hyprland-dnd-hold-raise.patch
      ./hyprland-patches/hyprland-dwindle-split-pointer-screen.patch
      ./hyprland-patches/hyprland-floating-resize-limits.patch
      ./hyprland-patches/hyprland-gesture-null-deref.patch
      ./hyprland-patches/hyprland-keep-work-buffers.patch
      ./hyprland-patches/hyprland-layer-commit-damage.patch
      ./hyprland-patches/hyprland-monitor-move-floating.patch
      ./hyprland-patches/hyprland-monitors-vrr-capable.patch
      ./hyprland-patches/hyprland-preferred-top-rate.patch
      ./hyprland-patches/hyprland-pseudo-real-box.patch
      ./hyprland-patches/hyprland-screen-focus-catch-up.patch
      ./hyprland-patches/hyprland-screenshare-exit.patch
      ./hyprland-patches/hyprland-screenshare-region-session.patch
      ./hyprland-patches/hyprland-session-relock-hidden.patch
      ./hyprland-patches/hyprland-snap-reserved-edge.patch
      ./hyprland-patches/hyprland-subsurface-orphan.patch
      ./hyprland-patches/hyprland-swipe-end-focus.patch
      ./hyprland-patches/hyprland-unfocused-look-per-screen.patch
      ./hyprland-patches/hyprland-vfr-hold.patch
      ./hyprland-patches/hyprland-vfr-hold-share.patch
      ./hyprland-patches/hyprland-visible-region-damage.patch
      ./hyprland-patches/hyprland-window-square-top.patch
      ./hyprland-patches/hyprland-workspace-swipe-one-empty.patch
      ./hyprland-patches/hyprland-workspace-swipe-screen.patch
      # (Last, on top of the others: see the note above.)
      ./hyprland-patches/hyprland-hdr-blur-symmetric.patch
      ./hyprland-patches/hyprland-hdr-default.patch
      # (On top of hdr-default: the same lines of Monitor.cpp.)
      ./hyprland-patches/hyprland-modeless-monitor-buffers.patch
      # (Written on top of all the others.)
      ./hyprland-patches/hyprland-boot-bar.patch
      ./hyprland-patches/hyprland-hide-until-moved.patch
    ];
    # Hyprland's own pictures — three anime wallpapers (48 MB) and the
    # "lock screen died" images — are drawn whenever Standard's config is not in
    # charge. Max (2026-10-03): "get rid of them, i hate them". Deleted, they
    # would show Hyprland's missing-texture pattern instead, so: plain black.
    postInstall = (old.postInstall or "") + ''
      for f in wall0.png wall1.png wall2.png lockdead.png lockdead2.png; do
        if [ -e "$out/share/hypr/$f" ]; then
          rm -f "$out/share/hypr/$f"
          ${final.imagemagick}/bin/magick -size 16x16 xc:black "PNG32:$out/share/hypr/$f"
        fi
      done
    '';
  });

  # Standard's terminal: stock foot plus one patch. It rides this overlay
  # because the overlay is already applied wherever Standard's packages are
  # made (the system, the dev box's /etc/nixos, the flake) — one place to
  # add it, none to forget.
  #
  #   drag-selection  foot only TAKES drops; nothing could be dragged out of
  #                   it (Max, 2026-10-08: "i want to be able to drag and drop
  #                   from and to the terminal"). A plain left press on
  #                   selected text that then travels starts a drag of that
  #                   text, as a copy — into an editor, a browser field, the
  #                   card. Let go without travelling it is the ordinary
  #                   click (the selection goes, on release now, not on
  #                   press). Not with Ctrl/Alt held.
  #                   A PROGRAM that takes the mouse (an editor, a chat in
  #                   the terminal) draws its own selection, and the terminal
  #                   has none ("i cant drag from your content. i select and
  #                   it gets copied, but no drag"). Two answers: a selection
  #                   made with Shift held there is the terminal's and drags
  #                   like any other; and where the program selected by
  #                   itself and then COPIED — by OSC 52, or a clipboard tool:
  #                   the clipboard changing within 3 s of the gesture — the
  #                   terminal keeps that text and the cells the gesture
  #                   spanned, and a press on them drags it (let go without
  #                   travelling, the click is passed on to the program).
  #                   What is carried is SEEN:
  #                   the text's first line, in the terminal's font, on a
  #                   plate of its colours turned over, beside the pointer
  #                   ("i want to see the text being dragged as i see on any
  #                   other place i drag from"). Standard's own; keep.
  # THE LOCK SCREEN'S MOVING BACKGROUND (Max, 2026-11-26: "add support for
  # live BG (GIFs, etc)"): hyprlock's background plays `video` (a GIF, a
  # film) through an ffmpeg child, over its still `path`. Its own folder:
  # hyprland-patches/ is read whole as HYPRLAND's patches by waveview's
  # fallback build.
  hyprlock = hypr055.hyprlock.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./hyprlock-patches/hyprlock-live-background.patch
      # THE STANDARD LOCK SCREEN (2026-11-27): a label's text from a FILE
      # (`file[update:N] path`, read in place: no program a second), what
      # golem-lock-feed writes while the screen is locked (home/idle.nix).
      ./hyprlock-patches/hyprlock-file-labels.patch
      # THE CURTAIN AND THE CARD (Max, 2026-11-27): a widget's `show` says
      # its screen (rest / auth / always); a key brings the card, Escape or
      # `stages:rest_after` seconds with nothing typed the curtain, at once
      # (no fade); clicks reach only what shows. A background path may name
      # "{output}" and lie under the runtime dir (the desktop's picture).
      ./hyprlock-patches/hyprlock-stages.patch
    ];
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/renderer/widgets/Background.cpp \
        --replace-fail '@ffmpeg@' '${final.ffmpeg-headless}/bin/ffmpeg'
    '';
  });
  foot = prev.foot.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./foot-patches/foot-drag-selection.patch
    ];
  });

  #   vscode          VS Code 1.144 moved its bundled ripgrep to
  #                   @vscode/ripgrep-universal/bin/linux-x64/rg; nixpkgs
  #                   26.05.13627 still swaps the old @vscode/ripgrep/bin/rg
  #                   for nixpkgs' ripgrep, its `rm` fails and the whole
  #                   system build with it (the dev box, 2026-11-07: VS Code
  #                   was installed from the dock). Same swap at the new
  #                   path; once nixpkgs follows, the old text is gone and
  #                   this replaces nothing. Drop it then.
  vscode = prev.vscode.overrideAttrs (old: {
    postPatch = builtins.replaceStrings
      [
        "rm resources/app/node_modules/@vscode/ripgrep/bin/rg"
        " resources/app/node_modules/@vscode/ripgrep/bin/rg\n"
      ]
      [
        "mkdir -p resources/app/node_modules/@vscode/ripgrep-universal/bin/linux-x64\nrm -f resources/app/node_modules/@vscode/ripgrep-universal/bin/linux-x64/rg"
        " resources/app/node_modules/@vscode/ripgrep-universal/bin/linux-x64/rg\n"
      ]
      (old.postPatch or "");
  });

  #   android-studio  NATIVE WAYLAND. On XWayland its menus and popups are X
  #                   windows of their own and went astray: opened away from
  #                   the menu bar, cut, stretched (Max, 2026-11-13: "i click
  #                   on file and it opens file menu but somewhere else in the
  #                   screen… it's not complete"). On Wayland a menu is a
  #                   popup the compositor fixes to its window. nixpkgs' own
  #                   switch: -Dawt.toolkit.name=WLToolkit on the launcher, the
  #                   Wayland library already in its FHS env. Proven with the
  #                   real 2025.3.4 in a nested Hyprland (File and its
  #                   submenus under their items, Recent Files and Settings at
  #                   their own sizes). Omarchy did the same the other way:
  #                   IntelliJ 2026.1 is Wayland by default and it dropped its
  #                   JetBrains XWayland rules. Drop this once Android Studio
  #                   is on that platform.
  android-studio = prev.android-studio.override { forceWayland = true; };

  #   uwsm-rewait     A WAIT THAT BREAKS IS NOT THE END OF THE SESSION.
  #                   uwsm holds the session open on `systemctl --user start
  #                   --wait <the compositor's unit>` and ended it the moment
  #                   that returned. When the session bus dies the systemctl
  #                   loses its connection ("D-Bus connection terminated
  #                   while waiting for unit") and returns 1: uwsm tore down
  #                   a desktop whose compositor was running perfectly (the
  #                   Acer, 2026-10-14, the bus killed on purpose). Now, while
  #                   the unit is still active, the wait starts over — asked
  #                   until the user manager answers, which it does not for
  #                   up to 90 s while it brings the bus back. Never when
  #                   the session was ASKED to stop (2026-11-21): starting
  #                   over is `systemctl --user start`, which cancelled the
  #                   stop of a restart and started the desktop again, for
  #                   the shutdown to kill it 90 s later.
  uwsm = prev.uwsm.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./uwsm-patches/uwsm-rewait.patch ];
  });
}
# THE DISPLAY BACKEND AT THE TOP LEVEL: only before NixOS 26.11.
# The compositor is built on the family's own aquamarine, with Standard's two
# patches, INSIDE the family (hypr055 above) on every release. On NixOS 26.05
# that same build was also everybody's `aquamarine`, as it was before the
# family was pinned, and it stays so there (the same builds as before).
# From 26.11 the release's own programs keep the release's backend: its
# hyprtoolkit (and what is made with it — the polkit agent) is written for a
# newer aquamarine than the family's and did not even configure against it
# (2026-12-08: "No package 'wayland-client' found", and with it every system
# that carries the agent). Two backends, never in one program.
// prev.lib.optionalAttrs (prev.lib.versionOlder prev.lib.trivial.release "26.11") {
  inherit (hypr055) aquamarine;
}
