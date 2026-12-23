# golem-hw-detect — read this machine's hardware and emit the Nix that
# tunes Standard for it. The S9 installer runs this on the TARGET, before the
# first build, so first boot comes up correctly sized and with the right GPU
# driver (see system/hardware.nix for what the emitted options drive).
#
#   golem-hw-detect            # print golem-hardware.nix to stdout
#   golem-hw-detect -o DIR     # write DIR/golem-hardware.nix and, via
#                              # nixos-generate-config, DIR/hardware-configuration.nix
#
# Pure read-only detection except for the files it is asked to write. Safe
# to run on a live machine to preview what the installer would generate.
{ pkgs, ... }:

{
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "golem-hw-detect";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.nixos-install-tools
        pkgs.util-linux # rfkill — one leg of the bluetooth triangulation
        # gnused — cpuModel's trim. Was UNDECLARED and resolved only from
        # the ambient PATH (writeShellApplication appends `:$PATH`), so it
        # worked purely because the golem-audit unit's PATH happens to
        # carry gnused. Caught live on the Lenovo, round 3: run under this
        # tool's OWN closure and the trim collapses, the `|| true` swallows
        # it, and the guard below reports `cpuModel = "unknown"` in
        # silence — the awk bug's exact shape, one field over.
        pkgs.gnused
      ];
      text = ''
        outdir=""
        if [[ "''${1:-}" == "-o" && -n "''${2:-}" ]]; then
          outdir="$2"
        fi

        # ── CPU: model, physical cores, logical threads ──────────────────
        # `nproc` counts LOGICAL cpus. Reporting that as "cores" told the
        # lab the Acer's i5-5200U had 4 cores when it has 2 (Max, caught
        # 2026-09-05) — a dual-core with SMT reads identically to a real
        # quad unless you look at the topology.
        #
        # Physical cores are counted from SYSFS, not /proc/cpuinfo: every
        # logical CPU on a shared physical core lists the same siblings in
        # thread_siblings_list, so the number of DISTINCT lists is the
        # physical-core count. sysfs is chosen deliberately over cpuinfo
        # because this pipeline then needs only cat/sort/grep — all from
        # coreutils and gnugrep, which are in runtimeInputs above. The
        # cpuinfo version parsed with awk (gawk), which was NOT declared and
        # so resolved only from the ambient PATH: it read 2 in an
        # interactive shell but was "command not found" under the boot
        # audit's clean systemd PATH — the ONLY context that feeds the
        # census — where the pipeline collapsed and the guard fell back to
        # threads. The Acer's audit reported cores=4 on real metal (caught
        # 2026-09-06, first live boot of the rehearsal stick) while every
        # SSH re-check said 2. A tool must not reach outside its own closure
        # for something this basic. Where sysfs has no topology (some exotic
        # kernels), fall back to threads rather than inventing a number.
        threads=$(nproc)
        cores=$(cat /sys/devices/system/cpu/cpu[0-9]*/topology/thread_siblings_list \
          2>/dev/null | sort -u | grep -c . || true)
        [[ "$cores" =~ ^[0-9]+$ ]] && (( cores > 0 )) || cores=$threads

        cpu_model=$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- \
          | sed 's/^ *//; s/ \+/ /g' || true)
        [ -n "$cpu_model" ] || cpu_model="unknown"

        # ── RAM (MiB) ────────────────────────────────────────────────────
        ram_kb=$(grep -m1 MemTotal /proc/meminfo | grep -oE '[0-9]+')
        ram_mb=$(( ram_kb / 1024 ))

        # ── GPUs, from the PCI display class (0x03xx) ─────────────────────
        # PCI and not /sys/class/drm: a drm card exists only once a driver
        # binds, so enumerating drm silently loses exactly the dGPU the
        # medium carries no driver for (#17b).
        #
        # PRIMARY is the boot_vga card — the one driving the display. The
        # old vendor priority (nvidia > amd > intel) picked the DISCRETE
        # chip on a muxless hybrid where the enabled, display-driving GPU
        # is the iGPU, so the census installed for the wrong screen (HP
        # dm4, round 2). boot_vga is the only signal that held on both
        # prototyped hybrids — a healthy offload dGPU also reads enable=1,
        # so enable cannot pick (changes.md #17, gpu-health-probe).
        gpu="auto"
        gpu2="none"; gpu2_bdf=""; gpu2_dir=""; gpu2_health=""
        intel_legacy=false
        nv_dev=""
        nv_slot=""
        intel_slot=""
        amd_slot=""
        primary_dir=""
        declare -a gpu_dirs=()
        # sysfs uevent → "PCI:bus:dev:fn" as X11 BusID wants it — DECIMAL,
        # while PCI_SLOT_NAME (0000:01:00.0) is hex. printf %d converts.
        slot_of() {
          local s
          s=$(grep -m1 '^PCI_SLOT_NAME=' "$1/uevent" 2>/dev/null | cut -d= -f2)
          [[ -n "$s" ]] || return 0
          s=''${s#*:}
          printf 'PCI:%d:%d:%d' "0x''${s%%:*}" "0x$(cut -d: -f2 <<<"$s" | cut -d. -f1)" "0x''${s##*.}"
        }
        vendor_word() {
          case "$1" in
            0x10de) echo nvidia ;;
            0x1002) echo amd ;;
            0x8086) echo intel ;;
            0x1af4|0x1234|0x15ad) echo virtio ;;
            *) echo other ;;
          esac
        }
        for d in /sys/bus/pci/devices/*; do
          [[ -r "$d/class" && -r "$d/vendor" ]] || continue
          case "$(cat "$d/class")" in 0x03*) ;; *) continue ;; esac
          gpu_dirs+=("$d")
          [[ "$(cat "$d/boot_vga" 2>/dev/null)" == "1" ]] && primary_dir="$d"
          id=$(tr -d '[:space:]' < "$d/vendor")
          case "$id" in
            0x10de)
              nv_dev=$(tr -d '[:space:]' < "$d/device" 2>/dev/null || true)
              nv_slot=$(slot_of "$d")
              ;;
            0x1002)
              # An AMD card's slot: on a laptop with an AMD processor and an
              # NVIDIA card beside it, PRIME needs the AMD one's address as
              # it needs the Intel one's on an Intel laptop (2026-12-23).
              amd_slot=$(slot_of "$d")
              ;;
            0x8086)
              intel_slot=$(slot_of "$d")
              # iHD (intel-media-driver) does hardware video decode only on
              # Broadwell+ (Gen8+); older parts need the LEGACY i965 driver,
              # or iHD silently gives no decode — which is why a 2013 HD 5000
              # CPU-decodes VP9 and cooks the chip.
              #
              # The test is NOT a single threshold, because Intel's device
              # ids do not grow monotonically with generation. Ironlake→
              # Haswell sit below 0x1600 (0x0042–0x0d26); Broadwell (0x16xx),
              # Skylake+ (0x1900+) and everything newer (0x3exx CoffeeLake,
              # 0x9bxx CometLake, 0x46xx TigerLake…) sit above it and are fine
              # on iHD. BUT the ancient GMA family (Gen3/4 — GMA 900 through
              # X4500, 2005–2009) has ids in 0x2500–0x2e99, ABOVE 0x1600
              # despite being the OLDEST — so a lone < 0x1600 test marked a
              # GMA 4500 (0x2a42) as iHD-capable and got no decode (Comodore,
              # round 1). Both ranges are legacy. (Braswell 0x22b0 is Gen8 and
              # iHD-capable, and sits below 0x2500, so it is correctly not
              # caught.) Display is unaffected either way — the kernel i915
              # driver handles all of these.
              dev=$(tr -d '[:space:]' < "$d/device" 2>/dev/null || true)
              if [[ -n "$dev" ]] && { (( dev < 0x1600 )) \
                   || { (( dev >= 0x2500 )) && (( dev <= 0x2e99 )); }; }; then
                intel_legacy=true
              fi
              ;;
          esac
        done
        if [[ -z "$primary_dir" ]]; then
          # No boot_vga flag anywhere: fall back to the first enabled card,
          # then to the first display device at all.
          for d in "''${gpu_dirs[@]}"; do
            [[ "$(cat "$d/enable" 2>/dev/null || echo 0)" -gt 0 ]] && { primary_dir="$d"; break; }
          done
        fi
        if [[ -z "$primary_dir" && ''${#gpu_dirs[@]} -gt 0 ]]; then
          primary_dir="''${gpu_dirs[0]}"
        fi
        if [[ -n "$primary_dir" ]]; then
          gpu=$(vendor_word "$(tr -d '[:space:]' < "$primary_dir/vendor")")
          [[ "$gpu" == "other" ]] && gpu="auto"
        fi
        # The SECOND display device (a hybrid): named, never silently
        # dropped — the sticker on the lid stays honest (#17b).
        primary_slot=""
        if [[ -n "$primary_dir" ]]; then
          pb=''${primary_dir##*/}; primary_slot=''${pb%.*}
        fi
        for d in "''${gpu_dirs[@]}"; do
          [[ "$d" == "$primary_dir" ]] && continue
          # A sibling FUNCTION of the primary's own chip is not a second
          # GPU: ancient GMA parts expose 00:02.0 (VGA) AND 00:02.1 (a
          # second display function of the SAME silicon), and the .1 was
          # promoted to gpu2 with a phantom "working" verdict on the
          # Comodore's only GPU (#26, round 3). Same PCI slot
          # (domain:bus:dev, function stripped) = same chip → skip.
          db=''${d##*/}
          [[ -n "$primary_slot" && "''${db%.*}" == "$primary_slot" ]] && continue
          gpu2=$(vendor_word "$(tr -d '[:space:]' < "$d/vendor")")
          gpu2_bdf=$db
          gpu2_dir="$d"
          break
        done

        # ── The dGPU health test (#17c) ──────────────────────────────────
        # Actively wake the second GPU and scan the kernel log at its own
        # PCI address. The polite signals LIE — the HP's runtime_status
        # read "active" after its radeon resume had failed — so only the
        # error log convicts. The lab has now broken this probe three
        # different ways (changes.md #17, #23, #23b): the HP read a FALSE
        # POSITIVE, the ASUS FLAPPED across boots, and the Lenovo read a
        # FALSE NEGATIVE. All three are the same two root causes.
        #
        # (1) FORCE COLD before every poke. Set control=auto, wait
        # (bounded) for a real suspend, THEN wake it. A poke at a chip
        # that is already awake is vacuous — it reads a clean 0 and
        # latches "working" for a chip that fails every real resume (the
        # HP). Forcing cold also doubles as a SETTLE WAIT: a chip still
        # initialising will not autosuspend, so the driver's own boot
        # chatter can never land inside the counting window. That was the
        # Lenovo's false negative — the audit starts at t=17.0 s while
        # nouveau's GSP init runs to t=20.4 s, so the old probe counted
        # ~40 lines of a healthy chip announcing itself. If it will not
        # go cold inside the bound the cold-resume path is untestable →
        # -1 → unspoken, NEVER a default "working".
        #
        # The bound is 15 s, not 10. Measured on the Lenovo's RTX 4050: a
        # rock-steady 7 s to go cold (three samples, no spread). Seven
        # seconds after that boot's init ends is ~t=27.4 s, so a 10 s
        # bound opened when the audit starts expires 0.4 s too early — on
        # the FASTEST machine in the lab. 15 s buys the margin back.
        #
        # (2) COUNT ONLY ERROR-LEVEL RECORDS THAT NAME THE DEVICE. The
        # old counter matched any line carrying the BDF, so ordinary init
        # lines ("NVIDIA AD107", "gsp: RM version", "drm: VRAM: 6141
        # MiB") convicted a healthy chip; and it matched a bare *ERROR*
        # from ANY device, so one Intel iGPU fault would be charged to
        # the NVIDIA chip — the Lenovo's boot carried exactly that line
        # (`i915 0000:00:02.0: [drm] *ERROR* Port E/TC#2`) 1.9 s outside
        # the window. Both filters verified live on the Lenovo: the HP's
        # `radeon …: No VRAM object for PCIE GART` and the ASUS's
        # `nouveau …: bus: MMIO write … [ PRIVRING ]` still convict, the
        # i915 fault no longer does, and three force-cold cycles on the
        # healthy RTX 4050 returned working/working/working.
        #
        # dmesg here is util-linux's (declared in runtimeInputs above, so
        # --level resolves inside this tool's own closure — the awk
        # lesson at the top of this file).
        #   0 errors            → working  (offload-worthy second GPU)
        #   errors, twice       → failing  (power it off, keep it quiet)
        #   anything in between → unspoken (facts stay silent; the config
        #                         keeps the conservative default stack)
        # Root only; the boot audit and the engine both run as root.
        if [[ "$gpu2" != "none" && -n "$gpu2_dir" && "$(id -u)" == "0" ]]; then
          # Error-level records naming this device, counted as a delta
          # across the resume — a filtered log cannot be indexed by line
          # number the way the old `tail -n +N` did.
          gpu2_dev_errs() {
            dmesg --level=emerg,alert,crit,err 2>/dev/null \
              | grep -c -F "$gpu2_bdf" || true
          }
          gpu2_cold() {  # 0 = the chip is genuinely suspended
            [[ "$(cat "$gpu2_dir/power/runtime_status" 2>/dev/null)" == "suspended" ]]
          }
          gpu2_probe() {
            local before after ctl0
            ctl0=$(cat "$gpu2_dir/power/control" 2>/dev/null || echo auto)
            if ! echo auto > "$gpu2_dir/power/control" 2>/dev/null; then
              echo -1; return 0
            fi
            # if-guarded, not `[[ ]] && break`: under errexit a false
            # guard on the LAST iteration fails the whole loop (#19a's
            # exact footgun).
            for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
              if gpu2_cold; then break; fi
              sleep 1
            done
            if ! gpu2_cold; then
              echo "$ctl0" > "$gpu2_dir/power/control" 2>/dev/null || true
              echo -1; return 0          # untestable, never a default pass
            fi
            before=$(gpu2_dev_errs)
            echo on > "$gpu2_dir/power/control" 2>/dev/null || true
            sleep 3
            after=$(gpu2_dev_errs)
            echo "$ctl0" > "$gpu2_dir/power/control" 2>/dev/null || true
            echo "$(( after - before ))"
          }
          e1=$(gpu2_probe)
          if [[ "$e1" == "0" ]]; then
            gpu2_health="working"
          elif [[ "$e1" != "-1" ]]; then
            # A reproducing retry, or no conviction: a single flake stays
            # unspoken rather than condemning a chip (verdict discipline).
            # Both pokes force cold now, so the retry is always a REAL
            # second cold resume — the passive wait that used to sit here
            # could never fire on a chip whose control was already "on".
            e2=$(gpu2_probe)
            [[ "$e2" == "0" || "$e2" == "-1" ]] || gpu2_health="failing"
          fi
        fi

        # ── NVIDIA generation, by device-id range (the iron law, spec §8) ─
        # NVIDIA ids are monotonic by generation: Turing starts at 0x1e00
        # (TU102) — everything at or above runs the open GSP module and the
        # current branch. 0x1340 (first Maxwell GM108M) up to 0x1dff is
        # Maxwell/Pascal/Volta — the 580 legacy branch's territory. Below
        # that (Kepler and older), or an unreadable id, stays "unknown" and
        # gpu-nvidia.nix leaves the machine on the nouveau/modesetting
        # floor: uncertain detection must land safe, never black-screen.
        nvidia_gen="unknown"
        if [[ -n "$nv_dev" ]]; then
          if (( nv_dev >= 0x1e00 )); then
            nvidia_gen="turing+"
          elif (( nv_dev >= 0x1340 )); then
            nvidia_gen="pre-turing"
          fi
        fi

        # ── Bluetooth: triangulate, never trust one path ─────────────────
        # Lab row 1 (Acer E5-573) lesson: /sys/class/bluetooth read empty in
        # one dump while rfkill showed hci0 — a USB radio can register late
        # or lose a race with udev. Three legs, any one convicts:
        # the sysfs class, an rfkill bluetooth row, or a USB interface of
        # class e0 (wireless controller — how btusb radios present).
        has_bt=false
        if [[ -n "$(ls -A /sys/class/bluetooth 2>/dev/null)" ]]; then
          has_bt=true
        elif rfkill list bluetooth 2>/dev/null | grep -q .; then
          has_bt=true
        else
          for c in /sys/bus/usb/devices/*/bInterfaceClass; do
            [[ -r "$c" && "$(cat "$c")" == "e0" ]] && { has_bt=true; break; }
          done
        fi

        # ── CPU vendor → microcode ───────────────────────────────────────
        cpu_vendor="unknown"
        case "$(grep -m1 '^vendor_id' /proc/cpuinfo | grep -oE '[A-Za-z]+$' || true)" in
          GenuineIntel) cpu_vendor="intel" ;;
          AuthenticAMD) cpu_vendor="amd" ;;
        esac

        # ── Chassis: DMI type, battery as the fallback tell ──────────────
        # SMBIOS chassis types: 8-11/14/31/32 are the portable family;
        # 3-7/15/16 the desktop family. Anything else stays unknown unless
        # a battery gives the laptop away.
        chassis="unknown"
        ct=$(tr -d '[:space:]' < /sys/class/dmi/id/chassis_type 2>/dev/null || true)
        case "$ct" in
          8|9|10|11|14|31|32) chassis="laptop" ;;
          3|4|5|6|7|15|16)    chassis="desktop" ;;
        esac
        if [[ "$chassis" == "unknown" ]] \
           && grep -qs '^Battery$' /sys/class/power_supply/*/type; then
          chassis="laptop"
        fi

        # ── VM guest: DMI vendor strings → that hypervisor's tools ──────
        vm_guest="none"
        sv=$(tr -d '\n' < /sys/class/dmi/id/sys_vendor 2>/dev/null || true)
        pn=$(tr -d '\n' < /sys/class/dmi/id/product_name 2>/dev/null || true)
        case "$sv" in
          QEMU*)                    vm_guest="qemu" ;;
          "VMware, Inc."*)          vm_guest="vmware" ;;
          "innotek GmbH"*)          vm_guest="virtualbox" ;;
          "Microsoft Corporation"*) [[ "$pn" == "Virtual Machine" ]] && vm_guest="hyperv" ;;
        esac

        # ── Fingerprint reader: USB vendors that mean fingerprint ───────
        # Validity 138a, Synaptics 06cb, Goodix 27c6 — on USB these
        # vendors are fingerprint hardware in practice. A false positive
        # costs an idle fprintd; nothing works until a finger is enrolled.
        has_fp=false
        for u in /sys/bus/usb/devices/*/idVendor; do
          [[ -r "$u" ]] || continue
          case "$(cat "$u")" in
            138a|06cb|27c6) has_fp=true; break ;;
          esac
        done

        # ── Internal panel DPI: native mode vs EDID physical width ──────
        # eDP only — external monitors are the user's business. EDID byte
        # 21 is the horizontal image size in cm; the first line of `modes`
        # is the native mode. DPI = px * 2.54 / cm. Gate on connector
        # STATUS, not file size: sysfs stats binary attrs (edid) as 0
        # bytes even when they read fine (Slim Pro 9i, 2026-09-04), and a
        # hybrid exposes a second, dead eDP on the dGPU that status
        # correctly rules out.
        panel_dpi=0
        for c in /sys/class/drm/card[0-9]*-eDP-*; do
          [[ "$(cat "$c/status" 2>/dev/null)" == "connected" ]] || continue
          wcm=$(od -An -tu1 -j21 -N1 "$c/edid" 2>/dev/null | tr -d ' ')
          px=$(head -1 "$c/modes" 2>/dev/null | cut -dx -f1)
          if [[ -n "$wcm" && -n "$px" ]] && (( wcm > 0 )); then
            panel_dpi=$(( px * 254 / (wcm * 100) ))
          fi
          break
        done

        # ── Firmware: how this machine boots ────────────────────────────
        # /sys/firmware/efi exists iff the kernel booted UEFI. The medium
        # boots the way the machine's firmware is set, so this is also how
        # the INSTALLED system must boot: uefi → systemd-boot, bios → GRUB.
        # 3 of the 5 lab machines boot BIOS (round 1), so this is not an
        # edge case. Nothing else gates on how we booted, so it is read here.
        firmware="bios"
        [[ -d /sys/firmware/efi ]] && firmware="uefi"

        # ── Broadcom wifi: the driver a stranger cannot guess ───────────
        # Broadcom (PCI vendor 0x14e4) wireless is the wifi that does not
        # just work — brcmfmac wants redistributable firmware and some parts
        # want the unfree broadcom_sta (wl) module. Detect the card so the
        # installed system enables the driver unasked; the Intel-MacBook
        # BCM4360 is exactly this, and it is a north-star target. Wireless
        # PCI class is 0x0280xx; ethernet (0x0200xx) does not count.
        broadcom_wifi=false
        for d in /sys/bus/pci/devices/*; do
          [[ -r "$d/vendor" && -r "$d/class" ]] || continue
          [[ "$(cat "$d/vendor")" == "0x14e4" ]] || continue
          case "$(cat "$d/class")" in 0x0280*) broadcom_wifi=true; break ;; esac
        done

        # ── Ambient light sensor → auto brightness ──────────────────────
        # autobrightness reads an iio `in_illuminance_*`. Three legs,
        # any one convicts (the bluetooth lesson: one path can be late): the
        # iio attribute itself, the sensor hub's ambient-light function
        # (HID usage 0x200041 — present as soon as the hub enumerates, before
        # the iio driver binds), or an ACPI ambient light device (ACPI0008).
        # A false positive costs a daemon that looks for 15 s at login and
        # leaves; a miss costs the feature — so the legs are generous.
        # (Apple's applesmc light sensor is not iio and is not covered.)
        light_sensor=false
        for f in /sys/bus/iio/devices/iio:device*/in_illuminance_raw \
                 /sys/bus/iio/devices/iio:device*/in_illuminance_input \
                 /sys/bus/platform/devices/HID-SENSOR-200041* \
                 /sys/bus/acpi/devices/ACPI0008*; do
          [[ -e "$f" ]] && { light_sensor=true; break; }
        done

        # ── FaceTime HD camera: the webcam a stranger cannot guess ──────
        # The Broadcom 720p FaceTime HD camera (PCI 0x14e4:0x1570, class
        # 0x0480 multimedia) in 2013+ Intel Macs needs the out-of-tree
        # facetimehd module + an ISP firmware blob nixpkgs extracts from
        # Apple's driver. Detect it by exact device id so the installed
        # system enables the camera unasked (quirks/facetimehd.nix). The
        # medium never needs the webcam; the installed system does.
        # PROVEN on the MacBookAir6,2 (2026-09-18): /dev/video0 captures.
        facetimehd=false
        for d in /sys/bus/pci/devices/*; do
          [[ -r "$d/vendor" && -r "$d/device" ]] || continue
          [[ "$(cat "$d/vendor")" == "0x14e4" && "$(cat "$d/device")" == "0x1570" ]] \
            && { facetimehd=true; break; }
        done

        # ── Emit ─────────────────────────────────────────────────────────
        # nvidia-only facts appear only on nvidia machines: a facts file is
        # data a human should be able to read top to bottom, so intel boxes
        # don't carry nvidia noise. PRIME bus ids only when detection saw
        # BOTH GPUs (a hybrid) — a desktop's dGPU drives displays directly.
        # The partner is the Intel card or, with none, the AMD one (the
        # laptops with an AMD processor: until 2026-12-23 they got no bus
        # ids, and the offload leaf the chooser still picked did not
        # evaluate — such a machine could never build its own system).
        gen() {
          cat <<EOF
        # Generated by golem-hw-detect on $(date -u +%Y-%m-%dT%H:%M:%SZ).
        # The target machine's detected hardware — imported by the installer
        # so Standard builds tuned for THIS box. Safe to regenerate.
        { ... }:
        {
          standard.hardware = {
            cpuModel = "$cpu_model";
            cores = $cores;
            threads = $threads;
            ramMB = $ram_mb;
            gpu = "$gpu";
            intelLegacy = $intel_legacy;
            firmware = "$firmware";
        EOF
          if [[ "$gpu" == "nvidia" || "$gpu2" == "nvidia" ]]; then
            echo "    nvidiaGen = \"$nvidia_gen\";"
            if [[ -n "$nv_slot" && -n "$intel_slot" ]]; then
              echo "    nvidiaBusId = \"$nv_slot\";"
              echo "    intelBusId = \"$intel_slot\";"
            elif [[ -n "$nv_slot" && -n "$amd_slot" ]]; then
              echo "    nvidiaBusId = \"$nv_slot\";"
              echo "    amdBusId = \"$amd_slot\";"
            fi
          fi
          if [[ "$gpu2" != "none" ]]; then
            echo "    gpu2 = \"$gpu2\";"
            echo "    gpu2BusAddr = \"$gpu2_bdf\";"
            [[ -n "$gpu2_health" ]] && echo "    gpu2Health = \"$gpu2_health\";"
          fi
          [[ "$vm_guest" != "none" ]] && echo "    vmGuest = \"$vm_guest\";"
          [[ "$has_fp" == true ]] && echo "    fingerprint = true;"
          [[ "$broadcom_wifi" == true ]] && echo "    broadcomWifi = true;"
          [[ "$facetimehd" == true ]] && echo "    hasFacetimeHD = true;"
          [[ "$light_sensor" == true ]] && echo "    lightSensor = true;"
          (( panel_dpi > 0 )) && echo "    panelDpi = $panel_dpi;"
          cat <<EOF
            hasBluetooth = $has_bt;
            cpuVendor = "$cpu_vendor";
            chassis = "$chassis";
          };
        }
        EOF
        }

        if [[ -n "$outdir" ]]; then
          mkdir -p "$outdir"
          gen > "$outdir/golem-hardware.nix"
          echo "wrote $outdir/golem-hardware.nix (ramMB=$ram_mb cores=$cores gpu=$gpu)" >&2
          # The rest of the machine's hardware (filesystems, kernel modules,
          # microcode) is nixos-generate-config's job — the installer folds
          # both files into the flake it builds.
          nixos-generate-config --no-filesystems --dir "$outdir" 2>/dev/null \
            && echo "wrote $outdir/hardware-configuration.nix" >&2 \
            || echo "note: nixos-generate-config skipped (needs root / a target root)" >&2
        else
          gen
        fi
      '';
    })
  ];
}
