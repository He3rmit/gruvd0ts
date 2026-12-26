-- -----------------------------------------------------
-- MONITOR CONFIGURATION (UNIFIED TEMPLATE)
-- -----------------------------------------------------
-- Run 'hyprctl monitors all' in your terminal to find your exact display
-- connectors, then replace the universal default below with explicit rules.
--
-- The universal default uses output = "" (Hyprland's wildcard for every
-- connected display) with position = "auto", which auto-detects the primary
-- display at its preferred mode and refresh rate.

-- --- UNIVERSAL DEFAULT (keep this to ensure something always displays) ---
hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = "1",
})

-- --- EXAMPLES ---
-- Single display (laptop or desktop):
-- hl.monitor({ output = "DP-1", mode = "preferred", position = "0x0", scale = "1" })

-- High-DPI display (4K or Retina, 1.5x / 2x fractional scaling):
-- hl.monitor({ output = "eDP-1", mode = "preferred", position = "0x0", scale = "1.5" })

-- Dual monitor setup (main + secondary to the right):
-- hl.monitor({ output = "DP-1", mode = "preferred", position = "0x0", scale = "1" })
-- hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "2560x0", scale = "1" })

-- Portrait / vertical monitor (rotated 90 degrees counter-clockwise):
-- hl.monitor({ output = "DP-2", mode = "preferred", position = "2560x0", scale = "1", transform = 1 })

-- Mirroring (presentations / projectors):
-- hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "auto", scale = "1", mirror = "DP-1" })
