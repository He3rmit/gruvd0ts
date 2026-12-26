#!/bin/bash
# ==============================================================================
# LIBRARY: lib-bind-engine.sh (DYNAMIC LUA BRIEFING ENGINE)
# PURPOSE: Parses Lua keybind configuration files to preserve Rofi HUD groupings,
#          translates AST dispatchers to clean pseudocode, and dynamically maps
#          hardware keycodes via active XKB layout.
# ==============================================================================

# Search paths (Defaults)
KB_CONFIG="$HOME/.config/hypr/modules/keyboard.lua"

# The Dynamic Translation Table
declare -A KEYCODES

# --- ENGINE: KEYCODE DISCOVERY ---
generate_keycode_map() {
    # Extract layout and variant, safely stripping quotes/spaces while preserving commas for multi-layout configs
    local layout=$(grep "kb_layout" "$KB_CONFIG" 2>/dev/null | awk -F '=' '{print $2}' | sed -e 's/["'\'' ]//g' | xargs)
    local variant=$(grep "kb_variant" "$KB_CONFIG" 2>/dev/null | awk -F '=' '{print $2}' | sed -e 's/["'\'' ]//g' | xargs)

    layout=${layout:-us}
    variant=${variant:-""}

    local cache_file="/tmp/hypr_keycode_map_${layout//,/_}_${variant//,/_}.cache"
    if [[ -f "$cache_file" && -s "$cache_file" ]]; then
        while IFS=":" read -r code symbol; do
            [[ -n "$code" && -n "$symbol" ]] && KEYCODES["code:$code"]="$symbol"
        done < "$cache_file"
        return
    fi

    local xkb_dump=$(xkbcli compile-keymap --layout "$layout" --variant "$variant" 2>/dev/null)
    # If compilation fails on combined string, fallback to primary layout
    if [[ -z "$xkb_dump" && "$layout" == *","* ]]; then
        local primary_layout="${layout%%,*}"
        local primary_variant="${variant%%,*}"
        xkb_dump=$(xkbcli compile-keymap --layout "$primary_layout" --variant "$primary_variant" 2>/dev/null)
    fi
    if [[ -z "$xkb_dump" ]]; then return; fi

    local tmp_cache=""
    while IFS=":" read -r code symbol; do
        if [[ -n "$code" && -n "$symbol" ]]; then
            KEYCODES["code:$code"]="${symbol^^}"
            tmp_cache+="${code}:${symbol^^}"$'\n'
        fi
    done < <(echo "$xkb_dump" | awk '
        {
            if (match($0, /<([A-Za-z0-9_]+)>[ \t]*=[ \t]*([0-9]+);/, arr)) {
                 code_map[arr[1]] = arr[2];
            }
            if (match($0, /key[ \t]+<([A-Za-z0-9_]+)>[ \t]*\{[ \t]*\[[ \t]*([^,\t\]]+)/, arr)) {
                if (arr[1] in code_map) {
                    symbol = arr[2];
                    gsub(/"/, "", symbol);
                    print code_map[arr[1]] ":" symbol;
                }
            }
        }
    ')
    [[ -n "$tmp_cache" ]] && echo -n "$tmp_cache" > "$cache_file" 2>/dev/null
}

# --- ENGINE: KEY SANITIZER ---
clean_key() {
    local k="$1"

    # Normalize Lua string concatenation & mainMod
    k="${k//mainMod/SUPER}"
    k="${k// \.\. / }"
    k="${k//\"/}"

    # Mouse & Touchpad Special mappings
    k="${k//mouse:272/LMB (Drag)}"
    k="${k//mouse:273/RMB (Resize)}"
    k="${k//mouse_down/Scroll Down}"
    k="${k//mouse_up/Scroll Up}"
    k="${k//code:202/Fn + F9 (Touchpad)}"
    k="${k//slash//}"

    # Dynamic XKB Keycode mapping (e.g., code:61 -> /, code:10 -> 1)
    if [[ "$k" =~ code:([0-9]+) ]]; then
        local c="code:${BASH_REMATCH[1]}"
        if [[ -n "${KEYCODES[$c]}" ]]; then
            local sym="${KEYCODES[$c]}"
            [[ "$sym" == "SLASH" ]] && sym="/"
            k="${k//$c/$sym}"
        fi
    fi

    # Capitalize arrow keys uniformly without corrupting words like Brightness
    k=" $k "
    k="${k// left / Left }"
    k="${k// right / Right }"
    k="${k// up / Up }"
    k="${k// down / Down }"
    k="${k# }"
    k="${k% }"

    # Format XF86 keys into readable titles
    if [[ "$k" == *XF86Tools* ]]; then
        k="Fn + F7 (MSI Center)"
    elif [[ "$k" == *XF86Assistant* ]]; then
        k="Assistant Key"
    elif [[ "$k" == *XF86* ]]; then
        k=$(echo "$k" | sed -E 's/XF86MonBrightness/Brightness/g; s/XF86([A-Z])/ \1/g; s/([a-z])([A-Z])/\1 \2/g; s/  */ /g; s/^ //')
    fi
    k="${k//+/ + }"
    while [[ "$k" == *"  "* ]]; do k="${k//  / }"; done
    k="${k#"${k%%[![:space:]]*}"}"
    k="${k%"${k##*[![:space:]]}"}"
    echo "$k"
}

# --- ENGINE: PSEUDOCODE TRANSLATOR ---
clean_pseudocode() {
    local action="$1"
    local comment="$2"

    # Priority 1: User inline comment (excluding keycode reminders like "code:39 = S")
    if [[ -n "$comment" && ! "$comment" =~ ^code:[0-9]+ ]]; then
        comment="${comment#"${comment%%[![:space:]]*}"}"
        comment="${comment%"${comment##*[![:space:]]}"}"
        echo "$comment"
        return
    fi

    # Strip trailing Lua table options (e.g. , { locked = true, repeating = true })
    if [[ "$action" =~ ^(.*),[[:space:]]*\{.*\}[[:space:]]*$ ]]; then
        action="${BASH_REMATCH[1]}"
    fi

    # Window management actions
    if [[ "$action" =~ hl\.dsp\.window\.([a-zA-Z0-9_]+) ]]; then
        local method="${BASH_REMATCH[1]}"
        if [[ "$action" =~ workspace\ *=\ *\"?([^\"\}]+) ]]; then
            local ws="${BASH_REMATCH[1]}"
            ws="${ws#"${ws%%[![:space:]]*}"}"
            ws="${ws%"${ws##*[![:space:]]}"}"
            if [[ "$ws" == "special:"* ]]; then
                echo "Move Window to Special (${ws#special:})"
            else
                echo "Move Window to Workspace $ws"
            fi
            return
        fi
        if [[ "$action" =~ direction\ *=\ *\"?([^\"\}]+) ]]; then
            local dir="${BASH_REMATCH[1]}"
            dir="${dir#"${dir%%[![:space:]]*}"}"
            dir="${dir%"${dir##*[![:space:]]}"}"
            echo "Move Window (${dir^})"
            return
        fi
        case "$method" in
            drag)       echo "Drag Window" ;;
            resize)     echo "Resize Window" ;;
            close)      echo "Close Window" ;;
            float)      echo "Toggle Floating Mode" ;;
            fullscreen) echo "Toggle Fullscreen Mode" ;;
            pseudo)     echo "Toggle Pseudo Tile" ;;
            *)          echo "Window: $method" ;;
        esac
        return
    fi

    # Navigation / Focus
    if [[ "$action" =~ hl\.dsp\.focus ]]; then
        if [[ "$action" =~ direction\ *=\ *\"?([a-zA-Z0-9_]+) ]]; then
            local dir="${BASH_REMATCH[1]}"
            echo "Focus Window (${dir^})"
            return
        elif [[ "$action" =~ workspace\ *=\ *\"?([^\"\}]+) ]]; then
            local ws="${BASH_REMATCH[1]}"
            ws="${ws#"${ws%%[![:space:]]*}"}"
            ws="${ws%"${ws##*[![:space:]]}"}"
            if [[ "$ws" == "e+1" ]]; then
                echo "Switch to Next Workspace"
            elif [[ "$ws" == "e-1" ]]; then
                echo "Switch to Previous Workspace"
            else
                echo "Switch to Workspace $ws"
            fi
            return
        fi
    fi

    # Special Workspaces / Scratchpads
    if [[ "$action" =~ hl\.dsp\.workspace\.toggle_special\(\"?([^\"]+)\"?\) ]]; then
        local sp="${BASH_REMATCH[1]}"
        sp="${sp#"${sp%%[![:space:]]*}"}"
        sp="${sp%"${sp##*[![:space:]]}"}"
        if [[ "$sp" == "scratchpad" ]]; then
            echo "Toggle Scratchpad Workspace"
        else
            echo "Toggle Special Workspace ($sp)"
        fi
        return
    fi

    # Layout actions
    if [[ "$action" =~ hl\.dsp\.layout\(\"?([^\"]+)\"?\) ]]; then
        local lmode="${BASH_REMATCH[1]}"
        if [[ "$lmode" == "togglesplit" ]]; then
            echo "Toggle Split / Join Layout"
        else
            echo "Layout: $lmode"
        fi
        return
    fi

    # Config reload actions (v0.57+)
    if [[ "$action" =~ hl\.dsp\.reload_config ]]; then
        echo "Reload Hyprland Configuration"
        return
    fi

    # Executed commands & scripts: strip paths, variables, extensions, and wrappers
    if [[ "$action" =~ hl\.dsp\.exec_cmd\((.*)\) ]]; then
        local cmd="${BASH_REMATCH[1]}"
        cmd="${cmd#"${cmd%%[![:space:]\"\'\(]*}"}"
        cmd="${cmd%"${cmd##*[![:space:]\"\'\)]}"}"

        # Clean well-known variables and commands
        case "$cmd" in
            terminal)         echo "Launch Terminal (Kitty)"; return ;;
            fileManager)      echo "Launch File Manager (Thunar)"; return ;;
            menu)             echo "App Launcher (Rofi)"; return ;;
            "hyprctl kill")   echo "Kill Window (Interactive Click)"; return ;;
            *"power-menu.sh"*) echo "Power / Session Menu (Rofi)"; return ;;
            *"action-menu.sh notifications"*) echo "Notification Menu (Rofi)"; return ;;
            *"action-menu.sh"*) echo "On-Demand Actions (Rofi)"; return ;;
            *"nmtui"*)              echo "Network Manager (nmtui)"; return ;;
            *"bluetoothctl"*)       echo "Bluetooth Manager (bluetoothctl)"; return ;;
            "mcontrolcenter") echo "MSI Center Control Panel"; return ;;
            *"brightness.sh up"*)     echo "Screen Brightness Up"; return ;;
            *"brightness.sh down"*)   echo "Screen Brightness Down"; return ;;
            *"volume.sh up"*)         echo "Volume Up"; return ;;
            *"volume.sh down"*)       echo "Volume Down"; return ;;
            *"volume.sh toggle"*)     echo "Mute Audio Output"; return ;;
            *"mic.sh toggle"*)        echo "Mute Microphone"; return ;;
            *"touchpad-toggle.sh"*)   echo "Toggle Touchpad"; return ;;
            *"mirror-hotplug.sh"*)    echo "Display Projection Menu (Mirror / Extend)"; return ;;
            *"playerctl next"*)       echo "Media Next"; return ;;
            *"playerctl play-pause"*) echo "Media Play / Pause"; return ;;
            *"playerctl previous"*)   echo "Media Previous"; return ;;
        esac

        # Strip directory paths
        if [[ "$cmd" =~ /([^/]+)$ ]]; then
            cmd="${BASH_REMATCH[1]}"
        fi

        # Clean extensions and known flags
        cmd=$(echo "$cmd" | sed -E 's/\.(sh|py)//g; s/ --fullscreen/ (Fullscreen)/g; s/ -t -sw//g')
        echo "$cmd"
        return
    fi

    # Fallback: Strip generic Lua wrapper and quotes
    local fallback=$(echo "$action" | sed -E 's/hl\.dsp\.[a-z_.]+\((.*)\)/\1/; s/\{[^}]*\}//g; s/\"//g' | xargs)
    echo "${fallback:-$action}"
}

