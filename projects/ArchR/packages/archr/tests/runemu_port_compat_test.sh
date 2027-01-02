#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

# Host test for the port compatibility mode in runemu.sh
# (port_compat_wanted, port_compat_ready, port_compat_learn) and the parts
# of archr-compat-debian that need no root: listed, the manifest check of
# install. Nothing is mounted or downloaded.
#   bash projects/ArchR/packages/archr/tests/runemu_port_compat_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPTS="${HERE}/../sources/scripts"
RUNEMU="${SCRIPTS}/runemu.sh"
TOOL="${SCRIPTS}/archr-compat-debian"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    echo "     got:      $2"
    echo "     expected: $3"
    FAILED=1
  fi
}
for f in "${RUNEMU}" "${TOOL}"; do
  if bash -n "${f}"; then echo "ok   bash -n ${f##*/}"; else echo "FAIL bash -n ${f##*/}"; FAILED=1; fi
done

# --- archr-compat-debian, as an unprivileged user ----------------------------
export ARCHR_COMPAT_SHARE="${TMP}/share" ARCHR_COMPAT_STATE="${TMP}/state"
mkdir -p "${ARCHR_COMPAT_SHARE}"
printf '# comment\nBully*.sh   # trailing\n  Halo.sh\n' >"${ARCHR_COMPAT_SHARE}/ports.list"
"${TOOL}" listed "bully - scholarship.sh"; check "listed: glob, any case" "$?" 0
"${TOOL}" listed "Halo.sh"; check "listed: plain name with spaces around" "$?" 0
"${TOOL}" listed "Other.sh"; check "listed: not on the list" "$?" 1

printf 'runtime image\n' >"${TMP}/img"
sha=$(sha256sum "${TMP}/img" | cut -d' ' -f1)
size=$(stat -c %s "${TMP}/img")
cat >"${ARCHR_COMPAT_SHARE}/manifest" <<EOF
VERSION=1
FILE=rt.squashfs
URL=http://127.0.0.1:9/rt.squashfs
SHA256=${sha}
SIZE=${size}
EOF
"${TOOL}" install "${TMP}/img" 2>/dev/null
check "install: a file that matches the manifest" "$?" 0
check "install: kept under its manifest name" "$(ls "${ARCHR_COMPAT_STATE}" | tr '\n' ' ')" "rt.squashfs rt.squashfs.sha256 "
mkdir -p "${ARCHR_COMPAT_STATE}/upper-0123456789ab" "${ARCHR_COMPAT_STATE}/upper-${sha:0:12}"
: >"${ARCHR_COMPAT_STATE}/old.squashfs"
printf 'other\n' >"${TMP}/bad"
sed -i "s/^SIZE=.*/SIZE=$(stat -c %s "${TMP}/bad")/" "${ARCHR_COMPAT_SHARE}/manifest"
sed -i "s/^FILE=.*/FILE=rt2.squashfs/" "${ARCHR_COMPAT_SHARE}/manifest"
"${TOOL}" install "${TMP}/bad" 2>/dev/null
check "install: a file with another SHA256 is refused" "$?" 1
check "install: and not kept" "$(ls "${ARCHR_COMPAT_STATE}" | grep -c rt2)" 0
# Back to the good image: the other images and layers go.
sed -i "s/^SIZE=.*/SIZE=${size}/; s/^FILE=.*/FILE=rt.squashfs/" "${ARCHR_COMPAT_SHARE}/manifest"
rm -f "${ARCHR_COMPAT_STATE}/rt.squashfs"
# A port the old image did not help gets another try with the new one.
mkdir -p "${ARCHR_COMPAT_STATE}/no" "${ARCHR_COMPAT_STATE}/wanted"
: >"${ARCHR_COMPAT_STATE}/no/Failed.sh"
: >"${ARCHR_COMPAT_STATE}/wanted/Wanted.sh"
"${TOOL}" install "${TMP}/img" 2>/dev/null
check "install: a new image forgets the ports the old one did not help" "$(ls "${ARCHR_COMPAT_STATE}/no" 2>/dev/null | wc -l)" 0
check "install: and keeps the ports that want it" "$(ls "${ARCHR_COMPAT_STATE}/wanted")" "Wanted.sh"
rm -rf "${ARCHR_COMPAT_STATE:?}/no" "${ARCHR_COMPAT_STATE:?}/wanted"
check "install: one image and its layer stay" "$(ls "${ARCHR_COMPAT_STATE}" | tr '\n' ' ')" "rt.squashfs rt.squashfs.sha256 upper-${sha:0:12} "
AMIONLINE=false "${TOOL}" ensure; check "ensure: installed and intact" "$?" 0
printf 'other image\n' >"${ARCHR_COMPAT_STATE}/rt.squashfs"
AMIONLINE=false "${TOOL}" ensure; check "ensure: an image of another size is not taken" "$?" 2
rm -f "${ARCHR_COMPAT_STATE}/rt.squashfs"
AMIONLINE=false "${TOOL}" ensure; check "ensure: missing and offline" "$?" 2

