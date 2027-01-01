#!/bin/bash

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2021-present 351ELEC

source /etc/profile

# This is a display for the Dirtywave M8, a music tracker, on the USB port.
# Without one m8c only shows a spinning cube, and Select + Start, which are
# keys of the M8, do not close it: people who opened it to see what it is
# reset the console. So without an M8 it says so and goes back.
m8_connected() {
  local dev
  for dev in /sys/bus/usb/devices/*/idVendor; do
    [ "$(cat "${dev}" 2>/dev/null)" = "16c0" ] || continue
    case "$(cat "${dev%idVendor}idProduct" 2>/dev/null)" in
      048a|048b) return 0 ;;
    esac
  done
  return 1
}

if ! m8_connected; then
  case "$(get_setting system.language)" in
    pt*) archr-toast info errors "O M8C precisa de um Dirtywave M8" "Ligue o M8 na porta USB e abra de novo." ;;
    es*) archr-toast info errors "M8C necesita un Dirtywave M8" "Conecta el M8 al puerto USB y ábrelo de nuevo." ;;
    ru*) archr-toast info errors "Для M8C нужен Dirtywave M8" "Подключите M8 к порту USB и откройте снова." ;;
    de*) archr-toast info errors "M8C braucht einen Dirtywave M8" "M8 am USB-Anschluss anschließen und erneut öffnen." ;;
    zh*) archr-toast info errors "M8C 需要 Dirtywave M8" "请将 M8 连接到 USB 接口后重新打开。" ;;
    *) archr-toast info errors "M8C needs a Dirtywave M8" "Connect the M8 to the USB port and open it again." ;;
  esac
  exit 0
fi

set_kill set "-9 m8c"

M8C_DIR="/storage/.local/share/m8c"
M8C_CONF_DIR="/usr/config/m8c"

if [ ! -d ${M8C_DIR} ]; then
  mkdir -p ${M8C_DIR}
fi

if [ ! -f "${M8C_DIR}/config.ini" ]; then
    if [ -f "${M8C_CONF_DIR}/${QUIRK_DEVICE}.ini" ]; then
        cp "${M8C_CONF_DIR}/${QUIRK_DEVICE}.ini" "${M8C_DIR}/config.ini"
    else
        if [ -f "${M8C_CONF_DIR}/config.ini" ]; then
            cp "${M8C_CONF_DIR}/config.ini" "${M8C_DIR}/config.ini"
        fi
    fi
fi

modprobe cdc-acm
modprobe snd-hwdep
modprobe snd-usbmidi-lib
modprobe snd-usb-audio

# Arrays to store connections for cleanup
MIDI_CONNECTIONS=()

#Connect all MIDI ports to Dirtywave in both directions
M8_ID=$(aconnect -iol | awk '/client [0-9]+: .*M8/ {print $2}' | tr -d ':')
M8_PORT="$M8_ID:0"

DEVICE_IDS=$(aconnect -iol | awk '/client [0-9]+:/ {print $2}' | tr -d ':' | grep -vE "^(0|$M8_ID)$")

for DEVICE_ID in $DEVICE_IDS; do
    DEVICE_PORT="$DEVICE_ID:0"
    # Store connections for later cleanup
    MIDI_CONNECTIONS+=("$DEVICE_PORT:$M8_PORT")
    MIDI_CONNECTIONS+=("$M8_PORT:$DEVICE_PORT")
    aconnect "$DEVICE_PORT" "$M8_PORT"
    aconnect "$M8_PORT" "$DEVICE_PORT"
done

#Capture M8 USB Source and Play it out the default audio sink
M8_AUDIO_SOURCE=$(pactl list sources | awk '/Name: alsa_input\.usb-DirtyWave/{print $2}')
pw-loopback -C $M8_AUDIO_SOURCE &

#Connect each BT Source and Play it to the M8 Sink
BT_SOURCES=$(pactl list | awk -F. '/Name: bluez_card/{print $2}')
M8_AUDIO_SINK=$(pactl list sinks | awk '/Name: alsa_output\.usb-DirtyWave/{print $2}')
for BT_SOURCE in $BT_SOURCES; do
	pw-loopback -C bluez_input.$BT_SOURCE.2 -P $M8_AUDIO_SINK &
done

# Connect each audio source to the M8 Sink, excluding the M8 device itself

# Get the M8 Audio Sink (your specific USB sink)
M8_AUDIO_SINK=$(pactl list sinks short | awk '/alsa_output\.usb-DirtyWave/{print $2}')

# List all audio sources, excluding monitor sources
ALL_SOURCES=$(pactl list sources short | awk '$2 !~ /\.monitor/ {print $2}')

# Loop over each source and connect it to the sink, but skip the M8 device's own source
for SRC in $ALL_SOURCES; do
    if [[ "$SRC" == *"usb-DirtyWave"* ]]; then
        continue
    fi
    pw-loopback -C "$SRC" -P "$M8_AUDIO_SINK" &
done

# Function to cleanup MIDI connections and audio routing
cleanup() {
    echo "Cleaning up MIDI connections and audio routing..."
    
    # Kill all pw-loopback processes
    echo "Terminating PipeWire loopback processes..."
    kill $(jobs -p) 2>/dev/null
    
    # Wait a moment for processes to terminate
    sleep 1
    
    # Force kill any remaining pw-loopback processes
    pkill -f pw-loopback 2>/dev/null
    
    # Disconnect MIDI connections
    echo "Disconnecting MIDI connections..."
    for connection in "${MIDI_CONNECTIONS[@]}"; do
        if [[ "$connection" == *":"* ]]; then
            src_port="${connection%:*}"
            dst_port="${connection#*:}"
            aconnect -d "$src_port" "$dst_port" 2>/dev/null || true
        fi
    done
    
    echo "Cleanup completed."
}

# Set up trap to cleanup on script exit
trap cleanup EXIT

sway_fullscreen "m8c" &

/usr/bin/m8c
