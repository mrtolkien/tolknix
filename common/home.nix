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

      # Enable vi keybindings, then load the tool integrations from a cache.
      # Their Home Manager integrations are off: each one ran its tool on every
      # new shell to print the same script, about 100 ms in total. The cache is
      # keyed by command line, and a store path changes when a tool is
      # upgraded, which starts a new cache file. To regenerate them, delete
      # ~/.cache/fish/init.
      interactiveShellInit = ''
        fish_vi_key_bindings

        function __source_cached_init
            set -l dir ~/.cache/fish/init
            set -l file $dir/(string escape --style=var -- "$argv")
            if not test -s $file
                mkdir -p $dir
                $argv >$file.tmp; and mv $file.tmp $file
            end
            source $file
        end

        __source_cached_init ${lib.getExe config.programs.zoxide.package} init fish
        if test "$TERM" != dumb -a "$TERM" != linux
            __source_cached_init ${lib.getExe config.programs.starship.package} init fish --print-full-init
            enable_transience
        end
        __source_cached_init ${lib.getExe config.programs.carapace.package} _carapace fish
        if not functions -q __direnv_export_eval
            __source_cached_init ${lib.getExe config.programs.direnv.package} hook fish
        end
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
        fish_add_path ~/go/bin # what `go env GOBIN` gives, without its 34 ms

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
    # The fish integrations of these four are loaded from a cache, in
    # fish.interactiveShellInit.
    direnv = {
      enable = true;
      enableFishIntegration = false;
    };
    zoxide = {
      enable = true;
      enableFishIntegration = false;
    };
    carapace = {
      enable = true;
      enableFishIntegration = false;
    };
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
      enableFishIntegration = false; # cached in fish.interactiveShellInit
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
          desc = "Go to Pictures";
        }
        {
          on = [
            "g"
            "f"
          ];
          run = "cd ~/Documents/";
          desc = "Go to Documents";
        }
        {
          on = [
            "g"
            "n"
          ];
          run = "cd ~/Development/";
          desc = "Go to Development";
        }
        {
          on = "<C-n>";
          run = "shell -- dragon-drop -x -i -T %h";
          for = "linux"; # darwin/home.nix has the macOS one
        }
        {
          # Yazi's own key for this, g f, goes to Documents
          on = [
            "g"
            "l"
          ];
          run = "follow";
          desc = "Follow hovered symlink";
        }
        {
          on = [
            "g"
            "r"
          ];
          run = ''shell -- ya emit cd "$(git rev-parse --show-toplevel)"'';
          desc = "Go to the Git root";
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
