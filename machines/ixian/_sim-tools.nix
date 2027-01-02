# Sim tools — Windows programs that go with a sim session, run in Wine on a
# hidden screen: Crew Chief (spotter, race engineer), SimHub (telemetry), Pit
# House (Moza settings only) and ACC Results Companion (session history). The
# operator's view, with the settings that live outside Nix and what to do when
# something breaks, is "Sim tools (ixian)" in docs/inventory.org.
#
# The linux-simracing-utils installer (github.com/srounce/linux-simracing-utils)
# gives them one Wine environment, plus Winecarte, which bridges ACC's shared
# memory out of Steam's Proton prefix into it. What this module adds:
#
#   * One lifecycle. Sim mode starts: the remote screen, Wine and every program
#     start. Sim mode ends: all of it stops. Each is a unit hanging off the Steam
#     session (gamescope-session.target) that runs only while the mode is sim, so
#     console mode and inference mode never see any of it.
#   * Shared units, written once: the hidden screen (Xvnc at 1920x1080, VNC on
#     localhost only, never on Gamescope's display), a window manager (Openbox)
#     and a taskbar (tint2, with a button for each tool on demand), the
#     Wine server with Wine's own services, and winehub (the bridge to ACC).
#     Each program is
#     a client of that one server in a unit of its own, generated from the
#     table of tools below, so stopping or crashing one leaves the rest alone.
#     Every program restarts whenever it exits: after a crash, and after its own
#     "Save profile and restart".
#   * Pinned: the installer commit (fetched by Nix, with a content hash), the
#     Wine and Winecarte tags, and any download a tool needs that has no
#     version (a kept copy whose checksum is checked), and an MSI from a site
#     that needs a login (a kept copy the user places in the cache). Nothing
#     updates by itself, with two exceptions: SimHub's module downloads GitHub's
#     newest release when it installs (its .NET runtimes come from Microsoft
#     through winetricks), and Pit House comes from the vendor's page and
#     repositories and then updates itself, so what they are is whatever was
#     current on the day. Reinstalling is how SimHub updates; tech-debt.md has
#     the entry.
#
# A program's own settings (Crew Chief's game, voices, mute button and 2 GB sound
# pack) are state in the Wine environment under the gaming user's home, set once
# over VNC. They are not in Nix and survive rebuilds.
#
# To add a program: one entry in `tools` (the upstream module id, or an msi; the
# .exe; and a pinned download if it needs one), then sudo simtoolsctl install. The install
# is run by hand, never by a deploy or at boot. simtoolsctl also starts, stops
# and reads the units of the console user's session, which has no SSH of its own.
# To reach the screen from a laptop: simtoolsctl vnc prints the two commands.
#
# Two more things sit here because the programs need them. Crew Chief looks for
# ACC's broadcasting.json under its own Wine's Documents, so the install links
# that folder to ACC's. Pit House reaches the base through the prefix's COM port
# (/dev/ttyACM0), which a udev rule below opens to the user logged in at the
# seat.
#
# Three upstream gaps the install unit covers (see docs/agents/tech-debt.md):
#   * winetricks must be on the PATH (the installer exits without it).
#   * The installer patches the ELF interpreter of Wine's bin/ only; the loader
#     in lib/wine/x86_64-unix/ still points at /lib64, which NixOS does not
#     have, so the first prefix start fails with "Could not start dynamically
#     linked executable". It is patched once, with the interpreter bin/wine got.
#   * The installer turns Wine's evdev and SDL input backends off and leaves
#     hidraw on, which the console user may not open for the Moza base (it has
#     no uaccess rule, and opening it system-wide could change how ACC sees the
#     wheel). Programs then list no controller. The prefix is switched to evdev
#     (DisableInput 0, DisableHidraw 1) after every installer run, because each
#     run sets its own values again.
#
# ACC's side is one file, broadcasting.json, which ships with the port at 0.
# sudo simtoolsctl acc-setup (ACC closed; --check only looks) sets port 9000
# and the default password, editing just those two values as text so ACC's
# UTF-16 encoding and layout stay as it wrote them, and keeping the first
# original as broadcasting.json.before-crewchief. Crew Chief already aims at
# 127.0.0.1:9000. ACC binds its UDP listener on every interface, so the firewall
# is what keeps port 9000 local; an assertion below fails the build if it is
# ever opened, and simtoolsctl acc-ports shows the listener while ACC runs.
{
  config,
  lib,
  pkgs,
  ...
}: let
  gamingUser = config.homelab.desktop.gaming.user;
  home = "/home/${gamingUser}";
  dir = "${home}/sim-tools";
  cache = "${home}/.cache/sim-tools";

  # Hand-maintained pins. To update one, read the upstream change, change the
  # value here, and run simtoolsctl install again with ACC closed.
  pins = {
    installer = {
      rev = "16564e4d1b1f33162194c62fc13f40c698c9a750";
      hash = "sha256-SOXYsmOk7ANmk/R+RzJQqD2iw0DVcjoxq2ogHjh99eo=";
    };
    # Wine is sangria, srounce/wine; Winecarte is srounce/winecarte. Both are
    # fetched by the installer from GitHub releases by tag, without a checksum.
    wine = "sangria-11.19-pre3";
    winecarte = "v0.6.2";
  };

  # The programs. The key names the unit (sim-tools-<key>).
  #   module    the linux-simracing-utils module that installs it; left out for
  #             a program with an msi instead
  #   exe       its Windows path
  #   msi       optional, instead of a module: an MSI kept in the tools' cache
  #             (the user puts it there: its site needs a login, so Nix cannot
  #             fetch it). The install checks its checksum and runs it silently
  #             when the program's file is missing.
  #   autostart optional, default true. false: not started with sim mode and not
  #             restarted when it exits; a button in the taskbar starts it (left
  #             click) and stops it (right click), or simtoolsctl start <key>
  #   label     optional: the name on that button, default the key
  #   download  optional: a file the module looks for in the install folder, for
  #             a program whose download has no version. A copy is kept and its
  #             checksum enforced; a different file from the site is refused.
  tools = {
    crewchief = {
      module = "crewchief";
      exe = ''C:\CrewChiefV4\CrewChiefV4.exe'';
      download = {
        file = "CrewChiefV4.msi";
        cacheFile = "CrewChiefV4-4.19.6.4.msi";
        version = "4.19.6.4";
        sha256 = "c0c1f71a790a5c75537d930b313f1d69c287ef5e264a9e2c198417e57f36a642";
        url = "https://thecrewchief.org/downloads/CrewChiefV4.msi";
        referer = "https://thecrewchief.org";
      };
    };

    # No pinned download: the module fetches the latest GitHub release itself.
    # Its install adds .NET 4.8, Core 3.1 and 8 to the prefix (slow, several GB).
    simhub = {
      module = "simhub";
      exe = ''C:\Program Files (x86)\SimHub\SimHubWPF.exe'';
    };

    # ACC Results Companion (BoHo): records ACC's sessions and shows results and
    # statistics. Its MSI is from a login-gated site, so it is a kept copy (1.24.27,
    # installed to Program Files\BoHo). It reads ACC's Results and Config folders
    # through the Documents link made above, and its window is a .NET form with a
    # bundled Chromium for some pages.
    arc = {
      exe = ''C:\Program Files\BoHo\ACC Results Companion\ACCResults.exe'';
      msi = {
        file = "ACCResults-1.24.27.msi";
        version = "1.24.27";
        sha256 = "bd1c2834b9d9413c6b0d857196b9b5955365786ecdae9cf59ac607e41cdb0feb";
      };
    };

    # On demand, for settings only. While Pit House ran, the base dropped off USB
    # and came back within seconds, over and over (six times in one morning, none
    # in the hours it was stopped), which ended a sim session once when it stayed
    # away past 30 s; its cause is not known (tech-debt.md). So it starts with a
    # click on the taskbar, and closing it ends it. Pit House installs from the vendor's own repositories and
    # updates itself when it starts, so it is not pinned either. It reaches the
    # base through the prefix's COM port (com3 is /dev/ttyACM0), which the udev
    # rule below opens to the console user. Not for firmware: an update restarts
    # the base under another USB id, and a failed one bricked it once, so do
    # firmware updates from Windows on another machine.
    pithouse = {
      module = "pithouse";
      autostart = false;
      label = "Pit House";
      exe = ''C:\Program Files (x86)\MOZA Pit House\MOZA Pit House.exe'';
    };
  };
  toolNames = lib.attrNames tools;
  autoStart = name: tools.${name}.autostart or true;
  # Started with sim mode and again whenever they exit; the others wait for a click.
  autoToolNames = lib.filter autoStart toolNames;
  onDemandNames = lib.filter (n: !(autoStart n)) toolNames;
  modules = lib.concatMapStringsSep "," (t: t.module) (lib.filter (t: t ? module) (lib.attrValues tools));

  installerSource = pkgs.fetchFromGitHub {
    owner = "srounce";
    repo = "linux-simracing-utils";
    inherit (pins.installer) rev hash;
  };

  # The screen. Display 77 is far from Gamescope's (:0, :1); VNC is 5900 plus
  # the display number, on localhost only. The installer gets a separate display
  # so it never collides with a running session.
  # Larger than the programs' windows on purpose. Wine treats a window that
  # covers the whole screen as a fullscreen game: it grabs the pointer and
  # follows it by relative motion, which drifts against a VNC screen's absolute
  # pointer (hover and clicks landed in the wrong place at 1280x800, where
  # SimHub's window was exactly the screen's size). Keep it above what the
  # programs ask for; the laptop viewer scrolls if its own screen is smaller.
  screenSize = "1920x1080";

  display = 77;
  installDisplay = 78;
  vncPort = 5900 + display;

  # Steam runs a game under a process named exactly reaper, with the app id in
  # its arguments. The scripts match that name, not a substring of any command
  # line, which a shell that merely mentions the id would also satisfy. ACC's
  # broadcasting API listens on the UDP port.
  accAppId = "805550";
  accUdpPort = 9000;

  # SimHub's web dashboards, for a phone or tablet on the LAN. The number is
  # SimHub's own default (its SimHubWebPort setting), held in the Registry. The
  # program listens on every interface, so the firewall decides who reaches it:
  # the LAN interface opens it, and nothing listens while sim mode is off
  # because SimHub starts and stops with the mode.
  simhubPort = (import ../../lib/registry.nix).identities.simhub.ports.dashboard.number;
  lanInterface = "enp5s0";

  # ACC's own Proton prefix, not the tools': ACC reads broadcasting.json from
  # here at start.
  accDocsDir = "${home}/.local/share/Steam/steamapps/compatdata/${accAppId}/pfx/drive_c/users/steamuser/Documents/Assetto Corsa Competizione";
  accConfigDir = "${accDocsDir}/Config";

  sessionTarget = "gamescope-session.target";

  # Written at the end of a successful install; nothing runs before it exists.
  installed = "${dir}/.pins";

  # Start only in sim mode, so console mode never sees any of it.
  simOnly = pkgs.writeShellScript "sim-tools-sim-only" ''
    [ "$(cat /run/console-mode/mode 2>/dev/null)" = sim ]
  '';

  # The panel's config: a bar along the top of the hidden screen that lists the
  # programs' windows, so a minimized one is a click away (the screen has no
  # desktop, and Openbox alone has no taskbar). A click on a task minimizes it if
  # it is in front, and restores it otherwise. Right- and middle-click on a task
  # do nothing, so a stray click cannot close a program. No clock or tray. One
  # text button for each tool on demand, before the tasks: left-click starts it,
  # right-click stops it (text, because the screen has no icon theme).
  tint2rc = pkgs.writeText "sim-tools-tint2rc" ''
    # Background 1: the bar
    rounded = 0
    border_width = 0
    background_color = #1e1e1e 100
    border_color = #000000 0

    # Background 2: a task
    rounded = 2
    border_width = 1
    background_color = #333333 100
    border_color = #555555 100

    # Background 3: the active task
    rounded = 2
    border_width = 1
    background_color = #2d6a9f 100
    border_color = #7fb2e5 100

    # Background 4: a minimized task
    rounded = 2
    border_width = 1
    background_color = #1a1a1a 100
    border_color = #3c3c3c 100

    # Background 5: a button
    rounded = 2
    border_width = 1
    background_color = #3b3b3b 100
    border_color = #888888 100

    panel_items = ${lib.concatStrings (map (_: "P") onDemandNames)}TS
    panel_size = 100% 30
    panel_margin = 0 0
    panel_padding = 4 3 4
    panel_background_id = 1
    panel_position = top center horizontal
    panel_layer = top
    strut_policy = follow_size
    autohide = 0

    # The tray: SimHub hides its main window there when closed or minimized,
    # and without a tray nothing on the screen brings it back.
    systray_padding = 4 2 4
    systray_background_id = 0
    systray_sort = ascending
    systray_icon_size = 24

    taskbar_mode = single_desktop
    taskbar_padding = 0 0 4
    taskbar_background_id = 0
    taskbar_active_background_id = 0

    task_icon = 0
    task_text = 1
    task_centered = 1
    task_maximum_size = 260 24
    task_padding = 8 3 8
    task_font = Sans 9
    task_font_color = #dddddd 100
    task_active_font_color = #ffffff 100
    task_iconified_font_color = #8a8a8a 100
    task_background_id = 2
    task_active_background_id = 3
    task_iconified_background_id = 4

    mouse_left = toggle_iconify
    mouse_middle = none
    mouse_right = none
    mouse_scroll_up = none
    mouse_scroll_down = none
    ${lib.concatMapStrings (n: ''

        button = new
        button_text = ${tools.${n}.label or n}
        button_tooltip = Start ${tools.${n}.label or n} (right-click stops it)
        button_lclick_command = ${pkgs.systemd}/bin/systemctl --user start sim-tools-${n}.service
        button_rclick_command = ${pkgs.systemd}/bin/systemctl --user stop sim-tools-${n}.service
        button_font = Sans 9
        button_font_color = #dddddd 100
        button_padding = 10 3 10
        button_background_id = 5
        button_centered = 1
      '')
      onDemandNames}
  '';

  waitForDisplay = pkgs.writeShellScript "sim-tools-wait-display" ''
    for _ in $(seq 1 100); do
      [ -S /tmp/.X11-unix/X${toString display} ] && exit 0
      sleep 0.2
    done
    echo "the display :${toString display} did not come up" >&2
    exit 1
  '';

  # What a Wine client needs around it. The wrappers in the install folder's
  # bin/ set Wine's library path themselves.
  winePath = [
    pkgs.bash
    pkgs.coreutils
    pkgs.findutils
    pkgs.gawk
    pkgs.gnugrep
    pkgs.gnused
    pkgs.procps
  ];
  wineEnv = {
    DISPLAY = ":${toString display}";
    WINEPREFIX = "${dir}/pfx";
    WINEDEBUG = "-all";
  };

  # A program's path uses backslashes, which a unit's ExecStart would read as
  # escapes; a script keeps them literal.
  runTool = name: t:
    pkgs.writeShellScript "sim-tools-run-${name}" ''
      exec ${dir}/bin/wine '${t.exe}'
    '';

  # winehub looks Steam's runtime up itself; it needs Wine's bin/ first on PATH
  # to start its Wine side.
  runWinehub = pkgs.writeShellScript "sim-tools-winehub" ''
    export PATH="${dir}/bin:$PATH"
    export WINECARTE_WINE2LINUX_EXE=${dir}/bin/wine2linux.exe
    exec ${dir}/bin/winehub
  '';

  # One pinned download: kept, checksum enforced, copied where the module looks.
  downloadStep = t: let
    d = t.download;
  in ''
    stage_download ${lib.escapeShellArg d.file} ${lib.escapeShellArg d.cacheFile} ${lib.escapeShellArg d.version} ${d.sha256} ${lib.escapeShellArg d.url} ${lib.escapeShellArg d.referer}
  '';
  msiTools = lib.filter (t: t ? msi) (lib.attrValues tools);
  msiSteps =
    lib.concatMapStrings (t: ''
      install_msi ${lib.escapeShellArg t.msi.file} ${lib.escapeShellArg t.msi.version} ${t.msi.sha256} ${lib.escapeShellArg (exeFile t)}
    '')
    msiTools;
  msiStamps = lib.concatMapStrings (t: "msi ${t.msi.file} ${t.msi.version} sha256 ${t.msi.sha256}\n") msiTools;
  downloadSteps = lib.concatMapStrings downloadStep (lib.filter (t: t ? download) (lib.attrValues tools));
  downloadStamps = lib.concatMapStrings (t: "download ${t.download.file} ${t.download.version} sha256 ${t.download.sha256}\n") (lib.filter (t: t ? download) (lib.attrValues tools));

  simToolsInstall = pkgs.writeShellApplication {
    name = "sim-tools-install";
    runtimeInputs = [
      config.nix.package
      pkgs.bash
      pkgs.cabextract
      pkgs.coreutils
      pkgs.curl
      pkgs.diffutils
      pkgs.findutils
      pkgs.gawk
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gnutar
      pkgs.gzip
      pkgs.p7zip
      pkgs.patchelf
      pkgs.procps
      pkgs.tigervnc
      pkgs.unzip
      pkgs.winetricks
      pkgs.xz
    ];
    text = ''
      dir=${dir}
      cache=${cache}
      log() { printf 'sim-tools-install: %s\n' "$*"; }

      if pgrep -a -x reaper | grep -q 'AppId=${accAppId}'; then
        log "ACC is running; close it first. The install is heavy on CPU and disk."
        exit 1
      fi
      if pgrep -u "$(id -u)" -x wineserver >/dev/null; then
        log "the sim tools are running; stop them first (sudo simtoolsctl stop, or simtoolsctl install, which does)"
        exit 1
      fi

      # A download with no version: a kept copy whose checksum is pinned. A
      # different file from the site is refused, not installed.
      install -d -m 0700 "$cache"
      stage_download() {
        local file="$1" kept="$cache/$2" version="$3" want="$4" url="$5" referer="$6" have
        if [ ! -e "$kept" ]; then
          log "downloading $file $version"
          curl -fsSL --retry 3 -H "Referer: $referer" -o "$kept.part" "$url"
          have="$(sha256sum "$kept.part" | cut -d' ' -f1)"
          if [ "$have" != "$want" ]; then
            rm -f "$kept.part"
            log "$url now serves a different file (sha256 $have), not the pinned $version. Not installing it."
            log "Look at what changed, then update its pin in machines/ixian/_sim-tools.nix."
            exit 1
          fi
          chmod 444 "$kept.part"
          mv "$kept.part" "$kept"
        fi
        have="$(sha256sum "$kept" | cut -d' ' -f1)"
        if [ "$have" != "$want" ]; then
          log "the kept copy $kept has checksum $have, not the pinned $want; remove it to download again"
          exit 1
        fi
        # -f: the copy an earlier install left is read-only, like the kept one.
        cp -f "$kept" "$dir/$file"
      }

      # The installer's own files come from the pinned commit; everything the
      # installer creates (bin, var, pfx, log) stays where it is.
      install -d -m 0755 "$dir"
      for f in install.sh LICENSE README.md lib modules; do
        rm -rf "''${dir:?}/$f"
        cp -r --no-preserve=mode,ownership "${installerSource}/$f" "$dir/$f"
      done
      chmod -R u+w "$dir/lib" "$dir/modules"
      chmod +x "$dir/install.sh"
      ${downloadSteps}
      # wine's loader, see the header.
      patch_loader() {
        local good target
        good="$(patchelf --print-interpreter "$dir/var/wine/bin/wine" 2>/dev/null)" || return 1
        target="$dir/var/wine/lib/wine/x86_64-unix/wine"
        [ -f "$target" ] || return 1
        if [ "$(patchelf --print-interpreter "$target")" != "$good" ]; then
          patchelf --set-interpreter "$good" "$target"
          log "patched the Wine loader to $good"
        fi
      }

      # A screen of its own for the installer's wineboot and .NET setups.
      Xvnc :${toString installDisplay} -localhost -nolisten tcp -SecurityTypes None -geometry 1280x800 -depth 24 >/dev/null 2>&1 &
      xvnc=$!
      trap 'kill "$xvnc" 2>/dev/null || true' EXIT
      for _ in $(seq 1 50); do
        [ -S /tmp/.X11-unix/X${toString installDisplay} ] && break
        sleep 0.2
      done
      export DISPLAY=:${toString installDisplay}
      uid="$(id -u)"
      export XDG_RUNTIME_DIR="/run/user/$uid"

      export LSU_SKIP_UPDATE=1
      export LSU_REPO=srounce/linux-simracing-utils
      export LSU_BRANCH=${pins.installer.rev}
      export UNATTENDED=1
      export LSU_WINE_CHANNEL=prerelease
      export LSU_WINE_VERSION=${pins.wine}
      export LSU_WINECARTE_VERSION=${pins.winecarte}

      run_installer() { (cd "$dir" && bash install.sh --modules ${modules}); }

      patch_loader || true
      if ! run_installer; then
        log "the installer stopped; patching the Wine loader if it needs it, and trying once more"
        patch_loader || { log "no Wine to patch, giving up"; exit 1; }
        run_installer
      fi
      patch_loader

      # Each installer run sets its own input values; these are ours.
      export WINEPREFIX="$dir/pfx"
      export WINEDEBUG=-all
      export PATH="$dir/bin:$PATH"
      bus='HKLM\System\CurrentControlSet\Services\winebus'
      wine reg add "$bus" /v DisableInput /t REG_DWORD /d 0 /f
      wine reg add "$bus" /v DisableHidraw /t REG_DWORD /d 1 /f
      # A program that comes as an MSI the user placed in the cache. A missing or
      # wrong file is reported and skipped, so it cannot block the other tools.
      install_msi() {
        local file="$1" version="$2" want="$3" exe="$4" kept="$cache/$1" have
        if [ -f "$exe" ]; then return 0; fi
        if [ ! -f "$kept" ]; then
          log "$file is not in $cache: download it (the site needs a login), put it there and install again"
          return 0
        fi
        have="$(sha256sum "$kept" | cut -d' ' -f1)"
        if [ "$have" != "$want" ]; then
          log "$kept has checksum $have, not the pinned $want; not installing it"
          return 0
        fi
        log "installing $file ($version)"
        wine msiexec /i "$(printf 'Z:%s' "$kept" | sed 's|/|\\|g')" /qn || log "the installer for $file failed"
      }
      ${msiSteps}

      # Crew Chief looks for ACC's broadcasting.json in its own Wine's Documents
      # and, not finding it, refuses to start with "needs to be updated and the
      # game restarted". The file is in ACC's own prefix (sim-tools-acc-setup
      # sets it), so the folder is linked rather than copied: one file, and
      # nothing for Crew Chief to rewrite. A dangling link is fine until ACC
      # has run once.
      acc_link="$dir/pfx/drive_c/users/$(id -un)/Documents/Assetto Corsa Competizione"
      if [ ! -e "$acc_link" ] && [ ! -L "$acc_link" ]; then
        ln -s ${lib.escapeShellArg accDocsDir} "$acc_link"
        log "linked Crew Chief's Documents to ACC's folder"
      fi

      # SimHub's installer can leave SimHub running, and -w waits for every Wine
      # program to exit, so the wait is capped before the server is stopped.
      timeout 120 wineserver -w || true
      wineserver -k || true

      printf 'installer %s\nwine %s\nwinecarte %s\nmodules %s\n%s' \
        ${pins.installer.rev} ${pins.wine} ${pins.winecarte} ${modules} ${lib.escapeShellArg (downloadStamps + msiStamps)} >"$dir/.pins"
      log "done; the tools run with the next sim mode session"
    '';
  };

  # Turns on ACC's broadcasting API for the tools that read it (Crew Chief's
  # spotter): UDP port 9000, password "asd" (Crew Chief's own default). ACC ships the file with the port
  # at 0. Only those two values change: the file is edited as text, not
  # re-serialised, so its encoding (UTF-16, as ACC writes it), line endings and
  # spelling stay byte for byte what ACC made. The first original is kept.
  accSetup = pkgs.writeShellApplication {
    name = "sim-tools-acc-setup";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.diffutils
      pkgs.glibc.bin
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
      pkgs.procps
    ];
    text = ''
      file="''${BROADCASTING_JSON:-${accConfigDir}/broadcasting.json}"
      want_port=${toString accUdpPort}
      want_pass=asd
      apply=1
      [ "''${1:-}" = "--check" ] && apply=0
      log() { printf 'acc-setup: %s\n' "$*"; }

      if pgrep -a -x reaper | grep -q 'AppId=${accAppId}'; then
        log "ACC is running; close it first (it rewrites this file when it exits)"
        exit 1
      fi
      if [ ! -f "$file" ]; then
        log "no $file: start ACC once so it writes its defaults, then close it"
        exit 1
      fi

      # The encoding ACC used, so it can be written back the same way.
      head2="$(head -c 2 "$file" | od -An -tx1 | tr -d ' \n')"
      bom=0
      case "$head2" in
        fffe) enc=UTF-16LE; bom=1 ;;
        ??00) enc=UTF-16LE ;;
        *) enc=UTF-8 ;;
      esac

      tmp="$(mktemp -d)"
      trap 'rm -rf "$tmp"' EXIT
      iconv -f "$enc" -t UTF-8 "$file" | sed '1s/^\xEF\xBB\xBF//' >"$tmp/old"
      if ! jq -e . "$tmp/old" >/dev/null 2>&1; then
        log "$file is not valid JSON; leaving it alone"
        exit 1
      fi
      for key in updListenerPort connectionPassword; do
        if ! grep -q "\"$key\"" "$tmp/old"; then
          log "the key $key (spelling matters) is not in $file; leaving it alone"
          exit 1
        fi
      done

      have_port="$(jq -r .updListenerPort "$tmp/old")"
      have_pass="$(jq -r .connectionPassword "$tmp/old")"
      if [ "$have_port" = "$want_port" ] && [ "$have_pass" = "$want_pass" ]; then
        log "already set: port $have_port, password \"$have_pass\""
        exit 0
      fi
      log "encoding $enc$([ "$bom" = 1 ] && echo ' with a BOM'); port $have_port -> $want_port, password \"$have_pass\" -> \"$want_pass\""
      if [ "$apply" = 0 ]; then
        log "--check: nothing written"
        exit 0
      fi

      sed -E \
        -e "s/(\"updListenerPort\"[[:space:]]*:[[:space:]]*)[0-9]+/\1$want_port/" \
        -e "s/(\"connectionPassword\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"/\1\"$want_pass\"/" \
        "$tmp/old" >"$tmp/new"
      jq -e . "$tmp/new" >/dev/null
      [ "$(jq -r .updListenerPort "$tmp/new")" = "$want_port" ]
      [ "$(jq -r .connectionPassword "$tmp/new")" = "$want_pass" ]
      [ "$(jq -S 'del(.updListenerPort, .connectionPassword)' "$tmp/old")" = "$(jq -S 'del(.updListenerPort, .connectionPassword)' "$tmp/new")" ] \
        || { log "the edit would change more than the two values; leaving the file alone"; exit 1; }

      if [ "$bom" = 1 ]; then printf '\377\376' >"$tmp/out"; else : >"$tmp/out"; fi
      iconv -f UTF-8 -t "$enc" "$tmp/new" >>"$tmp/out"

      bak="$file.before-crewchief"
      if [ ! -e "$bak" ]; then
        cp -p "$file" "$bak"
        log "kept the original as $bak"
      fi
      # Written in place, so the owner and mode stay as ACC had them.
      cat "$tmp/out" >"$file"

      iconv -f "$enc" -t UTF-8 "$file" | sed '1s/^\xEF\xBB\xBF//' | cmp -s - "$tmp/new" \
        || { log "verification failed; restore $bak"; exit 1; }
      log "done: $file now has port $want_port and password \"$want_pass\""
    '';
  };

  simtoolsctl = pkgs.writeShellApplication {
    name = "simtoolsctl";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.iproute2
      pkgs.nftables
      pkgs.systemd
      pkgs.util-linux
    ];
    text = ''
      user=${gamingUser}
      tools=(${lib.concatMapStringsSep " " (n: "sim-tools-${n}") autoToolNames})
      on_demand=(${lib.concatMapStringsSep " " (n: "sim-tools-${n}") onDemandNames})
      shared=(sim-tools-display sim-tools-wm sim-tools-panel sim-tools-wine sim-tools-winehub)
      ctl() { systemctl --user --machine="$user@.host" "$@"; }

      [ "$(id -u)" = 0 ] || { echo "simtoolsctl: run it with sudo" >&2; exit 1; }

      # A tool name as the units know it.
      units_for() {
        local u=()
        for t in "$@"; do u+=("sim-tools-$t"); done
        printf '%s\n' "''${u[@]}"
      }

      case "''${1:-}" in
        install)
          # The installer ends by stopping Wine, so the tools go first.
          ctl stop sim-tools-display 2>/dev/null || true
          echo "installing; follow it with: journalctl -fu sim-tools-install"
          systemctl start sim-tools-install.service
          # Back up again if a sim session is on; a no-op outside sim mode.
          ctl start "''${tools[@]}" || true
          ;;
        status)
          ctl status --no-pager "''${shared[@]}" "''${tools[@]}" "''${on_demand[@]}" || true
          ;;
        start|stop|restart)
          verb="$1"
          shift
          if [ "$#" -gt 0 ]; then
            mapfile -t units < <(units_for "$@")
          elif [ "$verb" = start ]; then
            units=("''${tools[@]}")
          else
            # Everything else depends on the screen, so it goes and comes back
            # with it.
            units=(sim-tools-display)
          fi
          ctl "$verb" "''${units[@]}"
          ;;
        logs)
          journalctl --no-pager -n "''${2:-80}" _UID="$(id -u "$user")" \
            ${lib.concatMapStringsSep " + " (u: "_SYSTEMD_USER_UNIT=${u}.service") (["sim-tools-display" "sim-tools-wm" "sim-tools-panel" "sim-tools-wine" "sim-tools-winehub"] ++ map (n: "sim-tools-${n}") toolNames)}
          ;;
        vnc)
          echo "on your laptop: ssh -N -L ${toString vncPort}:127.0.0.1:${toString vncPort} <ixian>"
          echo "then:           vncviewer 127.0.0.1::${toString vncPort}"
          ;;
        acc-setup)
          shift
          runuser -u "$user" -- ${lib.getExe accSetup} "$@"
          ;;
        acc-ports)
          echo "UDP ${toString accUdpPort} listeners (ACC binds it while a session runs):"
          ss -H -lunp 'sport = :${toString accUdpPort}' || true
          echo "firewall rules naming ${toString accUdpPort}: $(nft list ruleset 2>/dev/null | grep -cE 'dport.*\b${toString accUdpPort}\b' || true) (0 expected)"
          ;;
        *)
          echo "usage: sudo simtoolsctl install|status|vnc|acc-setup [--check]|acc-ports" >&2
          echo "       sudo simtoolsctl start|stop|restart [tool...]   (no tool: those that start with sim mode)" >&2
          echo "       sudo simtoolsctl logs [lines]      tools: ${lib.concatStringsSep ", " toolNames}" >&2
          exit 2
          ;;
      esac
    '';
  };

  # What every unit shares: the console user only, only once installed, and
  # following the Steam session, so they start and stop with it.
  sessionUnit = {
    partOf = [sessionTarget];
    wantedBy = [sessionTarget];
    unitConfig = {
      ConditionUser = gamingUser;
      ConditionPathExists = installed;
    };
  };

  # The program's file in the Wine prefix, from its Windows path.
  exeFile = t: "${dir}/pfx/drive_c${lib.replaceStrings ["\\"] ["/"] (lib.removePrefix "C:" t.exe)}";

  # A Wine client in a unit of its own. It needs the server, and prefers the
  # window manager and winehub, but the others do not depend on it.
  toolUnit = name: t:
    sessionUnit
    // lib.optionalAttrs (!(autoStart name)) {
      # Only a click (or simtoolsctl start) starts it; the session still stops it.
      wantedBy = [];
    }
    // {
      description = "${name} (sim tool, runs in Wine${lib.optionalString (!(autoStart name)) ", on demand"})";
      requires = ["sim-tools-wine.service"];
      wants = ["sim-tools-wm.service" "sim-tools-winehub.service"];
      after = ["sim-tools-wine.service" "sim-tools-wm.service" "sim-tools-winehub.service"];
      path = winePath;
      environment = wineEnv;
      unitConfig =
        sessionUnit.unitConfig
        // {
          # Only once this program is installed: a tool added to the table
          # before its install must not start and fail in a loop.
          ConditionPathExists = [installed (exeFile t)];
          # A broken install cannot loop forever.
          StartLimitIntervalSec = 300;
          StartLimitBurst = 10;
        };
      serviceConfig = {
        ExecCondition = simOnly;
        ExecStartPre = waitForDisplay;
        ExecStart = runTool name t;
        # Whenever it exits: a crash, or its own "save and restart". The stop
        # that comes with a restart clears whatever it had half started. A tool
        # on demand is not: closing it ends it, or it would reopen at once.
        Restart =
          if autoStart name
          then "always"
          else "no";
        RestartSec = 5;
        # Below the game in CPU and disk priority: ACC's frame rate is the
        # thing that must not change.
        Nice = 10;
        CPUWeight = 20;
        IOSchedulingClass = "best-effort";
        IOSchedulingPriority = 7;
      };
    };
