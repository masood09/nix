# Pit House VM — Moza's own software, for what Boxflat cannot do (firmware
# updates, a factory reset, Pit House-only features), in a small Windows 10 VM
# that owns the wheel while it runs.
#
# The idea comes from github.com/Par-python/moza-vm (MIT): Pit House has no
# Linux build and does not run under Wine, so a kiosk VM with the Moza USB
# devices passed through is the way. This is not a port of its scripts. It is
# declarative where it can be (libvirt, the two domain definitions, the helper,
# the hotplug and polkit rules), and keeps only the one stateful step, the
# Windows install, in `moza-vm-create`.
#
# Pieces:
#   moza-vm-create <windows10.iso>   once, as root: downloads Moza's offline
#                  Pit House package, builds a setup disc, installs Windows
#                  unattended (30 to 60 minutes) and leaves a kiosk VM.
#   moza-vm.service                  runs the VM and hands it the wheel; stopping
#                  it shuts Windows down gracefully and the wheel returns to
#                  Linux. The Pit House tile (gamectl) starts and stops it.
#   moza-vm-tile                     what the tile runs: start, view, stop.
#
# Nothing here is tested on the host yet: the VM needs a Windows ISO and ixian
# awake. See the checklist in docs/inventory.org.
#
# While the VM runs it owns the wheel, so Linux cannot see it: Boxflat,
# wheel-nav and the sim gesture are blind. /run/moza-vm/active tells sim-wake
# not to end sim mode over that.
{
  config,
  lib,
  pkgs,
  ...
}: let
  gamingUser = config.homelab.desktop.gaming.user;

  vmName = "moza-win";
  # Everything persistent lives on the model disk: the root is a tmpfs, so
  # libvirt's own state does not survive a boot and the VM is defined again
  # from the files below each time.
  dir = "/srv/models/moza-vm";
  spicePort = 5930;
  memoryMiB = 8192;
  vcpus = 6;
  diskGiB = 40;
  width = 1600;
  height = 900;
  # Moza's vendor id. Firmware updates re-enumerate the base under another id
  # on some devices: add its "vendor:product" here if Pit House loses the device
  # mid-update (the README of the project above found that for an STM32 DFU
  # bootloader, 0483:df11, and says it is a guess).
  usbIds = ["346e"];

  # Moza's download center sends its offline package through this page, which
  # holds a short-lived signed link to the zip, so it is read fresh each time.
  pithousePage = "https://ace.gudsen.vip/racing/cdn/indirect/63a5273b-749d-4cc6-9f69-2fc45cecf11f";

  virsh = "virsh -c qemu:///system";

  # The domain. During the install it also has the two discs; afterwards it does
  # not. BIOS and SATA and an e1000e NIC, because Windows has those drivers in
  # the box; QXL is only the display Windows falls back to a basic driver for.
  domainXml = {install}:
    pkgs.writeText "${vmName}${lib.optionalString install "-install"}.xml" ''
      <domain type='kvm'>
        <name>${vmName}</name>
        <!-- Fixed, so the install definition can be replaced by the run one:
             libvirt refuses the same name under a different (random) UUID. -->
        <uuid>3a458258-1bee-4577-a473-8be386cba546</uuid>
        <memory unit='MiB'>${toString memoryMiB}</memory>
        <vcpu placement='static'>${toString vcpus}</vcpu>
        <os>
          <type arch='x86_64' machine='q35'>hvm</type>
        </os>
        <features>
          <acpi/>
          <apic/>
          <!-- Windows' paravirtual interfaces: far less overhead per interrupt,
               timer and lock than the emulated hardware it would use otherwise. -->
          <hyperv mode='custom'>
            <relaxed state='on'/>
            <vapic state='on'/>
            <spinlocks state='on' retries='8191'/>
            <vpindex state='on'/>
            <synic state='on'/>
            <stimer state='on'/>
            <frequencies state='on'/>
            <tlbflush state='on'/>
            <ipi state='on'/>
          </hyperv>
        </features>
        <!-- One socket: Windows 10 Pro uses at most two, so the cores must not
             be presented as separate sockets. -->
        <cpu mode='host-passthrough'>
          <topology sockets='1' dies='1' cores='${toString vcpus}' threads='1'/>
        </cpu>
        <clock offset='localtime'>
          <timer name='hpet' present='no'/>
          <timer name='hypervclock' present='yes'/>
        </clock>
        <on_poweroff>destroy</on_poweroff>
        <on_reboot>restart</on_reboot>
        <on_crash>destroy</on_crash>
        <devices>
          <disk type='file' device='disk'>
            <driver name='qemu' type='qcow2'/>
            <source file='${dir}/disk.qcow2'/>
            <target dev='sda' bus='sata'/>
            <boot order='1'/>
          </disk>
      ${lib.optionalString install ''
        <disk type='file' device='cdrom'>
          <driver name='qemu' type='raw'/>
          <source file='${dir}/windows.iso'/>
          <target dev='sdb' bus='sata'/>
          <readonly/>
          <boot order='2'/>
        </disk>
        <disk type='file' device='cdrom'>
          <driver name='qemu' type='raw'/>
          <source file='${dir}/setup.iso'/>
          <target dev='sdc' bus='sata'/>
          <readonly/>
        </disk>
      ''}
          <controller type='usb' model='qemu-xhci'/>
          <interface type='user'>
            <model type='e1000e'/>
          </interface>
          <graphics type='spice' port='${toString spicePort}' autoport='no'>
            <listen type='address' address='127.0.0.1'/>
          </graphics>
          <video>
            <model type='qxl'/>
          </video>
          <input type='tablet' bus='usb'/>
          <channel type='spicevmc'>
            <target type='virtio' name='com.redhat.spice.0'/>
          </channel>
          <memballoon model='none'/>
        </devices>
      </domain>
    '';

  runXml = domainXml {install = false;};
  installXml = domainXml {install = true;};

  idsArray = lib.concatMapStringsSep " " lib.escapeShellArg usbIds;

  # Root-side control: run the VM for as long as it runs, hand it the wheel.
  moza-vm-ctl = pkgs.writeShellApplication {
    name = "moza-vm-ctl";
    runtimeInputs = [pkgs.coreutils pkgs.gnugrep pkgs.libvirt];
    text = ''
      ids=(${idsArray})
      flag=/run/moza-vm/active

      # virsh prints a blank line on stdout for an unknown domain, so the text
      # is stripped of line breaks before anything compares it.
      state() {
        local s
        s="$(${virsh} domstate ${vmName} 2>/dev/null)" || s=missing
        printf '%s' "$s" | tr -d '\r\n'
      }

      # Every attached or attachable Moza USB device as "bus device".
      moza_devices() {
        local d vid pid want
        for d in /sys/bus/usb/devices/*; do
          [ -r "$d/idVendor" ] || continue
          vid="$(cat "$d/idVendor")"
          pid="$(cat "$d/idProduct")"
          for want in "''${ids[@]}"; do
            if [ "$want" = "$vid" ] || [ "$want" = "$vid:$pid" ]; then
              echo "$((10#$(cat "$d/busnum"))) $((10#$(cat "$d/devnum")))"
            fi
          done
        done
      }

      attach_all() {
        local bus dev n=0
        while read -r bus dev; do
          [ -n "$bus" ] || continue
          if ${virsh} attach-device ${vmName} /dev/stdin --live >/dev/null 2>&1 <<XML
      <hostdev mode='subsystem' type='usb' managed='yes'>
        <source><address bus='$bus' device='$dev'/></source>
      </hostdev>
      XML
          then
            echo "moza-vm: attached USB device $bus/$dev"
            n=$((n + 1))
          fi
        done < <(moza_devices)
        echo "moza-vm: $n device(s) attached"
      }

      graceful_stop() {
        echo "moza-vm: asking Windows to shut down"
        # Asked again every 10 s: Windows ignores the request while it is still
        # booting (a window closed seconds after the tile started), so a single
        # request would leave the VM, and the wheel, stuck for good.
        for i in $(seq 0 119); do
          [ "$(state)" = running ] || { echo "moza-vm: VM is off, the wheel is back on Linux"; return 0; }
          if [ $((i % 10)) -eq 0 ]; then
            ${virsh} shutdown ${vmName} >/dev/null 2>&1 || true
          fi
          sleep 1
        done
        echo "moza-vm: Windows did not shut down within 120 s; leaving the VM running (a forced stop could break a firmware update)" >&2
        return 1
      }

      case "''${1:-}" in
        run)
          case "$(state)" in
            "shut off") ;;
            running) echo "moza-vm: already running" >&2; exit 1 ;;
            *) echo "moza-vm: the VM is not defined; run moza-vm-create first" >&2; exit 1 ;;
          esac
          trap 'graceful_stop; exit 0' TERM INT
          ${virsh} start ${vmName} >/dev/null
          attach_all
          install -d /run/moza-vm
          : >"$flag"
          # Only while Windows runs; when Pit House closes the kiosk powers the
          # VM off and this ends, which ends the service.
          while [ "$(state)" = running ]; do
            sleep 2 &
            wait $!
          done
          echo "moza-vm: VM stopped"
          ;;
        attach)
          # The udev rule's hook: a Moza device (re)appeared. Only while the VM runs.
          [ -e "$flag" ] && [ "$(state)" = running ] || exit 0
          attach_all
          ;;
        status)
          echo "VM: $(state)"
          [ -e "$flag" ] && echo "wheel: with the VM" || echo "wheel: with Linux"
          ;;
        *)
          echo "usage: moza-vm-ctl run|attach|status" >&2
          exit 2
          ;;
      esac
    '';
  };

  # Once, as root: Moza's package, a setup disc, an unattended Windows install.
  moza-vm-create = pkgs.writeShellApplication {
    name = "moza-vm-create";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.libvirt
      pkgs.qemu_kvm
      pkgs.unzip
      pkgs.xorriso
    ];
    text = ''
      usage() {
        echo "usage: moza-vm-create /path/to/windows10.iso [/path/to/pithouse.zip]" >&2
        echo "  The ISO is Microsoft's multi-edition Windows 10 (it must offer Windows 10 Pro)." >&2
        exit 2
      }
      log() { echo "moza-vm-create: $*"; }
      die() { echo "moza-vm-create: $*" >&2; exit 1; }

      [ "$(id -u)" = 0 ] || die "run it as root"
      domstate() {
        local s
        s="$(${virsh} domstate ${vmName} 2>/dev/null)" || s=missing
        printf '%s' "$s" | tr -d '\r\n'
      }

      [ "$#" -ge 1 ] && [ "$#" -le 2 ] || usage
      iso="$(readlink -f "$1")"
      zip_arg="''${2:-}"
      [ -f "$iso" ] || die "no such file: $iso"
      ${virsh} list >/dev/null 2>&1 || die "libvirt is not reachable (is libvirtd running?)"
      case "$(domstate)" in
        missing) ;;
        "shut off")
          if [ -e ${dir}/disk.qcow2 ]; then
            die "the VM already exists; delete ${dir}/disk.qcow2 first to start over"
          fi
          ;;
        *) die "the VM is running or in an odd state" ;;
      esac

      mkdir -p ${dir}/cache
      work="$(mktemp -d)"
      trap 'rm -rf "$work"' EXIT

      # 1. Windows' language. The answer file has to name the disc's language or
      #    Setup stops to ask. The first one in lang.ini's list is the default.
      lang=en-US
      if xorriso -osirrox on -indev "$iso" -extract /sources/lang.ini "$work/lang.ini" >/dev/null 2>&1; then
        found="$(awk '/^\[Available UI Languages\]/{f=1;next} /^\[/{f=0} f && /=/{gsub(/[ \t\r]/,""); split($0,a,"="); print a[1]; exit}' "$work/lang.ini")"
        [ -z "$found" ] || lang="$found"
      fi
      log "Windows language: $lang"

      # 2. Moza's offline Pit House package.
      # The list is read into a variable first: grep -q quits at its first match,
      # which kills unzip with a broken pipe, and under pipefail that reads as
      # "not found".
      check_zip() {
        local list
        list="$(unzip -Z1 "$1" 2>/dev/null)" || return 1
        grep -qxF 'MOZA Pit House/bin/MOZA Pit House.exe' <<<"$list"
      }
      zip=${dir}/cache/pithouse.zip
      if [ -n "$zip_arg" ]; then
        zip="$(readlink -f "$zip_arg")"
        check_zip "$zip" || die "$zip is not the Pit House offline package"
      elif [ -f "$zip" ] && check_zip "$zip"; then
        log "using the cached Pit House package: $zip"
      else
        log "asking Moza's download page for the current Pit House package"
        page="$(curl -fsSL --max-time 60 ${lib.escapeShellArg pithousePage})" || die "could not read Moza's download page"
        url="$(printf '%s' "$page" | grep -oE "https://cdn\.gudsen\.vip/[^\"' <>)]+\.zip[^\"' <>)]*" | head -n 1 | sed 's/&amp;/\&/g')" || true
        [ -n "$url" ] || die "no download link on Moza's page. Download the Pit House offline
        installer zip from https://mozaracing.com/pages/download-center yourself and pass it
        as the second argument."
        log "downloading ''${url%%\?*}"
        curl -fL --max-time 3600 --silent --show-error -o "$zip.part" "$url" || die "download failed"
        check_zip "$zip.part" || die "the download is not the Pit House package"
        mv "$zip.part" "$zip"
        # Moza publishes no checksum for it, so all there is to record is this one.
        log "downloaded $(du -h "$zip" | cut -f1), sha256 $(sha256sum "$zip" | cut -d' ' -f1)"
      fi

      # 3. The setup disc: the answer file, the two scripts and the package.
      log "building the setup disc"
      sed -e "s/@LANG@/$lang/g" -e "s/@WIDTH@/${toString width}/g" -e "s/@HEIGHT@/${toString height}/g" \
        ${./moza-vm/autounattend.xml.in} >"$work/autounattend.xml"
      xorriso -as mkisofs -quiet -J -joliet-long -R -V MOZA_SETUP -o ${dir}/setup.iso -graft-points \
        "autounattend.xml=$work/autounattend.xml" \
        "setup.ps1=${./moza-vm/setup.ps1}" \
        "kiosk.ps1=${./moza-vm/kiosk.ps1}" \
        "pithouse.zip=$zip"
      ln -sf "$iso" ${dir}/windows.iso
      qemu-img create -q -f qcow2 ${dir}/disk.qcow2 ${toString diskGiB}G

      # 4. Install. The VM powers itself off when setup.ps1 is done.
      log "defining and starting the VM; nothing to click, 30 to 60 minutes"
      ${virsh} define ${installXml} >/dev/null
      ${virsh} start ${vmName} >/dev/null
      start=$SECONDS
      while [ "$(domstate)" = running ]; do
        if [ $((SECONDS - start)) -gt 10800 ]; then
          die "still not finished after 3 hours; look at ${dir}/progress.png and C:\\MOZA\\setup.log in the VM"
        fi
        # A picture of the VM's screen, to look at without a viewer.
        ${virsh} screenshot ${vmName} ${dir}/progress.png >/dev/null 2>&1 || true
        sleep 30
      done
      log "the VM is off after $(((SECONDS - start) / 60)) minutes"

      # 5. From now on without the install discs.
      ${virsh} define ${runXml} >/dev/null
      rm -f ${dir}/windows.iso ${dir}/setup.iso
      log "done. If Windows never got as far as the kiosk, ${dir}/progress.png shows where it stopped."
    '';
  };

  # What the Gaming Mode tile runs, as the console user, inside Steam's sandbox:
  # start the VM through systemd (polkit allows exactly that unit), show it, and
  # shut it down when the window closes.
  moza-vm-tile = pkgs.writeShellApplication {
    name = "moza-vm-tile";
    runtimeInputs = [pkgs.coreutils pkgs.systemd pkgs.virt-viewer];
    text = ''
      systemctl start --no-block moza-vm.service
      # Wait for the VM's display to listen.
      for _ in $(seq 1 60); do
        if (exec 3<>/dev/tcp/127.0.0.1/${toString spicePort}) 2>/dev/null; then
          break
        fi
        sleep 1
      done
      remote-viewer spice://127.0.0.1:${toString spicePort} || true
      # The window closed: shut Windows down gracefully (a no-op if the kiosk
      # already powered it off) so the wheel comes back to Linux.
      systemctl stop moza-vm.service || true
    '';
  };
in {
  config = {
    virtualisation = {
      libvirtd = {
        enable = true;
        # The VM is started by its own service, never at boot.
        onBoot = "ignore";
        onShutdown = "shutdown";
        qemu = {
          package = pkgs.qemu_kvm;
          swtpm = {
            enable = false;
          };
        };
      };
    };

    environment = {
      systemPackages = [
        moza-vm-create
        moza-vm-ctl
        moza-vm-tile
        pkgs.virt-viewer
      ];
    };

    systemd = {
      services = {
        # libvirt forgets its definitions with the root filesystem, so the VM is
        # defined again at boot, once the model disk is there and the install
        # has produced a disk. Not while an install is running.
        moza-vm-define = {
          description = "Define the Pit House VM";
          wantedBy = ["multi-user.target"];
          after = ["libvirtd.service"];
          requires = ["libvirtd.service"];
          unitConfig = {
            RequiresMountsFor = "/srv/models";
            ConditionPathExists = "${dir}/disk.qcow2";
          };
          # Restarted by a deploy so a changed definition (size, devices) is stored
          # without a reboot. Defining an existing VM only updates what it boots
          # with next time, so this is safe while the VM is running.
          path = [pkgs.libvirt];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # An install in progress (the discs still there) keeps its own definition.
            ExecCondition = "${pkgs.bash}/bin/bash -c '! test -e ${dir}/setup.iso'";
            ExecStart = "${pkgs.libvirt}/bin/virsh -c qemu:///system define ${runXml}";
          };
        };

        # Runs for as long as the VM does. Starting it hands the VM the wheel;
        # stopping it (the tile does, when the window closes) shuts Windows down.
        moza-vm = {
          description = "Pit House VM (owns the Moza wheel while it runs)";
          after = ["libvirtd.service" "moza-vm-define.service"];
          requires = ["libvirtd.service"];
          unitConfig = {
            RequiresMountsFor = "/srv/models";
          };
          # A deploy must not shut a firmware update down.
          restartIfChanged = false;
          stopIfChanged = false;
          serviceConfig = {
            ExecStart = "${lib.getExe moza-vm-ctl} run";
            Restart = "no";
            TimeoutStopSec = 150;
            RuntimeDirectory = "moza-vm";
            RuntimeDirectoryMode = "0755";
          };
        };

        # Started by udev when a Moza device (re)appears: while the VM runs, give
        # it the device. A firmware update makes the base come back as a new one.
        moza-vm-attach = {
          description = "Hand a (re)connected Moza device to the Pit House VM";
          after = ["libvirtd.service"];
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe moza-vm-ctl} attach";
          };
        };
      };
    };

    services = {
      udev = {
        extraRules =
          lib.concatMapStringsSep "\n" (id: let
            parts = lib.splitString ":" id;
            vid = lib.elemAt parts 0;
            pid =
              if lib.length parts > 1
              then lib.elemAt parts 1
              else null;
          in ''
            ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${vid}"${lib.optionalString (pid != null) '', ATTR{idProduct}=="${pid}"''}, TAG+="systemd", ENV{SYSTEMD_WANTS}+="moza-vm-attach.service"
          '')
          usbIds;
      };
    };

    security = {
      polkit = {
        extraConfig = ''
          // ixian: the console account may start and stop the Pit House VM,
          // and nothing else of libvirt's. See machines/ixian/_moza-vm.nix.
          polkit.addRule(function (action, subject) {
            if (action.id == "org.freedesktop.systemd1.manage-units" &&
                subject.user == ${builtins.toJSON gamingUser} &&
                action.lookup("unit") == "moza-vm.service" &&
                ["start", "stop"].indexOf(action.lookup("verb")) >= 0) {
              return polkit.Result.YES;
            }
          });
        '';
      };
    };
  };
}
