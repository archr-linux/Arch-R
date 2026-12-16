#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for the name people read: ArcherOS. Every message the user can
# see from these scripts (the update's failures, the error report, the
# console's Bluetooth and USB names, the installer, the motd) says
# ArcherOS, never the old "Arch R"/"ArchR". Identifiers stay as they are
# (OS_NAME, ArchR_* variables, the ARCHR label, archr-* commands): only
# quoted text outside comments is looked at, minus those identifiers.
#   bash projects/ArchR/packages/archr/tests/brand_visible_text_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG="${HERE}/.."
TOP=$(cd "${PKG}/../../../.." && pwd)
FAILED=0
ok() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILED=1; }

# old_name_lines FILE: its lines, outside comments, with the old name in a
# quoted string (identifiers taken out first).
old_name_lines() {
  grep -nE '"[^"]*(Arch R|\bArchR\b)[^"]*"' "$1" |
    grep -vE '^[0-9]+:[[:space:]]*#' |
    sed -E 's/ArchR_[A-Z_]+//g; s/mod_ArchR|libgl_ArchR|ArchR_BACKUP|ArchR Gamepad//g' |
    grep -E '"[^"]*(Arch R|\bArchR\b)[^"]*"'
}

for f in \
  "${PKG}/sources/scripts/archr-update" \
  "${PKG}/sources/scripts/archr-error-report" \
  "${PKG}/sources/scripts/archr-bluetooth-agent" \
  "${PKG}/sources/scripts/archr-info" \
  "${PKG}/sources/scripts/archr-memory-manager" \
  "${PKG}/sources/scripts/archr-es-thebezelproject" \
  "${PKG}/sources/scripts/usbgadget"; do
  left=$(old_name_lines "${f}")
  if [ -z "${left}" ]; then ok "${f##*/}: no old name in what it says"; else
    fail "${f##*/}: still says the old name"; echo "${left}" | sed 's/^/     /'; fi
done

# installtointernal: its messages say ArcherOS; the partition name and the
# FAT label (ArchR) are identifiers and stay.
I="${PKG}/sources/scripts/installtointernal"
left=$(grep -nE '^[[:space:]]*echo .*\bArchR\b' "${I}")
if [ -z "${left}" ]; then ok "installtointernal: messages say ArcherOS"; else
  fail "installtointernal: a message still says ArchR"; echo "${left}" | sed 's/^/     /'; fi
if grep -q 'name "$RK_NUM" ArchR' "${I}" && grep -q -- '-n ArchR ' "${I}"; then
  ok "installtointernal: the partition name and label stay ArchR"; else
  fail "installtointernal: the partition name or label changed"; fi

# archr-info names the system ArcherOS (os-release's OS_NAME stays ArchR).
if grep -qx 'echo "OPERATING SYSTEM: ArcherOS"' "${PKG}/sources/scripts/archr-info"; then
  ok "archr-info: ArcherOS"; else fail "archr-info: operating system line"; fi

# The error report's first line.
if grep -qx '    echo "ArcherOS error report"' "${PKG}/sources/scripts/archr-error-report"; then
  ok "error report: first line names ArcherOS"; else fail "error report: first line"; fi

# The Bluetooth name: "<model> ArcherOS", or ArcherOS alone.
if grep -qF 'gadapter.Alias = f"{model} ArcherOS" if model else "ArcherOS"' \
  "${PKG}/sources/scripts/archr-bluetooth-agent"; then
  ok "bluetooth: the console is \"<model> ArcherOS\""; else fail "bluetooth: alias"; fi

# The USB gadget: manufacturer ArcherOS, while OS_NAME (ArchR) stays read.
U="${PKG}/sources/scripts/usbgadget"
if [ "$(grep -c '"ArcherOS" > "${g_\(cdc\|mtp\)}/strings/0x409/manufacturer"' "${U}")" = 2 ] &&
   ! grep -q 'OS_NAME}" > .*manufacturer' "${U}"; then
  ok "usbgadget: manufacturer ArcherOS (CDC and MTP)"; else fail "usbgadget: manufacturer"; fi

