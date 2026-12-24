# golem-install — install flow v1 (GolemInstall.md §6, PLAN.md).
#
#   golem-install --disk /dev/sda --owner max --full-name "Max Power"
#
# WHAT IT DOES, in the order the spec's one rule demands (facts in,
# evaluation out — never assembled configuration prose):
#
#   1. size the hibernation swap by ASKING THE FLAKE for the rule
#      (lib.standard.swapForHibernationMB) rather than reimplementing it here
#   2. partition GPT: ESP + swap + root, labelled ESP / swap / golem
#   3. gather Standard and this machine's files in a root-only stage on the
#      new root (until 2026-11-19 they were seeded into the owner's home and
#      stayed there: the system lived in ~/Golem)
#   4. drop the four per-machine files into the stage's hosts/target/:
#        golem-hardware.nix           the probe's facts
#        hardware-configuration.nix   nixos-generate-config's filesystems
#        machine.nix                  the human choices
#        postinstall-questions.json   what Standard deliberately did NOT
#                                      decide (postinstall/postinstall.md,
#                                      changes.md #33), for the installed
#                                      system's golem-postinstall-ask to
#                                      read back after first login
#   5. make the machine's FOLDER from them — /etc/nixos (configuration.nix,
#      hardware-configuration.nix, machine/ data) with Standard as root's own
#      editable copy in /etc/nixos/standard (docs/system/Layout.md,
#      system/machine/{relocate,checkout}.sh) — and ask for the first-boot
#      build (/var/lib/golem/first-boot.pending)
#   6. build (or accept) the toplevel and nixos-install it
#
# LUKS is a branch of step 2, exactly as this header predicted it would be
# (built 2026-09-05). --luks gives ESP + one LUKS2 container with LVM
# inside it holding swap and root; without it, the original three-partition
# layout, untouched. Everything after the partitioning is identical because
# both branches label their root `standard` and their swap `swap`.
#
# ONE container rather than two, because HIBERNATION IS LOCKED: resume has
# to read the swap from initrd, and separate volumes would mean either two
# passphrase prompts per boot or a keyfile with nowhere safe to live.
#
# THE DEFAULT INSTALL IS DECIDED (Max, 2026-09-05) and it is the plain
# branch: no encryption, ext4, a swap partition sized for hibernation, the
# whole disk erased. Encryption is a deliberate detour behind the disk
# step's "Advanced" row, not a question every stranger is asked.
#
# --rehearse IS THE SAME INSTALL WITH THE DESTRUCTIVE VERBS INTERCEPTED
# (Max, 2026-09-06: test the whole process on the five lab laptops before
# wiring the real installation). Every command that would change the disk
# goes through one runner, run(), which executes in a real install and
# records in a rehearsal — the SAME control flow either way, so the
# rehearsal cannot drift from the installer it rehearses (PLAN.md's
# harness-lying lesson: a hand-written fake would be the harness lying).
# What still executes in a rehearsal is everything read-only and the real
# work the flow exists for: the probe, the seed copy, the three dropped
# files, and step 5 as an EVALUATION of the exact system the install would
# build. The whole run leaves a bundle in /var/log/golem-rehearsal/ —
# plan, command transcript, checks, the dropped files, the eval verdict —
# for the dev box to pull over SSH and audit. It ends with `##golem
# rehearsed`, never 6/6: 6/6 is the surface's reboot trigger and a
# rehearsal has nothing to reboot into.
#
# DESTRUCTIVE (unless --rehearse). The named disk is repartitioned without
# recovery. --yes is required for a non-interactive run precisely so that
# a mistyped device in a script cannot quietly eat a machine.
{ pkgs, standardSrc, overrideArgs, standardRev ? "", dockSrc ? null, notBefore ? 0 }:

let
  lib = pkgs.lib;
  # THE LOCK SCREEN'S WORDS, FOR THE FIRST START (the rehearsal install of
  # 2026-12-09). The lock screen is the first screen of a new computer, and
  # its words are the dock's: the dock writes them, in the owner's language,
  # into ~/.local/state/golem/theme/hyprlock.conf — at ITS first start, a
  # moment after that first lock screen has read the file that is not there.
  # So a computer installed in Spanish opened on "Wednesday, December 9",
  # "Press any key to unlock" and "Sleep". The installer leaves that file
  # with the few words and the locale; the dock writes the whole of it over
  # this as soon as it runs. One file a catalogue of the dock's, named as a
  # locale starts (es, es_ES, pt_PT…); a country's catalogue is laid over
  # its language's, as the dock lays them. Written as the dock writes a word
  # (palette.rs `lock_words`): no `#`, no `$`, one line, nothing Pango reads
  # as markup.
  lockWords =
    let
      catalogue = l: builtins.fromJSON (builtins.readFile "${dockSrc}/crates/daemon/assets/i18n/${l}.json");
      layers = {
        es = [ "es" ]; es_ES = [ "es" "es_ES" ];
        pt = [ "pt" ]; pt_PT = [ "pt" "pt_PT" ];
        de = [ "de" ]; fr = [ "fr" ]; it = [ "it" ];
      };
      words = [
        { var = "golem_password"; en = "Password"; }
        { var = "golem_caps"; en = "Caps Lock is on"; }
        { var = "golem_sleep"; en = "Sleep"; }
        { var = "golem_fp"; en = "Or touch the fingerprint reader"; }
        { var = "golem_hint"; en = "Press any key to unlock"; }
        { var = "golem_fail"; en = "Wrong password"; }
      ];
      clean = w: lib.replaceStrings [ "#" "$" "\n" "\r" "&" "<" ">" ] [ "" "" " " "" "&amp;" "&lt;" "&gt;" ] w;
      file = names:
        let c = lib.foldl' (acc: l: acc // catalogue l) { } names; in
        lib.concatMapStrings (w: "\$${w.var} = ${clean (c.${w.en} or w.en)}\n") words;
    in
    pkgs.linkFarm "golem-lock-words"
      (lib.optionals (dockSrc != null)
        (lib.mapAttrsToList (name: names: { inherit name; path = pkgs.writeText "golem-lock-words-${name}" (file names); }) layers));
