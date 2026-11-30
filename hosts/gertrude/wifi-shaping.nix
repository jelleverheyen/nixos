# Incoming traffic shaping (CAKE) on the Wi-Fi interface, against bufferbloat.
#
# The Wi-Fi link (~70-90 Mbit/s) is slower than the internet connection, so
# during big downloads the router queues traffic for this PC and latency
# climbs to hundreds of ms. Capping incoming traffic slightly below the Wi-Fi
# speed keeps that queue empty: CAKE drops a few packets early, senders slow
# down, and everything else (games, calls) stays fast.
#
# Incoming traffic can't be queued directly, so it's redirected to an IFB
# device and shaped there. This also caps LAN traffic to this PC over Wi-Fi.
#
# Turn off for a test: sudo systemctl stop wifi-shaping
# Check drops/delays:  tc -s qdisc show dev ifb4wlp15s0
{ pkgs, ... }:
let
  iface = "wlp15s0";
  ifb = "ifb4${iface}";
  # Must stay below the real Wi-Fi throughput, or the router's queue fills again
  bandwidth = "60mbit";
in
{
  systemd.services.wifi-shaping = {
    description = "Shape incoming Wi-Fi traffic with CAKE (bufferbloat)";
    wantedBy = [ "sys-subsystem-net-devices-${iface}.device" ];
    bindsTo = [ "sys-subsystem-net-devices-${iface}.device" ];
    after = [ "sys-subsystem-net-devices-${iface}.device" ];
    path = [ pkgs.iproute2 ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    # Idempotent: also runs again when the config changes
    script = ''
      ip link show ${ifb} >/dev/null 2>&1 || ip link add ${ifb} type ifb
      ip link set ${ifb} up
      tc qdisc replace dev ${ifb} root cake bandwidth ${bandwidth} besteffort ingress
      tc qdisc del dev ${iface} ingress 2>/dev/null || true
      tc qdisc add dev ${iface} handle ffff: ingress
      tc filter add dev ${iface} parent ffff: matchall action mirred egress redirect dev ${ifb}
    '';
    preStop = ''
      tc qdisc del dev ${iface} ingress 2>/dev/null || true
      ip link del ${ifb} 2>/dev/null || true
    '';
  };
}
