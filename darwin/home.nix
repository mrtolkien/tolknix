{ lib, username, ... }:

{
  # macOS-specific home-manager configuration
  # Imports common config and adds macOS-specific overrides

  imports = [
    ../common/home.nix
    ./packages.nix
  ];

  home = {
    # User identity (macOS)
    inherit username;
    homeDirectory = "/Users/${username}";

  };

  xdg.configFile = {
    # macOS-specific dotfiles
    "ghostty/darwin.conf".source = ./dotfiles/ghostty/darwin.conf;

    # The shortcut tree of Raycast's Vim Leader Key extension. Raycast keeps
    # the tree in its own database: load this copy with the extension's
    # "Import Config" command.
    "raycast/leader-key.json".source = ./dotfiles/raycast/leader-key.json;

    # OmniWM (a cask, see apps.nix): key bindings and window rules. Its
    # settings.luau, in the same folder, stays writable for the Settings UI.
    "omniwm/init.luau".source = ./dotfiles/omniwm/init.luau;
  };

  # macOS-specific program overrides
  programs = {
    fish = {
      shellAbbrs = {
        f = "open ."; # Open in Finder
        v = "y ~/Vaults/Vaulki"; # Obsidian vault
      };

      shellInit = lib.mkAfter ''
        # macOS-specific PATHs
        fish_add_path /opt/homebrew/bin # brew
        fish_add_path ~/Development/flutter/bin
        fish_add_path ~/.fvm_flutter/bin
      '';
    };
  };
}
