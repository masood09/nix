# Sim Tools — opens ixian's hidden screen (Crew Chief and the other sim tools
# that run there, see machines/ixian/_sim-tools.nix) from usul.
#
# The screen is a VNC server on ixian's localhost, running only while ixian is
# in sim mode, so the launcher goes through an SSH tunnel and closes it when the
# viewer quits. It says so in plain words, as a notification and on stderr,
# when ixian is not answering (asleep or off) or is not in sim mode.
#
# `ixian` is an alias in the user's own ~/.ssh/config, not in this repo, so
# nothing here carries an address or a login. SIM_TOOLS_HOST and
# SIM_TOOLS_VIEWER override the host and the viewer (for testing).
#
# While the tunnel is open it is an SSH connection to ixian, which idle-suspend
# counts, so ixian stays awake until the viewer is closed.
{
  config,
  pkgs,
  ...
}: let
  user = config.homelab.primaryUser.userName;

  # VNC's port on ixian: 5900 plus the display number set in
  # machines/ixian/_sim-tools.nix (display 77). Keep the two in step.
  remotePort = 5977;

  simTools = pkgs.writeShellApplication {
    name = "sim-tools";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.iproute2
      pkgs.libnotify
      pkgs.openssh
      pkgs.tigervnc
    ];
    text = ''
      host="''${SIM_TOOLS_HOST:-ixian}"
      viewer="''${SIM_TOOLS_VIEWER:-vncviewer}"
      remote_port=${toString remotePort}
      ssh_opts=(-o BatchMode=yes -o ConnectTimeout=6)

      say() {
        printf 'sim-tools: %s\n' "$*" >&2
        notify-send --app-name="Sim Tools" --icon=video-display "Sim Tools" "$*" 2>/dev/null || true
      }
      fail() { say "$*"; exit 1; }

      # One short SSH call answers two questions: is the host awake, and is it
      # in sim mode. An SSH failure means it did not answer at all.
      rc=0
      mode="$(ssh "''${ssh_opts[@]}" "$host" 'cat /run/console-mode/mode 2>/dev/null; true' 2>/dev/null)" || rc=$?
      if [ "$rc" -ne 0 ]; then
        fail "$host is not answering: it is asleep or off. Wake it with the wheel or a controller, wait half a minute, then open Sim Tools again."
      fi
      if [ "$mode" != sim ]; then
        state="idle"
        [ -z "$mode" ] || state="in $mode mode"
        fail "sim mode is off on $host (it is $state). Start it with the wheel buttons, then open Sim Tools again."
      fi

      # Sim mode is on; the screen comes up a few seconds after it starts.
      up=0
      for _ in $(seq 1 10); do
        # The port is expanded here on purpose: it is the number to look for there.
        # shellcheck disable=SC2029
        if ssh "''${ssh_opts[@]}" "$host" "ss -ltn 'sport = :$remote_port' | grep -q LISTEN" 2>/dev/null; then
          up=1
          break
        fi
        sleep 3
      done
      if [ "$up" != 1 ]; then
        fail "sim mode is on, but the sim tools' screen is not up on $host. On $host: sudo simtoolsctl status"
      fi

      port_in_use() { ss -H -ltn "sport = :$1" | grep -q .; }
      local_port=5977
      while port_in_use "$local_port"; do local_port=$((local_port + 1)); done

      ssh -N -L "127.0.0.1:$local_port:127.0.0.1:$remote_port" "''${ssh_opts[@]}" \
        -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=3 "$host" &
      tunnel=$!
      trap 'kill "$tunnel" 2>/dev/null || true' EXIT

      ready=0
      for _ in $(seq 1 50); do
        # Look for the listening socket; connecting to the VNC port to test it
        # would count as a failed login on the server.
        if port_in_use "$local_port"; then
          ready=1
          break
        fi
        kill -0 "$tunnel" 2>/dev/null || fail "the SSH tunnel to $host stopped at once"
        sleep 0.2
      done
      [ "$ready" = 1 ] || fail "the SSH tunnel to $host did not come up"

      # RemoteResize off: the viewer must not resize ixian's screen to its window.
      "$viewer" -RemoteResize=0 "127.0.0.1::$local_port" || true
      echo "sim-tools: closed the tunnel; $host can suspend again" >&2
    '';
  };
in {
  home-manager = {
    users = {
      ${user} = {
        home = {
          packages = [simTools];
        };

        xdg = {
          desktopEntries = {
            sim-tools = {
              name = "Sim Tools";
              comment = "Crew Chief and the other sim tools on ixian (needs sim mode)";
              exec = "sim-tools";
              icon = "video-display";
              terminal = false;
              categories = ["Utility"];
            };
          };
        };
      };
    };
  };
}
