# GNOME (active when desktop.environment = "gnome").
{
  pkgs,
  lib,
  osConfig,
  ...
}:
let
  mediaKeys = "org/gnome/settings-daemon/plugins/media-keys";

  # Brightness keys (e.g. C_BRI_UP / C_BRI_DN on the Glove80) run the
  # DDC/CI `brightness` command. GNOME's own handler only drives built-in
  # backlights, and these monitors don't have one.
  brightnessKeys = {
    brightness-up = {
      binding = "XF86MonBrightnessUp";
      command = "brightness +10";
    };
    brightness-down = {
      binding = "XF86MonBrightnessDown";
      command = "brightness -10";
    };
  };
  keyPath = name: "/${mediaKeys}/custom-keybindings/${name}/";
in
{
  config = lib.mkIf (osConfig.desktop.environment == "gnome") {
    home.packages = [ pkgs.gnomeExtensions.vitals ];

    dconf.settings = {
      "org/gnome/shell".enabled-extensions = [
        pkgs.gnomeExtensions.vitals.extensionUuid
      ];

      # Release the keys from the shell so the custom shortcuts below get them
      "org/gnome/shell/keybindings" = {
        screen-brightness-up = lib.hm.gvariant.mkEmptyArray lib.hm.gvariant.type.string;
        screen-brightness-down = lib.hm.gvariant.mkEmptyArray lib.hm.gvariant.type.string;
      };

      ${mediaKeys}.custom-keybindings = map keyPath (lib.attrNames brightnessKeys);
    }
    // lib.mapAttrs' (
      name: key:
      lib.nameValuePair (lib.removePrefix "/" (lib.removeSuffix "/" (keyPath name))) (
        key // { inherit name; }
      )
    ) brightnessKeys;
  };
}
