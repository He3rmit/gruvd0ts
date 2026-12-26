#!/bin/bash
# -----------------------------------------------------
# gruvd0ts Clipboard Manager
# -----------------------------------------------------

THEME="$HOME/.config/rofi/themes/clipboard.rasi"
CACHE_DIR="$HOME/.cache/cliphist-thumbnails"
PINS_FILE="$HOME/.local/share/cliphist-pins"
mkdir -p "$CACHE_DIR" "${PINS_FILE%/*}"
[ -f "$PINS_FILE" ] || : > "$PINS_FILE"

# Source Pywal colors for wallpaper-first palette
WAL_COLORS="$HOME/.cache/wal/colors.sh"
BG_COLOR="#0a0f14"
if [ -f "$WAL_COLORS" ]; then
    # shellcheck source=/dev/null
    . "$WAL_COLORS"
    [ -n "$background" ] && BG_COLOR="$background"
fi
IMV_BG="${BG_COLOR#\#}"

# Capture originating window address & class before Rofi takes focus
TARGET_WINDOW_ADDR=$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null)
TARGET_WINDOW_CLASS=$(hyprctl activewindow -j 2>/dev/null | jq -r '.class // empty' 2>/dev/null)

# Prevent ImageMagick from hogging CPU cores & RAM while allowing fast decoding
export MAGICK_THREAD_LIMIT=4
export MAGICK_MEMORY_LIMIT=256MiB
export MAGICK_TIME_LIMIT=5

# Cleanup thumbnail cache files older than 3 days in background
(find "$CACHE_DIR" -type f -mtime +3 -delete 2>/dev/null) &

# Keybind cheat sheet shown at the bottom of the popup
KEYBIND_HINTS="Enter: Paste  |  Shift+Enter: Multi-Select  |  Alt+P: Preview  |  Alt+E: Edit  |  Alt+O: URL  |  Alt+S: Pin  |  Alt+Del: Delete  |  Alt+Shift+Del: Wipe"

notify_clip() {
    notify-send -u normal -a "Clipboard" -i "terminal" "$1" "$2"
}

