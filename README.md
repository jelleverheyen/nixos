# nixos

Flake-based NixOS configuration, with [Home Manager](https://github.com/nix-community/home-manager)
running as a NixOS module (so one `nixos-rebuild` applies both system and user config).

Tracks `nixos-26.05` / `release-26.05`; packages from `nixos-unstable` are available as `pkgs.unstable.<name>`.

## Layout

```
flake.nix            # inputs + nixosConfigurations (one entry per host)
hosts/<name>/
  configuration.nix  # host-specific system config (boot, hardware quirks, users, hostname)
  hardware-configuration.nix
  home.nix           # host-specific Home Manager config for the user
modules/system/      # shared NixOS modules (root-level: services, fonts, desktop, games, ...)
modules/home/        # shared Home Manager modules (user-level: packages, shell, terminal, ...)
```

### System vs. home

- **`modules/system`** holds anything that needs root or is machine-wide: services, display
  manager, fonts, networking, game servers. It is added to every host in `flake.nix`.
- **`modules/home`** holds per-user setup: user packages, fish/tmux/terminal config, dotfiles,
  user systemd services. It is imported from each host's `home.nix`.

Each directory has a `default.nix` that imports the individual modules; add a new module by
creating the file and listing it there.

Home Manager uses the system's `pkgs` (`useGlobalPkgs`) and installs into the user profile
(`useUserPackages`). Home modules can read system options through `osConfig`.

### Desktop environment

`desktop.environment` (`"gnome"` or `"hyprland"`, default `"gnome"`) is set per host and picks the
DE on both the system and home side (`modules/*/desktop/`).

## Adding a host

1. Create `hosts/<name>/` and copy in a `configuration.nix` and `home.nix` (use `gertrude` as a
   template). Set `networking.hostName`, users and `system.stateVersion` / `home.stateVersion`.
2. On the new machine, generate the hardware config:
   ```sh
   nixos-generate-config --show-hardware-config > hosts/<name>/hardware-configuration.nix
   ```
3. Register it in `flake.nix` under `nixosConfigurations`:
   ```nix
   <name> = inputs.nixpkgs.lib.nixosSystem {
     system = "x86_64-linux";
     specialArgs = { inherit inputs; };
     modules = [
       ./hosts/<name>/configuration.nix
       ./modules/system
       inputs.home-manager.nixosModules.home-manager
       {
         home-manager.useGlobalPkgs = true;
         home-manager.useUserPackages = true;
         home-manager.users.<user>.imports = [ ./hosts/<name>/home.nix ];
       }
     ];
   };
   ```
4. `git add` the new files (flakes only see tracked files) and build it.

## Usage

```sh
sudo nixos-rebuild switch --flake .#<host>   # build and activate
sudo nixos-rebuild build  --flake .#<host>   # build only
nix flake update                             # bump inputs
```
