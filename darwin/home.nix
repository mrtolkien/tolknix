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

    # Stops /usr/bin/login from printing "Last login: ..." in each new terminal.
    file.".hushlogin".text = "";

    # OmniWM refuses to load an image through a link into the Nix store, so the
    # system-usage widget gets a real copy of its logo.
    activation.omniwmLogo = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run install -m 644 ${./dotfiles/omniwm/m5-ultra.png} \
        "$HOME/.config/omniwm/shell/widgets/system-usage/m5-ultra.png"
    '';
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
    # Workspace bar widgets, linked file by file: shell/shell.luau, which
    # places them, and the rest of shell/ stay writable for the Settings UI.
    "omniwm/shell/widgets" = {
      source = ./dotfiles/omniwm/shell/widgets;
      recursive = true;
    };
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
        # The output of `brew shellenv fish`, which never changes
        set -gx HOMEBREW_PREFIX /opt/homebrew
        set -gx HOMEBREW_CELLAR /opt/homebrew/Cellar
        set -gx HOMEBREW_REPOSITORY /opt/homebrew/Library/.homebrew-is-managed-by-nix
        fish_add_path /opt/homebrew/bin /opt/homebrew/sbin
        set -q INFOPATH; or set INFOPATH ""
        set -gx INFOPATH /opt/homebrew/share/info $INFOPATH
        fish_add_path ~/Development/flutter/bin
        fish_add_path ~/.fvm_flutter/bin
        fish_add_path ~/.omlx/bin # oMLX
      '';
    };
  };
}
