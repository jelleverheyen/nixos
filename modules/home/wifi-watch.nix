{ pkgs, ... }:
let
  # Polls the Wi-Fi link and sends a desktop notification whenever the
  # frequency changes or the link drops, e.g. when the router leaves a DFS
  # channel after detecting radar. History: journalctl --user -u wifi-watch
  wifi-watch = pkgs.writeShellApplication {
    name = "wifi-watch";
    runtimeInputs = with pkgs; [
      iw
      gawk
      libnotify
      coreutils
    ];
    text = ''
      interval="''${WIFI_WATCH_INTERVAL:-10}"

      describe() {
        local f=$1
        if [ "$f" = none ]; then
          echo "disconnected"
        elif [ "$f" -lt 3000 ]; then
          echo "$f MHz (2.4 GHz, ch $(((f - 2407) / 5)))"
        else
          echo "$f MHz (5 GHz, ch $(((f - 5000) / 5)))"
        fi
      }

      last=""
      while true; do
        iface=$(iw dev | awk '/Interface/ { print $2; exit }')
        freq=""
        if [ -n "$iface" ]; then
          freq=$(iw dev "$iface" link | awk '/freq:/ { print int($2); exit }')
        fi
        freq="''${freq:-none}"

        if [ -n "$last" ] && [ "$freq" != "$last" ]; then
          msg="$(describe "$last") → $(describe "$freq")"
          urgency=normal
          hint=""
          if [ "$freq" = none ]; then
            urgency=critical
          elif [ "$last" != none ] && [ "$last" -ge 5490 ] && [ "$freq" -lt 5490 ]; then
            urgency=critical
            hint=$'\nRouter left its DFS channel, probably radar. Speed will likely drop.'
          fi
          echo "Wi-Fi changed: $msg"
          notify-send --urgency="$urgency" --app-name="Wi-Fi" "Wi-Fi channel changed" "$msg$hint" || true
        fi

        last="$freq"
        sleep "$interval"
      done
    '';
  };
in
{
  home.packages = [ wifi-watch ];

  systemd.user.services.wifi-watch = {
    Unit = {
      Description = "Notify on Wi-Fi channel changes and disconnects";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${wifi-watch}/bin/wifi-watch";
      Restart = "on-failure";
      RestartSec = 10;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
