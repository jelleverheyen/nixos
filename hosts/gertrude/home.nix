{
  pkgs,
  ...
}:
{
  imports = [
    ../../modules/home/default.nix
  ];

  home.stateVersion = "24.05";

  home.username = "jelle";
  home.homeDirectory = "/home/jelle";

  home.file = {
    # For managing dotfiles
  };

  # Return to the 5 GHz profile after falling back to 2.4 GHz (e.g. DFS radar).
  # NetworkManager profile names are kept generic: this repo is public.
  wifi.prefer5ghz = {
    enable = true;
    profile = "home-5ghz";
  };

  home.sessionVariables = {
    EDITOR = "nvim";
  };

  home.sessionPath = [
    "${builtins.toString ../../scripts}"
  ];

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;
}
