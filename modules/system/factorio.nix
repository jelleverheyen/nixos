{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.factorio;
  data = "${cfg.package}/share/factorio/data";

  # Edits to the stock example files; the world is created from them.
  mapGenSettings = pkgs.runCommand "map-gen-settings.json" { nativeBuildInputs = [ pkgs.jq ]; } ''
    jq '.starting_area = 2
        | reduce ("coal", "stone", "copper-ore", "iron-ore", "uranium-ore", "crude-oil") as $r
            (.; .autoplace_controls[$r] |= (.richness = 1.5 | .size = 1.5))' \
      ${data}/map-gen-settings.example.json > $out
  '';
  mapSettings = pkgs.runCommand "map-settings.json" { nativeBuildInputs = [ pkgs.jq ]; } ''
    jq '.enemy_expansion.enabled = false
        | .enemy_evolution.time_factor = 0.000002
        | .enemy_evolution.pollution_factor = 0.0000005
        | .enemy_evolution.destroy_factor = 0.001' \
      ${data}/map-settings.example.json > $out
  '';
in
{
  services.factorio = {
    enable = true;
    openFirewall = true; # UDP 34197
    package = pkgs.unstable.factorio-headless;
    saveName = "best-buds";
    game-name = "best-buds";
    public = false; # not listed on the public server browser
    lan = false;
    requireUserVerification = true; # players must have a valid factorio.com account
    autosave-interval = 5; # minutes
    nonBlockingSaving = true;
    allowedPlayers = [
      "vinoyl"
      "imrse"
    ];
  };

  # Wait for a working network: auth.factorio.com must resolve at startup
  systemd.services.factorio = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig.RestartSec = 10;
  };

  # Create the world with custom settings before the module's own pre-start
  # step, which only creates a default one if the save is missing.
  systemd.services.factorio.serviceConfig.ExecStartPre = lib.mkBefore [
    (pkgs.writeShellScript "factorio-create-world" ''
      save=/var/lib/${cfg.stateDirName}/saves/${cfg.saveName}.zip
      test -e "$save" || ${cfg.package}/bin/factorio \
        --config=${cfg.configFile} \
        --create="$save" \
        --map-gen-settings=${mapGenSettings} \
        --map-settings=${mapSettings}
    '')
  ];
}
