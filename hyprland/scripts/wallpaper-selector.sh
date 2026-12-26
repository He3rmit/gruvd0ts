#!/usr/bin/env bash

CORE_WALL_DIR="$HOME/.config/wallpapers/library"
USER_WALL_DIR="$HOME/Pictures/Wallpapers"
CURRENT_WALLPAPER_FILE="$HOME/.config/wallpapers/.current_wallpaper"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
SCRIPT_ACTION="$1"

# Create user directory if missing to prevent find errors
mkdir -p "$USER_WALL_DIR"

is_on_battery() {
    local found_ac=0
    for ac in /sys/class/power_supply/A{C,DP,CAD}* /sys/class/power_supply/online; do
        if [[ -f "$ac/online" ]]; then
            found_ac=1
            if [[ $(cat "$ac/online" 2>/dev/null) -eq 1 ]]; then
                return 1 # Plugged into AC
            fi
        fi
    done
    [[ $found_ac -eq 1 ]] && return 0 # Found AC and it was offline

    for bat in /sys/class/power_supply/BAT*; do
        if [[ -f "$bat/status" ]]; then
            local status
            status=$(cat "$bat/status" 2>/dev/null)
            [[ "$status" == "Discharging" ]] && return 0
        fi
    done
    return 1 # Default to AC (e.g. desktop)
}

sync_power_state() {
    local notify_flag="$1"
    local paused="false"
    local notify_msg="Live Wallpaper Resumed (AC Power)"
    if is_on_battery; then
        paused="true"
        notify_msg="Live Wallpaper Paused (Battery Power)"
    fi

    local found_socket=0
    for sock in "$RUNTIME_DIR"/mpvpaper-*.sock; do
        if [[ -S "$sock" ]]; then
            found_socket=1
            if command -v socat >/dev/null 2>&1; then
                echo "{\"command\": [\"set_property\", \"pause\", $paused]}" | socat - UNIX-CONNECT:"$sock" >/dev/null 2>&1
            else
                python3 -c "
import socket
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect('$sock')
s.sendall(b'{\"command\": [\"set_property\", \"pause\", $paused]}\n')
s.close()
" 2>/dev/null
            fi
        fi
    done

    if [[ $found_socket -eq 1 && "$notify_flag" == "--notify" ]]; then
        notify-send -u low -i "preferences-desktop-wallpaper" -h string:x-canonical-private-synchronous:sys-wallpaper "Wallpaper" "$notify_msg" 2>/dev/null &
    fi
}

apply_wallpaper() {
    local wall="$1"
    if [[ -z "$wall" || ! -f "$wall" ]]; then
        return
    fi
    
    # Save current wallpaper state
    echo "$wall" > "$CURRENT_WALLPAPER_FILE"
    
    local monitors=$(hyprctl monitors -j | jq -r '.[].name')
    
    # Kill existing daemons smartly
    local had_proc=0
    if pgrep -x mpvpaper >/dev/null 2>&1 || pgrep -x swaybg >/dev/null 2>&1; then
        had_proc=1
        pkill -x mpvpaper 2>/dev/null
        pkill -x swaybg 2>/dev/null
    fi
    rm -f "$RUNTIME_DIR"/mpvpaper-*.sock 2>/dev/null
    [[ $had_proc -eq 1 ]] && sleep 0.1
    
    # Determine type
    local is_video=0
    if [[ "$wall" =~ \.(mp4|webm|mkv)$ ]]; then
        if command -v mpvpaper >/dev/null 2>&1; then
            is_video=1
        else
            wall="$CORE_WALL_DIR/dusk.jpg"
        fi
    fi
    
    for monitor in $monitors; do
        if [[ $is_video -eq 1 ]]; then
            # Video settings (using existing fade script if it exists)
            local fade_opt=""
            if [[ -f "$HOME/.config/wallpapers/fade.lua" ]]; then
                fade_opt="--script=$HOME/.config/wallpapers/fade.lua --script-opts=fade_duration=1.0"
            fi
            
            local sock="$RUNTIME_DIR/mpvpaper-${monitor}.sock"
            rm -f "$sock"

            # If launching on battery, start paused immediately to save power
            local pause_opt=""
            if is_on_battery; then
                pause_opt="--pause=yes"
            fi

            # Using both loop-file and loop-playlist, plus keep-open to prevent premature exiting
            # Added hwdec=auto-safe to enable GPU decoding and reduce CPU draw from ~23% to <1%
            # Added input-ipc-server for zero-restart pause/resume when power source toggles
            mpvpaper -p -f "$monitor" "$wall" \
                -o "--no-audio --hwdec=auto-safe $pause_opt --input-ipc-server=$sock --loop-file=inf --loop-playlist=inf --keep-open=yes --fullscreen --panscan=1.0 --no-osc --no-osd-bar \
                    --geometry=100%x100% $fade_opt"
        else
            # Static image settings (swaybg is lighter and more stable for images)
            swaybg -o "$monitor" -i "$wall" -m fill &
        fi
    done
    
    # Disown swaybg if it was launched (shell bg)
    if [[ $is_video -eq 0 ]]; then
        disown -a
    fi
    
    # Extract colors and theme the system
    local wal_target="$wall"

    if [[ $is_video -eq 1 ]]; then
         local cname="${wall##*/}"
         if [[ -f "$HOME/.cache/wallpaper-thumbnails/${cname}.jpg" ]]; then
             wal_target="$HOME/.cache/wallpaper-thumbnails/${cname}.jpg"
         fi
    fi

    # Run pywal silently, skip its own wallpaper setting (-n)
    if command -v wal &>/dev/null; then
        wal -q -n -i "$wal_target"
    fi

    # Enforce the contrast floor and regenerate missing Pywal consumers
    # (colors.json, colors.lua, colors-rofi-dark.rasi, colors-kitty.conf),
    # falling back to Gruvbox Dark when pywal has not produced colors yet.
    local guard="$HOME/.config/wal/contrast-guard.py"
    if [[ -f "$guard" ]]; then
        local guard_err
        if ! guard_err=$(python3 "$guard" 2>&1); then
            printf 'contrast-guard failed: %s\n' "${guard_err:-unknown error}" >&2
            notify-send -a "Wallpaper" -u critical "Pywal Contrast Guard Failed" "${guard_err:-unknown error}" 2>/dev/null || true
        fi
    fi

    # Copy the dynamically generated hyprland variables to the permanent source
    if [[ -f "$HOME/.cache/wal/colors.lua" ]]; then
        mkdir -p "$HOME/.config/hypr/modules"
        cp "$HOME/.cache/wal/colors.lua" "$HOME/.config/hypr/modules/colors.lua" 2>/dev/null || true
    fi

    # Hot reload UI to fetch new colors
    pkill -SIGUSR2 waybar
    makoctl reload 2>/dev/null || true
    [[ "$SCRIPT_ACTION" != "--init" ]] && hyprctl reload 2>/dev/null
}

