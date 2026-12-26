-- -----------------------------------------------------
-- NVIDIA DRIVER CONFIGURATION (UNIFIED TEMPLATE)
-- -----------------------------------------------------
-- Only linked by the installer when an NVIDIA GPU is detected.
--
-- HYBRID LAPTOPS (iGPU + NVIDIA dGPU): leave these variables commented out so
-- the integrated GPU powers the display and decodes video while the NVIDIA GPU
-- can sleep. Launch heavy 3D apps on demand with `prime-run <command>`.
--
-- DESKTOP PCs (dedicated NVIDIA GPU driving all outputs): uncomment the three
-- lines below.

-- hl.env("LIBVA_DRIVER_NAME", "nvidia")
-- hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
-- hl.env("NVD_BACKEND", "direct")

-- NOTE: Do NOT set GBM_BACKEND="nvidia-drm" on modern Hyprland/Aquamarine (causes black screens).