in
pkgs.writeShellApplication {
  name = "golem-install";
  runtimeInputs = with pkgs; [
    coreutils gptfdisk dosfstools e2fsprogs util-linux
    nix nixos-install-tools gnused gnugrep jq git
    cryptsetup lvm2
    diffutils gnutar gzip
    # 5d, this machine's own system (system/machine/setup/install-build.sh):
    # the probe, the unit it runs in, the clock, the bar's reader.
    curl systemd gawk
  ];
  text = ''
    disk=""; owner="max"; fullname=""; hostname="Standard"
    system=""; labkey=""; labwifi=""; assume_yes=false
    prepare_only=false; skip_prepare=false; rehearse=false; force_floor=false
    own_off=false
    src="${standardSrc}"

    # The keyboard step's answer, already derived into its four values by
    # the time it reaches here: the installer surface asks ONE question
    # ("is this your keyboard") and the row behind the answer knows the
    # console keymap, the XKB layout, its variant and the group toggle.
    # Defaults are the module defaults, so omitting them changes nothing.
    kb_layout="us"; kb_variant=""; kb_options=""; kb_console="us"
    kb_model="pc104"; kb_font=""
    # Steps 1 and 2's answers: the language, and the timezone the language
    # proposed and the user confirmed against a clock.
    locale="en_US.UTF-8"
    timezone="UTC"
    answers=""
    passhash=""
    luks=false; luks_key=""; luks_uuid=""

    while [[ $# -gt 0 ]]; do
      case "$1" in
        --disk)      disk="''${2:?}"; shift 2 ;;
        --owner)     owner="''${2:?}"; shift 2 ;;
        --full-name) fullname="''${2:?}"; shift 2 ;;
        --hostname)  hostname="''${2:?}"; shift 2 ;;
        --system)    system="''${2:?}"; shift 2 ;;
        --lab-ssh)   labkey="''${2:?}"; shift 2 ;;
        --lab-wifi)  labwifi="''${2:?}"; shift 2 ;;
        --src)       src="''${2:?}"; shift 2 ;;
        --yes)       assume_yes=true; shift ;;
        --kb-layout)  kb_layout="''${2:?}"; shift 2 ;;
        --kb-variant) kb_variant="''${2-}"; shift 2 ;;
        --kb-options) kb_options="''${2-}"; shift 2 ;;
        --kb-model)   kb_model="''${2:?}"; shift 2 ;;
        --kb-console) kb_console="''${2:?}"; shift 2 ;;
        --kb-font)    kb_font="''${2-}"; shift 2 ;;
        --locale)     locale="''${2:?}"; shift 2 ;;
        --timezone)   timezone="''${2:?}"; shift 2 ;;
        # A HASH, never a password. The surface hashes it the moment it is
        # typed; nothing downstream of that screen has ever seen the text,
        # and a flag is visible in `ps` to every user on the machine.
        --password-hash) passhash="''${2:?}"; shift 2 ;;
        --luks)       luks=true; shift ;;
        --luks-key)   luks_key="''${2:?}"; shift 2 ;;
        # The surface's answers file (install-cli --out). One flag instead
        # of seven, so the two ends of the install actually join rather than
        # being re-typed into each other by whoever is driving.
        --answers)
          answers="''${2:?}"; shift 2
          [[ -r "$answers" ]] || { echo "golem-install: cannot read $answers" >&2; exit 2; }
          # shellcheck disable=SC1090
          . "$answers"
          locale="''${GOLEM_LOCALE:-$locale}"
          timezone="''${GOLEM_TIMEZONE:-$timezone}"
          kb_layout="''${GOLEM_KB_LAYOUT:-$kb_layout}"
          kb_variant="''${GOLEM_KB_VARIANT-$kb_variant}"
          kb_options="''${GOLEM_KB_OPTIONS-$kb_options}"
          kb_model="''${GOLEM_KB_MODEL:-$kb_model}"
          kb_console="''${GOLEM_KB_CONSOLE:-$kb_console}"
          kb_font="''${GOLEM_KB_FONT-$kb_font}"
          owner="''${GOLEM_OWNER:-$owner}"
          hostname="''${GOLEM_HOSTNAME:-$hostname}"
          passhash="''${GOLEM_PASS_HASH:-$passhash}"
          [[ "''${GOLEM_LUKS:-no}" == yes ]] && luks=true
          luks_key="''${GOLEM_LUKS_KEYFILE:-$luks_key}"
          ;;
        # The two halves, separable. A machine whose store cannot hold the
        # system closure (every machine — the medium's store is a tmpfs
        # overlay in RAM) needs the closure delivered to the TARGET disk
        # after it is mounted and before nixos-install runs. In the lab
        # that delivery is `nix copy` from the dev box; on a product stick
        # it would be a prebuilt closure carried in the image. Both want
        # the same seam, so the seam is a flag rather than a fork.
        --prepare-only) prepare_only=true; shift ;;
        --skip-prepare) skip_prepare=true; shift ;;
        --rehearse)     rehearse=true; shift ;;
        # THE LAB'S WAY TO THE FLOOR (2026-12-23): install the generic system
        # even on a machine a baked one matches. The floor is what most
        # strangers' machines get, and the lab's own machines all match, so
        # without this the road most people take is never driven on real
        # hardware. Also `golem.floor` on the medium's kernel command line
        # (the boot menu's edit key), for an install from the screen.
        --floor)        force_floor=true; shift ;;
        # THE LAB'S WAY TO THE FIRST START'S SCREEN (U1, 2026-12-23): leave
        # this machine's own system to the first start, as before the one
        # restart existed (step 5d). Also `golem.later` on the medium's
        # kernel command line, for an install from the screen.
        --no-own-build) own_off=true; shift ;;
        -h|--help)
          echo "usage: golem-install --disk DEV [--owner NAME] [--full-name STR]"
          echo "                     [--hostname NAME] [--system PATH] [--lab-ssh KEY] [--lab-wifi SSID] [--yes]"
          echo "                     [--kb-layout L] [--kb-variant V] [--kb-options O]"
          echo "                     [--locale L] [--timezone ZONE]"
          echo "                     [--kb-model M] [--kb-console KEYMAP] [--kb-font F]"
          echo "                     [--answers FILE]   (install-cli --out)"
          echo "                     [--luks --luks-key FILE]"
          echo "                     [--prepare-only | --skip-prepare] [--floor]"
          echo "                     [--rehearse]       (record, evaluate, write nothing)"
          exit 0 ;;
        *) echo "golem-install: unknown argument '$1'" >&2; exit 2 ;;
      esac
    done

    [[ -n "$disk" ]] || { echo "golem-install: --disk is required" >&2; exit 2; }
    [[ -b "$disk" ]] || { echo "golem-install: $disk is not a block device" >&2; exit 2; }
    [[ "$(id -u)" == 0 ]] || { echo "golem-install: must run as root" >&2; exit 2; }
    [[ -n "$fullname" ]] || fullname="$owner"
    if [[ "$rehearse" == true && ( "$prepare_only" == true || "$skip_prepare" == true ) ]]; then
      echo "golem-install: --rehearse rehearses the WHOLE flow — it cannot split at prepare" >&2
      exit 2
    fi

    # nvme0n1 → nvme0n1p1, sda → sda1: the kernel inserts a 'p' only when
    # the disk name ends in a digit. (Defined up here because the plan and
    # the preflight both name partitions before any is created.)
    part() { if [[ "$disk" =~ [0-9]$ ]]; then echo "''${disk}p$1"; else echo "''${disk}$1"; fi; }

    # ── The rehearsal seam ────────────────────────────────────────────
    # ONE runner for every command that would change the disk: a real
    # install executes and logs, a rehearsal logs what it WOULD have run.
    # The transcript is written in BOTH modes so a later real install on
    # the same machine can be diffed line-for-line against its rehearsal.
    logdir=/var/log/golem-install
    if [[ "$rehearse" == true ]]; then
      logdir=/var/log/golem-rehearsal
      rm -rf "$logdir"
    fi
    mkdir -p "$logdir"
    TR="$logdir/transcript.txt"
    CHK="$logdir/checks.txt"
    [[ "$rehearse" == true ]] && : > "$CHK"
    printf '%s\n' "── golem-install $(date -Is) $([[ "$rehearse" == true ]] && echo REHEARSAL) ──" >> "$TR"

    findings=0
    run() {
      if [[ "$rehearse" == true ]]; then
        printf '%s\n' "would  $*" >> "$TR"
      else
        printf '%s\n' "run    $*" >> "$TR"
        "$@"
      fi
    }
    note()       { printf '%s\n' "note   $*" >> "$TR"; }
    check_ok()   { printf '%s\n' "ok     $*" >> "$CHK"; }
    check_warn() { printf '%s\n' "warn   $*" >> "$CHK"; }
    # A failed check means the install cannot produce a booting machine.
    # Real mode stops on the spot — nothing destructive has happened yet
    # when these run. A rehearsal RECORDS it and keeps going: it exists to
    # collect findings, and dying at the first one on lab machine 3 would
    # hide findings 2 through n.
    check_fail() {
      printf '%s\n' "FAIL   $*" >> "$CHK"
      findings=$((findings + 1))
      if [[ "$rehearse" != true ]]; then
        echo "golem-install: $*" >&2
        exit 1
      fi
    }

    # ── The never-silent-death trap ───────────────────────────────────
    # Under errexit any failing command kills this script; before this
    # trap existed the TUI could only say "the installation stopped — the
    # log is above" over a log that said NOTHING (round 2, VM: the by-id
    # loop died exactly that way, one line before its own fallback). The
    # trap names the line and the command on stderr AND in the transcript,
    # and leaves a status file, so every future death is diagnosable from
    # the bundle alone. errtrace extends it into functions.
    set -o errtrace
    on_err() {
      err_status=$1; err_line=$2; err_cmd=$3
      echo "golem-install: died at line $err_line (exit $err_status): $err_cmd" >&2
      printf '%s\n' "died   line $err_line (exit $err_status): $err_cmd" >> "$TR"
      echo "error: line $err_line: $err_cmd (exit $err_status)" > "$logdir/status"
    }
    trap 'on_err "$?" "$LINENO" "$BASH_COMMAND"' ERR
    # Fallback for deaths ERR cannot see (nounset, plain exit n): any
    # nonzero exit that left no status gets a generic one.
    on_exit() {
      exit_status=$?
      if (( exit_status != 0 )) && [[ ! -f "$logdir/status" ]]; then
        echo "error: exit $exit_status (see transcript)" > "$logdir/status"
      fi
    }
    trap on_exit EXIT

    # ── 1. The swap size, from the flake's rule ───────────────────────
    ram_mb=$(( $(grep -m1 MemTotal /proc/meminfo | grep -oE '[0-9]+') / 1024 ))
    swap_mb=$(nix eval --offline --no-write-lock-file --raw \
      ${overrideArgs} \
      "path:$src#lib.standard.swapForHibernationMB" \
      --apply "f: toString (f $ram_mb)" 2>/dev/null)
    [[ "$swap_mb" =~ ^[0-9]+$ ]] || {
      echo "golem-install: could not get the swap rule from the flake" >&2; exit 1; }

    if [[ "$luks" == true && ! -r "$luks_key" ]]; then
      echo "golem-install: --luks needs --luks-key FILE (install-cli writes one)" >&2
      exit 2
    fi

    # How this machine boots decides the whole first partition and the
    # bootloader (see the census firmware fact). The installer runs on the
    # machine it installs, so it reads /sys/firmware/efi directly — same
    # source as the probe. UEFI → ESP + systemd-boot; BIOS → a 1 MiB
    # BIOS-boot partition + GRUB. GPT on both, so a BIOS disk can still grow
    # into dual-boot later (MBR's 4-partition limit could not).
    firmware="bios"; [[ -d /sys/firmware/efi ]] && firmware="uefi"
    # BIOS + LUKS would need GRUB to unlock the container (cryptomount) and
    # is not built yet — refuse rather than produce an unbootable disk.
    if [[ "$firmware" == "bios" && "$luks" == true ]]; then
      echo "golem-install: encryption on a BIOS/legacy machine is not supported yet" >&2
      exit 2
    fi
    # BIOS ONTO ANY DISK (2026-12-23). Until this date a baked system put
    # GRUB on /dev/sda, whatever disk was chosen, so a BIOS install onto any
    # other disk was refused here (2026-11-18): a virtio disk (GNOME Boxes,
    # virt-manager), NVMe, the second of two disks. Now a baked BIOS system's
    # GRUB device is /dev/standard-boot-disk, a name its bootloader install
    # points at the disk under `/` (system/Modular/boot/grub-bios.nix). The
    # engine makes the same name itself before nixos-install (step 5a) and
    # reads the chosen disk's boot code back after it: nothing is left to
    # the first start to find out.

    # R5-2: the --skip-prepare resume never gets --answers, so this header
    # printed the DEFAULT hostname ("Standard") while the seed's machine.nix
    # carried the real one (the ASUS's first real install: header said
    # Standard, the machine says asus). Display-only, but a header must not
    # lie about the run it resumes — read the name from the seed this run
    # is about to install, and say where it came from. Best-effort: /mnt
    # not mounted yet or no machine.nix leaves the default (the resume
    # preflight right after the plan still enforces both).
    hostname_src=""
    if [[ "$skip_prepare" == true && "$hostname" == "Standard" ]]; then
      seed_machine="/mnt/var/lib/golem/install-stage/hosts/target/machine.nix"
      if [[ -r "$seed_machine" ]]; then
        seed_host=$(sed -n 's/.*networking\.hostName *= *"\([^"]*\)".*/\1/p' "$seed_machine" | head -1)
        [[ -n "$seed_host" ]] && { hostname="$seed_host"; hostname_src="  (from seed)"; }
      fi
    fi

    {
      echo "── plan ─────────────────────────────────────────"
      if [[ "$rehearse" == true ]]; then
        echo "  mode        REHEARSAL — nothing will be written to $disk"
      fi
      echo "  disk        $disk  ($(lsblk -ndo SIZE "$disk" | tr -d ' '))"
      echo "  RAM         $ram_mb MB"
      echo "  firmware    $firmware  ($([[ "$firmware" == uefi ]] && echo 'systemd-boot' || echo 'GRUB'))"
      if [[ "$firmware" == uefi ]]; then
        echo "  ESP         512 MiB       label ESP"
      else
        echo "  bios-boot   1 MiB         (GRUB core, no filesystem)"
      fi
      echo "  swap        $swap_mb MiB  label swap   (hibernation, locked)"
      echo "  root        rest          label standard"
      echo "  owner       $owner ($fullname)"
      echo "  hostname    $hostname$hostname_src"
      if [[ "$luks" == true ]]; then
        echo "  encryption  LUKS2 on $(part 2), swap and root inside it"
      else
        echo "  encryption  none"
      fi
      echo
    } > "$logdir/plan.txt"
    cat "$logdir/plan.txt"

    # ── Preflight: what must be true before a byte moves ──────────────
    # Grown FOR the rehearsal, run in BOTH modes: every check the lab
    # teaches hardens the real install for free, because they are the
    # same code path.
    #
    # The bootloader follows the firmware, and since #92 it is GRUB on
    # BOTH: UEFI installs GRUB-EFI to the ESP (at the removable fallback
    # path — #94, because firmware deletes NVRAM entries), BIOS installs
    # GRUB to the disk via the BIOS-boot partition. This was a hard FAIL
    # in round 1 (systemd-boot is UEFI-only and BIOS support did not
    # exist); round 2 made BIOS a real path, so it is an ok line now.
    # ⚠ This string is the OPERATOR'S RECORD of what is about to happen —
    # it said "systemd-boot" for a day after the chooser stopped picking
    # it (caught on the asus's rehearsal, 2026-09-15). If the bootloader
    # decision moves again, this line moves with it.
    if [[ "$firmware" == uefi ]]; then
      check_ok "firmware: booted UEFI — GRUB-EFI to the ESP"
    else
      check_ok "firmware: booted BIOS/legacy — GRUB to $disk (BIOS-boot partition)"
    fi

    # The medium must never be its own target: lsblk resolves the disk
    # behind /iso (the mounted stick). Absent /iso means a dev box, where
    # the check has nothing to say.
    if medium_part=$(findmnt -no SOURCE /iso 2>/dev/null); then
      medium_pk=$(lsblk -no PKNAME "$medium_part" 2>/dev/null | head -1 || true)
      medium_disk="$medium_part"
      [[ -n "$medium_pk" ]] && medium_disk="/dev/$medium_pk"
      if [[ "$medium_disk" == "$disk" ]]; then
        check_fail "target: $disk is the medium this system booted from"
      else
        check_ok "target: $disk is not the boot medium ($medium_disk)"
      fi
    else
      check_ok "target: no /iso mount (not on the medium) — self-install check has nothing to say"
    fi

    # CAN THE FIRST SYSTEM REACH THIS DISK? (2026-12-23.) A baked system is
    # copied as it is: its initrd holds a fixed set of drivers (flake.nix
    # bakedFakeDisk) and measures nothing. A disk behind a controller that
    # set lacks installs fine from here, because this medium loads any driver
    # after it has started, and then the first start cannot find it: emergency
    # mode, in English, with the old system already erased. So before any
    # write: every driver the running kernel bound along this disk's own
    # device chain (the disk, its controller, whatever that sits behind) must
    # be built into the kernel or be in the first system's initrd, which says
    # what it holds in etc/golem/initrd-modules. The baked systems share one
    # initrd list, so the first one speaks for all. A medium with no such
    # list (an older bake) is not judged.
    disk_drivers() {
      local d m seen=" "
      d=$(readlink -f "/sys/class/block/$(basename "$(readlink -f "$1")")" 2>/dev/null) || return 0
      while [[ -n "$d" && "$d" == /sys/devices/* ]]; do
        if [[ -L "$d/driver/module" ]]; then
          m=$(basename "$(readlink -f "$d/driver/module")")
          # Only a LOADABLE module can be missing: one built into the kernel
          # has no initstate file.
          if [[ -e "/sys/module/$m/initstate" && "$seen" != *" $m "* ]]; then
            seen+="$m "
            printf '%s\n' "$m"
          fi
        fi
        d=$(dirname "$d")
      done
    }
    initrd_list=""
    if [[ -z "$system" && -r /etc/golem/baked-manifest.json ]]; then
      first_baked=$(jq -r '.[0].toplevel // empty' /etc/golem/baked-manifest.json 2>/dev/null || true)
      if [[ -n "$first_baked" && -r "$first_baked/etc/golem/initrd-modules" ]]; then
        initrd_list="$first_baked/etc/golem/initrd-modules"
      fi
    elif [[ -n "$system" && -r "$system/etc/golem/initrd-modules" ]]; then
      initrd_list="$system/etc/golem/initrd-modules"
    fi
    if [[ -n "$initrd_list" ]]; then
      missing_drivers=""
      needed_drivers=""
      while IFS= read -r m; do
        [[ -n "$m" ]] || continue
        needed_drivers+="$m "
        if ! grep -qxF -- "''${m//-/_}" "$initrd_list"; then missing_drivers+="$m "; fi
      done < <(disk_drivers "$disk")
      if [[ -n "$missing_drivers" ]]; then
        check_fail "disk: the first start could not reach $disk: its controller needs a driver the installed system does not start with (''${missing_drivers% }); nothing was written"
      else
        check_ok "disk: the first system's initrd holds every driver $disk needs (''${needed_drivers% })"
      fi
    else
      check_warn "disk: this medium's systems do not say what their initrd holds; the first start's reach of $disk is not checked"
    fi

    # NAMES ANOTHER DISK ALREADY WEARS (IN-2; Max, 2026-12-18: "detect and
    # warn"). This install finds what it made BY NAME (`mount
    # /dev/disk/by-label/standard` below), and so does the first system at
    # every start (flake.nix bakedFakeDisk: root, boot and swap by-label
    # standard, ESP and swap; an encrypted install's container by-partlabel
    # crypt). Two partitions wearing one name: the link points at whichever
    # udev saw last: an old Standard's root mounted here, a Dell's own "ESP"
    # taking the boot partition's place. Nothing of that disk is touched:
    # the install stops HERE, before anything is erased, and says which
    # disk and which names (golem-setup says it in words at the disk step).
    target_real=$(readlink -f "$disk")
    medium_real=""
    if [[ -n "''${medium_disk:-}" ]]; then medium_real=$(readlink -f "$medium_disk"); fi
    names_clash=""
    name_re='LABEL="([^"]*)" PARTLABEL="([^"]*)"'
    while IFS= read -r other; do
      if [[ "$other" == "$target_real" || "$other" == "$medium_real" ]]; then continue; fi
      worn=""
      while IFS= read -r line; do
        [[ $line =~ $name_re ]] || continue
        case "''${BASH_REMATCH[1]}" in
          standard|ESP|swap)
            if [[ " $worn " != *" ''${BASH_REMATCH[1]} "* ]]; then worn="$worn ''${BASH_REMATCH[1]}"; fi ;;
        esac
        if [[ "''${BASH_REMATCH[2]}" == crypt && " $worn " != *" crypt "* ]]; then worn="$worn crypt"; fi
      done < <(lsblk -nP -o LABEL,PARTLABEL "$other" 2>/dev/null || true)
      if [[ -n "$worn" ]]; then names_clash="$names_clash $other:''${worn# }"; fi
    done < <(lsblk -dnpo NAME,TYPE 2>/dev/null | awk '$2 == "disk" {print $1}' || true)
    if [[ -n "$names_clash" ]]; then
      check_fail "names: another disk already wears this install's partition names (''${names_clash# }); the first start finds root, boot and swap by those names and could take that disk's; unplug it, or install on it"
    else
      check_ok "names: no other disk wears standard, ESP, swap or crypt"
    fi

    # The full system closure is ~18.8 GiB; a root that cannot hold it
    # fails at the very end of nixos-install, which is the worst possible
    # place to find out.
    disk_mb=$(( $(blockdev --getsize64 "$disk") / 1048576 ))
    first_mb=512; [[ "$firmware" == bios ]] && first_mb=1
    root_mb=$(( disk_mb - first_mb - swap_mb ))
    if (( root_mb >= 20480 )); then
      check_ok "fit: root gets $root_mb MiB after boot+swap (the closure needs ~19 GiB)"
    else
      check_fail "fit: root would get $root_mb MiB of $disk_mb — the system closure alone is ~19 GiB"
    fi

    # Below a 4 GB machine the local eval/build cannot complete — it
    # thrashes the box into a swap spiral instead of failing (Comodore at
    # 1931 MB, Dell at 1790 MB, rounds 1-2). A sticker-4 GB machine
    # reports ~3700-3850 MB to the kernel after reserved memory, so the
    # cutoff sits at 3300: above every sticker-2/3 GB box, below the
    # lowest proven pass (3718 MB — evals 31-171 s). The message speaks
    # sticker language (Max, 2026-09-07). A rehearsal records the FAIL
    # and later SKIPS the eval so the machine stays responsive and the
    # rest of the flow still gets exercised; a real install refuses here
    # (check_fail exits in real mode). Prebuilt-closure delivery for
    # these machines is the round-4 question.
    #
    # WHAT THIS CHECK IS ACTUALLY ABOUT (clarified 2026-09-11, the
    # Comodore's first real install): it gates the LOCAL EVAL, not the
    # act of installing. `--prepare-only` evaluates nothing — it
    # partitions, mounts, seeds and drops the target files; the system
    # is BUILT ELSEWHERE and delivered (`nix copy`), which is the
    # closure-delivery seam the lab has used since the ASUS and the
    # shape a product stick will use. Refusing prepare on a small
    # machine therefore refused an install that was never going to
    # thrash it — the guard firing on the wrong verb. So: the floor
    # still FAILS a local-eval install, still records the finding in a
    # rehearsal, and now merely NOTES the situation when the eval is
    # not this machine's job. (A --skip-prepare resume is likewise
    # eval-free: it activates a closure that already exists.)
    ram_ok=true
    eval_is_local=true
    if [[ "$prepare_only" == true || "$skip_prepare" == true ]]; then
      eval_is_local=false
    elif [[ -r /etc/golem/baked-manifest.json ]]; then
      # 8e (the all-in medium): the product install is a DIRECT COPY of a baked
      # toplevel (below: `nixos-install --system <baked>`) — it evaluates and
      # BUILDS NOTHING on the machine, so the local-eval RAM floor does not apply.
      # The floor toplevel matches any firmware, so the fallback that WOULD eval
      # never runs on an 8e medium. Without this the comodore (1970 MB) was
      # REFUSED a copy that never thrashes it — the RAM guard firing on the wrong
      # verb, exactly the #note above (found on BIOS metal 2026-09-24).
      eval_is_local=false
    fi
    if (( ram_mb < 3300 )); then
      ram_ok=false
      if [[ "$eval_is_local" == false ]]; then
        check_warn "ram: $ram_mb MB is below the local-eval floor — fine here: this run does not evaluate (the system is built elsewhere and delivered)"
      else
        check_fail "ram: this machine has $ram_mb MB — installing Standard needs about 4 GB of RAM"
      fi
    else
      check_ok "ram: $ram_mb MB is enough to evaluate the system locally"
    fi

    if [[ "$assume_yes" != true && "$skip_prepare" != true && "$rehearse" != true ]]; then
      echo "This ERASES $disk completely. Type ERASE to continue:"
      read -r reply
      [[ "$reply" == "ERASE" ]] || { echo "aborted"; echo "aborted" > "$logdir/status"; exit 1; }
    fi

    # ── 2. Partition ──────────────────────────────────────────────────
    # A rehearsal redirects every target write into a shadow tree inside
    # the bundle; the real install's paths are untouched. $mnt is the ONLY
    # thing that differs — the code below is the same in both modes.
    mnt=/mnt
    if [[ "$rehearse" == true ]]; then
      mnt="$logdir/mnt"
      mkdir -p "$mnt"
    fi
    # THE STAGE (2026-11-19, the /etc/nixos layout): where this run gathers
    # Standard and the machine's files before they become its folder. Root's,
    # on the target disk (a resumed run finds it there), never in a home;
    # removed once the folder is made.
    seed="$mnt/var/lib/golem/install-stage"

    # THE MACHINE'S FOLDER, AND STANDARD BESIDE IT (docs/system/Layout.md). From
    # here on this machine IS /etc/nixos: the answers and the measured
    # hardware gathered in the stage become its configuration.nix,
    # hardware-configuration.nix and machine/ data (system/machine/
    # relocate.sh), and Standard — the medium's own files — becomes root's
    # editable copy in /etc/nixos/standard (checkout.sh; its git history
    # arrives with the first update). Nothing of the system goes into a
    # home. The baked system is of the same layout;
    # /var/lib/golem/first-boot.pending asks it to build this machine's own
    # system once, at its first start. Safe to call twice.
    make_folder() {
      local profile=minimal probe="$system" rev="" revarg=()
      if [[ -z "$probe" || ! -e "$probe" ]] && [[ -r /etc/golem/baked-manifest.json ]]; then
        probe=$(jq -r '.[0].toplevel // empty' /etc/golem/baked-manifest.json 2>/dev/null || true)
      fi
      if [[ -n "$probe" && -e "$probe/sw/bin/Hyprland" ]]; then profile=desktop; fi
      # Which Standard these files are: the commit the medium was built from
      # (Installer/preinstall/flake.nix), else what a baked system says of
      # itself.
      rev=${pkgs.lib.escapeShellArg standardRev}
      if [[ ! "$rev" =~ ^[0-9a-f]{40}$ && -n "$probe" && -x "$probe/sw/bin/nixos-version" ]]; then
        rev=$("$probe/sw/bin/nixos-version" --configuration-revision 2>/dev/null | sed 's/-dirty$//' || true)
      fi
      [[ "$rev" =~ ^[0-9a-f]{40}$ ]] && revarg=(--rev "$rev")
      if [[ ! -f "$mnt/etc/nixos/flake.nix" ]]; then
        # (nixos-generate-config left its files there; the one that matters
        # is already in the stage.)
        rm -rf "$mnt/etc/nixos"
        mkdir -p "$mnt/etc"
        if bash "$src/system/machine/relocate.sh" --from "$seed" --to "$mnt/etc/nixos" \
             --standard "$src" --profile "$profile" >>"$logdir/folder.log" 2>&1; then
          check_ok "folder: this machine's own files are in /etc/nixos ($profile)"
        else
          check_fail "folder: could not make /etc/nixos (folder.log has the trace)"
          return 1
        fi
      fi
      if [[ ! -f "$mnt/etc/nixos/standard/flake.nix" ]]; then
        rm -rf "$mnt/var/lib/golem/golem.git" "$mnt/etc/nixos/standard"
        # (The address and the branch are base/seed.nix's standard.upstream.)
        if bash "$src/system/machine/checkout.sh" --root "$mnt" --tree "$src" \
             --url https://github.com/maxpoww/StandardOS --branch stable "''${revarg[@]}" >>"$logdir/folder.log" 2>&1; then
          check_ok "folder: Standard ''${rev:0:12} is root's own copy in /etc/nixos/standard"
        else
          check_fail "folder: could not put Standard in /etc/nixos/standard (folder.log has the trace)"
          return 1
        fi
      fi
      if [[ "$rehearse" != true ]]; then
        : > "$mnt/var/lib/golem/first-boot.pending"
      fi
    }

    if [[ "$skip_prepare" == true ]]; then
      mountpoint -q /mnt || { echo "golem-install: --skip-prepare but /mnt is not mounted" >&2; exit 1; }
      [[ -d "$seed" ]] || { echo "golem-install: --skip-prepare but no seed at $seed" >&2; exit 1; }
      echo "resuming: /mnt mounted, seed present — install step only"
    else

    # Phase markers carry a KEY, not label text: the surface maps the key
    # to a translated string at display time (changes.md #18b — literal
    # English here painted "Evaluating the system" onto a Spanish run).
    echo "##golem 5/100 format"
    # Release the target disk COMPLETELY before wiping, or wipefs dies
    # "Device or resource busy" on a disk that already holds an OS. The old
    # three lines only touched /mnt and a hardcoded LUKS name "golem", so on
    # the FIRST real metal install (the asus's dogfood Standard, changes.md #105,
    # 2026-09-23) they missed the partition the live medium had auto-mounted
    # elsewhere, and wipefs failed at 1/6 (16%). Tear down whatever sits on
    # THIS disk, wherever it landed — swap, mounts, LVM, LUKS/dm — best-effort;
    # `run wipefs` stays the gate that proves the disk is finally free.
    run swapoff -a 2>/dev/null || true
    run umount -R /mnt 2>/dev/null || true
    # every mounted partition of THIS disk, deepest mountpoint first (the
    # medium auto-mounts old filesystems at /run/media/… etc, not /mnt)
    while read -r _m; do
      [ -n "$_m" ] && { umount -R "$_m" 2>/dev/null || umount -l "$_m" 2>/dev/null || true; }
    # (`|| true`: a blank disk has no mountpoint, grep finds nothing, and with
    # pipefail + errtrace the error trap fired inside this substitution and wrote
    # "error: line …: sort -r" into the status of a healthy install — the
    # manual's VM install, 23-Nov.)
    done < <(lsblk -nro MOUNTPOINT "$disk" 2>/dev/null | grep -v '^$' | sort -r || true)
    # device-mapper backed by this disk: LVM down, then remove crypt/dm leaves
    # (a re-install over an encrypted or LVM Standard, deepest first)
    vgchange -an 2>/dev/null || true
    while read -r _dm; do
      dmsetup remove -f "$_dm" 2>/dev/null || true
    done < <(lsblk -nrpo NAME,TYPE "$disk" 2>/dev/null | awk '$2 ~ /crypt|lvm|dm|raid|mpath/ {print $1}' | sort -r || true)
    cryptsetup close standard 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    # The gate — with RETRIES that KILL holders. On a RE-INSTALL the medium
    # re-grips the disk in the window right after teardown: systemd's GPT
    # auto-mount (systemd-gpt-auto-generator) re-mounts an old "Linux root"
    # partition and auto-swaps a swap partition by GPT type, a udev probe
    # re-opens it, or LVM re-assembles — so a single wipefs races that and
    # dies ("Device or resource busy"), the error trap fires, and getty
    # respawns the surface back to the language step (Max's MacBook, #106,
    # 2026-09-25). So: try wipefs; if busy, kill every process on the disk,
    # redo swapoff/umount/vgchange, settle, and retry — up to 4 times —
    # before giving up with a full holder dump. (#105 was one un-retried pass.)
    _wiped=false
    for _try in 1 2 3 4; do
      if wipefs -a "$disk" >>"$TR" 2>&1; then _wiped=true; break; fi
      note "wipefs try $_try: $disk still busy — killing holders, re-tearing down"
      fuser -k "$disk"* 2>/dev/null || true
      swapoff -a 2>/dev/null || true
      while read -r _m; do umount -l "$_m" 2>/dev/null || true; done \
        < <(lsblk -nro MOUNTPOINT "$disk" 2>/dev/null | grep -v '^$' | sort -r || true)
      vgchange -an 2>/dev/null || true
      udevadm settle 2>/dev/null || true
      sleep 1
    done
    if [[ "$_wiped" != true ]]; then
      note "wipefs failed after 4 tries — $disk still busy; holders below"
      { echo "--- lsblk ---"; lsblk "$disk"; echo "--- fuser ---"; fuser -mv "$disk"* 2>&1; } >> "$TR" 2>&1 || true
      check_fail "could not free $disk to wipe it after 4 tries — something still holds it (transcript.txt has lsblk + fuser)"
    fi
    run sgdisk --zap-all "$disk"

    if [[ "$luks" == true ]]; then
      # ── ENCRYPTED LAYOUT: ESP + one LUKS container + LVM inside ──────
      #
      # ONE container, not two, and LVM inside it — because HIBERNATION IS
      # LOCKED (memory.nix) and hibernation needs the swap readable from
      # initrd. Separate LUKS volumes for root and swap would mean either
      # typing the passphrase twice at every boot, or a keyfile for swap
      # that has to live somewhere — and the only place it could live is
      # the root that is not open yet. One container unlocked once gives
      # both, which is why the swap moves inside instead of staying its
      # own partition.
      #
      # The ESP stays outside and unencrypted, as it must: the firmware
      # reads it before anything can ask for a passphrase.
      run sgdisk -n1:0:+512M -t1:ef00 -c1:ESP   "$disk"
      run sgdisk -n2:0:0     -t2:8309 -c2:crypt "$disk"
      run partprobe "$disk" 2>/dev/null || true
      run udevadm settle

      run cryptsetup luksFormat --type luks2 --batch-mode \
        --key-file "$luks_key" "$(part 2)"
      run cryptsetup open --key-file "$luks_key" "$(part 2)" standard
      # The passphrase has done its job. It was written to a 0600 file on
      # the medium's tmpfs — RAM, never a disk — and it goes now rather
      # than at the end, so no later failure can leave it lying around.
      # A rehearsal keeps it: it opened no container, and shredding it
      # would eat the passphrase a real run right after might want.
      if [[ "$rehearse" == true ]]; then
        note "keyfile kept (rehearsal opened nothing): $luks_key"
      else
        shred -u "$luks_key" 2>/dev/null || rm -f "$luks_key"
      fi

      run pvcreate /dev/mapper/standard
      run vgcreate standardvg /dev/mapper/standard
      run lvcreate -L "''${swap_mb}M" -n swap standardvg
      run lvcreate -l 100%FREE -n root standardvg
      run udevadm settle

      run mkfs.fat -F32 -n ESP "$(part 1)"
      run mkswap -L swap /dev/standardvg/swap
      run mkfs.ext4 -F -L standard /dev/standardvg/root
      # The UUID of the CONTAINER, not of anything inside it: that is what
      # initrd has to be told to unlock, and it is stable across reboots
      # where /dev/sda2 is not.
      if [[ "$rehearse" == true ]]; then
        luks_uuid="REHEARSAL-0000-0000-0000-000000000000"
        note "luks uuid is a placeholder — the real install reads it from blkid after luksFormat"
      else
        luks_uuid=$(blkid -s UUID -o value "$(part 2)")
      fi
    elif [[ "$firmware" == uefi ]]; then
      run sgdisk -n1:0:+512M   -t1:ef00 -c1:ESP   "$disk"
      run sgdisk -n2:0:+"$swap_mb"M -t2:8200 -c2:swap  "$disk"
      run sgdisk -n3:0:0       -t3:8300 -c3:standard "$disk"
      run partprobe "$disk" 2>/dev/null || true
      run udevadm settle

      run mkfs.fat -F32 -n ESP "$(part 1)"
      run mkswap -L swap "$(part 2)"
      run mkfs.ext4 -F -L standard "$(part 3)"
    else
      # ── BIOS/legacy LAYOUT: GPT + a BIOS-boot partition + GRUB ──────
      # GPT even on BIOS (not MBR) so the disk can grow into dual-boot; a
      # 1 MiB partition of type ef02 (no filesystem) is where GRUB embeds
      # core.img, since a GPT disk has no post-MBR gap for it. There is no
      # ESP — BIOS firmware does not read one — and no separate /boot: GRUB
      # reads /boot straight off the root ext4. So: bios-boot, swap, root.
      run sgdisk -n1:0:+1M     -t1:ef02 -c1:bios  "$disk"
      run sgdisk -n2:0:+"$swap_mb"M -t2:8200 -c2:swap  "$disk"
      run sgdisk -n3:0:0       -t3:8300 -c3:standard "$disk"
      run partprobe "$disk" 2>/dev/null || true
      run udevadm settle

      # The BIOS-boot partition starts empty (2026-12-23): wiping a disk
      # clears its tables, not its sectors, and an earlier Standard on this
      # disk had its GRUB core in this very megabyte. Zeroed, whatever the
      # check finds there after the install is this install's.
      run dd if=/dev/zero of="$(part 1)" bs=1M count=1 conv=fsync status=none
      run mkswap -L swap "$(part 2)"
      run mkfs.ext4 -F -L standard "$(part 3)"
    fi
    run udevadm settle

    # by-label works for both layouts: the encrypted branch labels its
    # logical volumes `standard` and `swap` exactly as the plain branch labels
    # its partitions, so everything downstream of here is identical.
    # The mount TARGETS are spelled /mnt, not $mnt: in a real install the
    # two are the same, and in a rehearsal the mounts are recorded, not
    # executed — and the transcript must describe what the REAL install
    # would do, or it can never be diffed against a real run's transcript
    # (the first VM calibration recorded the shadow path here, which is a
    # transcript lying about the install it rehearses).
    echo "##golem 10/100 fs"
    run mount /dev/disk/by-label/standard /mnt
    # The ESP is mounted only on UEFI (plain or LUKS). On BIOS there is no
    # ESP: /boot lives on the root fs GRUB already reads, so nothing to mount.
    if [[ "$firmware" == uefi ]]; then
      mkdir -p "$mnt/boot"
      run mount /dev/disk/by-label/ESP /mnt/boot
    fi
    # ON before nixos-generate-config: that is how the swap partition ends
    # up in hardware-configuration.nix's swapDevices, which is what wires
    # boot.resumeDevice and the lid's suspend-then-hibernate. An install
    # that skips this boots WITHOUT hibernation and nothing complains.
    run swapon /dev/disk/by-label/swap

    # ── 3. Seed the checkout ──────────────────────────────────────────
    # Real work in both modes: the rehearsal copies into its shadow tree,
    # which is what lets step 5 evaluate the seed exactly as the real
    # install would.
    echo "##golem 14/100 seed"
    mkdir -p "$seed"
    cp -a "$src"/. "$seed"/
    chmod -R u+w "$seed"
    note "seed: $(du -sm "$seed" | cut -f1) MiB at $seed"

    # ── 4. The three dropped files ────────────────────────────────────
    echo "##golem 18/100 probe"
    mkdir -p "$seed/hosts/target"
    golem-hw-detect > "$seed/hosts/target/golem-hardware.nix"

    # The boot audit measured this machine ~a boot ago; the line above
    # measured it just now. They must agree, or detection is racing
    # something — the exact instability the three-boots-deep check on lab
    # row 1 existed to rule out. A warning, not a failure: unplugging a
    # USB radio between boot and install is legitimate.
    # The "# Generated by" header carries the probe's timestamp, which
    # differs on every run by construction — compare the FACTS (the first
    # VM calibration warned on nothing but the two timestamps).
    if [[ -f /var/log/golem-audit/golem-hardware.nix ]]; then
      if diff -q <(grep -v '^# Generated' /var/log/golem-audit/golem-hardware.nix) \
                 <(grep -v '^# Generated' "$seed/hosts/target/golem-hardware.nix") >/dev/null; then
        check_ok "facts: the probe now matches the boot audit fact for fact"
      else
        check_warn "facts: the probe now DIFFERS from the boot audit — hardware changed since boot, or detection is unstable:"
        diff <(grep -v '^# Generated' /var/log/golem-audit/golem-hardware.nix) \
             <(grep -v '^# Generated' "$seed/hosts/target/golem-hardware.nix") >> "$CHK" || true
      fi
    fi

    # The chooser's output — hosts/target/modules.nix, THE MACHINE as a
    # modular pointer list (Installing spec). Computed from the SAME facts
    # written above, so the leaves this machine gets and the census it ran
    # on can never disagree. Load-bearing for the modular standard-minimal
    # (its self-rebuild evaluates modules.nix); inert for the fat
    # standard-target (which imports the individual files, never this). A
    # chooser that THROWS — an unmatchable machine, e.g. an nvidia box
    # before its leaves land — is surfaced as a warning here rather than
    # blocking, because the fat path does not need it; a minimal install
    # would then fail visibly at its own rebuild, with the chooser's
    # reason. (Finding #62: without this drop the installed minimal seed
    # cannot reproduce itself — caught by the VM self-rebuild proof.)
    if modules_nix=$(nix eval --impure --raw --expr \
         "(import $seed/system/Modular/choose.nix { facts = (import $seed/hosts/target/golem-hardware.nix { }).standard.hardware; }).rendered" 2>"$logdir/choose.err"); then
      printf '%s' "$modules_nix" > "$seed/hosts/target/modules.nix"
      note "chose $(grep -c 'Modular/' "$seed/hosts/target/modules.nix") modules → hosts/target/modules.nix"
    else
      check_warn "chooser: could not resolve a module list for this machine (a minimal install will fail at rebuild; the fat target is unaffected):"
      tail -c 500 "$logdir/choose.err" >> "$CHK" 2>/dev/null || true
    fi

    # The fourth dropped file: what Standard is deliberately NOT deciding for
    # this machine (postinstall/postinstall.md). Computed from the SAME
    # facts just written above, so a question's trigger and the census
    # this install actually ran on can never disagree. An empty "[]" is the
    # overwhelmingly common case — most machines trigger nothing — and is
    # not a finding.
    golem-postinstall-questions --facts "$seed/hosts/target/golem-hardware.nix" \
      > "$seed/hosts/target/postinstall-questions.json"
    note "postinstall questions: $(jq 'length' "$seed/hosts/target/postinstall-questions.json") pending"

    if [[ "$rehearse" == true ]]; then
      # The real install lets nixos-generate-config MEASURE the mounted
      # target. Nothing is mounted here, so the file is assembled from a
      # measured half and a guaranteed half: --show-hardware-config reads
      # this machine's kernel modules without wanting a root, and the
      # filesystems are what the partitioning above guarantees by
      # construction — both branches label root `standard`, boot `ESP`, swap
      # `swap`. The real file will name the same devices by-uuid; the
      # header inside says so, so nobody mistakes synthesis for
      # measurement.
      hw=$(nixos-generate-config --show-hardware-config --no-filesystems)
      {
        printf '%s\n' "''${hw%\}}"
        echo "  # REHEARSAL SYNTHESIS — the real install measures these from the"
        echo "  # mounted target and writes by-uuid paths. Same devices, found a"
        echo "  # different way; the labels are guaranteed by the partitioning."
        echo "  fileSystems.\"/\" = { device = \"/dev/disk/by-label/standard\"; fsType = \"ext4\"; };"
        # UEFI has an ESP mounted at /boot; BIOS keeps /boot on the root fs
        # (GRUB reads it there), so no /boot filesystem entry.
        if [[ "$firmware" == uefi ]]; then
          echo "  fileSystems.\"/boot\" = { device = \"/dev/disk/by-label/ESP\"; fsType = \"vfat\"; options = [ \"fmask=0022\" \"dmask=0022\" ]; };"
        fi
        echo "  swapDevices = [ { device = \"/dev/disk/by-label/swap\"; } ];"
        echo "}"
      } > "$seed/hosts/target/hardware-configuration.nix"
      note "hardware-configuration.nix synthesized: measured modules + by-label filesystems ($firmware)"
    else
      nixos-generate-config --root /mnt
      cp /mnt/etc/nixos/hardware-configuration.nix "$seed/hosts/target/"
      # nixos-generate-config also drops a stock configuration.nix. Standard is
      # a flake distro; leaving a second, channel-shaped config on the disk
      # is only an invitation to rebuild the wrong thing.
      rm -f /mnt/etc/nixos/configuration.nix
    fi

    # The owner's password hash, root-only and OUTSIDE the system source
    # (base/users.nix: hashedPasswordFile). Without it the account would be
    # created with no password on the from-seed path.
    if [[ -n "$passhash" && "$passhash" != "!unhashed" ]]; then
      run install -d -m 700 /mnt/var/lib/golem /mnt/var/lib/golem/secrets
      ( umask 077; printf '%s\n' "$passhash" > /mnt/var/lib/golem/secrets/owner-password-hash )
    fi

    {
      echo "# The human choices for this machine, written by golem-install."
      echo "# Everything else about this system comes from the flake."
      echo "{ ... }:"
      echo "{"
      echo "  standard.owner = \"$owner\";"
      echo "  networking.hostName = \"$hostname\";"
      echo "  users.users.$owner.description = \"$fullname\";"
      echo
      echo "  # The language step's answer. Drives i18n.defaultLocale and"
      echo "  # which locales get generated — an ungenerated locale falls"
      echo "  # back to C at first boot without saying so."
      echo "  standard.locale.defaultLocale = \"$locale\";"
      echo "  standard.locale.timeZone = \"$timezone\";"
      # The owner's password is NOT written here: anything in this file is
      # copied into the world-readable Nix store. It goes to the root-only
      # /var/lib/golem/secrets/owner-password-hash (below, and applied to
      # /etc/shadow in step 5b); base/users.nix reads it at account creation.
      # The container's UUID, so initrd knows what to ask a passphrase for.
      # nixos-generate-config does NOT write this: it describes filesystems
      # it can see through an already-open mapper, not the thing that has to
      # be opened first — so a machine installed without this line comes up
      # in an initrd emergency shell, encrypted and unbootable.
      if [[ -n "$luks_uuid" ]]; then
        echo
        echo "  # Unlocked once in initrd; swap and root are LVM inside it,"
        echo "  # which is what lets hibernation resume from an encrypted swap."
        echo "  boot.initrd.luks.devices.standard.device = \"/dev/disk/by-uuid/$luks_uuid\";"
      fi
      # On BIOS the target installs GRUB, which needs the DISK to embed into
      # (the config default is a placeholder). This names the real target
      # disk — the by-id path, stable across reboots where /dev/sda is not.
      if [[ "$firmware" == bios ]]; then
        # errexit-safe on purpose: the round-2 form ended in a bare
        # `[[ ]] && { }` whose false guard returned 1 out of the command
        # substitution, and errexit killed the engine mid-file — on the
        # first disk with no by-id alias (VM, changes.md #19). An `if`
        # never leaks the guard's status; -e covers the unmatched-glob
        # literal.
        disk_byid=""
        for l in /dev/disk/by-id/*; do
          if [[ -e "$l" && "$(readlink -f "$l")" == "$disk" ]]; then
            disk_byid="$l"
            break
          fi
        done
        [[ -n "$disk_byid" ]] || disk_byid="$disk"
        echo
        echo "  # BIOS/legacy boot: GRUB embeds into this disk's BIOS-boot"
        echo "  # partition. by-id so it survives device-name reshuffles."
        echo "  boot.loader.grub.device = \"$disk_byid\";"
      fi
      echo
      echo "  # The keyboard step's one answer. Four values, three sinks:"
      echo "  # console.keyMap, services.xserver.xkb.*, and Hyprland's own"
      echo "  # input block — wired from these in system/configuration.nix"
      echo "  # and system/home/hyprland.nix. A comma in layout means a second"
      echo "  # Latin group so a non-Latin script can still type a URL."
      echo "  standard.keyboard = {"
      echo "    layout = \"$kb_layout\";"
      echo "    variant = \"$kb_variant\";"
      echo "    options = \"$kb_options\";"
      echo "    model = \"$kb_model\";"
      echo "    consoleKeyMap = \"$kb_console\";"
      # Only when the script needs one — null keeps the kernel default,
      # which is the right font for every Latin keymap.
      [[ -n "$kb_font" ]] && echo "    consoleFont = \"$kb_font\";"
      echo "  };"
      if [[ -n "$labkey" ]]; then
        echo
        echo "  # --lab-ssh: this machine is a lab testbed, reachable from the"
        echo "  # dev box. Standard ships no sshd by default; this is NOT what a"
        echo "  # stranger's install gets."
        echo "  services.openssh.enable = true;"
        echo "  services.openssh.settings.PasswordAuthentication = false;"
        echo "  users.users.$owner.openssh.authorizedKeys.keys = [ \"$labkey\" ];"
        echo "  users.users.root.openssh.authorizedKeys.keys = [ \"$labkey\" ];"
      fi
      if [[ -n "$labwifi" ]]; then
        echo
        echo "  # --lab-wifi: bake an OPEN-network profile so this lab testbed"
        echo "  # auto-joins after install and is reachable over SSH with NO"
        echo "  # keyboard (#64 — the installed minimal otherwise comes up dark"
        echo "  # with no known network). Lab-only; a stranger's install gets"
        echo "  # none of this — they pick their own wifi. autoconnect-retries=0"
        echo "  # (infinite) so a slow driver/AP at boot can't exhaust NM's"
        echo "  # default 4 and strand it (#63)."
        echo "  networking.networkmanager.ensureProfiles.profiles.golem-lab = {"
        echo "    connection = { id = \"golem-lab\"; type = \"wifi\"; autoconnect = true; \"autoconnect-retries\" = 0; };"
        echo "    wifi = { mode = \"infrastructure\"; ssid = \"$labwifi\"; };"
        echo "  };"
      fi
      echo "}"
    } > "$seed/hosts/target/machine.nix"

    echo "── this machine's files, as gathered ────────────"
    ls -1 "$seed/hosts/target"
    echo

    fi # end of prepare

    if [[ "$prepare_only" == true ]]; then
      echo "##golem prepared"
      echo "prepared: disk partitioned, /mnt mounted, seed at $seed."
      echo "deliver the system closure to /mnt, then re-run with"
      echo "  golem-install --disk $disk --owner $owner --skip-prepare --system PATH"
      exit 0
    fi

    # ── 5. Build and install ──────────────────────────────────────────
    if [[ "$rehearse" == true ]]; then
      # The rehearsal's payload: INSTANTIATE the exact system the real
      # install would build — from the seeded checkout, with the three
      # dropped files in place, through the same pin table, offline, on
      # this machine's own RAM. On the 4 GB class the eval is itself a
      # measurement: a machine that cannot evaluate its own system cannot
      # run a product install's build step either, and that is worth
      # knowing before any disk is touched.
      echo "##golem 20/100 eval"
      if [[ "$ram_ok" != true ]]; then
        # The ram check above already FAILed; running the eval anyway
        # would thrash the machine into the exact swap spiral the check
        # exists to prevent — and bury findings 2..n with it.
        note "eval SKIPPED: $ram_mb MB cannot evaluate the target without thrashing (see the ram check)"
      else
      t0=$SECONDS
      if make_folder && drv=$(nix eval --offline --raw \
          "path:$mnt/etc/nixos#nixosConfigurations.default.config.system.build.toplevel.drvPath" \
          2>"$logdir/eval.err"); then
        check_ok "eval: the target system instantiates in $(( SECONDS - t0 ))s → $drv"
        echo "$drv" > "$logdir/toplevel.drv"
        # On success the file holds only nix's input-override narration —
        # noise that contradicts "read checks.txt first". It stays when
        # the eval fails, because then it IS the finding's trace.
        rm -f "$logdir/eval.err"
      else
        check_fail "eval: the target system does NOT evaluate — eval.err has the trace"
      fi
      fi
      note "would nixos-install --root /mnt --system <built toplevel> --no-root-password --no-channel-copy"
      note "would chown the seed to $owner, then reboot on the 6/6 marker"

      # The bundle: everything the dev box needs to audit this machine's
      # would-be install. The dropped files are copied out of the shadow
      # seed because the seed itself goes — it is a full checkout in RAM,
      # and its job (feeding the eval) is done.
      cp -a "$seed/hosts/target" "$logdir/target"
      if [[ -n "$answers" && -r "$answers" ]]; then
        cp "$answers" "$logdir/answers"
      fi
      rm -rf "$mnt"
      if (( findings == 0 )); then
        echo ok > "$logdir/status"
      else
        echo "findings: $findings" > "$logdir/status"
      fi
      tmptar=$(mktemp /tmp/golem-rehearsal.XXXXXX)
      tar czf "$tmptar" -C "$logdir" .
      mv "$tmptar" "$logdir/rehearsal.tar.gz"

      echo "##golem rehearsed $findings"
      echo "── rehearsed ────────────────────────────────────"
      echo "  nothing was written to $disk"
      echo "  findings: $findings   report: $logdir"
      echo "  read checks.txt first; rehearsal.tar.gz is ready to pull"
      exit 0
    fi

    echo "##golem 20/100 install"
    if [[ -z "$system" ]]; then
      # THE PRODUCT PATH (8e, option A — Max 2026-09-18): install the BAKED
      # toplevel that matches this machine's chosen leaf-list, by DIRECT COPY
      # (nixos-install --system <baked>). No rebuild → the eval-mismatch that
      # broke the from-seed build (dirty version ≠ the baked one) cannot
      # happen. The chooser is deterministic, so a machine whose hardware
      # matches a baked fixture resolves to that fixture's exact leaf-list;
      # /etc/golem/baked-manifest.json maps leaf-list → the baked toplevel.
      # --impure: choose.nix is pure nix (no inputs), but importing it by
      # ABSOLUTE path needs impure mode (same as the modules.nix eval above).
      leaves_json=$(nix eval --impure --no-write-lock-file --json \
        --expr "(import $seed/system/Modular/choose.nix { facts = (import $seed/hosts/target/golem-hardware.nix { }).standard.hardware; }).leaves" \
        2>/dev/null || true)
      if grep -qw 'golem\.floor' /proc/cmdline 2>/dev/null; then force_floor=true; fi
      if [[ "$force_floor" == true ]]; then
        note "floor: asked for (--floor / golem.floor): the exact match is not looked for"
        echo "the generic FLOOR was asked for: this machine's exact match is not looked for"
        leaves_json=""
      fi
      if [[ -r /etc/golem/baked-manifest.json ]]; then
        # exact leaf-list match → the IDEAL baked toplevel for this hardware.
        # Only ATTEMPTED when the chooser actually produced a leaf-list; if it
        # threw (an unbaked hypervisor/GPU hits choose.nix's `refuse`) or the
        # facts file was unreadable, leaves_json is empty and we fall straight
        # through to the floor below.
        # Match on BOTH the leaf-list AND the chosen language (the language is
        # baked into the toplevel now — 2026-09-25 — since a direct-copy install
        # never rebuilds). Prefer the exact {leaves, locale}; if this language
        # wasn't baked (only the common set is), fall back to the en_US variant
        # of the same leaf-list so the machine still boots (English, not C) —
        # the language is then the only thing a later rebuild owes.
        if [[ -n "$leaves_json" ]]; then
          system=$(jq -r --argjson want "$leaves_json" --arg loc "$locale" \
            '.[] | select(.leaves == $want and .locale == $loc) | .toplevel' \
            /etc/golem/baked-manifest.json 2>/dev/null | head -1)
          if [[ -z "$system" || "$system" == "null" ]]; then
            system=$(jq -r --argjson want "$leaves_json" \
              '.[] | select(.leaves == $want and .locale == "en_US.UTF-8") | .toplevel' \
              /etc/golem/baked-manifest.json 2>/dev/null | head -1)
            [[ -n "$system" && "$system" != "null" ]] && \
              echo "language $locale not baked — using the en_US variant of this hardware (language deferred to a later rebuild)"
          fi
        fi
        # NEVER-FAIL (Max's L3): no exact match — OR the chooser could not run
        # at all (threw / bad facts → empty leaves_json) — falls to the generic
        # FLOOR for this firmware (gpu/auto, boots on any GPU), still a DIRECT
        # COPY. The floor needs ONLY $firmware, never the leaves, so it MUST sit
        # OUTSIDE the leaves_json guard: gating the floor on a successful
        # chooser was a never-fail HOLE — a chooser throw skipped the floor and
        # fell through to an offline source build that dies on a stranger's
        # machine. Now unknown/unresolvable hardware installs+boots on generic
        # drivers and can rebuild to its ideal config later.
        if [[ -z "$system" || "$system" == "null" ]]; then
          # WHICH FLOOR (2026-12-23): the first start has to go online to
          # build this machine's own system, and the plain floor has no
          # driver for a Broadcom Wi-Fi only `wl` drives. Where the census
          # saw that card, the floor that carries `wl` (flake.nix
          # bakedFloorVariants, `floorFor`) comes first; the plain one stays
          # the answer when there is none. The fact is read from the facts
          # FILE, as text: the chooser may be what failed.
          floor_for=""
          if grep -qE '^[[:space:]]*broadcomWifi[[:space:]]*=[[:space:]]*true;' \
               "$seed/hosts/target/golem-hardware.nix" 2>/dev/null; then
            floor_for="broadcomWifi"
          fi
          # Floor for this firmware, in the chosen language, else the en_US floor.
          for want_for in "$floor_for" ""; do
            for want_loc in "$locale" "en_US.UTF-8"; do
              system=$(jq -r --arg fw "$firmware" --arg loc "$want_loc" --arg for "$want_for" \
                '.[] | select(.isFloor == true and .firmware == $fw and .locale == $loc and ((.floorFor // "") == $for)) | .toplevel' \
                /etc/golem/baked-manifest.json 2>/dev/null | head -1 || true)
              if [[ -n "$system" && "$system" != "null" ]]; then break 2; fi
            done
          done
          [[ -n "$system" && "$system" != "null" ]] && \
            echo "no exact baked match — using the generic FLOOR (firmware=$firmware''${want_for:+, with $want_for}, boots on anything)"
        fi
      fi
      if [[ -n "$system" && "$system" != "null" && -e "$system" ]]; then
        echo "installing the BAKED toplevel — direct copy, offline:"
        echo "  $system"
      else
        # Last resort only (should be unreachable — the floor always matches):
        # a from-seed build. Offline this needs the deps present; a networked
        # medium can fetch them.
        echo "no baked match/floor — building this machine's system from its folder…"
        make_folder || exit 1
        system=$(nix build --offline --no-link --print-out-paths \
          "path:$mnt/etc/nixos#nixosConfigurations.default.config.system.build.toplevel")
      fi
    fi
    echo "installing system: $system"
    # A LAB medium's baked systems carry the lab door (built with GOLEM_LAB=1,
    # system/Modular/lab/lab-door.nix): this machine keeps it past its first
    # rebuild only with the flag in its own layer. Any other medium installs
    # no door at all.
    if [[ -e "$system/etc/golem/lab-door" ]]; then
      printf '%s\n' "# This machine is a lab testbed: the dev box reaches it over SSH" \
        "# (system/Modular/lab/lab-door.nix). Written by golem-install from a lab medium." \
        "{ standard.lab.door = true; }" > "$seed/hosts/target/lab.nix"
      note "lab: the installed system keeps the lab door (/etc/nixos/modules/lab.nix)"
    fi

    # ── 5a. The machine's folder (make_folder, above) ─────────────────────
    make_folder || { echo "golem-install: could not make this machine's /etc/nixos — nothing was installed" >&2; exit 1; }

    # THE FIRST START'S KEYBOARD (IN-1; Max, 2026-12-18): the baked system's
    # initrd reads keys as `us` and takes this file over its own vconsole.conf
    # (flake.nix bakedFakeDisk, boot.initrd.secrets), so an encrypted disk's
    # passphrase comes out at the first start as it was typed here. Written
    # BEFORE nixos-install: its bootloader install appends the file to the
    # first system's initrd, and fails when the file is not there (on every
    # install, `us` included). The keymap alone: no font in that initrd.
    mkdir -p "$mnt/etc/golem"
    if printf 'KEYMAP=%s\n' "$kb_console" > "$mnt/etc/golem/initrd-vconsole.conf"; then
      check_ok "keyboard: the first start's initrd reads keys as '$kb_console' (/etc/golem/initrd-vconsole.conf)"
    else
      check_fail "keyboard: could not write $mnt/etc/golem/initrd-vconsole.conf (the bootloader install needs it)"
    fi

    # THE DISK GRUB GOES TO, ON BIOS (2026-12-23): a baked system installs
    # GRUB on /dev/standard-boot-disk (system/Modular/boot/grub-bios.nix),
    # and its bootloader install points that name at the disk under `/`.
    # Made here as well, for the disk this run was told: nixos-install's
    # chroot shares /dev, so the name is there even if that search finds
    # nothing. A stale name from an earlier run on this medium goes first.
    if [[ "$firmware" == "bios" ]]; then
      rm -f /dev/standard-boot-disk
      if ln -sfn "$(readlink -f "$disk")" /dev/standard-boot-disk; then
        note "bios: /dev/standard-boot-disk -> $(readlink -f "$disk") (where a baked system installs GRUB)"
      else
        check_fail "bios: could not name the disk GRUB goes to (/dev/standard-boot-disk)"
      fi
    fi

    # Stream the copy (Max, 2026-09-23, on metal: the bar froze here for 2m30s
    # and "installing" is 90% of the wall-clock). nixos-install runs in the
    # background; the bar's PERCENT tracks the real copy (store paths landing in
    # /mnt), and the LABEL flies the closure's package NAMES past fast — the
    # Windows-XP feeling Max asked for (2026-09-23: "file names moving faster…
    # a feeling of dynamicity"). The names are the REAL things being copied,
    # captured ONCE from the same closure query the count uses, so the churn
    # costs nothing: no extra disk I/O (the find that measures real progress
    # still runs only every ~2 s), just an in-memory list cycled ~20×/s.
    total=$( { nix-store -qR "$system" 2>/dev/null || true; } | wc -l ); [[ "$total" -ge 1 ]] || total=1
    # The closure's store-path NAMES, hash prefix stripped. mapfile'd ONCE — NOT
    # `ls | head` per tick, which is the only reason the label used to be a bare
    # count (SIGPIPE under pipefail, SC2012); an array read has neither problem.
    mapfile -t names < <( { nix-store -qR "$system" 2>/dev/null || true; } \
      | sed -E 's#.*/[a-z0-9]{32}-##' )
    [[ "''${#names[@]}" -ge 1 ]] || names=( "$system" )
    nname=''${#names[@]}
    printf '%s\n' "run    nixos-install --root /mnt --system $system --no-root-password --no-channel-copy" >> "$TR"
    nixos-install --root /mnt --system "$system" --no-root-password --no-channel-copy \
      >>"$logdir/nixos-install.log" 2>&1 &
    ipid=$!
    i=0; tick=0; copied=0; pct=20
    while kill -0 "$ipid" 2>/dev/null; do
      # Real progress, measured only ~every 2 s (every 40 ticks): /mnt/nix/store
      # doesn't exist until nixos-install creates it, and a failed `find` under
      # pipefail would kill the whole install (it did, the first VM gate) — so
      # neutralise it, no dir yet just counts as 0. Keeping the find OFF the
      # per-tick path is what makes the fast name churn cost nothing on disk.
      if (( tick % 40 == 0 )); then
        copied=$( { find /mnt/nix/store -mindepth 1 -maxdepth 1 2>/dev/null || true; } | wc -l )
        # .links (and maybe .lock) sit beyond the closure, so the count can
        # nudge past total — clamp it; cap the bar at 95 (100 is the reboot).
        [[ "$copied" -gt "$total" ]] && copied=$total
        pct=$(( 20 + 75 * copied / total )); [[ "$pct" -gt 95 ]] && pct=95
      fi
      # Fly one name by per tick, wrapping the list; truncated so the 42-cell
      # bar + "  NN%  " + name never overflows an 80-col console and smears the
      # in-place redraw. The percent still says how far along the real copy is.
      nm=''${names[i]}; nm=''${nm:0:24}; i=$(( (i + 1) % nname ))
      echo "##golem $pct/100 copying $nm"
      tick=$(( tick + 1 ))
      sleep 0.05
    done
    if ! wait "$ipid"; then
      note "nixos-install failed — see nixos-install.log"
      check_fail "nixos-install failed ($logdir/nixos-install.log has the trace)"
    fi

    # ── 5a'. WHICH ACCOUNT the installed system really has (2026-11-15). A
    # baked system is one image for everybody: its account has the name it
    # was built with (it says so in /etc/golem/owner), not the name typed
    # here. Until this date everything below went to /home/<typed name>, an
    # account that did not exist: the session ran under the baked name
    # without the owner's language, the seed sat root-owned where nothing
    # looked for it, and the first-boot step failed forever. Now the owner's
    # things go to the account that exists; machine.nix carries the typed
    # name, and the first rebuilt generation renames the account and its
    # home at the next restart (system/Modular/base/users.nix).
    acct="$owner"
    if [[ -r "$system/etc/golem/owner" ]]; then
      acct=$(head -n1 "$system/etc/golem/owner")
      [[ "$acct" =~ ^[a-z][a-z0-9_-]{0,31}$ ]] || acct="$owner"
    fi
    if [[ "$acct" != "$owner" ]]; then
      # (Nothing of this run is in /home/<typed name> any more: the seed
      # went there until 2026-11-19. A resumed older run may have left it.)
      if [[ -d "/mnt/home/$owner" ]]; then
        if [[ -d "/mnt/home/$acct" ]]; then
          run cp -a "/mnt/home/$owner/." "/mnt/home/$acct/"
          run rm -rf "/mnt/home/$owner"
        else
          run mv -T "/mnt/home/$owner" "/mnt/home/$acct"
        fi
      fi
      note "account: the installed system's account is '$acct'; it becomes '$owner' at the first restart after the first-boot step"
    fi

    # ── 5b. Make gen-1 USABLE (the opt-A/baked path installs a GENERIC
    # toplevel that never imported this machine's machine.nix, so its owner
    # has no password and no key — the machine boots to a login nobody can
    # pass). Standard sets no users.mutableUsers, so the NixOS default (true)
    # holds: /etc/shadow and ~/.ssh are NOT reasserted on activation, so an
    # imperative password + authorized_keys set here PERSIST on the generic
    # system — it is loginable on first boot, offline, with no rebuild. The
    # seed's machine.nix still carries the DECLARATIVE answers (owner,
    # hostname, keys), so the first `rebuild` makes them
    # permanent AND swaps the generic hardware config for this box's measured
    # one. Harmless on the from-seed path (same values, re-applied). The
    # hostname stays the baked default until that first rebuild — cosmetic,
    # not a login blocker.
    if [[ -n "$passhash" && "$passhash" != "!unhashed" ]]; then
      # -e: the value is ALREADY a hash — the surface hashed it the moment it
      # was typed (a plaintext password has never reached this script).
      if printf '%s:%s\n' "$acct" "$passhash" \
           | nixos-enter --root /mnt -c 'chpasswd -e' 2>"$logdir/personalize.err"; then
        check_ok "owner: password applied to $acct on the generic system (loginable at first boot)"
      else
        check_warn "owner: could not set $acct's password on the generic system — first login will need a rebuild (personalize.err has the trace)"
      fi
    fi
    if [[ -n "$labkey" ]]; then
      # sshd's default AuthorizedKeysFile reads ~/.ssh/authorized_keys, which
      # is user-owned mutable state (not reasserted by activation), so the key
      # is live at first boot. Ownership is fixed by the chown -R below.
      sshdir="/mnt/home/$acct/.ssh"
      run install -d -m 700 "$sshdir"
      printf '%s\n' "$labkey" > "$sshdir/authorized_keys"
      run chmod 600 "$sshdir/authorized_keys"
      check_ok "owner: SSH key authorized for $acct on the generic system (reachable at first boot)"
    fi

    # ── 5b'. SEED the owner's LIVE SETTINGS (2026-10-13). The baked desktop is
    # one image for every language: it boots in English, in UTC, on a US
    # keyboard, and the answers given here only arrived with the first rebuild
    # and a restart (todo11: "a non-English install still shows an English
    # shell and English home folders"). The desktop has a second, rebuild-free
    # way to hold exactly these three: ~/.config/golem/settings.json, the file
    # the control panel's Language, Time zone and Keyboard layout write. The
    # dock reads it as it starts (shell strings, the apps it launches, the
    # compositor's keyboard) and base/user-dirs.nix names the home folders
    # from it. So the first session is already in the owner's language. The
    # rebuild still makes the same answers the SYSTEM's (machine.nix above);
    # this file keeps agreeing with them until the owner picks otherwise.
    live="/mnt/home/$acct/.config/golem"
    if run install -d -m 755 "/mnt/home/$acct/.config" "$live"; then
      jq_str() { printf '%s' "$1" | ${pkgs.gnused}/bin/sed 's/[\\"]/\\&/g'; }
      # (An if, not `write && ok || warn`: shellcheck SC2015 refused that, and
      # the installer could not be built from 2026-10-13 until 10-28.)
      if {
        printf '{\n'
        printf '  "keyboard": { "layout": "%s", "variant": "%s", "options": "%s" },\n' \
          "$(jq_str "$kb_layout")" "$(jq_str "$kb_variant")" "$(jq_str "$kb_options")"
        printf '  "language": "%s",\n' "$(jq_str "$locale")"
        printf '  "time_zone": "%s",\n' "$(jq_str "$timezone")"
        # The lock screen stands on Standard's picture until the owner picks
        # another (Max, 2026-12-13; desktop/lock-picture.nix ships it).
        printf '  "lock_background": "picture",\n'
        printf '  "lock_picture": "/etc/golem/lock.jpg"\n'
        printf '}\n'
      } > "$live/settings.json" 2>/dev/null; then
        check_ok "owner: language '$locale', time zone '$timezone', keyboard '$kb_layout' and the lock screen's picture seeded as live settings (in effect at first boot, no rebuild)"
      else
        check_warn "owner: could not seed the live settings — the first session is in English until the first rebuild"
      fi
      # The name the person typed, for the lock screen (2026-12-08). The baked
      # account is called by the name its image was built with until the first
      # rebuilt version renames it, so the first screen of every new install
      # read "Max". The lock reads this file while the account is not theirs
      # yet (system/home/golem-lock-feed.sh): the account's name, then the
      # name to show.
      if [[ "$acct" != "$owner" ]]; then
        if printf '%s\n%s\n' "$owner" "$fullname" > "$live/owner-name" 2>/dev/null; then
          check_ok "owner: the lock screen says '$fullname' from the first start (the account is '$acct' until the first rebuild renames it)"
        else
          check_warn "owner: could not leave the typed name for the lock screen — it says the image's own until the first rebuild"
        fi
      fi
    fi

    # ── 5c. THE FIRST LOCK SCREEN, in the owner's language (the header's
    # `lockWords` says why): its words where the dock has that language, and
    # the locale its date is written in, for every language.
    theme="/mnt/home/$acct/.local/state/golem/theme"
    lockwords=""
    lw_base=''${locale%%.*}
    for lw in "${lockWords}/$lw_base" "${lockWords}/''${lw_base%%_*}"; do
      if [[ -r "$lw" ]]; then lockwords=$lw; break; fi
    done
    if run install -d -m 755 "/mnt/home/$acct/.local" "/mnt/home/$acct/.local/state" "/mnt/home/$acct/.local/state/golem" "$theme"; then
      # shellcheck disable=SC2016
      if {
        if [[ -n "$lockwords" ]]; then cat "$lockwords"; fi
        printf '$golem_locale = %s\n' "$locale"
        # The lock screen's picture (desktop/lock-picture.nix) from the very
        # first lock: the dock writes this file again as it starts, but the
        # session's first lock comes up before it — the first screen of a new
        # install stood on a plain ground (2026-12-13). The veil: the dock's own.
        if chroot /mnt test -e /etc/golem/lock.jpg 2>/dev/null; then
          printf '$golem_wallpaper = /etc/golem/lock.jpg\n$golem_wallpaper_live = \n$golem_veil = rgba(00000059)\n'
        fi
      } > "$theme/hyprlock.conf" 2>/dev/null; then
        check_ok "owner: the first lock screen speaks '$locale' (its date; its words too where the desktop has that language)"
      else
        check_warn "owner: could not leave the lock screen's words — the first lock screen is in English"
      fi
    fi

    # What was put in the owner's home above (the key, the live settings)
    # is the owner's. (The system's own files are not there: /etc/nixos.)
    uid=$(chroot /mnt id -u "$acct" 2>/dev/null || echo "")
    gid=$(chroot /mnt id -g "$acct" 2>/dev/null || echo "")
    if [[ -n "$uid" && -n "$gid" ]]; then
      run chown -R "$uid:$gid" "/mnt/home/$acct"
    else
      echo "note: user '$acct' not found in the installed system — its home is left root-owned" >&2
    fi

    # ── 5c. SEED the console keyboard (2026-09-25). The LANGUAGE is now BAKED
    # into the toplevel we just copied — the installer matched {leaves, locale},
    # so /etc/locale.conf and the session LANG are already pt_PT with NO rebuild
    # (the 2026-09-24 install-time `nixos-rebuild` was removed: it ran a full
    # kernel/initrd build that ground for 8 min and died on the 2 GB comodore —
    # exactly the target build 8e exists to avoid). The console keymap is NOT a
    # baked dimension, so the installer writes it the same way it writes the
    # password + SSH key above: a plain /etc file that activation does not
    # reassert (base/console.nix leaves vconsole.conf unmanaged on the minimal).
    # Instant, no build, works on any hardware. Localized user dirs (Descargas…)
    # are created on first login by base/user-dirs.nix. Timezone + hostname stay
    # generic until a later rebuild — cosmetic, not a boot or language blocker.
    echo "##golem 97/100 finishing setup"
    vcon="/mnt/etc/vconsole.conf"
    if printf 'KEYMAP=%s\n' "$kb_console" > "$vcon" 2>/dev/null; then
      [[ -n "$kb_font" ]] && printf 'FONT=%s\n' "$kb_font" >> "$vcon" 2>/dev/null || true
      check_ok "keyboard: console keymap '$kb_console' seeded (mutable /etc, survives activation; XKB/desktop keymap arrives with the desktop leaf)"
    else
      check_warn "keyboard: could not write $vcon"
    fi

    echo
    # 100/100 = the copy bar is full ("Installed"). It is NO LONGER the reboot
    # trigger (#118) — the verify below runs, then the surface waits for ENTER.
    echo "##golem 100/100 done"

    # ── 5d. THIS MACHINE'S OWN SYSTEM, BEFORE THE ONE RESTART (U1; Max,
    # 2026-12-23: "¿no podemos hacer todo reiniciando una sola vez?" —
    # "antes del ISO"). Everything above made the copied system (gen-1)
    # whole; it is on the disk now (sync). With internet, the installer
    # builds what the first start's screen would build — the same program,
    # golem-setup-build, inside the new system — and the first start is
    # already the owner's own system: their account, their language, one
    # disk password. Fallback BY CONSTRUCTION: only a finished build removes
    # first-boot.pending, so every other end (no internet, too little
    # memory, the battery, ESC, a stall, the cap, a power cut, a stick
    # pulled) leaves exactly the disk of before, and the screen finishes at
    # the first start. It never fails the install: it always exits 0.
    #
    # The network the person chose in the installer's Wi-Fi step goes with
    # the machine first, built or not (gen-1 and gen-2 start online). The
    # surface leaves its name in /run/golem-install/wifi-profile.
    if [[ -r /run/golem-install/wifi-profile ]]; then
      wprof=$(head -n 1 /run/golem-install/wifi-profile)
      if [[ "$wprof" == /etc/NetworkManager/system-connections/*.nmconnection && -f "$wprof" ]] \
         && install -D -m 600 -o root -g root "$wprof" "$mnt/etc/NetworkManager/system-connections/''${wprof##*/}"; then
        check_ok "network: the Wi-Fi network chosen here is the new system's too (''${wprof##*/})"
      else
        check_warn "network: could not give the new system the Wi-Fi network chosen here"
      fi
    fi
    sync
    own_result="later none"
    if [[ "$rehearse" != true ]]; then
      own_env=(GOLEM_OWN_MNT="$mnt" GOLEM_OWN_NOT_BEFORE=${toString notBefore})
      [[ "$own_off" == true ]] && own_env+=(GOLEM_OWN_OFF=1)
      # (Its markers, ##own, go to the surface; its own words to its log.)
      env "''${own_env[@]}" bash "$src/system/machine/setup/install-build.sh" 2>>"$logdir/own-system.log" || true
      own_result=$(head -n 1 /run/golem-install-own/result 2>/dev/null || echo "later none")
    fi

    # ── #118 — VERIFY the install: the second bar, a real offline pre-flight ──
    # "will this boot?" asked on /mnt BEFORE the reboot, not hoped for after it.
    # Results go to the LOG; the surface shows only the bar and, at the end, the
    # verdict (§10 — never claim healthy unless it is; "terminada" is the soft
    # tell to read the log). Standard does not race the clock — it double-checks.
    # /mnt is still mounted here: this script unmounts it only at its very end
    # (below), and 5d left nothing holding it (its unit and reader are gone).
    vlog="$logdir/verify.txt"; : > "$vlog"
    vfail=0
    # The new system's paths are read INSIDE the new disk (/mnt), their links
    # followed there: a system built here (5d) is only in /mnt's store, not in
    # the medium's, where readlink -f would look and find nothing.
    in_mnt() {
      local p=$1 i=0 l
      while [ -L "/mnt$p" ] && [ "$i" -lt 40 ]; do
        l=$(readlink "/mnt$p")
        case $l in /*) p=$l ;; *) p=''${p%/*}/$l ;; esac
        i=$(( i + 1 ))
      done
      printf '%s' "$p"
    }
    sys=$(in_mnt /nix/var/nix/profiles/system)

    echo "##verify 12/100 bootloader"
    if [ -e /mnt/boot/EFI/BOOT/BOOTX64.EFI ] || [ -d /mnt/boot/grub ] || [ -d /mnt/boot/loader ]; then
      echo "ok   bootloader on the ESP" >> "$vlog"
    else echo "FAIL no bootloader on /mnt/boot" >> "$vlog"; vfail=$(( vfail + 1 )); fi
    # ON BIOS THE BOOT CODE IS ON THE DISK ITSELF, NOT IN A FILE (2026-12-23):
    # the firmware runs the chosen disk's first sector (GRUB's boot.img),
    # which loads GRUB's core from the 1 MiB BIOS-boot partition. Both are
    # read back from the disk that was chosen: boot code on another disk, or
    # none, is a machine that does not start. boot.img is known by its own
    # error words ("Hard Disk", "Geom"): the word "GRUB" is not in Standard's
    # (grub-quiet.patch takes the greeting out; the first try of this check
    # looked for it and called a good install failed). The partition was
    # zeroed when it was made (step 2), so anything in its first sector is
    # this install's core.
    if [[ "$firmware" == "bios" ]]; then
      if dd if="$disk" bs=440 count=1 2>/dev/null | grep -qa 'Hard Disk'; then
        echo "ok   GRUB's boot code is in the first sector of $disk" >> "$vlog"
      else
        echo "FAIL no GRUB boot code in the first sector of $disk" >> "$vlog"; vfail=$(( vfail + 1 ))
      fi
      if [[ "$(dd if="$(part 1)" bs=512 count=1 2>/dev/null | tr -d '\0' | wc -c)" -gt 0 ]]; then
        echo "ok   GRUB's core is in the BIOS-boot partition ($(part 1))" >> "$vlog"
      else
        echo "FAIL the BIOS-boot partition $(part 1) is empty: no GRUB core" >> "$vlog"; vfail=$(( vfail + 1 ))
      fi
    fi
    sleep 1

    echo "##verify 28/100 system"
    if [[ "$sys" == /nix/store/* ]] && [ -e "/mnt$sys" ]; then
      echo "ok   system profile → $sys" >> "$vlog"
    else echo "FAIL system profile missing" >> "$vlog"; vfail=$(( vfail + 1 )); fi
    sleep 1

    echo "##verify 44/100 kernel"
    if [[ "$sys" == /nix/store/* ]] && [ -e "/mnt$(in_mnt "$sys/kernel")" ] && [ -e "/mnt$(in_mnt "$sys/initrd")" ]; then
      echo "ok   kernel + initrd present" >> "$vlog"
    else echo "FAIL kernel/initrd missing" >> "$vlog"; vfail=$(( vfail + 1 )); fi
    sleep 1

    echo "##verify 60/100 fstab"
    if grep -qE '[[:space:]]/[[:space:]]' /mnt/etc/fstab 2>/dev/null; then
      echo "ok   fstab has a root entry" >> "$vlog"
    else echo "FAIL fstab has no root entry" >> "$vlog"; vfail=$(( vfail + 1 )); fi
    sleep 1

    echo "##verify 76/100 seed"
    if [ -f /mnt/etc/nixos/flake.nix ] && [ -f /mnt/etc/nixos/configuration.nix ] \
       && [ -f /mnt/etc/nixos/standard/flake.nix ] && [ -d /mnt/var/lib/golem/golem.git ]; then
      echo "ok   the machine's folder (/etc/nixos) and Standard beside it" >> "$vlog"
    else echo "FAIL /etc/nixos is not whole (the first build is owed)" >> "$vlog"; vfail=$(( vfail + 1 )); fi
    sleep 1

    echo "##verify 92/100 account"
    ahash=$( { grep "^$acct:" /mnt/etc/shadow 2>/dev/null || true; } | cut -d: -f2 )
    if [ "''${ahash:0:1}" = '$' ] || [ -s "/mnt/home/$acct/.ssh/authorized_keys" ]; then
      echo "ok   owner is loginable (password and/or key)" >> "$vlog"
    else echo "FAIL owner not loginable" >> "$vlog"; vfail=$(( vfail + 1 )); fi
    sleep 1

    # 5d's outcome, a NOTE and never a failure: a machine that builds its
    # own system at the first start is a healthy install (the road of before).
    case $own_result in
      built) echo "note this machine's own system was built here: the first start is it ($sys)" >> "$vlog" ;;
      *)     echo "note this machine's own system is built at the first start (''${own_result#later })" >> "$vlog" ;;
    esac

    echo "##verify 100/100 done"
    if [ "$vfail" -eq 0 ]; then
      echo "##verify-verdict sana";      echo "verdict: sana (0 failed)" >> "$vlog"
    else
      echo "##verify-verdict terminada"; echo "verdict: terminada ($vfail failed — see above)" >> "$vlog"
    fi

    # #126 — CLEAN-UNMOUNT the target so the FIRST boot doesn't fsck-recover.
    # The install reboots via golem-reboot (sync + reboot(2), no unmount), so the
    # root ext4 was left mounted+dirty — the first boot then spent ~14 s in the
    # initrd "recovering journal" (systemd-fsck on a spinning HDD), the worst
    # possible moment (the user's first impression, measured on the comodore).
    # Unmounting here (after verify, which was the last read of /mnt) leaves the
    # clean flag set, so first-boot fsck skips recovery. Best-effort — a failure
    # just falls back to the old dirty path, never blocks the reboot. Same clean
    # -sync-before-reboot the SSH-driven lab installs already relied on (changes.md
    # "sync; umount -R /mnt before quit"), now on the product path.
    # THE LOGS GO WITH THE MACHINE (2026-11-18: they lived only in the
    # medium's RAM — a problem seen after the first boot had nothing to
    # read). Root only, in the new system's /var/log; the screen's copy of
    # this run's output (output.txt) is there up to this line.
    if [[ "$rehearse" != true ]]; then
      # The stage did its job: the machine's files are its folder now.
      rm -rf "$seed"
      # Two units of the medium's own, whose words would die with its RAM:
      # the Broadcom rescue (wl-rescue.sh — a Mac has no other door into the
      # medium) and step 5d's build (the worker, update, nixos-enter's
      # activation; its last 400 lines). Nothing with a Wi-Fi password: the
      # password went to NetworkManager's own file, and NetworkManager's
      # journal stays out. Never a reason to fail the install.
      journalctl -b -u golem-wl-rescue -o cat --no-pager > "$logdir/wl-rescue.txt" 2>&1 || true
      { journalctl -b -u golem-install-own --no-pager 2>&1 || true; } | tail -n 400 > "$logdir/own-unit.txt" || true
      { mkdir -p /mnt/var/log/golem-install \
          && cp -a "$logdir"/. /mnt/var/log/golem-install/ \
          && chmod 0700 /mnt/var/log/golem-install; } 2>/dev/null || true
    fi

    sync
    umount -R /mnt 2>/dev/null || true

    echo "── done ─────────────────────────────────────────"
    echo "  installed to $disk; this machine's files are in /etc/nixos, Standard beside them (/etc/nixos/standard)"
    echo "  verify: $vlog"
  '';
}
