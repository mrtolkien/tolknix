-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/Configuring/Basics/Autostart/

-- Autostart necessary processes (like notifications daemons, status bars, etc.)
-- Or execute your favorite apps at launch like this:
--
hl.on("hyprland.start", function()
	hl.exec_cmd("gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'")
	hl.exec_cmd("gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'")
	-- Unlocks the KDE wallet with the login password. It comes from pacman's
	-- kwallet-pam, and does nothing without it: ksecretd then starts on demand
	-- (see linux/desktop.nix) and asks for the wallet's password.
	hl.exec_cmd("/usr/lib/pam_kwallet_init")
	hl.exec_cmd("solaar --window=hide")
	hl.exec_cmd("noctalia")
	hl.exec_cmd("flatpak run com.todoist.Todoist")
	hl.exec_cmd("flatpak run com.discordapp.Discord")
	hl.exec_cmd("pear-desktop")
	hl.exec_cmd("beeper")
end)
