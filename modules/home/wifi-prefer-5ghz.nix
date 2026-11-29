# Switches back to a preferred (5 GHz) Wi-Fi profile after a fallback.
#
# NetworkManager never leaves a working connection on its own, so after the
# 5 GHz network disappears (e.g. a DFS radar event) and the PC falls back to
# 2.4 GHz via another profile for the same SSID, it would stay there.
#
# While connected to the same SSID on a different BSSID, this scans every
# scanInterval seconds (scans cause brief latency spikes, so only then) and
# switches once the preferred BSSID has been seen in two scans in a row. A
# failed switch backs off for `backoff` seconds and sends a notification;
# run `wifi-reconnect` to retry right away. Successful switches aren't
# notified here: wifi-watch already reports them.
# History: journalctl --user -u wifi-prefer-5ghz
#
# The BSSID is read from the profile at runtime, so it never has to be in
# this (public) repo; pin it on the profile with nmcli or GNOME Settings.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.wifi.prefer5ghz;

  # Connect to the preferred profile now. Also used by the service itself.
  wifi-reconnect = pkgs.writeShellApplication {
    name = "wifi-reconnect";
    runtimeInputs = with pkgs; [
      iw
      gawk
      networkmanager
    ];
    text = ''
      default_profile=${lib.escapeShellArg cfg.profile}
      profile="''${1:-$default_profile}"
      iface=$(iw dev | awk '/Interface/ { print $2; exit }')
      if [ -z "$iface" ]; then
        echo "no wireless interface" >&2
        exit 1
      fi
      nmcli --wait 45 connection up id "$profile" ifname "$iface"
    '';
  };

  wifi-prefer-5ghz = pkgs.writeShellApplication {
    name = "wifi-prefer-5ghz";
    runtimeInputs = with pkgs; [
      iw
      gawk
      gnused
      coreutils
      networkmanager
      libnotify
      wifi-reconnect
    ];
    text = ''
      profile="''${WIFI_PREFER_PROFILE:?}"
      scan_interval="''${WIFI_PREFER_SCAN_INTERVAL:-180}"
      backoff="''${WIFI_PREFER_BACKOFF:-600}"
      settle="''${WIFI_PREFER_SETTLE:-10}"        # wait for scan results
      confirm_after="''${WIFI_PREFER_CONFIRM:-60}" # 2nd scan sooner after a hit
      idle_check="''${WIFI_PREFER_IDLE_CHECK:-30}" # link check when not on fallback
      need_hits=2

      # Setup problems that retrying won't fix: notify once and exit with 78
      # (EX_CONFIG), which the unit excludes from restarts. Transient problems
      # exit 1 and are retried by systemd without a notification.
      config_error() {
        echo "$1" >&2
        notify-send --urgency=critical --app-name="Wi-Fi" \
          "Wi-Fi 5 GHz preference stopped" \
          "$1"$'\n'"Fix it, then: systemctl --user restart wifi-prefer-5ghz" || true
        exit 78
      }

      if [ "$(nmcli -t -f RUNNING general 2>/dev/null || true)" != running ]; then
        echo "NetworkManager is not running (yet)" >&2
        exit 1
      fi

      ssid=$(nmcli -g 802-11-wireless.ssid connection show id "$profile" 2>/dev/null) ||
        config_error "NetworkManager profile '$profile' not found."
      if [ -z "$ssid" ]; then
        config_error "Profile '$profile' is not a Wi-Fi profile."
      fi
      target=$(nmcli -g 802-11-wireless.bssid connection show id "$profile" | sed 's/\\//g' | tr 'A-F' 'a-f')
      if [ -z "$target" ]; then
        config_error "Profile '$profile' has no BSSID set, so there's no 5 GHz network to prefer."
      fi

      iface=$(iw dev | awk '/Interface/ { print $2; exit }')
      if [ -z "$iface" ]; then
        echo "no wireless interface (yet)" >&2
        exit 1
      fi

      # Connected to the same SSID, but not on the preferred BSSID?
      on_fallback() {
        local link cur_bssid cur_ssid
        link=$(iw dev "$iface" link 2>/dev/null) || true
        cur_bssid=$(awk '/^Connected to/ { print tolower($3); exit }' <<<"$link")
        cur_ssid=$(awk '/^\tSSID: / { sub(/^\tSSID: /, ""); print; exit }' <<<"$link")
        [ -n "$cur_bssid" ] && [ "$cur_ssid" = "$ssid" ] && [ "$cur_bssid" != "$target" ]
      }

      # Was the preferred BSSID seen in the last 30 s of scan results?
      target_visible() {
        iw dev "$iface" scan dump 2>/dev/null | awk -v t="$target" '
          /^BSS / { bss = tolower(substr($2, 1, 17)) }
          bss == t && /last seen: [0-9]+ ms ago/ { if ($3 + 0 < 30000) found = 1 }
          END { exit !found }
        '
      }

      echo "Preferring '$profile' (SSID $ssid) on $iface"
      hits=0
      while true; do
        if ! on_fallback; then
          hits=0
          sleep "$idle_check"
          continue
        fi

        nmcli device wifi rescan ifname "$iface" >/dev/null 2>&1 || true
        sleep "$settle"
        # Re-check after sleeping: never override a manual switch made meanwhile
        if ! on_fallback; then
          hits=0
          continue
        fi
        if target_visible; then
          hits=$((hits + 1))
          echo "preferred network visible ($hits/$need_hits)"
        else
          hits=0
        fi

        if [ "$hits" -ge "$need_hits" ]; then
          hits=0
          echo "switching to '$profile'"
          if result=$(wifi-reconnect "$profile" 2>&1); then
            echo "switched to '$profile'"
            continue
          fi
          reason=$(tail -n 1 <<<"$result")
          echo "switch failed: $reason"
          # NetworkManager reconnects the fallback profile by itself
          notify-send --app-name="Wi-Fi" "Couldn't switch back to 5 GHz" \
            "$reason"$'\n'"Retrying in $((backoff / 60)) min, or run: wifi-reconnect" || true
          sleep "$backoff"
          continue
        fi

        if [ "$hits" -gt 0 ]; then
          sleep "$confirm_after"
        else
          sleep $((scan_interval - settle))
        fi
      done
    '';
  };
in
{
  options.wifi.prefer5ghz = {
    enable = lib.mkEnableOption "switching back to a preferred Wi-Fi profile after a fallback";

    profile = lib.mkOption {
      type = lib.types.str;
      description = "NetworkManager profile to prefer. It must have a BSSID set.";
    };

    scanInterval = lib.mkOption {
      type = lib.types.ints.between 30 3600;
      default = 180;
      description = "Seconds between scans while on the fallback.";
    };

    backoff = lib.mkOption {
      type = lib.types.ints.positive;
      default = 600;
      description = "Seconds to wait after a failed switch.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      wifi-prefer-5ghz
      wifi-reconnect
    ];

    systemd.user.services.wifi-prefer-5ghz = {
      Unit = {
        Description = "Switch back to the preferred Wi-Fi profile after a fallback";
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${wifi-prefer-5ghz}/bin/wifi-prefer-5ghz";
        Environment = [
          # Quoted: profile names may contain spaces
          "\"WIFI_PREFER_PROFILE=${cfg.profile}\""
          "WIFI_PREFER_SCAN_INTERVAL=${toString cfg.scanInterval}"
          "WIFI_PREFER_BACKOFF=${toString cfg.backoff}"
        ];
        Restart = "always";
        RestartSec = 30;
        # 78 = setup error (e.g. missing profile), already notified: don't loop
        RestartPreventExitStatus = 78;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
