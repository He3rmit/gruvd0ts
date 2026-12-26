-- HOST-SPECIFIC CONFIG — Unified Template
-- -------------------------------
-- Shared starter for laptops and desktops. Hardware capability flags live in
-- profile.conf; everything here is either universal or a harmless no-op when
-- the hardware is absent (e.g. touchpad/brightness binds on a desktop).
-- Run `hyprctl monitors all` to find your precise display names and adjust
-- monitor.lua accordingly.

-- Source the dynamic touchpad state (only created when HAS_TOUCHPAD=true;
-- harmless no-op on desktops without a touchpad).
pcall(require, "touchpad")

-- 1. Input: Hardware Quirks

-- Media & Audio Controls (standard keyboard keys)
hl.bind(mainMod .. " + ALT + M", hl.dsp.exec_cmd("~/.config/hypr/scripts/mirror-hotplug.sh")) -- Display Projection Menu (Mirror / Extend)
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness.sh up"), { locked = true, repeating = true }) -- Screen Brightness Up
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness.sh down"), { locked = true, repeating = true }) -- Screen Brightness Down
hl.bind("XF86PowerOff", hl.dsp.exec_cmd("~/.config/hypr/scripts/power-menu.sh")) -- Power / Session Menu (Rofi)

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("~/.config/hypr/scripts/volume.sh up"), { locked = true, repeating = true }) -- Volume Up
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("~/.config/hypr/scripts/volume.sh down"), { locked = true, repeating = true }) -- Volume Down
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("~/.config/hypr/scripts/volume.sh toggle"), { locked = true }) -- Mute Audio Output
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("~/.config/hypr/scripts/mic.sh toggle"), { locked = true }) -- Mute Microphone
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true }) -- Media Next
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true }) -- Media Play / Pause
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true }) -- Media Play / Pause
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true }) -- Media Previous
hl.bind("code:202", hl.dsp.exec_cmd("~/.config/hypr/scripts/touchpad-toggle.sh"), { locked = true, ignore_mods = true }) -- Toggle Touchpad

hl.config({
    input = {
        -- Touchpad settings are ignored by Hyprland when no touchpad exists.
        touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            drag_lock = true,
            disable_while_typing = true,
        },
        accel_profile = "adaptive",
        sensitivity = 0.5, -- set to 0 if you prefer the previous desktop default
    },
})

-- Optional keyboard layout override (applies on `hyprctl reload`, no re-stow):
-- hl.config({
--     input = {
--         kb_layout = "us",
--         kb_variant = "",
--         kb_options = "", -- e.g. "grp:alt_shift_toggle,caps:escape"
--     },
-- })

-- 2. Host-Specific Environment Variables
-- Example: Force screencasting to use Shared Memory (SHM) to fix EGL_BAD_MATCH CPU spikes on Intel
-- hl.env("XDG_DESKTOP_PORTAL_HYPRLAND_FORCE_SHM", 1)

-- 3. Host-Specific Autostart Daemons
-- Launch background tools specific to this machine (e.g. RGB controllers, fan management,
-- laptop bluetooth applet).
-- hl.exec_cmd("(sleep 2 && exec blueman-applet) &")
-- hl.exec_cmd("openrgb --profile default -b 50 &")
-- hl.exec_cmd("corectrl --minimize-systray &")