if [[ "$1" == "--power-sync" ]]; then
    sync_power_state "$2"
    exit 0
fi

if [[ "$1" == "--set" && -n "$2" ]]; then
    apply_wallpaper "$2"
    exit 0
fi

if [[ "$1" == "--init" ]]; then
    wall=""
    if [[ -f "$CURRENT_WALLPAPER_FILE" ]]; then
        wall=$(cat "$CURRENT_WALLPAPER_FILE")
    fi
    if [[ -z "$wall" || ! -f "$wall" ]]; then
        # Default fallback (Explicitly use static image from core)
        wall="$CORE_WALL_DIR/dusk.jpg"
        if [[ ! -f "$wall" ]]; then
            wall=$(find -L "$CORE_WALL_DIR" "$USER_WALL_DIR" -type f 2>/dev/null | head -n 1)
        fi
    fi
    apply_wallpaper "$wall"
    exit 0
fi

# Show rofi menu
CACHE_DIR="$HOME/.cache/wallpaper-thumbnails"
mkdir -p "$CACHE_DIR"

wall_exts=( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' )
if command -v mpvpaper >/dev/null 2>&1; then
    wall_exts+=( -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' )
fi
all_walls=$(find -L "$CORE_WALL_DIR" "$USER_WALL_DIR" -type f \( "${wall_exts[@]}" \) 2>/dev/null | grep -v '^[[:space:]]*$')

# Generate input for rofi
rofi_input=""
while IFS= read -r wall; do
    [[ -z "$wall" ]] && continue
    name="${wall##*/}"
    
    # Non-blocking thumbnail resolution: use cache if ready, otherwise fallback icon & render async
    thumb="$CACHE_DIR/${name}.jpg"
    if [[ -f "$thumb" ]]; then
        icon_path="$thumb"
    elif [[ "$wall" =~ \.(mp4|webm|mkv)$ ]]; then
        icon_path="video-x-generic"
        (nice -n 19 ffmpegthumbnailer -i "$wall" -o "$thumb" -s 256 -q 8 -c jpeg >/dev/null 2>&1) &
    else
        # Static images can be rendered directly by Rofi while thumbnail caches in background
        icon_path="$wall"
        (nice -n 19 magick "${wall}[0]" -resize 256x256^ -gravity center -extent 256x256 "$thumb" >/dev/null 2>&1) &
    fi
    
    # Append to input list
    rofi_input+="${name}\0icon\x1f${icon_path}\n"
done <<< "$all_walls"

# Show in rofi
selected_name=$(echo -en "$rofi_input" | rofi -dmenu -i -p "󰸉" -theme "$HOME/.config/rofi/themes/wallpaper-grid.rasi" -show-icons)

if [[ -n "$selected_name" ]]; then
    # Find full path mapping back to the name
    selected_path=$(echo "$all_walls" | grep -F "/$selected_name")
    if [[ -n "$selected_path" ]]; then
        selected_path=$(echo "$selected_path" | head -n 1)
        apply_wallpaper "$selected_path"
    fi
fi