# --- ENGINE: DATA STORAGE ---
declare -a BIND_KEYS
declare -A BIND_VALUES

TAB=$'\t'

add_or_update_bind() {
    local key_combo="$1"
    local category="$2"
    local hint="$3"

    if [[ -z "${BIND_VALUES[$key_combo]}" ]]; then
        BIND_KEYS+=("$key_combo")
    fi
    BIND_VALUES["$key_combo"]="${category}${TAB}${hint}"
}

remove_bind() {
    local key_combo="$1"
    if [[ -n "${BIND_VALUES[$key_combo]}" ]]; then
        unset 'BIND_VALUES[$key_combo]'
        local temp_keys=()
        for k in "${BIND_KEYS[@]}"; do
            if [[ "$k" != "$key_combo" ]]; then
                temp_keys+=("$k")
            fi
        done
        BIND_KEYS=("${temp_keys[@]}")
    fi
}

parse_bind_file() {
    local file="$1"
    local category="SYSTEM"

    # Contextual defaults based on configuration tier
    [[ "$file" == *"host.lua"* ]] && category="HARDWARE"
    [[ "$file" == *"user-keybinds.lua"* ]] && category="USER WORKFLOW"

    local RE_CATEGORY='^-- *CLUSTER [0-9]+: *(.*)'
    local RE_BIND='^hl\.bind\(([^,]+), *(.*)\)'
    local RE_UNBIND='^hl\.unbind\(([^)]+)\)'
    local RE_HINT='\)[^"'\''\\]*-- *(.*)'

    if [[ ! -f "$file" ]]; then return; fi

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ $RE_CATEGORY ]]; then
            category="${BASH_REMATCH[1]}"
            category=$(echo "$category" | sed -E 's/ *(\(|:|\[).*//; s/^THE //')
            category="${category^^}"
            continue
        fi

        if [[ "$line" =~ "Mouse Interaction" ]]; then
            category="MOUSE & WINDOW"
        fi

        if [[ "$line" =~ $RE_UNBIND ]]; then
            local ukey=$(clean_key "${BASH_REMATCH[1]}")
            remove_bind "$ukey"
            continue
        fi

        if [[ "$line" =~ $RE_BIND ]]; then
            local raw_key="${BASH_REMATCH[1]}"
            local action="${BASH_REMATCH[2]}"
            local key_combo=$(clean_key "$raw_key")

            local comment=""
            if [[ "$line" =~ $RE_HINT ]]; then
                comment="${BASH_REMATCH[1]}"
            fi

            local hint=$(clean_pseudocode "$action" "$comment")
            add_or_update_bind "$key_combo" "$category" "$hint"
        fi
    done < "$file"
}

print_bind_list() {
    for k in "${BIND_KEYS[@]}"; do
        if [[ -n "${BIND_VALUES[$k]}" ]]; then
            local val="${BIND_VALUES[$k]}"
            local category="${val%%$TAB*}"
            local hint="${val#*$TAB}"
            printf "%s\t%s\t%s\n" "$category" "$k" "$hint"
        fi
    done
}

generate_keycode_map
