#!/bin/bash
# gruvd0ts Clipboard Manager — middle-ground Rofi picker.
# Synchronous bounded thumbnails (visible on first open); Enter copies immediately.

THEME="$HOME/.config/rofi/themes/clipboard.rasi"
CACHE_DIR="$HOME/.cache/cliphist-thumbnails"
PINS_FILE="$HOME/.local/share/cliphist-pins"
mkdir -p "$CACHE_DIR" "${PINS_FILE%/*}"
[ -f "$PINS_FILE" ] || : > "$PINS_FILE"

BG_COLOR="#0a0f14"
if [ -f "$HOME/.cache/wal/colors.sh" ]; then
    # shellcheck source=/dev/null
    . "$HOME/.cache/wal/colors.sh"
    [ -n "$background" ] && BG_COLOR="$background"
fi
IMV_BG="${BG_COLOR#\#}"

export MAGICK_THREAD_LIMIT=4 MAGICK_MEMORY_LIMIT=256MiB MAGICK_TIME_LIMIT=5
(find "$CACHE_DIR" -type f -mtime +3 -delete 2>/dev/null) &

KEYBIND_HINTS="Enter: Copy  |  Alt+P: Preview  |  Alt+O: URL  |  Alt+S: Pin  |  Alt+Del: Delete  |  Alt+Shift+Del: Wipe"
MAX_THUMB_JOBS=4
THUMB_LIMIT=25
THUMB_JOBS=0

notify_clip() { notify-send -u normal -a "Clipboard" -i "terminal" "$1" "$2"; }

remove_pin() {
    local id="$1" tmp="$PINS_FILE.tmp" st
    if grep -vxF "$id" "$PINS_FILE" > "$tmp"; then
        :
    else
        st=$?
        if [ "$st" -ne 1 ]; then
            rm -f "$tmp"
            notify_clip "Pin Update Failed" "Could not update the clipboard pin list."
            return 1
        fi
    fi
    if ! mv "$tmp" "$PINS_FILE"; then
        rm -f "$tmp"
        notify_clip "Pin Update Failed" "Could not update the clipboard pin list."
        return 1
    fi
}

schedule_thumb() {
    local kind="$1" src="$2" out="$3" tmp="${3}.tmp.$$"
    case "$kind" in
        image) ( nice -n 19 magick -define jpeg:size=320x180 "$src"[0] -thumbnail '160x90>' -background "$BG_COLOR" -gravity center -extent 160x90 "$tmp" >/dev/null 2>&1 && mv -f "$tmp" "$out" || rm -f "$tmp" ) & ;;
        video) ( nice -n 19 ffmpegthumbnailer -i "$src" -o "$tmp" -s 160 >/dev/null 2>&1 && mv -f "$tmp" "$out" || rm -f "$tmp" ) & ;;
        binary) ( cliphist decode "$src" 2>/dev/null | nice -n 19 magick -define jpeg:size=320x180 - -thumbnail '160x90>' -background "$BG_COLOR" -gravity center -extent 160x90 "$tmp" >/dev/null 2>&1 && mv -f "$tmp" "$out" || rm -f "$tmp" ) & ;;
        *) return 0 ;;
    esac
    THUMB_JOBS=$((THUMB_JOBS + 1))
    if [ "$THUMB_JOBS" -ge "$MAX_THUMB_JOBS" ]; then wait; THUMB_JOBS=0; fi
}

