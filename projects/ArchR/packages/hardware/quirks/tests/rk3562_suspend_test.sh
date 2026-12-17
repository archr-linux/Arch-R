#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
q=$(dirname "$0")/../platforms/RK3562/030-suspend_mode
sed -e "s|^\\. /etc/profile$|. $tmp/profile|" -e "s|/proc/device-tree/compatible|$tmp/board|g" -e "s|/storage/|$tmp/storage/|g" -e "s|/usr/bin/suspendmode|suspendmode|g" "$q" >"$tmp/quirk"
export cfg=$tmp/config
cat >"$tmp/profile" <<'SH'
get_setting() { awk -F= -v k="$1" '$1==k {print $2;exit}' "$cfg"; }
set_setting() { awk -F= -v k="$1" '$1!=k' "$cfg" >"$cfg.new"; echo "$1=$2" >>"$cfg.new"; mv "$cfg.new" "$cfg"; }
suspendmode() { set_setting system.suspendmode "$1"; }
SH
. "$tmp/profile"
check() {
    printf "aislpc,%s\0" "$1" >"$tmp/board"
    case $1 in rg43h-pro|rg43v-pro-1024x600) printf 'aislpc,rg43v-pro\0' >>"$tmp/board";;esac
    printf 'rockchip,rk3562\0' >>"$tmp/board"
    printf 'system.suspend.experimental=%s\nsystem.suspendmode=%s\nsystem.suspend.auto=%s\n' "$2" "$3" "$4" >"$cfg"
    for pass in 1 2;do
      bash "$tmp/quirk"
      local state=false
      [[ $5 != 1 ]] || state=true
      grep -Fxq "DEVICE_SUSPEND_KERNEL=\"$state\"" "$tmp/storage/.config/profile.d/030-suspend-kernel" &&
      [[ $(get_setting system.suspend.experimental) == "$5" && $(get_setting system.suspendmode) == "$6" && $(get_setting system.suspend.auto) == "$7" ]] ||
        { echo "failed $* on boot $pass"; cat "$cfg"; exit 1; }
    done
}
for model in rg52-mini rg43h-pro unknown;do check "$model" '' '' '' '' off '';done
for model in rg43v-pro rg43v-pro-1024x600;do check "$model" '' off '' 1 mem 1;done
for model in rg52-mini rg43h-pro;do
  check "$model" 1 mem '' 0 off 1
  check "$model" 1 mem 1 0 off 1
  check "$model" 1 mem 0 1 mem 0
  check "$model" 1 freeze '' 1 freeze ''
  check "$model" 1 off '' 1 off ''
done
check rg43v-pro 0 mem 0 0 off 0
check rg43v-pro 1 mem '' 1 mem ''
echo 'ok RK3562 sleep defaults, migration, explicit choices and repeated boots'
