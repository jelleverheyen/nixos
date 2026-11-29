{ pkgs, ... }:
{
  # Network / Wi-Fi diagnostics
  environment.systemPackages = with pkgs; [
    iw # Wi-Fi link info: channel, signal, bitrates (`iw dev wlp15s0 link`)
    wavemon # Live TUI for Wi-Fi signal and link quality
    speedtest-go # CLI internet speed test
  ];

  # mtr (ping + traceroute); the module adds the setcap wrapper so it works without sudo
  programs.mtr.enable = true;
}
