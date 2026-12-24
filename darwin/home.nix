{
  lib,
  pkgs,
  username,
  ...
}:

let
  omniwm-companion = pkgs.callPackage ./omniwm-companion { };
  file-hand = lib.getExe (pkgs.callPackage ./file-hand { });
in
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

    packages = [ omniwm-companion ];

    # Stops /usr/bin/login from printing "Last login: ..." in each new terminal.
    file.".hushlogin".text = "";

    activation = {
      # OmniWM refuses to load an image through a link into the Nix store, so the
      # system-usage widget gets a real copy of its logo.
      omniwmLogo = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run install -m 644 ${./dotfiles/omniwm/m5-ultra.png} \
          "$HOME/.config/omniwm/shell/widgets/system-usage/m5-ultra.png"
      '';

      # settings.luau reads the size of the Quake terminal from this file, which
      # quake-size.sh rewrites. OmniWM refuses its settings when it is missing.
      omniwmQuakeSize = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ ! -e "$HOME/.config/omniwm/quake.luau" ]; then
          run cp ${pkgs.writeText "quake.luau" "return { width = 53.44, height = 95.00 }\n"} \
            "$HOME/.config/omniwm/quake.luau"
          run chmod u+w "$HOME/.config/omniwm/quake.luau"
        fi
      '';

      # The same for the displays that zen mode centers, which zen.sh rewrites.
      omniwmZen = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ ! -e "$HOME/.config/omniwm/zen.luau" ]; then
          run cp ${pkgs.writeText "zen.luau" "return {}\n"} "$HOME/.config/omniwm/zen.luau"
          run chmod u+w "$HOME/.config/omniwm/zen.luau"
        fi
      '';
    };
  };

  # The terminal border, the pointer and the keymap drawing around OmniWM (see main.m)
  launchd.agents.omniwm-companion = {
    enable = true;
    config = {
      ProgramArguments = [ (lib.getExe omniwm-companion) ];
      RunAtLoad = true;
      KeepAlive = true;
      ProcessType = "Interactive";
    };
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
    # The drawing that Control + Option + J shows, and the scratchpads of single apps
    "omniwm/keymap.json".source = ./dotfiles/omniwm/keymap.json;
    # init.luau calls the companion by this path
    "omniwm/companion".source = lib.getExe omniwm-companion;
    "omniwm/scratchpad.sh".source = ./dotfiles/omniwm/scratchpad.sh;
    "omniwm/quake-size.sh".source = ./dotfiles/omniwm/quake-size.sh;
    "omniwm/zen.sh".source = ./dotfiles/omniwm/zen.sh;
    # Workspace bar widgets, linked file by file: shell/shell.luau, which
    # places them, and the rest of shell/ stay writable for the Settings UI.
    "omniwm/shell/widgets" = {
      source = ./dotfiles/omniwm/shell/widgets;
      recursive = true;
    };
  };

  # macOS-specific program overrides
  programs = {
    yazi = {
      # Yazi has no setting to hide some files only
      # (https://github.com/sxyazi/yazi/issues/3835). The patch leaves .DS_Store
      # out of every listing, so that select all does not take it either.
      package = pkgs.yazi.override {
        yazi-unwrapped = pkgs.yazi-unwrapped.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ./patches/yazi-hide-ds-store.patch ];
        });
      };

      keymap.mgr.prepend_keymap = [
        {
          on = "<C-n>";
          run = "shell -- ${file-hand} drag %s";
          desc = "Drag selected files to an app";
        }
        {
          on = "<C-y>";
          run = "shell -- ${file-hand} copy %s";
          desc = "Copy selected files for macOS apps";
        }
        {
          on = [
            "g"
            "i"
          ];
          run = "cd '~/Library/Mobile Documents/com~apple~CloudDocs'";
          desc = "Go to iCloud Drive";
        }
        {
          on = [
            "g"
            "o"
          ];
          run = ''shell -- f=%h; if [ -n "$f" ]; then open -R "$f"; else open .; fi'';
          desc = "Show in the Finder";
        }
      ];
    };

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
