#!/usr/bin/env python3
"""
Active Window Switcher (Wayland Native for Hyprland)
Features:
  - Discovers all open windows across all workspaces & monitors via hyprctl.
  - Sorted by Most-Recently-Used (MRU) focus history.
  - Displays Workspace badges, window titles, app classes, and high-res icons.
  - Enter: Instantly focus and switch to the selected window's workspace.
  - Alt+Delete: Remotely close the selected window without switching to it (switcher stays open).
  - Alt+Shift+Delete: Close ALL listed windows and exit.
  - Alt+W: Pull the selected window to the current active/special workspace (switcher stays open).
  - Footnote (revisit): a force-kill-on-selected variant (hl.dsp.window.kill) was prototyped
    and removed because a Shift+letter rofi chord is typed into the entry instead of binding;
    if revisited, use a non-ambiguous chord (e.g. Alt+k) or the proper uppercase/keysym.
"""

import json
import os
import subprocess
import sys

ROFI_THEME = os.path.expanduser("~/.config/rofi/themes/window.rasi")
CACHE_FILE = "/tmp/rofi_window_apps.json"


def get_icon_map():
    """Builds a class-to-icon lookup from cached desktop applications."""
    icon_map = {
        "zen": "zen",
        "zen-browser": "zen",
        "antigravity-ide": "antigravity-ide",
        "kitty": "kitty",
        "thunar": "org.xfce.thunar",
        "firefox": "firefox",
        "chromium": "chromium",
        "google-chrome": "google-chrome",
        "discord": "discord",
        "spotify": "spotify",
        "steam": "steam",
        "code": "vscode",
    }
    if os.path.exists(CACHE_FILE):
        try:
            with open(CACHE_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            for app in data.get("apps", []):
                desktop = os.path.basename(app.get("desktop", "")).replace(".desktop", "").lower()
                icon = app.get("icon", "")
                if desktop and icon:
                    icon_map[desktop] = icon
                name = app.get("name", "").lower()
                if name and icon:
                    icon_map[name] = icon
        except Exception:
            pass
    return icon_map


def _hypr(expr: str):
    """Run a Hyprland Lua dispatch expression (0.57+ API)."""
    subprocess.run(
        ["hyprctl", "dispatch", expr],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def focus_window(address: str):
    """Focus/switch to the selected window (Hyprland 0.57+ Lua dispatcher)."""
    _hypr(f'hl.dsp.focus({{ window = "address:{address}" }})')


def close_window(address: str):
    """Close the selected window without switching to it (Lua dispatcher)."""
    _hypr(f'hl.dsp.window.close({{ window = "address:{address}" }})')


def pull_window(address: str, ws_id):
    """Move the selected window to the active workspace (silent pull, Lua dispatcher)."""
    ws_lit = str(ws_id) if isinstance(ws_id, int) else f'"{ws_id}"'
    _hypr(f'hl.dsp.window.move({{ window = "address:{address}", workspace = {ws_lit} }})')


def active_workspace_id():
    """Return the active workspace id, or None on failure."""
    try:
        raw = subprocess.check_output(["hyprctl", "activeworkspace", "-j"], stderr=subprocess.DEVNULL)
        return json.loads(raw).get("id")
    except Exception:
        return None


def focused_special_workspace():
    """Return the focused monitor's active special workspace name, or None."""
    try:
        raw = subprocess.check_output(["hyprctl", "monitors", "-j"], stderr=subprocess.DEVNULL)
        for monitor in json.loads(raw):
            if monitor.get("focused"):
                special = monitor.get("specialWorkspace") or {}
                return special.get("name") or None
    except Exception:
        pass
    return None


def fetch_clients():
    """Return MRU-sorted valid windows, or exit(1) with a notification on error."""
    try:
        raw = subprocess.check_output(["hyprctl", "clients", "-j"], stderr=subprocess.DEVNULL)
        clients = json.loads(raw)
    except Exception as e:
        subprocess.run(["notify-send", "-a", "Window Switcher", "Hyprctl Error", str(e)])
        sys.exit(1)
    valid = [
        c for c in clients
        if c.get("mapped", True) and c.get("title") and not c.get("hidden", False)
    ]
    valid.sort(key=lambda c: c.get("focusHistoryID", 999))
    return valid


def build_menu(valid_clients, icon_map):
    """Build the rofi input string and a display->client lookup."""
    display_map = {}
    rofi_lines = []
    for c in valid_clients:
        ws_name = c.get("workspace", {}).get("name", "?")
        if ws_name.startswith("special:"):
            ws_label = f"[{ws_name.replace('special:', '')}]"
        else:
            ws_label = f"[{ws_name}]"

        title = c.get("title", "").strip()
        if len(title) > 68:
            title = title[:65] + "..."

        cls = c.get("class", "").strip()
        display = f"{ws_label:<5}  {title}  ({cls})"
        display_map[display] = c

        cls_lower = cls.lower()
        icon = icon_map.get(cls_lower, cls_lower)

        addr = c.get("address", "")
        meta = f"{cls} {ws_name} {title}"
        rofi_lines.append(f"{display}\0icon\x1f{icon}\x1finfo\x1f{addr}\x1fmeta\x1f{meta}")

    return "\n".join(rofi_lines), display_map


def resolve_target(raw_out, valid_clients, display_map):
    s = raw_out.strip()
    if not s or s == "-1":
        return valid_clients[1] if len(valid_clients) > 1 else valid_clients[0]
    if s in display_map:
        return display_map[s]
    q = s.lower()
    for client in valid_clients:
        c_class = client.get("class", "").lower()
        c_title = client.get("title", "").lower()
        if q == c_class or q in c_title or q in c_class:
            return client
    return valid_clients[1] if len(valid_clients) > 1 else valid_clients[0]


def notify(icon: str, title: str, body: str):
    subprocess.Popen(
        ["notify-send", "-a", "Window Switcher", "-i", icon, title, body],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def main():
    icon_map = get_icon_map()
    closed_addresses = set()

    while True:
        valid_clients = fetch_clients()
        # Graceful close (WM_DELETE) is async; hide windows we just asked to close so
        # the refreshed list gives immediate feedback. They reappear next session
        # if the app refused to exit.
        if closed_addresses:
            valid_clients = [c for c in valid_clients if c.get("address") not in closed_addresses]
        if not valid_clients:
            subprocess.run([
                "notify-send",
                "-a", "Window Switcher",
                "-i", "preferences-system-windows",
                "Window Switcher",
                "No active windows found.",
            ])
            sys.exit(0)

        rofi_input, display_map = build_menu(valid_clients, icon_map)

        ws_id = active_workspace_id()
        pull_ws = focused_special_workspace() or ws_id
        mesg = "Enter: Focus  |  Alt+Delete: Close  |  Alt+Shift+Delete: Close All  |  Alt+W: Pull here"
        if pull_ws is not None:
            mesg += f" (ws {pull_ws})"
        mesg += "  |  Esc: Cancel"

        rofi_cmd = [
            "rofi",
            "-dmenu",
            "-i",
            "-p", "󰍹 Windows",
            "-show-icons",
            "-kb-custom-1", "Alt+Delete",
            "-kb-custom-2", "Alt+w",
            "-kb-custom-3", "Alt+Shift+Delete",
            "-mesg", mesg,
        ]

        if os.path.exists(ROFI_THEME):
            rofi_cmd.extend(["-theme", ROFI_THEME])

        # If 2 or more windows exist, pre-select index 1 (previous window) for quick toggle
        if len(valid_clients) > 1:
            rofi_cmd.extend(["-selected-row", "1"])

        try:
            proc = subprocess.run(
                rofi_cmd,
                input=rofi_input,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                check=False,
            )
        except Exception as e:
            subprocess.run(["notify-send", "-a", "Window Switcher", "Rofi Error", str(e)])
            sys.exit(1)

        # Alt+Delete → close selected window, then refresh and stay open
        if proc.returncode == 10:
            target = resolve_target(proc.stdout, valid_clients, display_map)
            if target:
                close_window(target["address"])
                closed_addresses.add(target["address"])
                notify("window-close", "Window Terminated", f"Closed {target.get('title', 'window')}")
            continue

        # Alt+W → pull selected window to the focused special/active workspace, then refresh
        if proc.returncode == 11:
            target = resolve_target(proc.stdout, valid_clients, display_map)
            if target and pull_ws is not None:
                pull_window(target["address"], pull_ws)
                notify("go-next", "Window Pulled", f"Moved {target.get('title', 'window')} to workspace {pull_ws}")
            continue

        # Alt+Shift+Delete → close every listed window and exit
        if proc.returncode == 12:
            count = len(valid_clients)
            for client in valid_clients:
                close_window(client["address"])
            notify("window-close", "All Windows Closed", f"Closed {count} window(s)")
            sys.exit(0)

        # Esc / cancel
        if proc.returncode != 0:
            sys.exit(0)

        # Enter → focus selected window and exit
        target = resolve_target(proc.stdout, valid_clients, display_map)
        if target:
            focus_window(target["address"])
        return


if __name__ == "__main__":
    main()