is_terminal_window() {
    local class="$1"
    [ -z "$class" ] && return 1

    local primary_term="${TERMINAL:-kitty}"

    # 1. Direct match with configured $TERMINAL or common terminal emulators
    case "${class,,}" in
        *"${primary_term,,}"*|kitty|alacritty|foot|wezterm|ghostty|contour|xterm|urxvt|gnome-terminal*|konsole|terminator|xfce4-terminal)
            return 0
            ;;
    esac

    # 2. Dynamic system discovery fallback: check if window matches any installed terminal emulator
    local installed_terms
    installed_terms=$(grep -lis "TerminalEmulator" /usr/share/applications/*.desktop ~/.local/share/applications/*.desktop 2>/dev/null | sed -E 's/.*\/([^/]+)\.desktop$/\1/' | tr '[:upper:]' '[:lower:]')
    if echo "$installed_terms" | grep -qi "${class}"; then
        return 0
    fi

    return 1
}

paste_to_active_window() {
    (
        # Explicitly direct Hyprland to focus the originating target window
        if [ -n "$TARGET_WINDOW_ADDR" ]; then
            hyprctl dispatch focuswindow "address:${TARGET_WINDOW_ADDR}" >/dev/null 2>&1
        fi

        # Adaptive focus check: wait until target window is verified active (max 500ms in 20ms steps)
        local waited=0
        while [ $waited -lt 25 ]; do
            local current_addr
            current_addr=$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null)
            if [ -n "$TARGET_WINDOW_ADDR" ] && [ "$current_addr" = "$TARGET_WINDOW_ADDR" ]; then
                break
            elif [ -z "$TARGET_WINDOW_ADDR" ] && [ -n "$current_addr" ] && [[ "${current_addr,,}" != *"rofi"* ]]; then
                break
            fi
            sleep 0.02
            waited=$((waited + 1))
        done

        # Micro-settle buffer so wl-copy finishes registering clipboard ownership
        # and the Wayland input server processes the focus event before wtype fires.
        sleep 0.08

        if is_terminal_window "$TARGET_WINDOW_CLASS"; then
            wtype -M ctrl -M shift -s 30 -k v -s 30 -m shift -m ctrl
        else
            wtype -M ctrl -s 30 -k v -s 30 -m ctrl
        fi
    ) &
}

remove_pin() {
    local id="$1" grep_status
    if grep -vxF "$id" "$PINS_FILE" > "$PINS_FILE.tmp"; then
        :
    else
        grep_status=$?
        if [ "$grep_status" -ne 1 ]; then
            rm -f "$PINS_FILE.tmp"
            notify_clip "Pin Update Failed" "Could not update the clipboard pin list."
            return 1
        fi
    fi

    if ! mv "$PINS_FILE.tmp" "$PINS_FILE"; then
        rm -f "$PINS_FILE.tmp"
        notify_clip "Pin Update Failed" "Could not update the clipboard pin list."
        return 1
    fi
}

generate_list() {
    local img_count=0
    local sync_count=0
    local pin_tmp unpin_tmp
    pin_tmp=$(mktemp) || return 1
    unpin_tmp=$(mktemp) || return 1

    # Record an entry, routing pinned items to the top of the list.
    emit_entry() {
        local _id="$1" _label="$2" _icon="$3"
        if [ -f "$PINS_FILE" ] && grep -qxF "$_id" "$PINS_FILE" 2>/dev/null; then
            printf '%s\t\xf3\xb0\x90\x83 %s\0icon\x1f%s\n' "$_id" "$_label" "$_icon" >> "$pin_tmp"
        else
            printf '%s\t%s\0icon\x1f%s\n' "$_id" "$_label" "$_icon" >> "$unpin_tmp"
        fi
    }

    cliphist list | head -n 150 | while IFS=$'\t' read -r id content; do
        
        # Detect file paths or file URIs (including paths containing spaces)
        file_path=""
        clean_content="${content%$'\r'}"
        if [[ "$content" =~ file://(.*) ]]; then
            file_path=$(echo -e "${BASH_REMATCH[1]//%/\\x}")
            file_path="${file_path%$'\r'}"
        elif [[ "$clean_content" == /* ]] && [ -e "$clean_content" ]; then
            file_path="$clean_content"
        fi

        if [ -n "$file_path" ] && [ -f "$file_path" ]; then
            filename="${file_path##*/}"
            read -r clean_hash _ < <(echo -n "$file_path" | md5sum)
            preview_file="$CACHE_DIR/uri_${clean_hash}.png"
            ext="${file_path##*.}"
            ext_lc="${ext,,}"

            case "$ext_lc" in
                mp4|mkv|webm|avi|mov|flv|wmv)
                    label="󰕧 Video • ${filename}"
                    if [ ! -f "$preview_file" ]; then
                        if [ $sync_count -lt 3 ]; then
                            sync_count=$((sync_count + 1))
                            ffmpegthumbnailer -i "$file_path" -o "$preview_file" -s 160 >/dev/null 2>&1
                        elif [ $img_count -lt 25 ]; then
                            img_count=$((img_count + 1))
                            (nice -n 19 ffmpegthumbnailer -i "$file_path" -o "$preview_file" -s 160 >/dev/null 2>&1) &
                        fi
                    fi
                    icon_val="$preview_file"
                    [ ! -f "$preview_file" ] && icon_val="video-x-generic"
                    ;;
                png|jpg|jpeg|gif|webp|svg)
                    label="󰈟 Image • ${filename}"
                    if [ ! -f "$preview_file" ]; then
                        if [ $sync_count -lt 3 ]; then
                            sync_count=$((sync_count + 1))
                            magick "$file_path"[0] -thumbnail '160x90>' -background "$BG_COLOR" -gravity center -extent 160x90 "$preview_file" >/dev/null 2>&1
                        elif [ $img_count -lt 25 ]; then
                            img_count=$((img_count + 1))
                            (nice -n 19 magick "$file_path"[0] -thumbnail '160x90>' -background "$BG_COLOR" -gravity center -extent 160x90 "$preview_file" >/dev/null 2>&1) &
                        fi
                    fi
                    icon_val="$preview_file"
                    [ ! -f "$preview_file" ] && icon_val="image-x-generic"
                    ;;
                mp3|flac|wav|ogg|m4a)
                    label="󰎈 Audio • ${filename}"
                    icon_val="audio-x-generic"
                    ;;
                pdf|doc|docx|odt|epub)
                    label="󰈙 Document • ${filename}"
                    icon_val="x-office-document"
                    ;;
                *)
                    label="󰈔 File • ${filename}"
                    icon_val="text-x-generic"
                    ;;
            esac

            emit_entry "$id" "$label" "$icon_val"

        elif [ -n "$file_path" ] && [ -d "$file_path" ]; then
            filename="${file_path##*/}"
            [ -z "$filename" ] && filename="$file_path"
            label="󰉋 Folder • ${filename}"
            icon_val="folder"
            emit_entry "$id" "$label" "$icon_val"

        elif [[ "$content" =~ binary.*data ]]; then
            preview_file="$CACHE_DIR/${id}.png"
            
            # Extract resolution and size if provided by cliphist
            res=""
            bsize=""
            if [[ "$content" =~ ([0-9]+x[0-9]+) ]]; then
                res="${BASH_REMATCH[1]}"
            fi
            if [[ "$content" =~ ([0-9]+(\.[0-9]+)?\ [KMG]?i?B) ]]; then
                bsize="${BASH_REMATCH[1]}"
            fi

            if [ -n "$res" ] && [ -n "$bsize" ]; then
                label="󰹑 Screenshot • ${res} (${bsize})"
            elif [ -n "$res" ]; then
                label="󰹑 Screenshot • ${res}"
            elif [ -n "$bsize" ]; then
                label="󰋩 Image Clip • ${bsize}"
            else
                label="󰋩 Image Clip"
            fi

            if [ ! -f "$preview_file" ]; then
                if [ $sync_count -lt 3 ]; then
                    sync_count=$((sync_count + 1))
                    cliphist decode "$id" 2>/dev/null | magick - -thumbnail '160x90>' -background "$BG_COLOR" -gravity center -extent 160x90 "$preview_file" >/dev/null 2>&1
                elif [ $img_count -lt 25 ]; then
                    img_count=$((img_count + 1))
                    (nice -n 19 cliphist decode "$id" 2>/dev/null | nice -n 19 magick - -thumbnail '160x90>' -background "$BG_COLOR" -gravity center -extent 160x90 "$preview_file" >/dev/null 2>&1) &
                fi
            fi

            icon_val="$preview_file"
            [ ! -f "$preview_file" ] && icon_val="image-x-generic"
            emit_entry "$id" "$label" "$icon_val"

        else
            clean="${content//  / }"
            clean="${clean//  / }"
            # Fast pure-bash whitespace trimming (no subshell, no quote escaping issues)
            trimmed="${clean#"${clean%%[![:space:]]*}"}"
            trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"

            # Hex color code swatch detection (#ffffff, #1a1a24ff)
            if [[ "$trimmed" =~ ^#[0-9a-fA-F]{6}$ ]] || [[ "$trimmed" =~ ^#[0-9a-fA-F]{8}$ ]]; then
                label="󰏘 Hex Color • ${trimmed}"
                swatch_file="$CACHE_DIR/color_${trimmed#\#}.png"
                if [ ! -f "$swatch_file" ]; then
                    magick -size 80x80 xc:"$trimmed" -bordercolor '#ffffff33' -border 2 "$swatch_file" >/dev/null 2>&1
                fi
                icon_val="$swatch_file"
                [ ! -f "$swatch_file" ] && icon_val="preferences-color"
                emit_entry "$id" "$label" "$icon_val"

            # URL / Web link detection
            elif [[ "$trimmed" =~ ^https?:// ]]; then
                label="󰌹 ${clean:0:110}"
                emit_entry "$id" "$label" "applications-internet"

            # Shell commands and code blocks detection
            elif [[ "$trimmed" =~ ^(sudo|git|curl|pacman|yay|docker|npm|cargo|pip|export|def|class|function|import|const|let|var)[[:space:]] ]]; then
                label="󰞷 ${clean:0:110}"
                emit_entry "$id" "$label" "utilities-terminal"

            # Standard text snippet (uses Papirus text editor icon instead of giant blank paper)
            else
                label="󰦨 ${clean:0:110}"
                emit_entry "$id" "$label" "accessories-text-editor"
            fi
        fi
    done

    cat "$pin_tmp" "$unpin_tmp"
    rm -f "$pin_tmp" "$unpin_tmp"
}

# Kill Rofi if already running
if pgrep -x "rofi" > /dev/null; then
    pkill rofi
    exit 0
fi

while true; do
selection=$(generate_list | rofi -dmenu \
    -theme "$THEME" \
    -p "󰅇" \
    -mesg "$KEYBIND_HINTS" \
    -display-columns 2 \
    -show-icons \
    -multi-select "Shift+Enter" \
    -kb-custom-1 "Alt+Delete" \
    -kb-custom-2 "Alt+Shift+Delete" \
    -kb-custom-3 "Alt+p" \
    -kb-custom-4 "Alt+e" \
    -kb-custom-5 "Alt+o" \
    -kb-custom-6 "Alt+s")

exit_code=$?
[ -z "$selection" ] && exit 0
clip_ids=$(echo "$selection" | awk '{print $1}')

case $exit_code in
    0)  # ENTER — Paste (Supports Multi-Select Concatenation)
        item_count=$(echo "$clip_ids" | grep -c '^[0-9]')

        if [ "$item_count" -gt 1 ]; then
            # Multi-selection: join entries with double newlines
            merged_text=""
            while read -r id; do
                [ -z "$id" ] && continue
                entry_text=$(cliphist decode "$id" 2>/dev/null)
                if [ -n "$merged_text" ]; then
                    merged_text="${merged_text}"$'\n\n'"${entry_text}"
                else
                    merged_text="${entry_text}"
                fi
            done <<< "$clip_ids"

            echo -n "$merged_text" | wl-copy
            paste_to_active_window
            notify_clip "Pasted" "Merged ${item_count} items & pasted into active window."
        else
            first_id=$(echo "$clip_ids" | head -n 1)
            raw_meta=$(cliphist list | awk -F'\t' -v id="$first_id" '$1 == id { print $2; exit }')

            target_path=""
            if [[ "$raw_meta" =~ file://(.*) ]]; then
                file_path=$(echo -e "${BASH_REMATCH[1]//%/\\x}")
                target_path="${file_path%$'\r'}"
            elif [[ "$raw_meta" == /* ]] && [ -e "${raw_meta%$'\r'}" ]; then
                target_path="${raw_meta%$'\r'}"
            fi

            if [ -n "$target_path" ] && [ -e "$target_path" ]; then
                encoded_path="${target_path// /%20}"
                file_uri="file://${encoded_path}"
                echo -n "$file_uri" | wl-copy --type text/uri-list
            elif [[ "$raw_meta" =~ binary.*data ]]; then
                mime_type="image/png"
                [[ "$raw_meta" =~ (jpeg|jpg) ]] && mime_type="image/jpeg"
                [[ "$raw_meta" =~ gif ]] && mime_type="image/gif"
                [[ "$raw_meta" =~ webp ]] && mime_type="image/webp"
                cliphist decode "$first_id" | wl-copy --type "$mime_type"
            else
                cliphist decode "$first_id" | wl-copy
            fi

            paste_to_active_window
            notify_clip "Clipboard Updated" "Pasted into active window."
        fi
        exit 0
        ;;

    12) # Alt+P — Preview / Open Media (First item)
        first_id=$(echo "$clip_ids" | head -n 1)
        raw_head=$(cliphist decode "$first_id" 2>/dev/null | head -n 1)
        clean_head="${raw_head%$'\r'}"

        target_path=""
        if [[ "$clean_head" == file://* ]]; then
            raw_path="${clean_head#file://}"
            target_path=$(echo -e "${raw_path//%/\\x}")
        elif [[ "$clean_head" == /* ]] && [ -e "$clean_head" ]; then
            target_path="$clean_head"
        fi

        if [ -n "$target_path" ] && [ -e "$target_path" ]; then
            ext="${target_path##*.}"
            ext_lc=$(echo "$ext" | tr '[:upper:]' '[:lower:]')
            case "$ext_lc" in
                png|jpg|jpeg|gif|webp|svg)
                    if which imv >/dev/null 2>&1; then
                        imv -b "$IMV_BG" "$target_path" &
                    else
                        xdg-open "$target_path" &
                    fi
                    notify_clip "Preview" "Previewing ${target_path##*/}..."
                    ;;
                mp4|mkv|webm|avi|mov|flv|wmv)
                    if which mpv >/dev/null 2>&1; then
                        mpv --title="Clip-Preview" --autofit=960x540 "$target_path" &
                    else
                        xdg-open "$target_path" &
                    fi
                    notify_clip "Preview" "Playing ${target_path##*/}..."
                    ;;
                *)
                    (xdg-open "$target_path") &
                    notify_clip "Preview" "Opening ${target_path##*/}..."
                    ;;
            esac
        elif [[ "$clean_head" =~ ^https?:// ]]; then
            (xdg-open "$clean_head") &
            notify_clip "Opening URL" "Opening URL in browser..."
        else
            mime_type=$(cliphist decode "$first_id" 2>/dev/null | file -b --mime-type -)
            if [[ "$mime_type" == image/* ]]; then
                tmp_img="$CACHE_DIR/preview_${first_id}.png"
                cliphist decode "$first_id" > "$tmp_img"
                if which imv >/dev/null 2>&1; then
                    imv -b "$IMV_BG" "$tmp_img" &
                else
                    xdg-open "$tmp_img" &
                fi
                notify_clip "Preview" "Opening image preview..."
            else
                notify_clip "Text Preview" "${clean_head:0:300}"
            fi
        fi
        exit 0
        ;;

    10) # Alt+Delete — Delete Entry
        while read -r id; do
            [ -z "$id" ] && continue
            rm -f "$CACHE_DIR/${id}.png" "$CACHE_DIR/preview_${id}.png"
            cliphist list | awk -F'\t' -v id="$id" '$1 == id { print; exit }' | cliphist delete
            remove_pin "$id" || exit 1
        done <<< "$clip_ids"
        notify_clip "Entry Removed" "Clipboard item and thumbnail cache removed."
        continue
        ;;

    11) # Alt+Shift+Delete — Clear History
        cliphist wipe
        : > "$PINS_FILE"
        rm -rf "${CACHE_DIR:?}"/*
        notify-send -u critical -a "Clipboard" "CLIPBOARD CLEARED" "History cache erased."
        exit 0
        ;;

    13) # Alt+E — Edit Selection (Annotate Screenshots with Satty/Swappy / Edit Text)
        first_id=$(echo "$clip_ids" | head -n 1)
        raw_head=$(cliphist decode "$first_id" 2>/dev/null | head -n 1)
        clean_head="${raw_head%$'\r'}"

        target_path=""
        if [[ "$clean_head" == file://* ]]; then
            raw_path="${clean_head#file://}"
            target_path=$(echo -e "${raw_path//%/\\x}")
        elif [[ "$clean_head" == /* ]] && [ -e "$clean_head" ]; then
            target_path="$clean_head"
        fi

        # Resolve an editor that is actually installed. Prefer the caller's
        # choice, then fall back through common editors. Never hardcode an
        # optional package (e.g. nano); report a clear error if none exist.
        PREFERRED_EDITOR="${CLIPBOARD_EDITOR:-${VISUAL:-${EDITOR:-}}}"
        if [ -z "$PREFERRED_EDITOR" ] || ! command -v "$PREFERRED_EDITOR" >/dev/null 2>&1; then
            PREFERRED_EDITOR=""
            for _ed in nvim vim micro nano vi; do
                if command -v "$_ed" >/dev/null 2>&1; then
                    PREFERRED_EDITOR="$_ed"
                    break
                fi
            done
        fi
        if [ -z "$PREFERRED_EDITOR" ]; then
            notify_clip "Editor Unavailable" "No terminal editor found — install nvim, vim, or nano."
            exit 1
        fi

        if [ -n "$target_path" ] && [ -e "$target_path" ]; then
            ext="${target_path##*.}"
            ext_lc=$(echo "$ext" | tr '[:upper:]' '[:lower:]')

            case "$ext_lc" in
                png|jpg|jpeg|webp)
                    notify_clip "Editing Media" "Opening image annotator for ${target_path##*/}..."
                    if command -v satty >/dev/null 2>&1; then
                        satty --filename "$target_path" --output-filename "$target_path" --early-exit
                    elif command -v swappy >/dev/null 2>&1; then
                        swappy -f "$target_path" -o "$target_path"
                    else
                        xdg-open "$target_path" &
                    fi
                    ;;
                mp4|mkv|webm|avi|mov|flv|wmv|mp3|wav|ogg)
                    notify_clip "Opening Media" "${target_path##*/}"
                    xdg-open "$target_path" &
                    ;;
                *)
                    notify_clip "Editing File" "Opening ${target_path##*/} in ${PREFERRED_EDITOR}..."
                    if [ "$PREFERRED_EDITOR" == "code" ]; then
                        code "$target_path" &
                    else
                        ${TERMINAL:-kitty} --class floating -e "$PREFERRED_EDITOR" "$target_path" &
                    fi
                    ;;
            esac
        else
            mime_type=$(cliphist decode "$first_id" 2>/dev/null | file -b --mime-type -)

            if [[ "$mime_type" == image/* ]]; then
                tmp_img="/tmp/cliphist-edit-$$.png"
                cliphist decode "$first_id" > "$tmp_img"

                if command -v satty >/dev/null 2>&1; then
                    notify_clip "Editing Screenshot" "Opening screenshot in Satty..."
                    satty --filename "$tmp_img" --output-filename "$tmp_img" --early-exit
                    if [ -s "$tmp_img" ]; then
                        wl-copy --type image/png < "$tmp_img"
                        notify_clip "Clipboard Updated" "Annotated screenshot saved to clipboard."
                    fi
                elif command -v swappy >/dev/null 2>&1; then
                    notify_clip "Editing Screenshot" "Opening screenshot in Swappy..."
                    swappy -f "$tmp_img" -o "$tmp_img"
                    if [ -s "$tmp_img" ]; then
                        wl-copy --type image/png < "$tmp_img"
                        notify_clip "Clipboard Updated" "Annotated screenshot saved to clipboard."
                    fi
                else
                    xdg-open "$tmp_img" &
                fi
                rm -f "$tmp_img"
            else
                tmp_file="/tmp/cliphist-edit-$$.txt"
                : > "$tmp_file"
                echo "$clip_ids" | while read -r id; do
                    [ -z "$id" ] && continue
                    cliphist decode "$id" >> "$tmp_file"
                    echo "" >> "$tmp_file"
                done

                notify_clip "Editing Text Snippet" "Opening editor (${PREFERRED_EDITOR})..."

                if [ "$PREFERRED_EDITOR" == "code" ]; then
                    code -w "$tmp_file"
                else
                    ${TERMINAL:-kitty} --class floating -e "$PREFERRED_EDITOR" "$tmp_file"
                fi

                if [ -s "$tmp_file" ]; then
                    cat "$tmp_file" | wl-copy
                    notify_clip "Clipboard Updated" "Edited text saved to clipboard."
                fi
                rm -f "$tmp_file"
            fi
        fi
        exit 0
        ;;

    14) # Alt+O — Open URL(s) (Supports multiple URLs & text with embedded links)
        urls=()
        while read -r id; do
            [ -z "$id" ] && continue
            raw_text=$(cliphist decode "$id" 2>/dev/null)
            while IFS= read -r u; do
                [ -n "$u" ] && urls+=("$u")
            done < <(echo "$raw_text" | grep -Eo '(https?|ftp|file)://[-a-zA-Z0-9+&@#/%?=~_|!:,.;]*[-a-zA-Z0-9+&@#/%=~_|]')
        done <<< "$clip_ids"

        if [ ${#urls[@]} -eq 0 ]; then
            notify_clip "No URL Found" "No valid web link detected in this clipboard entry."
        else
            mapfile -t unique_urls < <(printf "%s\n" "${urls[@]}" | sort -u)
            open_count=0
            for u in "${unique_urls[@]}"; do
                xdg-open "$u" >/dev/null 2>&1 &
                open_count=$((open_count + 1))
                [ $open_count -ge 5 ] && break
            done
            notify_clip "Opening URL" "Opening ${open_count} URL(s) in browser..."
        fi
        exit 0
        ;;

    15) # Alt+S — Pin / Unpin Selection (pinned items float to the top)
        while read -r id; do
            [ -z "$id" ] && continue
            if grep -qxF "$id" "$PINS_FILE" 2>/dev/null; then
                remove_pin "$id" || exit 1
            else
                echo "$id" >> "$PINS_FILE"
            fi
        done <<< "$clip_ids"
        notify_clip "Pin Toggled" "Clipboard pin state updated."
        continue
        ;;
esac
exit 0
done