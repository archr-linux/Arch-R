#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2021-present Team LibreELEC (https://libreelec.tv)

. /run/sway/sway-daemon.conf
SWAY_LOG_FILE=/var/log/sway.log

if [ ! -z "$(lsmod | grep 'nvidia')" ]; then
  export WLR_NO_HARDWARE_CURSORS=1
  SWAY_GPU_ARGS="--unsupported-gpu"
fi

if [ ! -S "$XDG_RUNTIME_DIR/bus" ]; then
    dbus-daemon --session --address=unix:path=$XDG_RUNTIME_DIR/bus &
fi

# Ports made for other systems set XDG_RUNTIME_DIR=/tmp before SDL, so
# they looked for the compositor in /tmp and stopped at "wayland not
# available" (LEGO Batman, PSPverse, Don't Starve, N.O.V.A. HD...). The
# same name in /tmp points at ours; a link made before sway starts simply
# works once the socket is there.
ln -sfn "$XDG_RUNTIME_DIR/${WAYLAND_DISPLAY:-wayland-1}" /tmp/wayland-1 2>/dev/null

# start sway, even if no input devices are connected
export WLR_LIBINPUT_NO_DEVICES=1

logger -t Sway "### Starting Sway with -V ${SWAY_GPU_ARGS} ${SWAY_DAEMON_ARGS}"
/usr/bin/sway -V ${SWAY_GPU_ARGS} ${SWAY_DAEMON_ARGS} > ${SWAY_LOG_FILE} 2>&1
