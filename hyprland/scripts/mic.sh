#!/usr/bin/env bash
# ~/.config/hypr/scripts/mic.sh
# 1. VALIDATE: Check arguments first before probing audio daemon
ACTION="${1:-}"
case "$ACTION" in
  up|down|toggle|mute|unmute|status) ;;
  *)
    echo "Usage: $0 {up|down|toggle|mute|unmute|status}" >&2
    exit 1
    ;;
esac

WPCTL=$(command -v wpctl)
NOTIFY=$(command -v notify-send)
STEP="5%"

if [[ -z "$WPCTL" ]]; then
  if [ "$ACTION" != "status" ] && [[ -n "$NOTIFY" ]]; then
    $NOTIFY -a "Microphone" -u critical "Microphone" "Error: 'wpctl' (Wireplumber) not found in PATH." &
  fi
  echo "Error: wpctl not found." >&2
  exit 1
fi

# 1b. STATUS: read-only query for action-menu / status commands (no notify/LED).
if [ "$ACTION" = "status" ]; then
  OUT=$($WPCTL get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null)
  if [ -z "$OUT" ]; then
    for i in {1..5}; do
      sleep 0.1
      OUT=$($WPCTL get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null)
      [ -n "$OUT" ] && break
    done
  fi
  if [ -z "$OUT" ]; then
    echo "Error: microphone source not responding." >&2
    exit 1
  fi
  if [[ "$OUT" == *"[MUTED]"* || "$OUT" == *"MUTED"* ]]; then echo true; else echo false; fi
  exit 0
fi

# 2. TRANSMIT: Send the command to the audio source
case "$ACTION" in
  up)     $WPCTL set-volume @DEFAULT_AUDIO_SOURCE@ "$STEP"+ ;;
  down)   $WPCTL set-volume @DEFAULT_AUDIO_SOURCE@ "$STEP"- ;;
  toggle) $WPCTL set-mute @DEFAULT_AUDIO_SOURCE@ toggle ;;
  mute)   $WPCTL set-mute @DEFAULT_AUDIO_SOURCE@ 1 ;;
  unmute) $WPCTL set-mute @DEFAULT_AUDIO_SOURCE@ 0 ;;
esac

# 2. Query audio source state (immediate check with retry fallback for waking devices)
OUT=$($WPCTL get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null)
if [ -z "$OUT" ]; then
    for i in {1..5}; do
        sleep 0.1
        OUT=$($WPCTL get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null)
        if [ -n "$OUT" ]; then break; fi
    done
fi

# 3. VERIFY: If after 0.5s there is still no output, report a telemetry failure
if [ -z "$OUT" ]; then
  $NOTIFY -a "Microphone" -u critical "Microphone" "Telemetry Lost: Microphone source not responding." &
  exit 1
fi

# 4. PARSE: Extract volume and mute status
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

# 5. NOTIFY: Update the Microphone HUD
if [ "$MUTED" = "true" ]; then
  ICON="microphone-sensitivity-muted-symbolic"
  MSG="Muted"
  HINT_VAL=0
else
  ICON="microphone-sensitivity-high-symbolic"
  MSG="${VOL_PERC}%"
  HINT_VAL=$VOL_PERC
fi

# Sync physical micmute LED if brightnessctl is available
if command -v brightnessctl >/dev/null 2>&1; then
  if [ "$MUTED" = "true" ]; then
    brightnessctl --device="platform::micmute" set 1 >/dev/null 2>&1
  else
    brightnessctl --device="platform::micmute" set 0 >/dev/null 2>&1
  fi
fi

$NOTIFY -a "Microphone" -t 1200 -u low -i "$ICON" -h string:x-canonical-private-synchronous:sys-mic -h int:value:"$HINT_VAL" "Microphone" "$MSG" 2>/dev/null &
exit 0
