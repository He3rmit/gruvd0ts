#!/usr/bin/env python3
"""Regression coverage for the completed TASK_003 implementation."""

import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parents[1]
CLIPHIST_SCRIPT = REPO_ROOT / "hyprland/scripts/cliphist-rofi.sh"
ACTION_MENU = REPO_ROOT / "hyprland/scripts/action-menu.sh"
POWER_MENU = REPO_ROOT / "hyprland/scripts/power-menu.sh"
VOLUME_SCRIPT = REPO_ROOT / "hyprland/scripts/volume.sh"
BRIGHTNESS_SCRIPT = REPO_ROOT / "hyprland/scripts/brightness.sh"
MIC_SCRIPT = REPO_ROOT / "hyprland/scripts/mic.sh"
MAKO_CONFIG = REPO_ROOT / "core/mako/config"
WAYBAR_CONFIG = REPO_ROOT / "core/waybar/config.jsonc"
WAYBAR_STYLE = REPO_ROOT / "core/waybar/style.css"


class ClipboardPinTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.home = self.root / "home"
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        self.history = self.root / "history.tsv"
        self.history.write_text("10\tfirst text\n20\tsecond text\n30\tthird text\n", encoding="utf-8")
        self._write_stub(
            "cliphist",
            """#!/bin/bash
case "$1" in
    list) cat "$CLIPHIST_HISTORY" ;;
    decode) awk -F '\\t' -v id="$2" '$1 == id { print $2; exit }' "$CLIPHIST_HISTORY" ;;
    delete) cat >/dev/null ;;
    wipe) : ;;
esac
""",
        )
        self._write_stub(
            "rofi",
            """#!/bin/bash
cat > "$ROFI_INPUT_FILE"
countf="${ROFI_INPUT_FILE}.count"
n=$(cat "$countf" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$countf"
if [ "$n" -eq 1 ]; then
    printf '%s' "$ROFI_SELECTION"
    exit "$ROFI_EXIT_CODE"
fi
printf '%s' ""
exit 0
""",
        )
        self._write_stub("pgrep", "#!/bin/bash\nexit 1\n")
        self._write_stub("hyprctl", "#!/bin/bash\nexit 0\n")
        self._write_stub("notify-send", "#!/bin/bash\nexit 0\n")

    def tearDown(self):
        self.temp_dir.cleanup()

    def _write_stub(self, name, content):
        stub = self.bin_dir / name
        stub.write_text(content, encoding="utf-8")
        stub.chmod(0o755)

    def _run_clipboard(self, selection="", exit_code=0):
        rofi_input = self.root / f"rofi-input-{os.getpid()}-{len(list(self.root.glob('rofi-input-*')))}"
        env = os.environ.copy()
        env.update(
            {
                "HOME": str(self.home),
                "PATH": f"{self.bin_dir}:/usr/bin:/bin",
                "CLIPHIST_HISTORY": str(self.history),
                "ROFI_INPUT_FILE": str(rofi_input),
                "ROFI_SELECTION": selection,
                "ROFI_EXIT_CODE": str(exit_code),
            }
        )
        result = subprocess.run(
            ["bash", str(CLIPHIST_SCRIPT)],
            capture_output=True,
            check=False,
            env=env,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return rofi_input.read_bytes()

    def test_pins_are_listed_first_and_missing_or_empty_files_are_safe(self):
        pins_file = self.home / ".local/share/cliphist-pins"
        pins_file.parent.mkdir(parents=True)
        pins_file.write_text("30\n", encoding="utf-8")
        pinned_output = self._run_clipboard()
        pinned_text = pinned_output.decode("utf-8")
        pinned_rows = pinned_text.splitlines()
        self.assertEqual([row.split("\t", 1)[0] for row in pinned_rows], ["30", "10", "20"])
        self.assertIn("󰐃 ", pinned_rows[0])

        pins_file.unlink()
        missing_output = self._run_clipboard().decode("utf-8")
        self.assertEqual(
            [row.split("\t", 1)[0] for row in missing_output.splitlines()],
            ["10", "20", "30"],
        )
        self.assertTrue(pins_file.is_file())

        pins_file.write_text("", encoding="utf-8")
        empty_output = self._run_clipboard().decode("utf-8")
        self.assertNotIn("󰐃 ", empty_output)

    def test_alt_s_adds_then_removes_selected_pin(self):
        pins_file = self.home / ".local/share/cliphist-pins"
        self._run_clipboard("20\tsecond text", exit_code=15)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "20\n")

        self._run_clipboard("20\tsecond text", exit_code=15)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "")

    def test_delete_and_wipe_update_pins(self):
        pins_file = self.home / ".local/share/cliphist-pins"
        pins_file.parent.mkdir(parents=True)
        pins_file.write_text("10\n20\n30\n", encoding="utf-8")

        self._run_clipboard("20\tsecond text", exit_code=10)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "10\n30\n")

        self._run_clipboard("10\tfirst text", exit_code=10)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "30\n")

        self._run_clipboard("30\tthird text", exit_code=10)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "")

        pins_file.write_text("10\n30\n", encoding="utf-8")
        self._run_clipboard("10\tfirst text", exit_code=11)
        self.assertEqual(pins_file.read_text(encoding="utf-8"), "")


