#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Hermetic tests for the launcher session's locale and keyboard helpers.
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export root
mkdir -p "$root"/{bin,cache,locale/pt_BR.UTF-8}
touch "$root/locale/pt_BR.UTF-8/LC_NAME" "$root/base.lst"
export PATH="$root/bin:$PATH"
export real_awk=$(command -v awk)
# Redirect absolute paths only in temporary copies, never on the host.
for tool in archr-apply-locale archr-keyboard; do
    sed -e "s|/etc/profile.d/001-functions|$root/functions|g" \
        -e "s|/etc/profile|$root/profile|g" \
        -e "s|/storage/.cache|$root/cache|g" \
        -e "s|/storage/.config/locale|$root/locale|g" \
        -e "s|/var/log/archr-apply-locale.log|$root/locale.log|g" \
        -e "s|/usr/share/X11/xkb/rules/base.lst|$root/base.lst|g" \
        "$pkg/sources/scripts/$tool" >"$root/bin/$tool"
done
# Keep the real config resolver but leave PATH pointing at the test doubles.
sed '/^export PATH=/d' "$pkg/profile.d/001-functions" >"$root/functions"
echo 'J_CONF="$root/system.cfg"' >>"$root/functions"
cat >"$root/profile" <<'EOF'
echo profile >>"$root/events"
. "$root/functions"
performance() { echo performance >>"$root/events"; }
restore() { echo restore >>"$root/events"; }
DEVICE_CPU_GOVERNOR=restore
EOF
cat >"$root/bin/awk" <<'EOF'
#!/bin/bash
echo awk >>"$root/events"
exec "$real_awk" "$@"
EOF
cat >"$root/bin/systemctl" <<'EOF'
#!/bin/bash
echo "$*" >>"$root/events"
EOF
cat >"$root/bin/localedef" <<'EOF'
#!/bin/bash
echo "generate $2" >>"$root/events"
[ ! -f "$root/fail" ] || exit 1
mkdir -p "${!#}"
touch "${!#}/LC_NAME"
EOF
chmod +x "$root/bin/"*
failed=0
expect() {
    if [[ "$2" != "$3" ]]; then
        printf 'FAIL %s: got [%s], expected [%s]\n' "$1" "$2" "$3" >&2
        failed=1
    else
        echo "PASS $1"
    fi
}
locale_case() {
    local label=$1 status=$2 rc=0
    shift 2
    : >"$root/events"
    archr-apply-locale "$@" >"$root/out" 2>"$root/err" || rc=$?
    expect "$label status" "$rc" "$status"
}
printf '%s\n' system.timezone=UTC system.language=de_DE >"$root/system.cfg"
printf UTC >"$root/cache/system_timezone"
locale_case ready 0 --no-generate --language pt_BR
expect 'ready language' "$(<"$root/out")" $'LANG=pt_BR.UTF-8\nLANGUAGE=pt_BR.UTF-8'
expect 'only timezone read, unchanged without trailing newline' "$(<"$root/events")" \
    $'awk\nunset-environment LOCPATH\nimport-environment LANG LANGUAGE'
printf Europe/Berlin >"$root/cache/system_timezone"
locale_case empty 0 --no-generate --language ''
expect 'resolved empty language' "$(<"$root/out")" ''
expect 'changed timezone, clear manager' "$(<"$root/events")" \
    $'awk\nrestart tz-data.service\nunset-environment LANG LANGUAGE LOCPATH'
expect 'timezone cache' "$(<"$root/cache/timezone")" TIMEZONE=UTC
expect 'previous timezone updated' "$(<"$root/cache/system_timezone")" UTC
locale_case vanished 3 --no-generate --language it_IT
expect 'fast path never generates' "$(<"$root/events")" awk
locale_case standalone 3 --no-generate
expect 'standalone reads config' "$(<"$root/events")" $'profile\nawk\nawk'
locale_case cold 0
expect 'generation with governor restore' "$(<"$root/events")" \
    $'profile\nawk\nawk\nperformance\ngenerate de_DE\nrestore\nunset-environment LOCPATH\nimport-environment LANG LANGUAGE'
touch "$root/fail"
rm "$root/locale/de_DE.UTF-8/LC_NAME"
locale_case failure 1
expect 'apply even after failed generation' "$(<"$root/out")" $'LANG=de_DE.UTF-8\nLANGUAGE=de_DE.UTF-8'
expect 'restore on failure' "$(grep -c '^restore$' "$root/events")" 1
keyboard_case() {
    local actual
    printf '%s\n' "$3" >"$root/system.cfg"
    : >"$root/events"
    actual=$(archr-keyboard get)
    expect "$1 layout and variant" "$actual" "$2"
    expect "$1 single pass" "$(<"$root/events")" awk
}
keyboard_case defaults 'us ' ''
keyboard_case none 'us ' $'system.kblayout=us\nsystem.kbvariant=none'
keyboard_case variant 'us intl' 'system.kbvariant=intl'
keyboard_case exact 'br abnt2' $'systemXkblayout=xx\nsystem.kbvariant=abnt2\nsystem.kblayout=br\nsystem.kblayout=de'
keyboard_case precedence 'de nodeadkeys' $'global.system.kblayout=fr\nsystem.kblayout=br\nsystem.system.kblayout=de\nsystem.kbvariant=\nsystem.kbvariant=ignored\nglobal.system.kbvariant=nodeadkeys'
exit "$failed"
