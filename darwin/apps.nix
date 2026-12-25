{ username, ... }:

{
  # Graphical applications of the workstation, installed by Homebrew casks.
  # Homebrew itself is installed by nix-homebrew (see flake.nix).

  nix-homebrew = {
    enable = true;
    user = username;
    # Its fish integration ran `brew shellenv` in every new shell, about 17 ms;
    # darwin/home.nix sets the same variables directly.
    enableFishIntegration = false;
  };

  homebrew = {
    enable = true;

    # Applications removed from this list stay installed; remove them with
    # `brew uninstall --cask <name>`.
    onActivation.cleanup = "none";

    casks = [
      # Daily: the counterparts of the Linux desktop
      "ghostty"
      "omniwm" # Tiling window manager, workspace bar and borders
      "raycast" # Launcher, in place of Vicinae
      "google-chrome"
      "firefox"
      "obsidian"
      "beeper"
      "discord"
      "todoist-app"
      "t3-code"
      "codex" # T3 Code's second provider; Claude Code installs itself in ~/.local
      "handy" # Speech to text
      "tailscale-app"
      "orbstack" # Docker engine and CLI
      "bettermouse"
      "betterdisplay"

      # Making
      "freecad"
      "kicad"
      "blender"
      "orcaslicer"
      "godot"

      # Media and leisure
      "obs"
      "steam"

      # TODO: TEMP
      "orion"
    ];
  };
}
