{ pkgs, ... }:
let
  # Sends a desktop notification on Wi-Fi disconnects, reconnects and channel
  # changes. History: journalctl --user -u wifi-watch
  #
  # `iw event` output is human-readable and not a stable format, so events are
  # only used as a trigger: the actual state always comes from `iw dev <iface>
  # link`, plus a check after WIFI_WATCH_POLL seconds without events. The only text
  # matched is "disconnected", to catch drops that reconnect before we look;
  # if that ever changes, longer drops are still caught via the state check.
  #
  # Leaving a DFS channel (52-144) is flagged as "possibly radar"; a client
  # can't tell radar apart from e.g. a manual change or router reboot, only
  # the router's own log can confirm it.
  wifi-watch = pkgs.writeShellApplication {
    name = "wifi-watch";
    runtimeInputs = with pkgs; [
      iw
      gawk
      libnotify
      coreutils
    ];
    text = ''
      iface=""
      poll="''${WIFI_WATCH_POLL:-60}"

      pick_iface() {
        if [ -z "$iface" ]; then
          iface=$(iw dev | awk '/Interface/ { print $2; exit }')
        fi
      }

      # Call pick_iface in the main shell first: run via $(...), its choice is lost
      current_freq() {
        local f=""
        if [ -n "$iface" ]; then
          # iw fails if the interface vanished: treat that as disconnected
          f=$(iw dev "$iface" link 2>/dev/null | awk '/freq:/ { print int($2); exit }') || true
        fi
        echo "''${f:-none}"
      }

      describe() {
        local f=$1
        if [ "$f" = none ]; then
          echo "not connected"
        elif [ "$f" -eq 2484 ]; then
          echo "$f MHz (2.4 GHz, ch 14)"
        elif [ "$f" -lt 2484 ]; then
          echo "$f MHz (2.4 GHz, ch $(((f - 2407) / 5)))"
        elif [ "$f" -eq 5935 ]; then
          echo "$f MHz (6 GHz, ch 2)"
        elif [ "$f" -ge 5950 ]; then
          echo "$f MHz (6 GHz, ch $(((f - 5950) / 5)))"
        else
          echo "$f MHz (5 GHz, ch $(((f - 5000) / 5)))"
        fi
      }

      # DFS channels 52-144 (5260-5720 MHz)
      is_dfs() {
        [ "$1" != none ] && [ "$1" -ge 5250 ] && [ "$1" -le 5730 ]
      }

      notify() {
        local urgency=$1 title=$2 body=$3
        echo "$title: $body"
        notify-send --urgency="$urgency" --app-name="Wi-Fi" "$title" "$body" || true
      }

      # Body text for moving from $1 to $2, with a radar hint when leaving DFS
      change_msg() {
        local from=$1 to=$2
        if [ "$from" = "$to" ]; then
          echo "Back on $(describe "$to")"
          return
        fi
        echo "$(describe "$from") → $(describe "$to")"
        if is_dfs "$from"; then
          echo "Left a DFS channel: possibly radar (check the router log)."
        fi
      }

      pick_iface
      last=$(current_freq) # current frequency, or "none"
      before_drop=""       # frequency before the current outage
      down_since=""        # start of the current outage

      mark_down() {
        if [ -z "$down_since" ]; then
          down_since=$(date +%s)
          before_drop=$last
        fi
        last=none
      }

      # Compare the real link state with what we last saw and report changes
      reconcile() {
        local now was urgency=normal msg
        pick_iface
        now=$(current_freq)
        if [ "$now" = "$last" ]; then
          return
        fi
        if [ "$now" = none ]; then
          was=$last
          mark_down
          notify critical "Wi-Fi disconnected" "Was on $(describe "$was")"
          return
        fi
        if [ "$last" = none ]; then
          if [ -n "$down_since" ]; then
            msg="Offline for $(($(date +%s) - down_since)) s"$'\n'"$(change_msg "$before_drop" "$now")"
            if is_dfs "$before_drop" && [ "$before_drop" != "$now" ]; then
              urgency=critical
            fi
          else
            msg="On $(describe "$now")"
          fi
          notify "$urgency" "Wi-Fi connected" "$msg"
        else
          if is_dfs "$last"; then
            urgency=critical
          fi
          notify "$urgency" "Wi-Fi channel changed" "$(change_msg "$last" "$now")"
        fi
        last=$now
        down_since=""
        before_drop=""
      }

      echo "Monitoring Wi-Fi on ''${iface:-no interface}: $(describe "$last")"

      # iw flushes stdout after every event (print_event in event.c), so no
      # stdbuf is needed. read -t is an inactivity timeout: any event, from any
      # interface, triggers a state check, and so does $poll s of silence.
      iw event | {
        while true; do
          if IFS= read -r -t "$poll" line; then
            # Report our own disconnects straight from the event, so drops that
            # reconnect before the state check are still caught
            case "$line" in
              "$iface ("*"): disconnected"*)
                if [ "$last" != none ]; then
                  was=$last
                  mark_down
                  notify critical "Wi-Fi disconnected" "Was on $(describe "$was") — ''${line#*): disconnected }"
                fi
                ;;
            esac
            reconcile
          else
            # Status > 128 is the poll timeout; anything else means iw exited
            if [ "$?" -le 128 ]; then
              echo "iw event stopped" >&2
              exit 1
            fi
            reconcile
          fi
        done
      }
    '';
  };
in
{
  home.packages = [ wifi-watch ];

  systemd.user.services.wifi-watch = {
    Unit = {
      Description = "Notify on Wi-Fi disconnects and channel changes";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${wifi-watch}/bin/wifi-watch";
      # Restart even on a clean exit: the script should only stop if `iw event` dies
      Restart = "always";
      RestartSec = 10;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