in {
  config = {
    assertions = [
      {
        assertion = let
          fw = config.networking.firewall;
          perInterface = lib.concatMap (i: i.allowedUDPPorts) (lib.attrValues fw.interfaces);
          inRange = lib.any (r: r.from <= accUdpPort && accUdpPort <= r.to) fw.allowedUDPPortRanges;
        in
          !(lib.elem accUdpPort (fw.allowedUDPPorts ++ perInterface)) && !inRange;
        message = "ixian: UDP ${toString accUdpPort} (ACC's broadcasting API) must stay closed in the firewall; the tools reach it on localhost. See machines/ixian/_sim-tools.nix.";
      }
    ];

    environment = {
      systemPackages = [simtoolsctl];
    };

    networking = {
      firewall = {
        interfaces = {
          ${lanInterface} = {
            allowedTCPPorts = [simhubPort];
          };
        };
      };
    };

    services = {
      udev = {
        # The Moza base's serial port, for the user logged in at the seat (the
        # console account in a sim session). A 70- file, because the uaccess
        # tag is acted on by 73-seat-late.rules: a rule in extraRules (99-local)
        # would tag it too late. It names the seat's user and nobody else; a
        # mode of 0666 would open the port to every account.
        packages = [
          (pkgs.writeTextDir "lib/udev/rules.d/70-moza-serial.rules" ''
            SUBSYSTEM=="tty", KERNEL=="ttyACM*", ATTRS{idVendor}=="346e", TAG+="uaccess"
          '')
        ];
      };
    };

    systemd = {
      services = {
        sim-tools-install = {
          description = "Install the sim tools (pinned; run by hand)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          # Started by simtoolsctl install only, never by a deploy or at boot.
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            User = gamingUser;
            Group = "users";
            ExecStart = lib.getExe simToolsInstall;
            TimeoutStartSec = "2h";
            Nice = 10;
            CPUWeight = 50;
          };
        };
      };

      user = {
        services =
          {
            sim-tools-display =
              sessionUnit
              // {
                description = "The sim tools' hidden screen (VNC on localhost only)";
                serviceConfig = {
                  ExecCondition = simOnly;
                  # -UseBlacklist=0: every client arrives through an SSH tunnel as
                  # 127.0.0.1, and Xvnc counts a connection that drops before the
                  # handshake as a failed login, so a few quick opens and closes
                  # locked the only viewer out ("Too many security failures").
                  # There is no login to guard: no password, localhost only.
                  ExecStart = "${pkgs.tigervnc}/bin/Xvnc :${toString display} -localhost -nolisten tcp -SecurityTypes None -UseBlacklist=0 -AlwaysShared -geometry ${screenSize} -depth 24";
                  Restart = "on-failure";
                  RestartSec = 10;
                };
              };

            sim-tools-wm =
              sessionUnit
              // {
                description = "Window manager for the sim tools' screen";
                requires = ["sim-tools-display.service"];
                after = ["sim-tools-display.service"];
                environment = {
                  DISPLAY = ":${toString display}";
                };
                serviceConfig = {
                  ExecCondition = simOnly;
                  ExecStartPre = waitForDisplay;
                  ExecStart = "${pkgs.openbox}/bin/openbox";
                  Restart = "on-failure";
                  RestartSec = 10;
                };
              };

            # A taskbar for the screen, about 25 MB and no measurable CPU. It
            # needs the window manager: that is what reserves its strip.
            sim-tools-panel =
              sessionUnit
              // {
                description = "Taskbar for the sim tools' screen";
                requires = ["sim-tools-display.service"];
                wants = ["sim-tools-wm.service"];
                after = ["sim-tools-display.service" "sim-tools-wm.service"];
                # tint2 runs a button's command through sh, which a user unit's
                # default PATH does not have: without it a click only logs "Failed
                # to execute".
                path = [pkgs.bash];
                environment = {
                  DISPLAY = ":${toString display}";
                };
                serviceConfig = {
                  ExecCondition = simOnly;
                  ExecStartPre = waitForDisplay;
                  ExecStart = "${pkgs.tint2}/bin/tint2 -c ${tint2rc}";
                  Restart = "on-failure";
                  RestartSec = 10;
                };
              };

            # The Wine server, kept running, and Wine's own services (services.exe,
            # explorer, plugplay and the rest), so they belong to this unit and
            # not to whichever program started first.
            sim-tools-wine =
              sessionUnit
              // {
                description = "The sim tools' Wine server and services";
                requires = ["sim-tools-display.service"];
                after = ["sim-tools-display.service"];
                path = winePath;
                environment = wineEnv;
                serviceConfig = {
                  ExecCondition = simOnly;
                  ExecStartPre = waitForDisplay;
                  ExecStart = "${dir}/bin/wineserver -f -p";
                  ExecStartPost = "${dir}/bin/wine wineboot --init";
                  ExecStop = "${dir}/bin/wineserver -k";
                  TimeoutStopSec = 20;
                  Restart = "on-failure";
                  RestartSec = 10;
                };
              };

            # The bridge that carries ACC's shared memory into Wine.
            sim-tools-winehub =
              sessionUnit
              // {
                description = "winehub: ACC's shared memory into the sim tools' Wine";
                requires = ["sim-tools-wine.service"];
                after = ["sim-tools-wine.service"];
                path = winePath;
                environment = wineEnv;
                serviceConfig = {
                  ExecCondition = simOnly;
                  ExecStart = runWinehub;
                  Restart = "always";
                  RestartSec = 5;
                };
              };
          }
          // lib.mapAttrs' (name: t: lib.nameValuePair "sim-tools-${name}" (toolUnit name t)) tools;
      };
    };
  };
}