# would-use: the one answer to "does this port run in compatibility mode",
# asked by runemu.sh at the launch and by the launcher before its notice.
# get_setting comes from the profile; here a stand-in reads a file.
cat >"${TMP}/profile" <<'PROFILE'
get_setting() {
  [ "$1" = compat ] || return 0
  local value
  value=$(grep -F -- "port:$3=" "${COMPAT_TEST_SETTINGS}" 2>/dev/null | head -1)
  value=${value#*=}
  [ -n "${value}" ] || { value=$(grep '^global=' "${COMPAT_TEST_SETTINGS}" 2>/dev/null); value=${value#*=}; }
  echo "${value}"
}
PROFILE
export ARCHR_COMPAT_PROFILE="${TMP}/profile" COMPAT_TEST_SETTINGS="${TMP}/settings"
: >"${COMPAT_TEST_SETTINGS}"
WU="${TMP}/wu"
mkdir -p "${WU}"
printf '#!/bin/bash\n./game\n' >"${WU}/Plain.sh"
printf '#!/bin/bash\nsudo apt-get install -y libfoo\n' >"${WU}/Apt.sh"
printf '#!/bin/bash\n./halo\n' >"${WU}/Halo.sh"
would() { "${TOOL}" would-use "${WU}/$1" && echo yes || echo no; }
check "would-use: a plain port" "$(would Plain.sh)" no
check "would-use: a script that installs with apt-get" "$(would Apt.sh)" yes
check "would-use: on our list" "$(would Halo.sh)" yes
check "would-use: no script given" "$("${TOOL}" would-use && echo yes || echo no)" no
"${TOOL}" would-use "${WU}/Missing.sh"; check "would-use: a missing script is a plain no (1)" "$?" 1
mkdir -p "${ARCHR_COMPAT_STATE}/wanted" "${ARCHR_COMPAT_STATE}/no"
: >"${ARCHR_COMPAT_STATE}/wanted/Plain.sh"
check "would-use: marked after a failed run" "$(would Plain.sh)" yes
: >"${ARCHR_COMPAT_STATE}/no/Apt.sh"
check "would-use: marked as failing there too" "$(would Apt.sh)" no
rm -rf "${ARCHR_COMPAT_STATE}/wanted" "${ARCHR_COMPAT_STATE}/no"
# A mark left before the image now installed (one put there before
# drop_old forgot them) gives the port another try, and goes.
cp "${TMP}/img" "${ARCHR_COMPAT_STATE}/rt.squashfs"
mkdir -p "${ARCHR_COMPAT_STATE}/no"
: >"${ARCHR_COMPAT_STATE}/no/Apt.sh"
touch -d '-1 hour' "${ARCHR_COMPAT_STATE}/no/Apt.sh"
check "would-use: a mark older than the image is not taken" "$(would Apt.sh)" yes
check "would-use: and is dropped" "$(ls "${ARCHR_COMPAT_STATE}/no")" ""
: >"${ARCHR_COMPAT_STATE}/no/Apt.sh"
check "would-use: a mark newer than the image is" "$(would Apt.sh)" no
rm -rf "${ARCHR_COMPAT_STATE:?}/no" "${ARCHR_COMPAT_STATE}/rt.squashfs"
# The runtime is arm64: a 32-bit port (PORT_32BIT, PortMaster's word for it)
# gains nothing in there, whatever mark an earlier run left.
printf '#!/bin/bash\nNXV7_PORT=x; PORT_32BIT="Y"\nsudo apt-get install -y libfoo\n' >"${WU}/Arm32.sh"
printf '#!/bin/bash\n# PORT_32BIT="Y"\nPORT_32BIT="N"\nsudo apt-get install -y libfoo\n' >"${WU}/Arm64.sh"
mkdir -p "${ARCHR_COMPAT_STATE}/wanted"
: >"${ARCHR_COMPAT_STATE}/wanted/Arm32.sh"
check "would-use: a 32-bit port never, not even marked" "$(would Arm32.sh)" no
check "would-use: PORT_32BIT=N or in a comment is not one" "$(would Arm64.sh)" yes
echo 'port:Arm32.sh=debian' >"${COMPAT_TEST_SETTINGS}"
check "would-use: system.cfg debian still forces it" "$(would Arm32.sh)" yes
: >"${COMPAT_TEST_SETTINGS}"
rm -rf "${ARCHR_COMPAT_STATE:?}/wanted"

# The Vulkan driver of Arch R, for the runtime's loader: 64- and 32-bit,
# never one masked with /dev/null, by their path under /.host.
eval "$(sed -n '/^host_vulkan() {/,/^}/p; /^host_arm32() {/,/^}/p' "${TOOL}")"
VK="${TMP}/vulkan"
mkdir -p "${VK}/icd.d" "${VK}/implicit_layer.d"
printf '{"ICD": {"library_path" : "/usr/lib/mali/libMaliVulkan.so.1", "library_arch" : "64"}}\n' >"${VK}/icd.d/mali.json"
printf '{"ICD": {"library_path": "/usr/lib32/mali/libMaliVulkan.so.1", "library_arch": "32"}}\n' >"${VK}/icd.d/mali_32.json"
ln -s /dev/null "${VK}/icd.d/panfrost_icd.json"
printf '{"layer": {"library_path": "/usr/lib/libVkLayer_window_system_integration.so"}}\n' >"${VK}/implicit_layer.d/VkLayer_window_system_integration.json"
printf '{"layer": {"library_path": "/usr/lib/libVkLayer_window_system_integration.so", "library_arch": "32"}}\n' >"${VK}/implicit_layer.d/VkLayer_window_system_integration_32.json"
printf '{"layer": {"library_path": "/usr/lib/libMangoHud.so"}}\n' >"${VK}/implicit_layer.d/MangoHud.aarch64.json"
host_vulkan "${TMP}/vkout" "${VK}"
check "vulkan: the driver in use and its Wayland layer, nothing else" \
  "$(cd "${TMP}/vkout" 2>/dev/null && find . -type f | LC_ALL=C sort | tr '\n' ' ')" \
  "./icd.d/mali.json ./icd.d/mali_32.json ./implicit_layer.d/VkLayer_window_system_integration.json ./implicit_layer.d/VkLayer_window_system_integration_32.json "
check "vulkan: the driver by its path in the runtime" \
  "$(grep -o '"/[^"]*"' "${TMP}/vkout/icd.d/mali.json" 2>/dev/null)" '"/.host/usr/lib/mali/libMaliVulkan.so.1"'
check "vulkan: the layer too" \
  "$(grep -o '"/[^"]*"' "${TMP}/vkout/implicit_layer.d/VkLayer_window_system_integration.json" 2>/dev/null)" \
  '"/.host/usr/lib/libVkLayer_window_system_integration.so"'
host_vulkan "${TMP}/vknone" "${TMP}/missing"
check "vulkan: no driver, no folder to mount" "$([ -e "${TMP}/vknone" ] && echo made || echo none)" none
check "vulkan: the 32-bit driver too" \
  "$(grep -o '"/[^"]*"' "${TMP}/vkout/icd.d/mali_32.json" 2>/dev/null)" '"/.host/usr/lib32/mali/libMaliVulkan.so.1"'

# 32-bit programs in the runtime: Arch R's armhf loader and libraries.
RT="${TMP}/rt" L32="${TMP}/lib32"
mkdir -p "${RT}/usr/lib" "${RT}/etc"
host_arm32 "${RT}" "${L32}"
check "arm32: no lib32, nothing made" "$(find "${RT}" -type l -o -type f)" ""
mkdir -p "${L32}"
: >"${L32}/ld-linux-armhf.so.3"
host_arm32 "${RT}" "${L32}"
check "arm32: the armhf loader" "$(readlink "${RT}/usr/lib/ld-linux-armhf.so.3")" /.host/usr/lib32/ld-linux-armhf.so.3
check "arm32: the folder Arch R's library cache names" "$(readlink "${RT}/usr/lib32")" /.host/usr/lib32
check "arm32: the multiarch folder" "$(readlink "${RT}/usr/lib/arm-linux-gnueabihf")" /.host/usr/lib32
host_arm32 "${RT}" "${L32}"
check "arm32: a second run changes nothing" "$(find "${RT}" -type l | wc -l)" 3
echo 'port:Halo.sh=native' >"${COMPAT_TEST_SETTINGS}"
check "would-use: system.cfg native wins over the list" "$(would Halo.sh)" no
echo 'port:Plain.sh=debian' >"${COMPAT_TEST_SETTINGS}"
check "would-use: system.cfg debian forces it" "$(would Plain.sh)" yes
echo 'global=off' >"${COMPAT_TEST_SETTINGS}"
check "would-use: ports.compat=off turns it off" "$(would Apt.sh)" no
echo 'global=auto' >"${COMPAT_TEST_SETTINGS}"
check "would-use: ports.compat=auto decides per port" "$(would Apt.sh)" yes
: >"${COMPAT_TEST_SETTINGS}"

# --- runemu.sh --------------------------------------------------------------
eval "$(sed -n '/^function port_dir() {/,/^}/p; /^function port_title() {/,/^}/p;
  /^function prep_run() {/,/^}/p; /^function prep_end() {/,/^}/p;
  /^function port_compat_wanted() {/,/^}/p; /^function port_compat_toast() {/,/^}/p;
  /^function port_compat_ready() {/,/^}/p; /^function port_compat_learn() {/,/^}/p;
  /^function port_32bit() {/,/^}/p; /^COMPAT_SIGNS=/p; /^COMPAT_OFFLINE+\{0,1\}=/p; /^function port_own_logs() {/,/^}/p' "${RUNEMU}")"
log() { :; }
declare -A SETTINGS=()
get_setting() {
  case "$1" in
    system.language) echo "${SETTINGS[lang]:-}" ;;
    compat) echo "${SETTINGS["$3"]:-${SETTINGS[global]:-}}" ;;
  esac
}
COMPAT_STATE="${TMP}/cstate"
COMPAT_SHARE="${ARCHR_COMPAT_SHARE}"
COMPAT="${TOOL}"
OUTPUT_LOG="${TMP}/exec.log"
export ARCHR_TOAST_DIR="${TMP}/notify"
PATH="${SCRIPTS}:${PATH}"
PORTS="${TMP}/ports"
mkdir -p "${PORTS}"
printf '#!/bin/bash\n./game\n' >"${PORTS}/Plain.sh"
printf '#!/bin/bash\n$ESUDO apt-get install -y python3-pygame\n' >"${PORTS}/Apt.sh"
printf '#!/bin/bash\necho "use apt-get install to get it"\n' >"${PORTS}/Echo.sh"
printf '#!/bin/bash\n./halo\n' >"${PORTS}/Halo.sh"

# runemu.sh asks the tool: its settings go through the profile stand-in.
wanted() {
  local key
  for key in "${!SETTINGS[@]}"; do
    case "${key}" in
    lang) ;;
    global) echo "global=${SETTINGS[${key}]}" ;;
    *) echo "port:${key}=${SETTINGS[${key}]}" ;;
    esac
  done >"${COMPAT_TEST_SETTINGS}"
  port_compat_wanted "${PORTS}/$1" && echo yes || echo no
}
check "wanted: a plain port" "$(wanted Plain.sh)" no
check "wanted: a script that installs with apt-get" "$(wanted Apt.sh)" yes
check "wanted: apt-get only in a message is not an install" "$(wanted Echo.sh)" no
check "wanted: on our list" "$(wanted Halo.sh)" yes
SETTINGS[Halo.sh]=native
check "wanted: system.cfg native wins over the list" "$(wanted Halo.sh)" no
SETTINGS[Plain.sh]=debian
check "wanted: system.cfg debian forces it" "$(wanted Plain.sh)" yes
SETTINGS=([global]=off)
check "wanted: ports.compat=off turns it off" "$(wanted Apt.sh)" no
SETTINGS=()

toast() {
  local f out=""
  for f in "${ARCHR_TOAST_DIR}"/*.toast; do
    [ -f "${f}" ] && out+="$(tr '\n' '|' <"${f}")"
  done
  rm -f "${ARCHR_TOAST_DIR}"/*.toast
  echo "${out}"
}

# Learning from a run: the output after RUN_OFFSET decides.
printf 'old run: error while loading shared libraries: libfoo.so.1\n' >"${OUTPUT_LOG}"
offset=$(stat -c %s "${OUTPUT_LOG}")
echo "ok, nothing missing" >>"${OUTPUT_LOG}"
PORT_COMPAT=0
port_compat_learn "${PORTS}/Plain.sh" "${offset}"
check "learn: an earlier run's error is not this one's" "$(ls "${COMPAT_STATE}/wanted" 2>/dev/null)" ""
echo "./game: /lib/libc.so.6: version \`GLIBC_2.41' not found (required by ./game)" >>"${OUTPUT_LOG}"
port_compat_learn "${PORTS}/Plain.sh" "${offset}"
check "learn: GLIBC_2.41 marks the port" "$(ls "${COMPAT_STATE}/wanted")" "Plain.sh"
check "learn: and says so" "$(toast)" "info|errors|Plain|Next time it opens with Debian's libraries|"
check "wanted: after the mark" "$(wanted Plain.sh)" yes
PORT_COMPAT=1
port_compat_learn "${PORTS}/Plain.sh" "${offset}"
check "learn: failing in compatibility too takes the mark back" "$(ls "${COMPAT_STATE}/wanted")" ""
check "wanted: and never again" "$(wanted Plain.sh)" no
PORT_COMPAT=0
SETTINGS[Apt.sh]=native
port_compat_learn "${PORTS}/Apt.sh" "${offset}"
check "learn: an explicit setting is left alone" "$(ls "${COMPAT_STATE}/wanted")" ""
SETTINGS=()
toast >/dev/null

# A learned mark that does not help: the port fails in there at once without
# naming a library (Demon's Souls, exit 84). Back to Arch R, and free to ask
# for Debian again; a long run or the exit shortcut (0) leaves the mark.
printf 'nxv7: game directory missing\n' >"${OUTPUT_LOG}"
PORT_COMPAT=1
mkdir -p "${COMPAT_STATE}/wanted"
for run in "84 8 " "84 600 Mark.sh" "0 8 Mark.sh" "143 8 Mark.sh"; do
  read -r rc secs left <<<"${run}"
  : >"${COMPAT_STATE}/wanted/Mark.sh"
  port_compat_learn "${PORTS}/Mark.sh" 0 "${secs}" "${rc}"
  check "learn: exit ${rc} after ${secs} s in compatibility mode" "$(ls "${COMPAT_STATE}/wanted")" "${left}"
done
check "learn: and it is not barred from Debian" "$([ -e "${COMPAT_STATE}/no/Mark.sh" ] && echo barred || echo free)" free
rm -f "${COMPAT_STATE}/wanted/Mark.sh"
# A 32-bit port is never sent to the runtime by itself.
PORT_COMPAT=0
printf '#!/bin/bash\nPORT_32BIT="Y"\n./game\n' >"${PORTS}/Arm32.sh"
printf './game: error while loading shared libraries: libfoo.so.1\n' >"${OUTPUT_LOG}"
port_compat_learn "${PORTS}/Arm32.sh" 0 3 127
check "learn: a 32-bit port is not marked" "$(ls "${COMPAT_STATE}/wanted")" ""
check "learn: nor told about Debian" "$(toast)" ""
# The offline tests below read exec.log from where this run began.
printf 'run\n' >"${OUTPUT_LOG}"
offset=$(stat -c %s "${OUTPUT_LOG}")

# A port that downloads its own libraries on the first run and found no
# internet: its missing libraries are no reason for Debian (Fallout New
# Vegas, newvitas: the verdict is in its own log, not in exec.log).
mkdir -p "${PORTS}/newvitas/r36s"
printf '#!/bin/bash\nGAMEDIR="/$directory/ports/newvitas"\n./newvitas\n' >"${PORTS}/Vegas.sh"
printf '#!/bin/bash\n./game\n' >"${PORTS}/Net.sh"
cat >"${PORTS}/newvitas/r36s/log-r36s.txt" <<'EOF'
FALTA libEGL.so (pedida por newvitas-nextos) -> driver de video de 32 bits (EGL)
FALTA libSDL2-2.0.so.0 (pedida por newvitas-nextos) -> SDL2 de 32 bits (libsdl2-2.0-0)
RESUMO ok=8 faltam=3 glibc=OK
sem internet para baixar as bibliotecas
EOF
echo "./newvitas-nextos: error while loading shared libraries: libEGL.so: cannot open shared object file" >>"${OUTPUT_LOG}"
PORT_COMPAT=0
port_compat_learn "${PORTS}/Vegas.sh" "${offset}" 48
check "learn: no internet in the port's own log: not marked" "$(ls "${COMPAT_STATE}/wanted" 2>/dev/null)" ""
check "learn: and no toast" "$(toast)" ""
PORT_COMPAT=1
port_compat_learn "${PORTS}/Vegas.sh" "${offset}" 48
check "learn: nor taken back from compatibility mode" "$([ -e "${COMPAT_STATE}/no/Vegas.sh" ] && echo no || echo kept)" kept
PORT_COMPAT=0
# An old log from another day says nothing about this run.
touch -d '-1 day' "${PORTS}/newvitas/r36s/log-r36s.txt"
port_compat_learn "${PORTS}/Vegas.sh" "${offset}" 48
check "learn: a port log older than the run is not read" "$(ls "${COMPAT_STATE}/wanted")" "Vegas.sh"
rm -f "${COMPAT_STATE}/wanted/Vegas.sh"
toast >/dev/null
for line in "curl: (6) Could not resolve host: github.com" "no internet connection, cannot download libs" \
  "wget: unable to resolve host address 'example.org'" "Temporary failure in name resolution"; do
  printf 'run\n' >"${OUTPUT_LOG}"
  offset=$(stat -c %s "${OUTPUT_LOG}")
  printf '%s\n%s\n' "${line}" "./game: error while loading shared libraries: libfoo.so.1" >>"${OUTPUT_LOG}"
  port_compat_learn "${PORTS}/Net.sh" "${offset}" 10
  check "learn: offline in exec.log (${line}): not marked" "$(ls "${COMPAT_STATE}/wanted" 2>/dev/null)" ""
done
toast >/dev/null

# Ready: the runtime is there, or offline the port does not start.
AMIONLINE=false
SETTINGS[lang]=pt_BR
port_compat_ready "${PORTS}/Apt.sh"
check "ready: offline and missing" "$?" 1
check "ready: toast in the system language" "$(toast | cut -d'|' -f1-4)" "error|network|Apt|Precisa baixar o Debian: conecte à internet (1 MB)"
cp "${TMP}/img" "${ARCHR_COMPAT_STATE}/rt.squashfs"
echo "${sha}" >"${ARCHR_COMPAT_STATE}/rt.squashfs.sha256"
port_compat_ready "${PORTS}/Apt.sh"
check "ready: installed" "$?" 0

# The runtime's libpipewire (1.4) crashes with Arch R's modules (1.2).
check "sound: no PipeWire module of Arch R in the runtime" \
  "$(grep -c 'PIPEWIRE_MODULE_DIR=' "${TOOL}")" 0
check "sound: OpenAL goes by pipewire-pulse" \
  "$(grep -c 'ALSOFT_DRIVERS=${ALSOFT_DRIVERS:-pulse,alsa}' "${TOOL}")" 1

exit "${FAILED}"
