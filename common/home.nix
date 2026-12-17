{
  pkgs,
  lib,
  config,
  ...
}:

let
  lazygitConfigDir =
    if pkgs.stdenv.hostPlatform.isDarwin && !config.xdg.enable then
      "Library/Application Support"
    else
      config.xdg.configHome;
in
{
  # Shared home-manager configuration for both macOS and Linux
  # Platform-specific configs import this and add overrides

  imports = [ ./packages.nix ];

  news.display = "show";
  home = {
    stateVersion = "24.11";
    enableNixpkgsReleaseCheck = false; # Disable version check for unstable

    # Note: nixpkgs.config is set at the system/flake level, not here
    # (darwin/configuration.nix for macOS, flake.nix for Linux)
  };

  # Shared dotfiles; dotfiles/ mirrors the layout of ~/.config
  xdg.configFile = {
    "lsd/config.yaml".source = ./dotfiles/lsd/config.yaml;
    "ghostty/config".source = ./dotfiles/ghostty/config;
    "ghostty/cursor_blaze.glsl".source = ./dotfiles/ghostty/cursor_blaze.glsl;
  };

  # The Home Manager lazygit module declares this same file, at this
  # platform-dependent path, and disables it while programs.lazygit.settings
  # is empty. Force our YAML file in instead.
  home.file."${lazygitConfigDir}/lazygit/config.yml" = {
    enable = lib.mkForce true;
    source = lib.mkForce ./dotfiles/lazygit/config.yml;
  };

  # Program configurations
  programs = {
    fish = {
      enable = true;

      # Enable vi keybindings
      interactiveShellInit = ''
        fish_vi_key_bindings
      '';

      # Shared abbreviations
      shellAbbrs = {
        dps = "docker ps";
        l = "lazygit";
        n = "nvim";
        u = "cd ~/.local/share/uraeda/Uraeda";
        # Platform-specific abbreviations added in platform configs
      };

      # Shared shell initialization
      shellInit = ''
        # Add Nix profile to PATH first (critical for home-manager packages)
        fish_add_path ~/.nix-profile/bin
        fish_add_path /nix/var/nix/profiles/default/bin
        if command -q go
            fish_add_path (go env GOBIN)
        end

        function fish_greeting
            fastfetch
        end

        # Set environment variables
        set -gx BUN_INSTALL "$HOME/.bun"
        set -gx HISTIGNORE "pwd:ls:cd"
        set -gx npm_config_prefix "$HOME/.local"

        fish_add_path $BUN_INSTALL/bin # bun
        fish_add_path ~/.local/bin # uvx
        if test -f "$HOME/.cargo/env.fish"
            source "$HOME/.cargo/env.fish"
        end

        # Platform-specific PATHs added in platform configs
      '';
    };

    # Shell enhancements
    fzf = {
      enable = true;
      historyWidget.command = "";
    };
    lsd.enable = true;
    direnv.enable = true;
    zoxide.enable = true;
    carapace.enable = true;
    tealdeer.enable = true;
    fastfetch = {
      enable = true;
      settings = {
        # A config file without a module list shows only the logo. This is the
        # default list from `fastfetch --gen-config`, without "packages": counting
        # the Nix and Homebrew packages took about 130 ms on each new shell.
        modules = [
          "title"
          "separator"
          "os"
          "host"
          "kernel"
          "uptime"
          "shell"
          "display"
          "de"
          "wm"
          "wmtheme"
          "theme"
          "icons"
          "font"
          "cursor"
          "terminal"
          "terminalfont"
          "cpu"
          "gpu"
          "memory"
          "swap"
          "disk"
          "localip"
          "battery"
          "poweradapter"
          "locale"
          "break"
          "colors"
        ];
      };
    };

    # AI harness
    "pi-coding-agent".enable = true;

    # Node bloatware
    bun.enable = true;

    # Candidate for removal; keep installed until its usage is confirmed.
    zellij.enable = true;

    # Git tools
    lazygit.enable = true;

    # Shell prompt - using Linux colorful version as standard
    starship = {
      enable = true;
      enableTransience = true; # Replaces previous prompts with custom string
      settings = builtins.fromTOML (builtins.readFile ./dotfiles/starship.toml);
    };

    # Git configuration
    git = {
      enable = true;
      ignores = [ "*.swp" ];
      lfs = {
        enable = true;
      };
      signing.format = null;
      settings = {
        user = {
          name = "mrtolkien";
          email = "8489650+mrtolkien@users.noreply.github.com";
        };
        init.defaultBranch = "main";
        core = {
          editor = "nvim";
          autocrlf = "input";
        };
        pull.rebase = true;
        rebase.autoStash = true;
        credential."https://github.com" = {
          helper = "!${pkgs.gh}/bin/gh auth git-credential";
        };
        credential."https://gist.github.com" = {
          helper = "!${pkgs.gh}/bin/gh auth git-credential";
        };
      };
    };

    # Difftastic (git diff tool)
    difftastic = {
      enable = true;
      git.enable = true;
    };

    # Shell history
    atuin = {
      enable = true;
      settings = {
        filter_mode_shell_up_key_binding = "directory";
        dialect = "uk";
      };
    };

    # Neovim editor
    neovim = {
      enable = true;
      defaultEditor = true;
      viAlias = true;
      vimAlias = true;
      withRuby = false;
      withPython3 = false;
      sideloadInitLua = true;
    };

    # File manager
    yazi = {
      enable = true;
      shellWrapperName = "y";

      keymap.mgr.prepend_keymap = [
        {
          on = [
            "g"
            "p"
          ];
          run = "cd ~/Pictures/";
        }
        {
          on = [
            "g"
            "f"
          ];
          run = "cd ~/Documents/";
        }
        {
          on = [
            "g"
            "n"
          ];
          run = "cd ~/Development/";
        }
        {
          on = "<C-n>";
          run = "shell -- dragon-drop -x -i -T %h";
        }
        {
          on = [
            "g"
            "r"
          ];
          run = ''shell -- ya emit cd "$(git rev-parse --show-toplevel)"'';
        }
        {
          on = [
            "g"
            "u"
          ];
          run = "cd ~/.local/share/uraeda/Uraeda";
          desc = "Go to Uraeda";
        }
      ];

      settings = {
        mgr = {
          show_hidden = true;
          linemode = "mtime";
        };
        preview = {
          max_width = 1000;
          max_height = 1000;
        };
      };
    };
  };
}
