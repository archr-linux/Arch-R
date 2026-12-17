#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cfg=$tmp/storage/.config
mkdir -p "$cfg"/{system/configs,retroarch} "$tmp/bin"
sed -e "s|/etc/profile|$tmp/profile|g" -e "s|/storage/|$tmp/storage/|g" \
    -e "s|/usr/config/|$tmp/config/|g" "$here/../sources/scripts/chksysconfig" >"$tmp/check"
echo "touch '$tmp/loaded'" >"$tmp/profile"
printf '#!/bin/bash\necho "$*" >>"%s/sync"\n' "$tmp" >"$tmp/bin/rsync"
chmod +x "$tmp/bin/rsync"
export PATH="$tmp/bin:$PATH"
echo system.hostname=aislpc >"$cfg/system/configs/system.cfg"
echo a >"$cfg/retroarch/retroarch.cfg"
echo a >"$cfg/retroarch/retroarch-core-options.cfg"
bash "$tmp/check" backup
printf 'a\0b\n' >"$cfg/system/configs/system.cfg"
LC_ALL=C bash "$tmp/check" verify
grep -qx system.hostname=aislpc "$cfg/system/configs/system.cfg"
[[ ! -e $tmp/sync ]]
rm "$cfg/retroarch/retroarch.cfg"
bash "$tmp/check" verify
[[ $(<"$tmp/sync") == "-a $tmp/config/ $cfg" ]]
[[ ! -e $tmp/loaded ]] || { echo "FAIL loaded the profile"; exit 1; }
echo 'ok backup, recovery and missing config without profile'
