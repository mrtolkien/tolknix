{ pkgs, username, ... }:

{
  # Nix is installed and updated by the Determinate installer, so nix-darwin
  # does not manage it: nix.* options such as nix.gc are unavailable. Collect
  # garbage manually.
  nix.enable = false;

  # Enable fonts dir
  fonts.packages = with pkgs; [ monaspace ];

  # The platform the configuration will be used on.
  nixpkgs.hostPlatform = "aarch64-darwin";
  nixpkgs.config.allowUnfree = true;

  programs.fish = {
    enable = true;
    # Translate the system's shell init into fish at build time. Without it,
    # foreign-env started bash three times in every new shell, about 40 ms.
    useBabelfish = true;
  };
  environment.shells = [ pkgs.fish ];

  users.knownUsers = [ username ];
  users.users.${username} = {
    name = username;
    uid = 501;
    gid = 20;
    home = "/Users/${username}";
    shell = pkgs.fish;
  };

  # The Mac never sleeps: timers, scheduled agent sessions and release builds run
  # at any hour. Its displays still turn off after 10 minutes.
  power.sleep = {
    computer = "never";
    display = 10;
  };

  system = {
    primaryUser = username;
    stateVersion = 4;

    # MacOS system configuration
    defaults = {
      NSGlobalDomain = {
        AppleShowAllExtensions = true;
        ApplePressAndHoldEnabled = false;
        AppleKeyboardUIMode = 3;

        KeyRepeat = 1;

        InitialKeyRepeat = 12;

        # The macOS menu bar hides and slides over OmniWM's workspace bar when
        # the pointer touches the top edge, with the real app menus and menu
        # bar icons. OmniWM's bar uses windowLevel = "floating" for that,
        # which stays above tiled windows that scroll past the top edge.
        _HIHideMenuBar = true;
      };

      dock = {
        autohide = true;
        show-recents = false;
        # The Dock holds the daily applications and nothing else.
        persistent-apps = [
          "/Applications/Ghostty.app"
          "/Applications/T3 Code (Beta).app"
          "/Applications/Orion.app"
          "/Applications/Obsidian.app"
          "/Applications/Todoist.app"
          "/Applications/Beeper Desktop.app"
          "/Applications/Discord.app"
        ];
        persistent-others = [ ];
        showhidden = true;
        launchanim = true;
        orientation = "left";
        tilesize = 48;
        # AeroSpace keeps the windows of hidden workspaces in a corner of the
        # screen. Grouping by application keeps Mission Control readable, and
        # a fixed order of Spaces keeps macOS from moving them around.
        expose-group-apps = true;
        mru-spaces = false;
      };

      finder = {
        AppleShowAllExtensions = true;
        FXEnableExtensionChangeWarning = false;
        FXPreferredViewStyle = "Nlsv";
        QuitMenuItem = true;
      };

      trackpad = {
        TrackpadThreeFingerDrag = false;
      };

      CustomUserPreferences = {
        # System Settings > Menu Bar > Show menu bar background: the revealed
        # menu bar gets a blurred background that covers OmniWM's bar below it.
        NSGlobalDomain.SLSMenuBarUseBlurredAppearance = true;

        # Command + Space belongs to Raycast: turn off Spotlight's shortcut
        # (symbolic hotkey 64) and give the same chord to Raycast (key code 49
        # is Space). Raycast reads its hotkey when it starts.
        "com.apple.symbolichotkeys".AppleSymbolicHotKeys = {
          "64" = {
            enabled = false;
            value = {
              parameters = [
                32
                49
                1048576
              ];
              type = "standard";
            };
          };
          # Control + Up belongs to OmniWM's Overview (init.luau): turn off
          # Mission Control (32) and its slow-motion variant with Shift (34).
          # Key code 126 is Up Arrow.
          "32" = {
            enabled = false;
            value = {
              parameters = [
                65535
                126
                8650752
              ];
              type = "standard";
            };
          };
          "34" = {
            enabled = false;
            value = {
              parameters = [
                65535
                126
                8781824
              ];
              type = "standard";
            };
          };
          # Print Screen on a PC keyboard sends F13 (key code 105) to macOS.
          # It starts "Copy picture of selected area to clipboard" (31): drag
          # a zone, or press Space and click a window. 8388608 marks a
          # function key with no modifier.
          "31" = {
            enabled = true;
            value = {
              parameters = [
                65535
                105
                8388608
              ];
              type = "standard";
            };
          };
          # F14 starts "Copy picture of screen to clipboard" (29). Scroll
          # Lock, on the Y key of the Dokodemo's fn layer, reaches macOS as
          # F14. Key code 107 is F14.
          "29" = {
            enabled = true;
            value = {
              parameters = [
                65535
                107
                8388608
              ];
              type = "standard";
            };
          };
          # F14 lowers display brightness by default (53): turn that off. The
          # keyboard's brightness keys send media codes and do not use it.
          "53" = {
            enabled = false;
            value = {
              parameters = [
                65535
                107
                8388608
              ];
              type = "standard";
            };
          };
        };
        "com.raycast.macos".raycastGlobalHotkey = "Command-49";
      };
    };

    keyboard = {
      enableKeyMapping = true;
    };

    # Make the running session read the changed shortcuts without a logout.
    # activateSettings also writes the macOS mouse speed over BetterMouse's own
    # acceleration, which makes the pointer crawl, so BetterMouse restarts
    # afterwards to apply its settings again.
    activationScripts.postActivation.text = ''
      sudo -u ${username} /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u

      if pgrep -xqu ${username} BetterMouse; then
        echo >&2 "restarting BetterMouse..."
        pkill -xu ${username} BetterMouse || true
        for _ in $(seq 1 25); do
          pgrep -xqu ${username} BetterMouse || break
          sleep 0.2
        done
        launchctl asuser "$(id -u -- ${username})" sudo --user=${username} -- open -g -a BetterMouse || true
      fi
    '';
  };

}
