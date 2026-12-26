-- -----------------------------------------------------
-- AUTOSTART & SERVICES
-- -----------------------------------------------------

-- --- CORE SERVICES ---

-- --- CLIPBOARD & SCRIPTS ---

-- Note: Personalized Apps and Trays should be placed in your host-specific 
-- override file (e.g. hosts/your-host/hypr-host.lua) so they don't break 
-- other users' setups!

hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE")
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE")
    hl.exec_cmd("if [ -f /usr/lib/hyprpolkitagent/hyprpolkitagent ]; then exec /usr/lib/hyprpolkitagent/hyprpolkitagent; elif [ -f /usr/lib/polkit-kde-authentication-agent-1 ]; then exec /usr/lib/polkit-kde-authentication-agent-1; fi")
    hl.exec_cmd("if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active --quiet gnome-keyring-daemon.socket; then :; else gnome-keyring-daemon --start --components=secrets & fi")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("~/.config/hypr/scripts/media-idle-inhibit.sh &")
    hl.exec_cmd("command -v hyprsunset >/dev/null 2>&1 && [ -s \"$HOME/.config/hypr/hyprsunset.conf\" ] && hyprsunset")
    hl.exec_cmd("command -v nm-applet >/dev/null 2>&1 && nm-applet --indicator &") -- optional: network-manager-applet
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    hl.exec_cmd("xhost +si:localuser:root")
    hl.exec_cmd("~/.config/hypr/scripts/wallpaper-selector.sh --init")
    hl.exec_cmd("killall waybar; exec waybar")
    hl.exec_cmd("if command -v mako >/dev/null 2>&1 && ! pgrep -x mako >/dev/null 2>&1; then mako; fi")
    hl.exec_cmd("~/.config/hypr/scripts/wallpaper-power-watcher.sh &")
end)