# The MTP responder's names.
M="${TOP}/projects/ArchR/packages/sysutils/umtprd/etc/umtprd.conf"
if grep -qx 'manufacturer "ArcherOS"' "${M}" && grep -qx 'product "ArcherOS Device"' "${M}"; then
  ok "umtprd: ArcherOS names"; else fail "umtprd: names"; fi

# Samba's description, and the migration of the card's own copy.
S="${TOP}/projects/ArchR/packages/network/samba"
if grep -qx '  server string = ArcherOS' "${S}/config/smb.conf"; then
  ok "samba: server string ArcherOS"; else fail "samba: server string"; fi
C=$(mktemp -d); trap 'rm -rf "${C}"' EXIT
printf '[global]\n  server string = ArchR\n  map to guest = Never\n' >"${C}/smb.conf"
printf '[global]\n  server string = Mine\n' >"${C}/mine.conf"
for conf in smb.conf mine.conf; do
  sed -n '/server string = ArchR/,/^fi$/p' "${S}/daemons/002-samba" |
    sed "s#/storage/.config/\${CONF}#${C}/${conf}#g" | bash
done
if grep -qx '  server string = ArcherOS' "${C}/smb.conf" && grep -qx '  server string = Mine' "${C}/mine.conf"; then
  ok "samba: the card's copy moves to ArcherOS, a changed one stays"; else fail "samba: migration"; fi

# The Tools list: what it shows (developer, publisher, name, desc) says
# ArcherOS; the script path stays.
G="${TOP}/projects/ArchR/packages/misc/modules/sources/gamelist.xml"
left=$(grep -nE '<(developer|publisher|name|desc)>[^<]*\bArchR\b' "${G}")
if [ -z "${left}" ]; then ok "Tools gamelist: ArcherOS"; else
  fail "Tools gamelist: the old name shows"; echo "${left}" | sed 's/^/     /'; fi
if grep -qF '<path>./Install ArchR.sh</path>' "${G}"; then ok "Tools gamelist: script path kept"; else
  fail "Tools gamelist: script path changed"; fi

# The motd: no "ARCH R" art left, same box width as before (54 columns).
MOTD="${PKG}/sources/motd"
if [ "$(awk '{ print length($0) }' "${MOTD}" | sort -u | grep -v '^0$')" = 54 ]; then
  ok "motd: every line 54 columns"; else fail "motd: width"; fi
if grep -q '██████╗     ║$' "${MOTD}" || grep -q 'Arch R' "${MOTD}"; then
  fail "motd: still the old art"; else ok "motd: new art"; fi

# The boot screens' messages read the display name; the update file check
# keeps DISTRONAME.
# (fs-resize is only read here, never run; the sysrq guard asks every test
# naming it to point SYSRQ_TRIGGER away from the host's.)
export SYSRQ_TRIGGER="${C}/sysrq-trigger"
B="${TOP}/projects/ArchR/packages/sysutils/busybox"
if grep -q 'Please do not reboot or turn off your @DISTRO_PRETTYNAME@ device!' "${B}/scripts/fs-resize" &&
   grep -q 'Please re-install @DISTRO_PRETTYNAME@' "${B}/scripts/init" &&
   grep -q 'grep @DISTRONAME@' "${B}/scripts/init" &&
   [ "$(grep -c 's/@DISTRO_PRETTYNAME@/' "${B}/package.mk")" = 2 ]; then
  ok "busybox: boot messages say the display name"; else fail "busybox: boot messages"; fi

# os-release: NAME and OS_NAME stay DISTRONAME, PRETTY_NAME is the display name.
IMG="${TOP}/scripts/image"
if grep -qx 'NAME="${DISTRONAME}"' "${IMG}" && grep -qx 'OS_NAME="${DISTRONAME}"' "${IMG}" &&
   grep -qx 'PRETTY_NAME="${DISTRO_PRETTYNAME:-${DISTRONAME}} ${OS_VERSION}"' "${IMG}" &&
   grep -q '^  DISTRO_PRETTYNAME="ArcherOS"' "${TOP}/distributions/ArchR/options" &&
   grep -q '^  DISTRONAME="ArchR"' "${TOP}/distributions/ArchR/options"; then
  ok "os-release: PRETTY_NAME ArcherOS, NAME and OS_NAME kept"; else fail "os-release"; fi

exit ${FAILED}