class ConfigAndWallpaperTests(unittest.TestCase):
    def test_mako_config_is_minimal_gruvbox(self):
        config = MAKO_CONFIG.read_text(encoding="utf-8")
        for needle in (
            "JetBrainsMono Nerd Font",
            "background-color=#282828",
            "text-color=#ebdbb2",
            "border-color=#d79921",
            "icon-path=/usr/share/icons/Gruvbox-Plus-Dark:/usr/share/icons/Papirus:/usr/share/icons/hicolor:/usr/share/pixmaps",
            "format=<b>%s</b>\\n%b",
            "[mode=dnd]",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, config)

    def test_canonical_waybar_config_and_flat_style(self):
        config = WAYBAR_CONFIG.read_text(encoding="utf-8")
        for needle in (
            '"wireplumber"',
            '"backlight"',
            '"battery"',
            '"mpris"',
            '"group/media"',
            '"mpris#long"',
            '"hide-leader-when-expanded"',
            '"group/audio"',
            '"group/extras"',
            '"custom/extras"',
            '"group/brightness"',
            '"pulseaudio/slider"',
            '"backlight/slider"',
            '"max-length": 28',
            '"max-length": 60',
            "{:%H:%M}",
            "~/.config/hypr/scripts/power-menu.sh",
            "kitty --class gruvd0ts-tui -e nmtui",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, config)
        for banned in (
            "swaync",
            "wlogout",
            "peripheral-monitor",
            "custom/notification",
            '"hyprland/window"',
            '"custom/windows"',
            '"group/volume"',
            '"on-click": "play-pause"',
        ):
            with self.subTest(banned=banned):
                self.assertNotIn(banned, config)
        self.assertFalse((REPO_ROOT / "core/waybar/common.jsonc").exists())
        self.assertFalse((REPO_ROOT / "core/waybar/layouts").exists())
        self.assertFalse((REPO_ROOT / "core/waybar/styles").exists())

        css = WAYBAR_STYLE.read_text(encoding="utf-8")
        for needle in (
            "#1d2021",
            "#282828",
            "#ebdbb2",
            "#d79921",
            "#fe8019",
            "#mpris",
            "#audio",
            "#extras",
            "#custom-extras",
            "#mpris.stopped",
            "#brightness",
            "#pulseaudio-slider trough",
            "#backlight-slider highlight",
        ):
            with self.subTest(css=needle):
                self.assertIn(needle, css)
        self.assertNotIn("@import", css)

    def test_notification_scripts_set_explicit_app_name(self):
        cases = (
            (VOLUME_SCRIPT, "Volume"),
            (BRIGHTNESS_SCRIPT, "Brightness"),
            (MIC_SCRIPT, "Microphone"),
        )
        for script, app in cases:
            text = script.read_text(encoding="utf-8")
            with self.subTest(script=script.name, app=app):
                self.assertIn(f'-a "{app}"', text)
        for script in (VOLUME_SCRIPT, MIC_SCRIPT):
            self.assertIn('MSG="Muted"', script.read_text(encoding="utf-8"))
        self.assertNotIn('"Volume muted"', VOLUME_SCRIPT.read_text(encoding="utf-8"))
        self.assertNotIn('"Microphone muted"', MIC_SCRIPT.read_text(encoding="utf-8"))

    def test_power_and_action_menus_use_selector(self):
        power = POWER_MENU.read_text(encoding="utf-8")
        action = ACTION_MENU.read_text(encoding="utf-8")
        self.assertIn("selector.rasi", power)
        self.assertNotIn("hyprlock", power)
        self.assertNotIn("Lock", power)
        for cmd in (
            "systemctl suspend",
            "systemctl hibernate",
            "systemctl reboot",
            "systemctl poweroff",
            "-theme-str",
            "columns: 5",
            "lines: 1",
        ):
            with self.subTest(power=cmd):
                self.assertIn(cmd, power)

        self.assertIn("selector.rasi", action)
        for token in (
            "gamemode.sh --toggle",
            "mirror-hotplug.sh",
            "recorder.sh",
            "presentation-mode",
            "presentation-mode-status",
            "hotspot-status",
            "mic.sh toggle",
            "volume.sh toggle",
            "volume.sh mute-status",
            "Mute Volume",
            "-theme-str",
            "columns: 3",
            "hyprsunset",
            "kitty --class gruvd0ts-tui -e nmtui",
            "kitty --class gruvd0ts-tui -e bluetoothctl",
            "makoctl",
            "hyprlock",
        ):
            with self.subTest(action=token):
                self.assertIn(token, action)

    def _write_stub(self, directory, name, content):
        stub = directory / name
        stub.write_text(content, encoding="utf-8")
        stub.chmod(0o755)

    @unittest.skipUnless(shutil.which("shellcheck"), "shellcheck is not installed")
    def test_cliphist_script_passes_shellcheck(self):
        result = subprocess.run(
            ["shellcheck", str(CLIPHIST_SCRIPT)],
            capture_output=True,
            check=False,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


class HotspotStatusTests(unittest.TestCase):
    def _run_status(self, env_values):
        with tempfile.TemporaryDirectory() as temp_dir:
            bin_dir = Path(temp_dir) / "bin"
            bin_dir.mkdir()
            stub = bin_dir / "nmcli"
            stub.write_text(
                "#!/usr/bin/env bash\n"
                "case \"$*\" in\n"
                "  \"-t -f TYPE device status\") printf '%s\\n' \"$NMCLI_DEVICES\" ;;\n"
                "  \"-t -f NAME connection show --active\") printf '%s\\n' \"$NMCLI_ACTIVE\" ;;\n"
                "  \"-g 802-11-wireless.mode connection show MyAP\") printf '%s\\n' \"$NMCLI_MODE\" ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            stub.chmod(0o755)
            env = os.environ.copy()
            env.update(
                {
                    "PATH": f"{bin_dir}:/usr/bin:/bin",
                    "NMCLI_DEVICES": "",
                    "NMCLI_ACTIVE": "",
                    "NMCLI_MODE": "",
                }
            )
            env.update(env_values)
            result = subprocess.run(
                ["bash", str(ACTION_MENU), "hotspot-status"],
                capture_output=True,
                check=False,
                env=env,
                text=True,
                timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            return result.stdout.strip()

    def test_hotspot_status_requires_wifi_and_active_ap(self):
        self.assertEqual(self._run_status({"NMCLI_DEVICES": "ethernet"}), "false")
        self.assertEqual(
            self._run_status(
                {"NMCLI_DEVICES": "wifi", "NMCLI_ACTIVE": "MyAP", "NMCLI_MODE": "ap"}
            ),
            "true",
        )
        self.assertEqual(
            self._run_status(
                {"NMCLI_DEVICES": "wifi", "NMCLI_ACTIVE": "MyAP", "NMCLI_MODE": "infrastructure"}
            ),
            "false",
        )
        self.assertEqual(self._run_status({"NMCLI_DEVICES": "wifi"}), "false")


class NotificationMenuTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.root = Path(self.temp_dir.name)
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        self.home = self.root / "home"
        self.home.mkdir()
        self.calls = self.root / "mako-calls.log"
        self.notify_log = self.root / "notify.log"
        self.rofi_input = self.root / "rofi-input"
        self.rofi_menu_input = self.root / "rofi-menu-input"
        self.rofi_count = self.root / "rofi-count"
        self.wl_out = self.root / "wl-out"
        self._write_stub(
            "makoctl",
            """#!/bin/bash
printf '%s\\n' "$*" >> "$MAKO_CALLS"
if [ "${MAKO_RUNNING:-1}" != "1" ]; then
    echo "failed to connect to mako" >&2
    exit 1
fi
case "$1" in
    mode)
        if [ "${MAKO_DND:-0}" = "1" ]; then printf 'dnd\\n'; else printf 'default\\n'; fi
        ;;
    history) cat "$MAKO_HISTORY" ;;
esac
""",
        )
        self._write_stub(
            "rofi",
            """#!/bin/bash
n=$(cat "$ROFI_COUNT" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$ROFI_COUNT"
if [ "$n" -eq 1 ]; then
    cat > "$ROFI_MENU_INPUT"
    printf '%s' "$ROFI_MENU_SELECTION"
else
    cat > "$ROFI_INPUT"
    printf '%s' "$ROFI_HISTORY_SELECTION"
fi
""",
        )
        self._write_stub(
            "wl-copy",
            """#!/bin/bash
cat > "$WL_COPY_OUT"
""",
        )
        self._write_stub(
            "notify-send",
            """#!/bin/bash
printf '%s\\n' "$*" >> "$NOTIFY_LOG"
""",
        )

    def tearDown(self):
        self.temp_dir.cleanup()

    def _write_stub(self, name, content):
        stub = self.bin_dir / name
        stub.write_text(content, encoding="utf-8")
        stub.chmod(0o755)

    def _run(self, menu_selection, history_selection="", history_json="[]",
             mako_running="1", dnd="0"):
        history_file = self.root / "history.json"
        history_file.write_text(history_json, encoding="utf-8")
        env = os.environ.copy()
        env.update(
            {
                "HOME": str(self.home),
                "PATH": f"{self.bin_dir}:/usr/bin:/bin",
                "MAKO_CALLS": str(self.calls),
                "NOTIFY_LOG": str(self.notify_log),
                "MAKO_HISTORY": str(history_file),
                "MAKO_RUNNING": mako_running,
                "MAKO_DND": dnd,
                "ROFI_MENU_SELECTION": menu_selection,
                "ROFI_MENU_INPUT": str(self.rofi_menu_input),
                "ROFI_HISTORY_SELECTION": history_selection,
                "ROFI_INPUT": str(self.rofi_input),
                "ROFI_COUNT": str(self.rofi_count),
                "WL_COPY_OUT": str(self.wl_out),
            }
        )
        result = subprocess.run(
            ["bash", str(ACTION_MENU), "notifications"],
            capture_output=True,
            check=False,
            env=env,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result

    def _notifications(self):
        if not self.notify_log.exists():
            return ""
        return self.notify_log.read_text(encoding="utf-8")

    def _calls(self):
        if not self.calls.exists():
            return ""
        return self.calls.read_text(encoding="utf-8")

    def test_history_uses_json_and_app_name(self):
        payload = json.dumps(
            [
                {"app_name": "Brave", "summary": "Hello", "body": "World"},
                {"app_name": "Mako", "summary": "Only summary", "body": ""},
            ]
        )
        self._run("󰋼  History", "Brave: Hello — World", payload)
        self.assertIn("history -j", self._calls())
        self.assertNotIn("list", self._calls())
        lines = self.rofi_input.read_text(encoding="utf-8").splitlines()
        self.assertEqual(lines, ["Brave: Hello — World", "Mako: Only summary"])
        self.assertEqual(self.wl_out.read_text(encoding="utf-8"), "Brave: Hello — World")

    def test_empty_history_notifies(self):
        self._run("󰋼  History", "", "[]")
        self.assertIn("History is empty", self._notifications())
        self.assertFalse(self.rofi_input.exists())

    def test_mako_not_running_notifies(self):
        self._run("󰋼  History", "", "[]", mako_running="0")
        self.assertIn("mako is not running", self._notifications())
        self.assertNotIn("history", self._calls())

    def test_history_omits_redundant_or_generic_app_name(self):
        payload = json.dumps(
            [
                {"app_name": "notify-send", "summary": "Microphone", "body": "Muted"},
                {"app_name": "Volume", "summary": "Volume", "body": "80%"},
                {"app_name": "Brave", "summary": "Hello", "body": ""},
            ]
        )
        self._run("󰋼  History", "", payload)
        lines = self.rofi_input.read_text(encoding="utf-8").splitlines()
        self.assertEqual(
            lines,
            ["Microphone — Muted", "Volume — 80%", "Brave: Hello"],
        )

    def test_toggle_dnd_calls_mode_toggle(self):
        self._run("󰂚  Toggle DND (OFF)", dnd="0")
        self.assertIn("mode -t dnd", self._calls())

    def test_dnd_state_label_reflects_active_modes(self):
        self._run("󰂚  Toggle DND (ON)", dnd="1")
        menu = self.rofi_menu_input.read_text(encoding="utf-8")
        self.assertIn("Toggle DND (ON)", menu)
        self.assertNotIn("Toggle DND (OFF)", menu)


CONTRAST_GUARD = REPO_ROOT / "core/wal/contrast-guard.py"


def _load_contrast_guard():
    spec = importlib.util.spec_from_file_location("contrast_guard", CONTRAST_GUARD)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class ContrastGuardTests(unittest.TestCase):
    def _run_guard(self, cache_dir):
        result = subprocess.run(
            ["python3", str(CONTRAST_GUARD), "--cache-dir", str(cache_dir)],
            capture_output=True,
            check=False,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def _assert_consumers_exist(self, cache_dir):
        for name in ("colors.json", "colors.lua", "colors-rofi-dark.rasi", "colors-kitty.conf"):
            with self.subTest(name=name):
                path = cache_dir / name
                self.assertTrue(path.is_file(), f"missing {name}")
                self.assertGreater(path.stat().st_size, 0, f"empty {name}")

    def test_missing_cache_bootstraps_gruvbox_dark_fallback(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            cache = Path(temp_dir) / "wal"
            self._run_guard(cache)
            self._assert_consumers_exist(cache)

            data = json.loads((cache / "colors.json").read_text(encoding="utf-8"))
            self.assertEqual(data["special"]["background"].lower(), "#1d2021")
            self.assertEqual(data["special"]["foreground"].lower(), "#ebdbb2")
            self.assertEqual(data["special"]["cursor"].lower(), "#fe8019")
            for i in range(16):
                self.assertIn(f"color{i}", data["colors"])

            rasi = (cache / "colors-rofi-dark.rasi").read_text(encoding="utf-8")
            self.assertIn("background: #1d2021;", rasi)
            self.assertIn("rgba(29,32,33, 0.90)", rasi)

            kitty = (cache / "colors-kitty.conf").read_text(encoding="utf-8")
            self.assertIn("background   #1d2021", kitty)
            self.assertIn("foreground   #ebdbb2", kitty)

            lua = (cache / "colors.lua").read_text(encoding="utf-8")
            self.assertIn("local colors = {", lua)
            self.assertIn('background = "0xff1d2021"', lua)
            self.assertIn('foreground = "0xffebdbb2"', lua)

    def test_low_contrast_palette_is_raised_and_derived_files_regenerated(self):
        guard = _load_contrast_guard()
        with tempfile.TemporaryDirectory() as temp_dir:
            cache = Path(temp_dir) / "wal"
            cache.mkdir(parents=True)
            data = {
                "wallpaper": "/tmp/wall.jpg",
                "alpha": "100",
                "special": {
                    "background": "#000000",
                    "foreground": "#010101",
                    "cursor": "#020202",
                },
                "colors": {"color0": "#000000", **{f"color{i}": "#030303" for i in range(1, 16)}},
            }
            (cache / "colors.json").write_text(json.dumps(data), encoding="utf-8")

            self._run_guard(cache)
            self._assert_consumers_exist(cache)

            out = json.loads((cache / "colors.json").read_text(encoding="utf-8"))
            bg = out["special"]["background"]
            self.assertEqual(bg.lower(), "#000000")
            self.assertEqual(out["colors"]["color0"].lower(), "#000000")
            self.assertGreaterEqual(guard.contrast_ratio(out["special"]["foreground"], bg), 7.0 - 1e-6)
            for i in range(1, 16):
                with self.subTest(color=f"color{i}"):
                    self.assertGreaterEqual(
                        guard.contrast_ratio(out["colors"][f"color{i}"], bg), 3.0 - 1e-6
                    )

            fg = out["special"]["foreground"].lower()
            self.assertIn(fg, (cache / "colors-rofi-dark.rasi").read_text(encoding="utf-8"))
            self.assertIn(fg, (cache / "colors-kitty.conf").read_text(encoding="utf-8"))
            self.assertIn(fg.lstrip("#"), (cache / "colors.lua").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
