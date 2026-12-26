-- Host-Specific Visual Overrides (neutral stub)
-- ──────────────────────────────────────────────────────────────────────────────
-- Core defaults live in hyprland/modules/visuals.lua (tearing, VRR, animations,
-- direct scanout, xwayland scaling). Override only what this machine needs.
-- ──────────────────────────────────────────────────────────────────────────────

-- Example: weak GPU / battery saver
-- hl.config({
--     decoration = {
--         blur = { enabled = false },
--         shadow = { enabled = false },
--     },
--     animations = { enabled = false },
-- })

-- Example: FreeSync / G-Sync display (0 = off, 1 = always, 2 = fullscreen only)
-- hl.config({
--     misc = { vrr = 2 },
-- })

-- Example: NVIDIA / multi-monitor flicker mitigation
-- hl.config({
--     render = { direct_scanout = false },
--     cursor = { no_hardware_cursors = true },
-- })