path_from_meta() {
    local meta="$1" p=""
    if [[ "$meta" =~ file://(.*) ]]; then
        p=$(echo -e "${BASH_REMATCH[1]//%/\\x}")
    elif [[ "$meta" == /* ]] && [ -e "${meta%$'\r'}" ]; then
        p="${meta%$'\r'}"
    fi
    printf '%s' "$p"
}

clip_meta() { cliphist list | awk -F'\t' -v id="$1" '$1 == id { print $2; exit }'; }

generate_list() {
    local entries img_count=0 pin_tmp unpin_tmp
    pin_tmp=$(mktemp) || return 1
    unpin_tmp=$(mktemp) || return 1
    entries=$(mktemp) || return 1

    emit_entry() {
        local _id="$1" _label="$2" _icon="$3"
        if [ -f "$PINS_FILE" ] && grep -qxF "$_id" "$PINS_FILE" 2>/dev/null; then
            printf '%s\t\xf3\xb0\x90\x83 %s\0icon\x1f%s\n' "$_id" "$_label" "$_icon" >> "$pin_tmp"
        else
            printf '%s\t%s\0icon\x1f%s\n' "$_id" "$_label" "$_icon" >> "$unpin_tmp"
        fi
    }
    queue_thumb() {
        local kind="$1" src="$2" preview="$3"
        if [ ! -f "$preview" ] && [ "$img_count" -lt "$THUMB_LIMIT" ]; then
            img_count=$((img_count + 1))
            schedule_thumb "$kind" "$src" "$preview"
        fi
    }

    while IFS=$'\t' read -r id content; do
        file_path=""
        clean_content="${content%$'\r'}"
        if [[ "$content" =~ file://(.*) ]]; then
            file_path=$(echo -e "${BASH_REMATCH[1]//%/\\x}")
            file_path="${file_path%$'\r'}"
        elif [[ "$clean_content" == /* ]] && [ -e "$clean_content" ]; then
            file_path="$clean_content"
        fi

        icon_val=""; fallback=""; label=""
        if [ -n "$file_path" ] && [ -f "$file_path" ]; then
            filename="${file_path##*/}"
            read -r clean_hash _ < <(echo -n "$file_path" | md5sum)
            preview_file="$CACHE_DIR/uri_${clean_hash}.png"
            ext_lc="${file_path##*.}"; ext_lc="${ext_lc,,}"
            case "$ext_lc" in
                mp4|mkv|webm|avi|mov|flv|wmv)
                    label="󰕧 Video • ${filename}"; icon_val="$preview_file"; fallback="video-x-generic"
                    queue_thumb video "$file_path" "$preview_file" ;;
                png|jpg|jpeg|gif|webp|svg)
                    label="󰈟 Image • ${filename}"; icon_val="$preview_file"; fallback="image-x-generic"
                    queue_thumb image "$file_path" "$preview_file" ;;
                mp3|flac|wav|ogg|m4a) label="󰎈 Audio • ${filename}"; icon_val="audio-x-generic" ;;
                pdf|doc|docx|odt|epub) label="󰈙 Document • ${filename}"; icon_val="x-office-document" ;;
                *) label="󰈔 File • ${filename}"; icon_val="text-x-generic" ;;
            esac
        elif [ -n "$file_path" ] && [ -d "$file_path" ]; then
            filename="${file_path##*/}"; [ -z "$filename" ] && filename="$file_path"
            label="󰉋 Folder • ${filename}"; icon_val="folder"
        elif [[ "$content" =~ binary.*data ]]; then
            preview_file="$CACHE_DIR/${id}.png"
            res=""; bsize=""
            [[ "$content" =~ ([0-9]+x[0-9]+) ]] && res="${BASH_REMATCH[1]}"
            [[ "$content" =~ ([0-9]+(\.[0-9]+)?\ [KMG]?i?B) ]] && bsize="${BASH_REMATCH[1]}"
            if [ -n "$res" ] && [ -n "$bsize" ]; then label="󰹑 Screenshot • ${res} (${bsize})"
            elif [ -n "$res" ]; then label="󰹑 Screenshot • ${res}"
            elif [ -n "$bsize" ]; then label="󰋩 Image Clip • ${bsize}"
            else label="󰋩 Image Clip"; fi
            icon_val="$preview_file"; fallback="image-x-generic"
            queue_thumb binary "$id" "$preview_file"
        else
            clean="${content//  / }"; clean="${clean//  / }"
            trimmed="${clean#"${clean%%[![:space:]]*}"}"; trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
            if [[ "$trimmed" =~ ^https?:// ]]; then
                label="󰌹 ${clean:0:110}"; icon_val="applications-internet"
            elif [[ "$trimmed" =~ ^(sudo|git|curl|pacman|yay|docker|npm|cargo|pip|export|def|class|function|import|const|let|var)[[:space:]] ]]; then
                label="󰞷 ${clean:0:110}"; icon_val="utilities-terminal"
            else
                label="󰦨 ${clean:0:110}"; icon_val="accessories-text-editor"
            fi
        fi
        printf '%s\x1f%s\x1f%s\x1f%s\n' "$id" "$label" "$icon_val" "${fallback:-$icon_val}" >> "$entries"
    done < <(cliphist list | head -n 150)

    wait
    while IFS=$'\x1f' read -r id label icon_val fallback; do
        [ -n "$icon_val" ] && [ ! -f "$icon_val" ] && icon_val="$fallback"
        emit_entry "$id" "$label" "$icon_val"
    done < "$entries"
    cat "$pin_tmp" "$unpin_tmp"
    rm -f "$pin_tmp" "$unpin_tmp" "$entries"
}

if pgrep -x "rofi" > /dev/null; then pkill rofi; exit 0; fi

while true; do
    selection=$(generate_list | rofi -dmenu -theme "$THEME" -p "󰅇" -mesg "$KEYBIND_HINTS" \
        -display-columns 2 -show-icons \
        -kb-custom-1 "Alt+Delete" -kb-custom-2 "Alt+Shift+Delete" \
        -kb-custom-3 "Alt+p" -kb-custom-4 "Alt+o" -kb-custom-5 "Alt+s")
    exit_code=$?
    [ -z "$selection" ] && exit 0
    clip_id=$(printf '%s\n' "$selection" | head -n 1 | awk '{print $1}')

    case $exit_code in
        0)  # ENTER — copy immediately (manual Ctrl+V)
            raw_meta=$(clip_meta "$clip_id")
            target_path=$(path_from_meta "$raw_meta")
            if [ -n "$target_path" ] && [ -e "$target_path" ]; then
                encoded_path="${target_path// /%20}"
                printf 'file://%s' "$encoded_path" | wl-copy --type text/uri-list
            elif [[ "$raw_meta" =~ binary.*data ]]; then
                mime_type="image/png"
                [[ "$raw_meta" =~ (jpeg|jpg) ]] && mime_type="image/jpeg"
                [[ "$raw_meta" =~ gif ]] && mime_type="image/gif"
                [[ "$raw_meta" =~ webp ]] && mime_type="image/webp"
                cliphist decode "$clip_id" | wl-copy --type "$mime_type"
            else
                cliphist decode "$clip_id" | wl-copy
            fi
            notify_clip "Clipboard Updated" "Copied to clipboard."
            exit 0 ;;
        12) # Alt+P — Preview / Open Media
            raw_head=$(cliphist decode "$clip_id" 2>/dev/null | head -n 1)
            clean_head="${raw_head%$'\r'}"
            target_path=$(path_from_meta "$raw_head")
            if [ -n "$target_path" ] && [ -e "$target_path" ]; then
                ext_lc="${target_path##*.}"; ext_lc="${ext_lc,,}"
                case "$ext_lc" in
                    png|jpg|jpeg|gif|webp|svg)
                        if command -v imv >/dev/null 2>&1; then imv -b "$IMV_BG" "$target_path" & else xdg-open "$target_path" & fi
                        notify_clip "Preview" "Previewing ${target_path##*/}..." ;;
                    mp4|mkv|webm|avi|mov|flv|wmv)
                        if command -v mpv >/dev/null 2>&1; then mpv --title="Clip-Preview" --autofit=960x540 "$target_path" & else xdg-open "$target_path" & fi
                        notify_clip "Preview" "Playing ${target_path##*/}..." ;;
                    *) (xdg-open "$target_path") & notify_clip "Preview" "Opening ${target_path##*/}..." ;;
                esac
            elif [[ "$clean_head" =~ ^https?:// ]]; then
                (xdg-open "$clean_head") & notify_clip "Opening URL" "Opening URL in browser..."
            else
                mime_type=$(cliphist decode "$clip_id" 2>/dev/null | file -b --mime-type -)
                if [[ "$mime_type" == image/* ]]; then
                    tmp_img="$CACHE_DIR/preview_${clip_id}.png"
                    cliphist decode "$clip_id" > "$tmp_img"
                    if command -v imv >/dev/null 2>&1; then imv -b "$IMV_BG" "$tmp_img" & else xdg-open "$tmp_img" & fi
                    notify_clip "Preview" "Opening image preview..."
                else
                    notify_clip "Text Preview" "${clean_head:0:300}"
                fi
            fi
            exit 0 ;;
        10) # Alt+Delete — Delete Entry
            rm -f "$CACHE_DIR/${clip_id}.png" "$CACHE_DIR/preview_${clip_id}.png"
            cliphist list | awk -F'\t' -v id="$clip_id" '$1 == id { print; exit }' | cliphist delete
            remove_pin "$clip_id" || exit 1
            notify_clip "Entry Removed" "Clipboard item and thumbnail cache removed."
            continue ;;
        11) # Alt+Shift+Delete — Clear History
            cliphist wipe; : > "$PINS_FILE"; rm -rf "${CACHE_DIR:?}"/*
            notify-send -u critical -a "Clipboard" "CLIPBOARD CLEARED" "History cache erased."
            exit 0 ;;
        13) # Alt+O — Open URL(s)
            urls=(); raw_text=$(cliphist decode "$clip_id" 2>/dev/null)
            while IFS= read -r u; do [ -n "$u" ] && urls+=("$u"); done \
                < <(printf '%s\n' "$raw_text" | grep -Eo '(https?|ftp|file)://[-a-zA-Z0-9+&@#/%?=~_|!:,.;]*[-a-zA-Z0-9+&@#/%=~_|]')
            if [ ${#urls[@]} -eq 0 ]; then
                notify_clip "No URL Found" "No valid web link detected in this clipboard entry."
            else
                mapfile -t unique_urls < <(printf '%s\n' "${urls[@]}" | sort -u)
                open_count=0
                for u in "${unique_urls[@]}"; do
                    xdg-open "$u" >/dev/null 2>&1 &
                    open_count=$((open_count + 1))
                    [ "$open_count" -ge 5 ] && break
                done
                notify_clip "Opening URL" "Opening ${open_count} URL(s) in browser..."
            fi
            exit 0 ;;
        14) # Alt+S — Pin / Unpin Entry
            if grep -qxF "$clip_id" "$PINS_FILE" 2>/dev/null; then
                remove_pin "$clip_id" || exit 1
            else
                echo "$clip_id" >> "$PINS_FILE"
            fi
            notify_clip "Pin Toggled" "Clipboard pin state updated."
            continue ;;
    esac
    exit 0
done
