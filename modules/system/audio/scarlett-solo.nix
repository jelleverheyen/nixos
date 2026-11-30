# Focusrite Scarlett Solo: trimmed UCM profile.
#
# Upstream's Scarlett-2i.conf exposes devices the Solo doesn't support
# (e.g. the "Direct" profile). ./Scarlett-2i.conf is a cleaned-up copy.
#
# Instead of overlaying alsa-ucm-conf (alsa-lib links it in, so an overlay
# would rebuild alsa-lib and everything that depends on it), build a patched
# copy on the side and point only PipeWire/WirePlumber at it.
{ pkgs, ... }:
let
  alsa-ucm-conf-scarlett = pkgs.alsa-ucm-conf.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      install -Dm644 ${./Scarlett-2i.conf} \
        $out/share/alsa/ucm2/USB-Audio/Focusrite/Scarlett-2i.conf
    '';
  });

  env.ALSA_CONFIG_UCM2 = "${alsa-ucm-conf-scarlett}/share/alsa/ucm2";
in
{
  systemd.user.services.pipewire.environment = env;
  systemd.user.services.wireplumber.environment = env;
}
