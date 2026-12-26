#!/usr/bin/env bash
# ~/.config/hypr/scripts/volume.sh
WPCTL="/usr/bin/wpctl"
NOTIFY="/usr/bin/notify-send"
STEP="5%"

case "$1" in
  up)     $WPCTL set-volume @DEFAULT_AUDIO_SINK@ "$STEP"+ ;;
  down)   $WPCTL set-volume @DEFAULT_AUDIO_SINK@ "$STEP"- ;;
  toggle) $WPCTL set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
  mute)   $WPCTL set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
  status)
    [[ "$($WPCTL get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)" == *"MUTED"* ]] && echo false || echo true
    exit 0
    ;;
  mute-status)
    [[ "$($WPCTL get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)" == *"MUTED"* ]] && echo true || echo false
    exit 0
    ;;
  *) echo "Usage: $0 {up|down|toggle|mute|status|mute-status}" >&2; exit 1 ;;
esac

OUT=$($WPCTL get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)

if [[ "$OUT" == *"[MUTED]"* || "$OUT" == *"MUTED"* ]]; then
    VOL_PERC=0
    MUTED=true
else
    MUTED=false
    num="${OUT#*Volume: }"
    num="${num%% *}"
    num="${num%%%*}"
    if [[ "$num" =~ ^([0-9]+)\.([0-9]{1,2}) ]]; then
        int_part="${BASH_REMATCH[1]}"
        dec_part="${BASH_REMATCH[2]}"
        [[ ${#dec_part} -eq 1 ]] && dec_part="${dec_part}0"
        VOL_PERC=$(( 10#$int_part * 100 + 10#$dec_part ))
    else
        VOL_PERC=$(( 10#${num:-0} ))
    fi
fi

if [ "$MUTED" = "true" ]; then
    ICON="audio-volume-muted-symbolic"
    MSG="Muted"
    HINT_VAL=0
else
    ICON="audio-volume-high-symbolic"
    MSG="${VOL_PERC}%"
    HINT_VAL=$VOL_PERC
fi

$NOTIFY -a "Volume" -t 1000 -u low -i "$ICON" -h string:x-canonical-private-synchronous:sys-volume -h int:value:"$HINT_VAL" "Volume" "$MSG" 2>/dev/null &
