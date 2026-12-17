#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Exercise login profile fragments without sourcing the host's profile.
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp"/{etc,user}
sed -e "s|/etc/profile.d|$tmp/etc|g" -e "s|/storage/.config/profile.d|$tmp/user|g" \
    "$pkg/config/profile" >"$tmp/profile"
sed -e "s|/etc/hostname|$tmp/hostname|g" -e '/^\. \/etc\/os-release/d' \
    "$pkg/profile.d/098-busybox" >"$tmp/etc/098-busybox"
printf 'archr-1234' >"$tmp/hostname"
printf 'VALID=yes\n' >"$tmp/user/first"
printf 'INVALID=yes\0\n' >"$tmp/user/bad"
printf 'INVALID=yes\n' >"$tmp/user/other.new"
printf 'INVALID=yes\n' >"$tmp/user/last.broken"
# In bash the NUL check and hostname need no external processes.
cat() { echo cat >>"$tmp/extra"; command cat "$@"; }
tr() { echo tr >>"$tmp/extra"; command tr "$@"; }
wc() { echo wc >>"$tmp/extra"; command wc "$@"; }
unset VALID INVALID
set +eu
. "$tmp/profile"
set -eu
[[ $HOSTNAME == archr-1234 && $VALID == yes && -z ${INVALID:-} ]]
[[ -f $tmp/user/bad.broken && ! -e $tmp/user/bad ]]
if [[ -s $tmp/extra ]]; then echo "FAIL extra commands: $(<"$tmp/extra")"; exit 1; fi
echo 'ok hostname, valid profile and NUL quarantine'
