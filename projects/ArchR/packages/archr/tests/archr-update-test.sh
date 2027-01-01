#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-update's machine interface (check --json, update
# --progress): the real script against a fake pacman, ping, curl and df on
# PATH, with every path moved into a temporary directory. Never runs pacman.
#   bash projects/ArchR/packages/archr/tests/archr-update-test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-update"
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

bash -n "${SCRIPT}" && echo "ok   bash -n" || { echo "FAIL bash -n"; FAILED=1; }

mkdir -p "${TMP}/bin" "${TMP}/db/local/x-1" "${TMP}/storage-cache" "${TMP}/power/battery" "${TMP}/run"
# As on the device: the cache is a symlink into the storage partition.
ln -s "${TMP}/storage-cache" "${TMP}/cache"
echo 1 >"${TMP}/db/local/x-1/desc"
echo 1 >"${TMP}/db/local/x-1/files"
printf 'VERSION="2.1.1"\nBUILD_ID="abc"\n' >"${TMP}/os-release"
echo "updates.branch=next" >"${TMP}/system.cfg"
cat >"${TMP}/profile" <<EOF
get_setting() { sed -n "s/^\${1}=//p" "${TMP}/system.cfg"; }
EOF

# Installed packages and what the repo offers ("name version size").
printf 'linux 6.12.94-3\nretroarch 1.21.0-3\nmesa 26.2.1-1\n' >"${TMP}/installed"
printf 'linux 6.12.95-1 3000\nretroarch 1.22.0-1 2000\nlibnew 1.0-1 1000\n' >"${TMP}/offered"

# The Arch R key is in the keyring: the host's own pacman-key never runs.
cat >"${TMP}/bin/pacman-key" <<'EOF'
#!/bin/bash
echo "pacman-key $*" >>"${FAKE}/calls"
exit 0
EOF
chmod +x "${TMP}/bin/pacman-key"

# umount: a path in ${FAKE}/mountinfo (field 5) is a bind mount, as
# gpudriver's /dev/null over the Vulkan WSI layer on panfrost.
cat >"${TMP}/bin/umount" <<'EOF'
#!/bin/bash
p="${!#}"
echo "umount $*" >>"${FAKE}/calls"
awk -v p="$p" '$5 != p' "${FAKE}/mountinfo" >"${FAKE}/mountinfo.new"
mv "${FAKE}/mountinfo.new" "${FAKE}/mountinfo"
EOF
chmod +x "${TMP}/bin/umount"

cat >"${TMP}/bin/pacman" <<'EOF'
#!/bin/bash
# Fake pacman: just enough of -Q, -Sy, -Sup, -Suw and -Su for archr-update.
echo "pacman $*" >>"${FAKE}/calls"
# The offline path passes --config: keep a copy, serve from its Server.
CONF=""
for ((i = 1; i < $#; i++)); do
  [ "${!i}" = --config ] && { j=$((i + 1)); CONF="${!j}"; }
done
[ -n "${CONF}" ] && cp "${CONF}" "${FAKE}/conf-used"
# A package whose file reads wrong while pacman extracts it, after others
# were replaced (reports 6b3511880446, 8ca28c3d2e92): pacman stops there,
# and the package's db entry is left without desc.
truncated() {
  [ "$1" = "${FAKE_TRUNC:-}" ] || return 0
  [ "$(cat "${FAKE}/trunc-count" 2>/dev/null || echo 0)" -lt "${FAKE_TRUNC_TIMES:-1}" ] || return 0
  echo $(($(cat "${FAKE}/trunc-count" 2>/dev/null || echo 0) + 1)) >"${FAKE}/trunc-count"
  mkdir -p "${PACMAN_DB}/local/$1-9-9"
  echo "error: could not extract /usr/lib/compat/libavcodec.so.58 (${FAKE_TRUNC_MSG:-Truncated tar archive detected while reading data})"
  echo "error: problem occurred while upgrading $1"
  echo "error: could not commit transaction"
  echo "error: failed to commit transaction (transaction aborted)"
  echo "Errors occurred, no packages were upgraded."
  exit 1
}
case "$1" in
  -Qlq) cat "${FAKE}/files-$2" 2>/dev/null ;;
  -Q) cat "${FAKE}/installed" ;;
  -Syy)
    [ -n "${FAKE_SYNC_TORN:-}" ] && exec bash "$0" -Syy-online
    echo ":: Synchronizing package databases..."
    SERVER=$(sed -n 's#^Server = file://##p' "${CONF}")
    [ -f "${SERVER}/archr.db" ] && [ -f "${SERVER}/archr.db.sig" ] ||
      { echo "error: failed retrieving file 'archr.db' from file://${SERVER}"; exit 1; }
    [ -n "${FAKE_SIG_FAIL:-}" ] && {
      echo "error: archr: signature from \"Someone <x@example.invalid>\" is invalid"
      echo "error: failed to synchronize all databases (invalid or corrupted database (PGP signature))"
      exit 1; }
    # Like pacman 7 with a file:// server: the db is copied into the sync
    # dir, its signature is checked where it is and not copied.
    mkdir -p "${PACMAN_DB}/sync" && cp "${SERVER}/archr.db" "${PACMAN_DB}/sync/archr.db"
    exit 0 ;;
  -Sy|-Syy-online)
    echo ":: Synchronizing package databases..."
    # FAKE_SYNC_TORN: the error of each try, one per line; the next ones work.
    if [ -n "${FAKE_SYNC_TORN:-}" ]; then
      echo "$1" >>"${FAKE}/syncs"
      torn=$(sed -n "$(wc -l <"${FAKE}/syncs")p" <<<"${FAKE_SYNC_TORN}")
      [ -n "${torn}" ] && { echo "error: ${torn}"; echo "error: failed to synchronize all databases (x)"; exit 1; }
    fi
    [ -n "${FAKE_SYNC_FAIL:-}" ] && { echo "error: failed to synchronize all databases (unexpected error)"; exit 1; }
    [ -n "${FAKE_SYNC_NET:-}" ] && {
      echo "error: failed retrieving file 'archr.db' from github.com : Could not resolve host: github.com"
      echo "error: failed to synchronize all databases (invalid url for server)"; exit 1; }
    exit 0 ;;
  -Sup)
    while read -r n v s; do
      echo "$n $v $s https://example.invalid/repo-next/$n-$v-aarch64.pkg.tar.zst"
    done <"${FAKE}/offered" ;;
  -Suw)
    trap 'echo "Interrupt signal received"; exit 130' INT
    mkdir -p "${PACMAN_CACHE}/download-XyZ"
    while read -r n v s; do
      f="$n-$v-aarch64.pkg.tar.zst"
      # A link that works but drops: each try brings more of the file.
      if [ "$n" = "${FAKE_DOWNLOAD_DROPS_PKG:-}" ]; then
        drops=$(cat "${FAKE}/drops" 2>/dev/null || echo 0)
        if [ "${drops}" -lt "${FAKE_DOWNLOAD_DROPS}" ]; then
          echo $((drops + 1)) >"${FAKE}/drops"
          head -c $(((drops + 1) * s / 8)) /dev/zero >"${PACMAN_CACHE}/download-XyZ/$f.part"
          echo "error: failed to commit transaction (unexpected error)"
          exit 1
        fi
      fi
      if [ "$n" = "${FAKE_DOWNLOAD_FAIL:-}" ] ||
         { [ "$n" = "${FAKE_DOWNLOAD_FAIL_ONCE:-}" ] && [ ! -e "${FAKE}/failed-once" ]; }; then
        touch "${FAKE}/failed-once"
        echo "error: failed retrieving file '$f' from example.invalid : ${FAKE_DOWNLOAD_MSG:-Could not resolve host}"
        exit 1
      fi
      head -c $((s / 2)) /dev/zero >"${PACMAN_CACHE}/download-XyZ/$f.part"
      sleep "${FAKE_STEP:-0.3}"
      head -c "$s" /dev/zero >"${PACMAN_CACHE}/download-XyZ/$f.part"
      mv "${PACMAN_CACHE}/download-XyZ/$f.part" "${PACMAN_CACHE}/$f"
    done <"${FAKE}/offered"
    rmdir "${PACMAN_CACHE}/download-XyZ" ;;
  -Si) grep -q "^${!#} " "${FAKE}/installed" "${FAKE}/offered" 2>/dev/null ;;
  -S)
    # A reinstall of named packages (a repair): each one, nothing else.
    if [ "$2" = --overwrite ]; then
      [ -n "${FAKE_REPAIR_NET:-}" ] && {
        echo "error: failed retrieving file 'x.pkg.tar.zst' from github.com : Could not resolve host: github.com"
        echo "error: failed to commit transaction (invalid url for server)"; exit 1; }
      # What is left in the cache when the reinstall starts.
      ls "${PACMAN_CACHE}" >"${FAKE}/cache-seen"
      for n in "${@:4}"; do
        case "$n" in -*) break ;; esac
        echo "reinstalling $n..."
        truncated "$n"
        echo "$n" >>"${FAKE}/repaired"
      done
      exit 0
    fi
    # One named package of the upgrade (the kernel first): as -Su, only it.
    echo "resolving dependencies..."
    CACHE=$([ -n "${CONF}" ] && sed -n 's#^CacheDir = ##p' "${CONF}")
    while read -r n v s; do
      case " $* " in *" $n "*) ;; *) continue ;; esac
      [ -n "${CACHE}" ] && [ ! -f "${CACHE}/$n-$v-aarch64.pkg.tar.zst" ] &&
        { echo "error: failed retrieving file '$n-$v-aarch64.pkg.tar.zst' from file:///x : Couldn't open file"; exit 1; }
      echo "upgrading $n..."
      echo "$n" >>"${FAKE}/done-S"
      sleep "${FAKE_STEP:-0.3}"
    done <"${FAKE}/offered"
    echo ":: Running post-transaction hooks..."
    echo "(1/1) Syncing the kernel to the boot partition..." ;;
  -Su)
    echo ":: Starting full system upgrade..."
    echo "checking package integrity..."
    [ -n "${FAKE_FULL:-}" ] && { echo "error: Partition / too full: 9 blocks needed, 1 blocks free"; exit 1; }
    # As pacman does: file conflicts stop it before anything changes.
    echo "checking for file conflicts..."
    # A file no package owns is replaced only when an --overwrite pattern
    # matches it, as pacman does: the pattern is matched (fnmatch, with
    # backslash escapes) against the path relative to the root.
    if [ -n "${FAKE_CONFLICT:-}" ]; then
      patterns=()
      for ((i = 1; i < $#; i++)); do
        [ "${!i}" = --overwrite ] && { j=$((i + 1)); patterns+=("${!j}"); }
      done
      [ -s "${FAKE}/conflicts" ] ||
        printf 'archr %s\narchr %s\n' "${FAKE}/root/usr/sbin/ldconfig" "${FAKE}/root/usr/lib/aarch64-linux-gnu" >"${FAKE}/conflicts"
      left=""
      replace=()
      while read -r owner path; do
        [ -e "${path}" ] || [ -L "${path}" ] || continue
        covered=""
        for pattern in "${patterns[@]}"; do
          # shellcheck disable=SC2053 # a glob, as pacman's --overwrite.
          [[ "${path#/}" == ${pattern} ]] && covered=1
        done
        if [ -n "${covered}" ]; then
          replace+=("${path}")
        else
          left="${left}${owner}: ${path} exists in filesystem"$'\n'
        fi
      done <"${FAKE}/conflicts"
      if [ -n "${left}" ]; then
        echo "error: failed to commit transaction (conflicting files)"
        printf '%s' "${left}"
        echo "Errors occurred, no packages were upgraded."
        exit 1
      fi
      # Replaced in place: each one was still there when pacman ran.
      for path in "${replace[@]}"; do
        echo "${path}" >>"${FAKE}/overwritten"
        rm -f -- "${path}"
        echo new >"${path}"
      done
    fi
    [ -n "${FAKE_CONFLICT_OWNED:-}" ] && {
      echo "error: failed to commit transaction (conflicting files)"
      echo "util-linux: /usr/bin/flock exists in filesystem (owned by busybox)"
      echo "Errors occurred, no packages were upgraded."
      exit 1; }
    CACHE=$([ -n "${CONF}" ] && sed -n 's#^CacheDir = ##p' "${CONF}")
    # What the update recorded before installing (archr-update-repair's).
    cp "${UPDATE_STATE}/pending-install" "${FAKE}/marker-seen" 2>/dev/null
    # A cached package that is not one (a power cut while it was written):
    # pacman cannot open it and stops before changing anything.
    while read -r n v s; do
      [ "$n" = "${FAKE_CORRUPT:-}" ] || continue
      [ "$(cat "${FAKE}/corrupt-count" 2>/dev/null || echo 0)" -lt "${FAKE_CORRUPT_TIMES:-1}" ] || continue
      echo $(($(cat "${FAKE}/corrupt-count" 2>/dev/null || echo 0) + 1)) >"${FAKE}/corrupt-count"
      echo "error: could not open file ${PACMAN_CACHE}/$n-$v-aarch64.pkg.tar.zst: Unrecognized archive format"
      echo "error: failed to commit transaction (cannot open package file)"
      echo "Errors occurred, no packages were upgraded."
      exit 1
    done <"${FAKE}/offered"
    while read -r n v s; do
      [ -n "${CACHE}" ] && [ ! -f "${CACHE}/$n-$v-aarch64.pkg.tar.zst" ] &&
        { echo "error: failed retrieving file '$n-$v-aarch64.pkg.tar.zst' from file:///x : Couldn't open file"; exit 1; }
      grep -qx "$n" "${FAKE}/done-S" 2>/dev/null && continue
      [ -n "${FAKE_INSTALL_NET:-}" ] && {
        echo "error: failed retrieving file '$n-$v-aarch64.pkg.tar.zst' from github.com : Could not resolve host: github.com"
        echo "error: failed to commit transaction (invalid url for server)"; exit 1; }
      echo "upgrading $n..."
      truncated "$n"
      [ -n "${FAKE_INSTALL_FAIL:-}" ] && { echo "error: failed to commit transaction (conflicting files)"; exit 1; }
      sleep "${FAKE_STEP:-0.3}"
    done <"${FAKE}/offered"
    echo ":: Running post-transaction hooks..."
    echo "(1/2) Arming ConditionNeedsUpdate..."
    echo "(2/2) Updating module dependencies..."
    touch "${FAKE}/installed-ok" ;;
esac
EOF
printf '#!/bin/sh\nexit ${FAKE_PING:-0}\n' >"${TMP}/bin/ping"
# zstd -t: only the package FAKE_BAD_ZST names reads wrong.
cat >"${TMP}/bin/zstd" <<'EOF'
#!/bin/sh
[ -n "${FAKE_BAD_ZST:-}" ] || exit 0
case "$*" in *"/${FAKE_BAD_ZST}-"*) exit 1 ;; esac
exit 0
EOF
cat >"${TMP}/bin/curl" <<'EOF'
#!/bin/sh
echo "curl $*" >>"${FAKE}/calls"
[ -f "${FAKE}/changelog" ] || exit 22
# curl's whole-file limit: a bigger file fails the download (exit 63).
case " $* " in
  *" --max-filesize 65536 "*) [ "$(wc -c <"${FAKE}/changelog")" -le 65536 ] || exit 63 ;;
esac
cat "${FAKE}/changelog"
EOF
cat >"${TMP}/bin/df" <<'EOF'
#!/bin/sh
echo "Filesystem 1024-blocks Used Available Capacity Mounted"
echo "/dev/root 1000000 1 ${FAKE_FREE_KB:-900000} 1% /"
EOF
# Records its arguments, then runs the holder command it was given.
cat >"${TMP}/bin/systemd-inhibit" <<'EOF'
#!/bin/bash
echo "$*" >"${FAKE}/inhibit"
while [ "${1#--}" != "$1" ]; do shift; done
exec "$@"
EOF
# tar as it is, slowed down to extract when asked (to cancel meanwhile).
cat >"${TMP}/bin/tar" <<EOF
#!/bin/bash
[ "\$1" = -x ] && [ -n "\${FAKE_TAR_SLOW:-}" ] && sleep "\${FAKE_TAR_SLOW}"
exec $(command -v tar) "\$@"
EOF
# The clock: FAKE_NOW stands for "now"; setting it (-s) and the RTC are logged.
cat >"${TMP}/bin/date" <<'EOF'
#!/bin/bash
for a in "$@"; do
  case "${a}" in
    -s) echo "date $*" >>"${FAKE}/calls"; exit 0 ;;
  esac
done
[ -n "${FAKE_NOW:-}" ] && [ "$*" = +%s ] && { echo "${FAKE_NOW}"; exit 0; }
exec /usr/bin/date "$@"
EOF
cat >"${TMP}/bin/hwclock" <<'EOF'
#!/bin/bash
echo "hwclock $*" >>"${FAKE}/calls"
EOF
chmod +x "${TMP}/bin/"*
printf '2.1.2\n\nLauncher 1.5: "temas" e sons.\nKernel novo.\n' >"${TMP}/changelog"
echo 80 >"${TMP}/power/battery/capacity"
echo Discharging >"${TMP}/power/battery/status"

run() {
  env PATH="${TMP}/bin:${PATH}" FAKE="${TMP}" ARCHR_UPDATE_PROFILE="${TMP}/profile" \
    MIRRORLIST="${TMP}/mirrorlist" PACMAN_DB="${TMP}/db" PACMAN_CACHE="${TMP}/cache" \
    OS_RELEASE="${TMP}/os-release" UPDATE_LOG="${TMP}/log/archr-update.log" \
    UPDATE_LOCK="${TMP}/run/archr-update.lock" UPDATE_STATE="${TMP}/state" \
    POWER_SUPPLY="${TMP}/power" UPDATE_PROGRESS="${TMP}/run/progress" \
    UPDATE_CANCEL="${TMP}/run/cancel" PACMAN_CONF="${TMP}/pacman.conf" \
    ARCHR_UPDATE_OFFLINE_DIR="${TMP}/card/update" OFFLINE_WORK="${TMP}/storage/.archr-update-offline" \
    DT_COMPATIBLE="${TMP}/compatible" TICK=0.2 "$@" bash "${SCRIPT}" "${ARGS[@]}"
}
# A field of the last JSON line on stdin.
field() {
  tail -n 1 | python3 -c "import json,sys; v=json.load(sys.stdin).get('$1'); print(json.dumps(v) if isinstance(v,(list,dict,bool)) or v is None else v)"
}
# Wait up to 30 s for a pattern in a file.
wait_for() {
  local n=0
  until grep -q "$1" "$2" 2>/dev/null; do
    sleep 0.1
    n=$((n + 1))
    [ "${n}" -lt 300 ] || return 1
  done
}
reset() {
  rm -rf "${TMP}/cache"/* "${TMP}/state" "${TMP}/calls" "${TMP}/done-S" "${TMP}/installed-ok" "${TMP}/inhibit" "${TMP}/failed-once" "${TMP}/drops" \
    "${TMP}/marker-seen" "${TMP}/corrupt-count" "${TMP}/repaired" "${TMP}/trunc-count" "${TMP}/cache-seen" "${TMP}/db/local/retroarch-9-9"
}

### check --json
ARGS=(check --json)
OUT=$(run)
check "check exits 0" "$?" 0
check "check is one valid JSON line" "$(printf '%s\n' "${OUT}" | python3 -c 'import json,sys; [json.loads(l) for l in sys.stdin]; print(1)' 2>&1)" 1
check "check os version" "$(field os_version <<<"${OUT}")" 2.1.1
check "check release: none reached" "$(field release <<<"${OUT}")" ""
# next has no published repo tag yet: it falls back to stable.
check "check channel" "$(field channel <<<"${OUT}")" stable
check "check total" "$(field total <<<"${OUT}")" 3
check "check download size" "$(field download_size <<<"${OUT}")" 6000
check "check kernel needs a reboot" "$(field reboot_reason <<<"${OUT}")" kernel
check "check new version" "$(field new_version <<<"${OUT}")" 2.1.2
check "check news keeps quotes and lines" "$(field news <<<"${OUT}")" 'Launcher 1.5: "temas" e sons.
Kernel novo.'
check "check packages" "$(field packages <<<"${OUT}")" \
  '[{"name": "linux", "old": "6.12.94-3", "new": "6.12.95-1", "size": 3000}, {"name": "retroarch", "old": "1.21.0-3", "new": "1.22.0-1", "size": 2000}, {"name": "libnew", "old": "", "new": "1.0-1", "size": 1000}]'
check "an unpublished channel reads stable" "$(grep '^Server' "${TMP}/mirrorlist")" \
  "Server = https://github.com/archr-linux/archr-repo/releases/download/repo-stable"
check "log written" "$(grep -c 'check: 3 package' "${TMP}/log/archr-update.log")" 1

# The channel's changelog.txt grows with every update: past 64 KiB a
# whole-file limit failed the download (curl exit 63), new_version stayed
# empty and no update was recorded (RK3326, 20261228.32). Only the head is
# read now, with a range.
cp "${TMP}/changelog" "${TMP}/changelog.small"
{ printf '2.1.2\n\nLauncher 1.5: "temas" e sons.\nKernel novo.\n'; head -c 90000 /dev/zero | tr '\0' 'x'; echo; } >"${TMP}/changelog"
rm -f "${TMP}/calls"
OUT=$(run)
check "a changelog past 64 KiB: the version still read" "$(field new_version <<<"${OUT}")" 2.1.2
check "the changelog head is read with a range" "$(grep -c 'curl .*--range 0-32767' "${TMP}/calls")" 1
mv "${TMP}/changelog.small" "${TMP}/changelog"

# An RK3562 board reads its own tags; the kernel of one SoC must never
# reach the other.
printf 'aislpc,rg43v-pro\0rockchip,rk3562\0' >"${TMP}/compatible"
OUT=$(run)
check "rk3562 reads its own tag" "$(grep '^Server' "${TMP}/mirrorlist")" \
  "Server = https://github.com/archr-linux/archr-repo/releases/download/repo-stable-rk3562"
printf 'hardkernel,odroid-go2\0rockchip,rk3326\0' >"${TMP}/compatible"
OUT=$(run)
check "rk3326 keeps the bare tag" "$(grep '^Server' "${TMP}/mirrorlist")" \
  "Server = https://github.com/archr-linux/archr-repo/releases/download/repo-stable"
rm -f "${TMP}/compatible"

mv "${TMP}/changelog" "${TMP}/changelog.off"
printf 'archr-launcher 1.4.2-1\n' >"${TMP}/installed"
printf 'archr-launcher 1.5.0-1 500\n' >"${TMP}/offered"
OUT=$(run)
check "no changelog: empty notes" "$(field new_version <<<"${OUT}")$(field news <<<"${OUT}")" ""
check "launcher needs a reboot" "$(field reboot_reason <<<"${OUT}")" launcher
# A kernel module package (mali-bifrost): the old module stays loaded.
printf 'archr-launcher 1.4.2-1\nmali-bifrost-r54p3 02eac0-3\n' >"${TMP}/installed"
printf 'mali-bifrost-r54p3 02eac0-4 500\n' >"${TMP}/offered"
printf '/usr/lib/modules/6.12.114/mali-bifrost/mali_kbase.ko\n' >"${TMP}/files-mali-bifrost-r54p3"
OUT=$(run)
check "kernel module package needs a reboot" "$(field reboot_reason <<<"${OUT}")" kernel
rm -f "${TMP}/files-mali-bifrost-r54p3"
printf 'archr-launcher 1.4.2-1\n' >"${TMP}/installed"
printf 'archr-launcher 1.5.0-1 500\n' >"${TMP}/offered"
: >"${TMP}/offered"
OUT=$(run)
check "nothing pending: exit 0" "$?" 0
check "nothing pending: total 0, no reboot" "$(field total <<<"${OUT}") $(field reboot_required <<<"${OUT}")" "0 false"
OUT=$(FAKE_PING=1 run)
check "no network: a refusal, exit 75" "$?" 75
check "no network: reason" "$(field error <<<"${OUT}")" network
OUT=$(FAKE_SYNC_FAIL=1 run)
check "sync failure: a fault, exit 1" "$?" 1
check "sync failure: reason" "$(field error <<<"${OUT}")" sync
OUT=$(FAKE_SYNC_NET=1 run)
check "sync without DNS: a refusal, exit 75" "$?" 75
check "sync without DNS: reason" "$(field error <<<"${OUT}")" network
# While an update is being published, GitHub serves the old index with the
# new signature (or no index) for about a minute: the sync is tried again.
SIG='archr: signature from "ArchR Master <x@example.invalid>" is invalid'
rm -f "${TMP}/syncs"
OUT=$(FAKE_SYNC_TORN="${SIG}"$'\n'"failed retrieving file 'archr.db' from github.com : The requested URL returned error: 404" SYNC_TICKS=1 run)
check "index being replaced: the sync is tried again" "$? $(field error <<<"${OUT}")" "0 null"
check "index being replaced: the tries again download it anew" "$(tr '\n' ' ' <"${TMP}/syncs")" "-Sy -Syy-online -Syy-online "
rm -f "${TMP}/syncs"
OUT=$(FAKE_SYNC_TORN="$(printf '%s\n' "${SIG}" "${SIG}" "${SIG}" "${SIG}" "${SIG}" "${SIG}" "${SIG}" "${SIG}")" SYNC_TICKS=1 run)
check "signature that stays invalid: a fault, exit 1" "$? $(field error <<<"${OUT}")" "1 sync"
check "signature that stays invalid: 5 tries" "$(wc -l <"${TMP}/syncs")" 5
rm -f "${TMP}/syncs"
OUT=$(FAKE_SYNC_TORN="some other error" SYNC_TICKS=1 run)
check "another sync error: one try" "$? $(wc -l <"${TMP}/syncs")" "1 1"
exec 8>>"${TMP}/run/archr-update.lock"
flock -n 8
OUT=$(run)
check "second run: busy" "$(field error <<<"${OUT}")" busy
flock -u 8
mv "${TMP}/changelog.off" "${TMP}/changelog"
# Nothing pending and the channel's update is newer: the system has all of
# it (an image built the day of its release), so it is on that update.
OUT=$(run)
check "nothing pending, a newer update: the system is on it" \
  "$(field os_version <<<"${OUT}")|$(cat "${TMP}/state/version" 2>/dev/null)" "2.1.2|2.1.2"
rm -rf "${TMP}/state"

### update --progress
printf 'linux 6.12.94-3\nretroarch 1.21.0-3\n' >"${TMP}/installed"
printf 'linux 6.12.95-1 3000\nretroarch 1.22.0-1 2000\n' >"${TMP}/offered"
ARGS=(update --progress)
reset
OUT=$(run)
check "update exits 0" "$?" 0
check "every line is JSON" "$(printf '%s\n' "${OUT}" | python3 -c 'import json,sys; [json.loads(l) for l in sys.stdin]; print(1)' 2>&1)" 1
PHASES=$(printf '%s\n' "${OUT}" | python3 -c '
import json, sys
seen = []
for line in sys.stdin:
    phase = json.loads(line)["phase"]
    if not seen or seen[-1] != phase:
        seen.append(phase)
print(" ".join(seen))')
check "phases in order" "${PHASES}" "sync download install hooks install hooks done"
check "download grows to the total" "$(printf '%s\n' "${OUT}" | python3 -c '
import json, sys
d = [json.loads(l) for l in sys.stdin if "\"download\"" in l]
b = [e["bytes"] for e in d]
print(b == sorted(b), d[-1]["percent"], d[-1]["total"], any(e["package"] for e in d))')" "True 100 5000 True"
check "install counts packages" "$(printf '%s\n' "${OUT}" | grep '"install"' | python3 -c '
import json, sys
print(" ".join("%s:%d/%d" % (e["package"], e["current"], e["count"]) for e in map(json.loads, sys.stdin)))')" \
  "linux:1/2 retroarch:2/2"
check "hooks are reported" "$(printf '%s\n' "${OUT}" | grep -c 'Arming ConditionNeedsUpdate')" 1
check "done reports the reboot and versions" "$(field reboot_reason <<<"${OUT}") $(field old_version <<<"${OUT}") $(field new_version <<<"${OUT}") $(field count <<<"${OUT}")" \
  "kernel 2.1.1 2.1.2 2"
check "new version recorded" "$(cat "${TMP}/state/version")" 2.1.2
check "download and install are separate" "$(grep -o 'pacman -S[a-zA-Z]*' "${TMP}/calls" | tr '\n' ' ')" \
  "pacman -Sy pacman -Sup pacman -Suw pacman -S pacman -Su "
check "the kernel goes first, alone, in its own transaction" "$(grep "^pacman -S " "${TMP}/calls" | cut -d" " -f2-4)" "-S --needed linux"
check "the progress file holds the same lines" "$(cat "${TMP}/run/progress")" "${OUT}"
check "install holds a sleep, shutdown and keys inhibitor" "$(cut -d' ' -f1-2 "${TMP}/inhibit")" \
  "--what=sleep:shutdown:handle-power-key:handle-suspend-key --mode=block"
check "pacman output in the log" "$(grep -c '^upgrading linux...' "${TMP}/log/archr-update.log")" 1
check "a successful install empties the cache" "$(find "${TMP}/storage-cache" -name '*.pkg.tar*' | wc -l | tr -d ' ')" 0

# Packages already current (installed by archr-update update or pacman):
# the run has nothing to do and still records the release's version.
cp "${TMP}/offered" "${TMP}/offered.keep"
: >"${TMP}/offered"
reset
OUT=$(run)
check "up to date: exit 0, nothing installed" "$?|$(field count <<<"${OUT}")|$(grep -c 'pacman -Su ' "${TMP}/calls")" "0|0|0"
check "up to date: version recorded" "$(cat "${TMP}/state/version")|$(field new_version <<<"${OUT}")" "2.1.2|2.1.2"
mv "${TMP}/offered.keep" "${TMP}/offered"

reset
OUT=$(FAKE_DOWNLOAD_FAIL=retroarch run)
# The link lost DNS: the network, a refusal (75, no error report).
check "download without DNS: exit 75" "$?" 75
check "download without DNS: reason and pacman line" "$(field reason <<<"${OUT}")|$(field line <<<"${OUT}")|$(field changed <<<"${OUT}")" \
  "network|error: failed retrieving file 'retroarch-1.22.0-1-aarch64.pkg.tar.zst' from example.invalid : Could not resolve host|false"
check "download failure installs nothing" "$(grep -c 'pacman -Su ' "${TMP}/calls")" 0
check "an interrupted download stays for the next run" "$(find "${TMP}/storage-cache" -name '*.pkg.tar*' | wc -l | tr -d ' ')" 1
# linux came on the first try, which does not count: three more without a byte.
check "download failure: three tries in a row without progress" "$(grep -c 'pacman -Suw' "${TMP}/calls")" 4

reset
OUT=$(FAKE_DOWNLOAD_FAIL=retroarch FAKE_DOWNLOAD_MSG="Resolving timed out after 10000 milliseconds" run)
# curl's DNS timeout (an R36S Clone on 09/12): the network too, not a fault.
check "download with a DNS timeout: exit 75, reason network" "$?|$(field reason <<<"${OUT}")" "75|network"

reset
OUT=$(FAKE_DOWNLOAD_DROPS_PKG=retroarch FAKE_DOWNLOAD_DROPS=5 run)
check "a link that drops five times while it works installs" "$?|$(grep -c 'pacman -Suw' "${TMP}/calls")|$(field phase <<<"$(tail -n 1 <<<"${OUT}")")" "0|6|done"

reset
OUT=$(FAKE_DOWNLOAD_FAIL_ONCE=retroarch run)
check "a dropped download is tried again and installs" "$?|$(grep -c 'pacman -Suw' "${TMP}/calls")|$(field phase <<<"$(tail -n 1 <<<"${OUT}")")" "0|2|done"

reset
OUT=$(FAKE_INSTALL_NET=1 run)
check "install without DNS: exit 75, reason network" "$?|$(field reason <<<"${OUT}")" "75|network"

reset
OUT=$(FAKE_INSTALL_FAIL=1 run)
check "install failure: reason" "$(field reason <<<"${OUT}")|$(field line <<<"${OUT}")|$(field changed <<<"${OUT}")" \
  "install|error: failed to commit transaction (conflicting files)|true"
check "a failed install keeps the cache" "$(find "${TMP}/storage-cache" -name '*.pkg.tar*' | wc -l | tr -d ' ')" 2
# Files no package owns in the way of the update (a port's link, a copied
# tool): a copy kept aside, path kept, and the install runs again with
# --overwrite for exactly those paths, which pacman replaces in place.
reset
rm -f "${TMP}/conflicts" "${TMP}/overwritten"
mkdir -p "${TMP}/root/usr/sbin" "${TMP}/root/usr/lib"
echo port >"${TMP}/root/usr/sbin/ldconfig"
ln -s /usr/lib "${TMP}/root/usr/lib/aarch64-linux-gnu"
OUT=$(FAKE_CONFLICT=1 run MOVED_DIR="${TMP}/moved")
check "unowned files in the way: installed" "$?|$(field phase <<<"${OUT}")|$(grep -c 'pacman -Su ' "${TMP}/calls")" "0|done|2"
check "unowned files in the way: a copy kept aside" \
  "$(cat "${TMP}"/moved/*"${TMP}/root/usr/sbin/ldconfig")|$(readlink "${TMP}"/moved/*"${TMP}/root/usr/lib/aarch64-linux-gnu")" \
  "port|/usr/lib"
check "unowned files in the way: replaced in place, never moved away" \
  "$(cat "${TMP}/root/usr/sbin/ldconfig")|$(wc -l <"${TMP}/overwritten")" "new|2"
check "unowned files in the way: logged" "$(grep -c 'no package owns it' "${TMP}/log/archr-update.log")" 2
# A factory reset left the image's db over a newer system: one of the
# files in the way is under gpudriver's bind mount. It is unmounted, a
# copy kept, and the install runs again (report 17d69213fcdc stayed on archr 88).
reset
rm -f "${TMP}/conflicts" "${TMP}/overwritten"
mkdir -p "${TMP}/root/usr/sbin" "${TMP}/root/usr/lib"
echo port >"${TMP}/root/usr/sbin/ldconfig"
rm -f "${TMP}/root/usr/lib/aarch64-linux-gnu"
ln -s /usr/lib "${TMP}/root/usr/lib/aarch64-linux-gnu"
echo "36 25 0:5 /null ${TMP}/root/usr/sbin/ldconfig rw,nosuid - devtmpfs devtmpfs rw" >"${TMP}/mountinfo"
OUT=$(FAKE_CONFLICT=1 run MOVED_DIR="${TMP}/moved3" MOUNTINFO="${TMP}/mountinfo")
check "a bind-mounted file in the way: unmounted, kept, installed" \
  "$(field phase <<<"${OUT}")|$(grep -c "^umount ${TMP}/root/usr/sbin/ldconfig$" "${TMP}/calls")|$(cat "${TMP}"/moved3/*"${TMP}/root/usr/sbin/ldconfig")|$(grep -c 'unmounted ' "${TMP}/log/archr-update.log")" \
  "done|1|port|1"
: >"${TMP}/mountinfo"
# Report a274633aef48: the local db went back to the image's list (archr 88)
# over a system on archr 143, so 106 files of the packages being upgraded
# (archr's own scripts, libmali, libbz2.so.1, upterm, a quirks file with
# spaces in its path) were "exists in filesystem". The kernel goes first;
# then the files are replaced in place, the libraries the running system
# uses never leave /usr, and the update ends.
reset
rm -f "${TMP}/overwritten"
R="${TMP}/root"
mkdir -p "${R}/usr/bin" "${R}/usr/lib" "${R}/usr/lib/autostart/quirks/devices/Game Console R36S Soysauce"
for f in "${R}/usr/bin/upterm" "${R}/usr/bin/archr-update-repair" "${R}/usr/lib/libmali.so.1.10.0" \
         "${R}/usr/lib/autostart/quirks/devices/Game Console R36S Soysauce/050-game-configs" "${R}/usr/lib/we*ird[1]"; do
  echo current >"${f}"
done
ln -sfn libbz2.so.1.0.8 "${R}/usr/lib/libbz2.so.1"
printf '%s\n' "upterm ${R}/usr/bin/upterm" "archr ${R}/usr/bin/archr-update-repair" "libmali ${R}/usr/lib/libmali.so.1.10.0" \
  "bzip2 ${R}/usr/lib/libbz2.so.1" "quirks ${R}/usr/lib/autostart/quirks/devices/Game Console R36S Soysauce/050-game-configs" \
  "archr ${R}/usr/lib/we*ird[1]" >"${TMP}/conflicts"
OUT=$(FAKE_CONFLICT=1 run MOVED_DIR="${TMP}/moved6")
check "db back to the image's list: kernel first, then the update ends" \
  "$?|$(field phase <<<"${OUT}")|$(grep -c '^pacman -S --needed linux' "${TMP}/calls")|$(grep -c 'pacman -Su ' "${TMP}/calls")" "0|done|1|2"
check "db back to the image's list: every file replaced in place" \
  "$(sort "${TMP}/overwritten" | tr '\n' '|')" \
  "$(cut -d' ' -f2- "${TMP}/conflicts" | sort | tr '\n' '|')"
check "db back to the image's list: a copy of each kept aside" \
  "$(cat "${TMP}"/moved6/*"${R}/usr/lib/libmali.so.1.10.0")|$(readlink "${TMP}"/moved6/*"${R}/usr/lib/libbz2.so.1")|$(cat "${TMP}"/moved6/*"${R}/usr/lib/we*ird[1]")" \
  "current|libbz2.so.1.0.8|current"
check "db back to the image's list: a glob character in a path matches only that path" \
  "$(grep -c -- '--overwrite .*we\\\*ird\\\[1]' "${TMP}/calls")" 1
# A copy that cannot be kept (no room, a broken storage): nothing replaced,
# the files stay as they are, and the log says why.
reset
rm -f "${TMP}/overwritten"
printf '%s\n' "upterm ${R}/usr/bin/upterm" >"${TMP}/conflicts"
echo current >"${R}/usr/bin/upterm"
: >"${TMP}/moved-is-a-file"
OUT=$(FAKE_CONFLICT=1 run MOVED_DIR="${TMP}/moved-is-a-file")
check "no copy kept: the update fails, the file untouched, the log says why" \
  "$(field reason <<<"${OUT}")|$(field line <<<"${OUT}")|$(cat "${R}/usr/bin/upterm")|$([ -e "${TMP}/overwritten" ] && echo replaced || echo none)|$(grep -c "could not keep a copy of ${R}/usr/bin/upterm" "${TMP}/log/archr-update.log")" \
  "install|error: failed to commit transaction (conflicting files): upterm: ${R}/usr/bin/upterm exists in filesystem|current|none|1"
rm -f "${TMP}/conflicts" "${TMP}/overwritten"
reset
OUT=$(FAKE_CONFLICT_OWNED=1 run MOVED_DIR="${TMP}/moved2")
# The kernel went first, alone: the failed long transaction leaves it changed.
check "a file another package owns: not moved, named in the error" \
  "$(field reason <<<"${OUT}")|$(field line <<<"${OUT}")|$(field changed <<<"${OUT}")|$(grep -c 'pacman -Su ' "${TMP}/calls")|$([ -e "${TMP}/moved2" ] && echo moved || echo none)" \
  "install|error: failed to commit transaction (conflicting files): util-linux: /usr/bin/flock exists in filesystem (owned by busybox)|true|1|none"
reset
OUT=$(FAKE_FULL=1 run)
check "install without room: space" "$(field reason <<<"${OUT}")|$(field changed <<<"${OUT}")" "space|true"
reset
OUT=$(FAKE_FREE_KB=10 run)
check "no room to download: space before pacman" "$(field reason <<<"${OUT}") $(grep -c 'pacman -Suw' "${TMP}/calls")" "space 0"
echo 20 >"${TMP}/power/battery/capacity"
reset
OUT=$(run)
check "low battery: refused" "$(field reason <<<"${OUT}")" battery
echo Charging >"${TMP}/power/battery/status"
reset
OUT=$(run)
check "low battery on the charger: allowed" "$(field phase <<<"${OUT}")" done
echo 80 >"${TMP}/power/battery/capacity"
echo Discharging >"${TMP}/power/battery/status"

# SIGTERM while downloading cancels; while installing it is ignored.
reset
run FAKE_STEP=1 >"${TMP}/out" &
RUN=$!
wait_for '"download"' "${TMP}/out"
kill -TERM "$(pgrep -P "${RUN}" -f "${SCRIPT}" || echo "${RUN}")" 2>/dev/null
wait "${RUN}"
check "cancel during the download" "$(field reason <"${TMP}/out")" cancelled
check "cancel installs nothing" "$(grep -c 'pacman -Su ' "${TMP}/calls")" 0
# The launcher cancels with a file: it may not be this script's parent.
reset
run FAKE_STEP=1 >"${TMP}/out" &
RUN=$!
wait_for '"download"' "${TMP}/out"
touch "${TMP}/run/cancel"
wait "${RUN}"
check "cancel file during the download" "$(field reason <"${TMP}/out")" cancelled
check "cancel file removed" "$([ -e "${TMP}/run/cancel" ] && echo left || echo gone)" gone
# A run that finds the lock taken leaves the followed file alone.
echo '{"phase":"install"}' >"${TMP}/run/progress"
flock -n 8
OUT=$(run)
check "busy run: reason" "$(field reason <<<"${OUT}")" busy
check "busy run: progress file untouched" "$(cat "${TMP}/run/progress")" '{"phase":"install"}'
flock -u 8
reset
run FAKE_STEP=0.6 >"${TMP}/out" &
RUN=$!
wait_for '"install"' "${TMP}/out"
for PID in $(pgrep -f "${SCRIPT}"); do kill -TERM "${PID}" 2>/dev/null; done
wait "${RUN}"
check "TERM during the install is ignored" "$(field phase <"${TMP}/out") $([ -e "${TMP}/installed-ok" ] && echo installed)" "done installed"

### An install a power cut may interrupt: recorded for archr-update-repair
reset
OUT=$(run)
check "the install is recorded before pacman runs" "$(cat "${TMP}/marker-seen" 2>/dev/null)" \
  "linux 6.12.95-1 ${TMP}/cache/linux-6.12.95-1-aarch64.pkg.tar.zst
retroarch 1.22.0-1 ${TMP}/cache/retroarch-1.22.0-1-aarch64.pkg.tar.zst"
check "a finished install leaves no record" "$(field phase <<<"${OUT}")|$(ls -A "${TMP}/state" | grep -c pending)" "done|0"
reset
OUT=$(FAKE_INSTALL_FAIL=1 run)
check "an install that failed after changing files stays recorded" "$(field reason <<<"${OUT}")|$(cut -d' ' -f1 "${TMP}/state/pending-install" 2>/dev/null | tr '\n' ' ')" \
  "install|linux retroarch "
reset
OUT=$(FAKE_CONFLICT_OWNED=1 run MOVED_DIR="${TMP}/moved4")
check "an install refused before changing files leaves no record" "$(field reason <<<"${OUT}")|$([ -e "${TMP}/state/pending-install" ] && echo left || echo gone)" "install|gone"

# A cached package a power cut left corrupt: removed, downloaded again, installed.
reset
OUT=$(FAKE_CORRUPT=retroarch run)
check "a corrupt cached package: downloaded again and installed" \
  "$?|$(field phase <<<"${OUT}")|$(grep -c 'pacman -Suw' "${TMP}/calls")|$(grep -c "removed the corrupt ${TMP}/cache/retroarch-1.22.0-1-aarch64.pkg.tar.zst" "${TMP}/log/archr-update.log")" \
  "0|done|2|1"
reset
OUT=$(FAKE_CORRUPT=retroarch FAKE_CORRUPT_TIMES=2 run)
check "corrupt twice: one retry only, then the error" "$(field reason <<<"${OUT}")|$(grep -c 'pacman -Suw' "${TMP}/calls")|$(field line <<<"${OUT}")" \
  "install|2|error: failed to commit transaction (cannot open package file)"

# A package that reads wrong while pacman extracts it, with others already
# replaced: the bad file goes, the whole transaction is installed again at
# once, and nothing is left for the repair at boot.
reset
OUT=$(FAKE_TRUNC=retroarch FAKE_BAD_ZST=retroarch run MOVED_DIR="${TMP}/moved-cut")
check "a package cut while extracting: installed again at once" \
  "$?|$(field phase <<<"${OUT}")|$(tr '\n' ' ' <"${TMP}/repaired")|$(ls -A "${TMP}/state" | grep -c pending)" \
  "0|done|linux retroarch |0"
check "only the bad file left the cache" "$(tr '\n' ' ' <"${TMP}/cache-seen")" "linux-6.12.95-1-aarch64.pkg.tar.zst "
check "the half-written db entry was set aside" "$(ls -d "${TMP}"/moved-cut/*/db-local/retroarch-9-9 2>/dev/null | wc -l)|$([ -e "${TMP}/db/local/retroarch-9-9" ] && echo left || echo gone)" "1|gone"
reset
OUT=$(FAKE_TRUNC=retroarch run MOVED_DIR="${TMP}/moved-cut")
check "a good file the card read wrong once: kept and installed" \
  "$(field phase <<<"${OUT}")|$(grep -c retroarch "${TMP}/cache-seen")" "done|1"
reset
OUT=$(FAKE_TRUNC=retroarch FAKE_TRUNC_TIMES=2 run MOVED_DIR="${TMP}/moved-cut")
check "cut twice: one retry only, the record stays for the boot" \
  "$(field reason <<<"${OUT}")|$(grep -c 'pacman -S --overwrite' "${TMP}/calls")|$(cut -d' ' -f1 "${TMP}/state/pending-install" | tr '\n' ' ')" \
  "install|1|linux retroarch "
reset
OUT=$(FAKE_TRUNC=retroarch FAKE_BAD_ZST=retroarch FAKE_REPAIR_NET=1 FAKE_PING=0 run MOVED_DIR="${TMP}/moved-cut")
check "no network for the retry: the record stays for the boot" \
  "$(field phase <<<"${OUT}")|$(cut -d' ' -f1 "${TMP}/state/pending-install" 2>/dev/null | tr '\n' ' ')" "error|linux retroarch "
reset
OUT=$(FAKE_TRUNC=retroarch FAKE_TRUNC_MSG="Write failed: No space left on device" run MOVED_DIR="${TMP}/moved-cut")
check "a full card is not a bad package: no retry" \
  "$(field reason <<<"${OUT}")|$(grep -c 'pacman -S --overwrite' "${TMP}/calls")" "install|0"

# What a repair at boot could not bring back, and a half-written db entry
# (report 1ad5a5b49a74): reinstalled by the next update, also with nothing
# else to install.
reset
cp "${TMP}/offered" "${TMP}/offered.keep"
: >"${TMP}/offered"
printf 'linux 6.12.94-3\nretroarch 1.21.0-3\nmesa 26.2.1-1\ntinyxml2-so10 10.0.0-1\n' >"${TMP}/installed"
mkdir -p "${TMP}/state" "${TMP}/db/local/tinyxml2-so10-10.0.0-1" "${TMP}/db/local/gone-1-1"
echo desc >"${TMP}/db/local/tinyxml2-so10-10.0.0-1/desc"
echo "mesa 26.2.1-1 ${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst" >"${TMP}/state/pending-online"
OUT=$(run MOVED_DIR="${TMP}/moved5")
check "pending and half-written packages reinstalled" "$?|$(field phase <<<"${OUT}")|$(sort "${TMP}/repaired" 2>/dev/null | tr '\n' ' ')" \
  "0|done|mesa tinyxml2-so10 "
check "the reinstall overwrites" "$(grep -c -- "^pacman -S --overwrite \* " "${TMP}/calls")" 1
check "half-written db entries set aside" \
  "$([ -e "${TMP}/db/local/tinyxml2-so10-10.0.0-1" ] && echo left || echo gone)|$(ls "${TMP}"/moved5/*/db-local 2>/dev/null | tr '\n' ' ')" \
  "gone|gone-1-1 tinyxml2-so10-10.0.0-1 "
check "a package no longer in the repo is dropped, logged" "$(grep -c 'gone: not in the repository' "${TMP}/log/archr-update.log")" 1
check "nothing pending afterwards" "$(ls -A "${TMP}/state" | grep -c pending)" 0
rm -rf "${TMP}/db/local"/*-1
mkdir -p "${TMP}/db/local/x-1"; echo 1 >"${TMP}/db/local/x-1/desc"; echo 1 >"${TMP}/db/local/x-1/files"
mv "${TMP}/offered.keep" "${TMP}/offered"
printf 'linux 6.12.94-3\nretroarch 1.21.0-3\n' >"${TMP}/installed"

### Update without network: a bundle on the card
cp "${HERE}/../../sysutils/pacman/config/pacman.conf" "${TMP}/pacman.conf"
mkdir -p "${TMP}/card/update" "${TMP}/storage"
CARD="${TMP}/card/update"
# bundle FILE ID [CHANNEL] [PACKAGE TO LEAVE OUT]: a bundle of the offered packages.
bundle() {
  local stage="${TMP}/stage" n v s
  rm -rf "${stage}"
  mkdir -p "${stage}"
  printf 'id=%s\nchannel=%s\ncreated=2026-11-13T12:00:00Z\n' "$2" "${3:-stable}" >"${stage}/archr-update.txt"
  printf '%s\n\n- Launcher: "temas" novos.\n\n- System: fix.\n20261113.1\n\n- Older fix.\n20261112.6\n\n- Oldest.\n' "$2" >"${stage}/changelog.txt"
  echo db >"${stage}/archr.db"
  echo sig >"${stage}/archr.db.sig"
  while read -r n v s; do
    [ "${n}" = "${4:-}" ] && continue
    head -c $((s * 100)) /dev/zero >"${stage}/${n}-${v}-aarch64.pkg.tar.zst"
  done <"${TMP}/offered"
  (cd "${stage}" && command tar -cf "$1" archr-update.txt changelog.txt archr.db archr.db.sig ./*.pkg.tar.zst --transform 's#^\./##')
}
# Nothing on the card or in the work dir; installed update 20261112.6.
offline_reset() {
  reset
  find "${CARD}" -mindepth 1 -delete
  find "${TMP}/storage" -mindepth 1 -delete
  rm -f "${TMP}/conf-used"
  mkdir -p "${TMP}/state"
  echo 20261112.6 >"${TMP}/state/update-id"
}
count() { ls -A "$1" | wc -l | tr -d ' '; }
printf 'linux 6.12.94-3\nretroarch 1.21.0-3\n' >"${TMP}/installed"
printf 'linux 6.12.95-1 3000\nretroarch 1.22.0-1 2000\n' >"${TMP}/offered"

ARGS=(offline --json)
offline_reset
OUT=$(run)
check "offline scan: nothing on the card" "$?|${OUT}" '0|{"found":false}'
echo junk >"${CARD}/archr-update.tar"
check "offline scan: an unreadable file is not an update" "$(run)" '{"found":false}'
bundle "${CARD}/archr-update.tar" 20261113.4
OUT=$(run)
check "offline scan: found, exit 0" "$?|$(field found <<<"${OUT}")|$(field file <<<"${OUT}")|$(field id <<<"${OUT}")|$(field channel <<<"${OUT}")|$(field newer <<<"${OUT}")|$(field current <<<"${OUT}")" \
  "0|true|${CARD}/archr-update.tar|20261113.4|stable|true|20261112.6"
check "offline scan: changelog down to the installed id" "$(field changelog <<<"${OUT}")" \
  '["- Launcher: \"temas\" novos.", "- System: fix.", "- Older fix."]'
bundle "${CARD}/archr-update-20261113.10.tar" 20261113.10
bundle "${CARD}/archr-update-20261113.9.tar" 20261113.9
check "offline scan: the newest of several" "$(field id <<<"$(run)")" 20261113.10
bundle "${CARD}/archr-update-next.tar" 20261120.1 next
check "offline scan: this console's channel first" "$(field id <<<"$(run)")" 20261113.10
offline_reset
bundle "${CARD}/archr-update.tar" 20261120.1 next
OUT=$(run)
check "offline scan: another channel is reported as such" "$(field found <<<"${OUT}") $(field channel <<<"${OUT}")" "true next"
# An RK3562 picks its own family's file over the RK3326 one.
bundle "${CARD}/archr-update-r36s.tar" 20261125
bundle "${CARD}/archr-update-rk3562.tar" 20261113.4 stable-rk3562
printf 'aislpc,rg43v-pro\0rockchip,rk3562\0' >"${TMP}/compatible"
check "offline scan: an RK3562 takes its own family's file" "$(field file <<<"$(run)")" "${CARD}/archr-update-rk3562.tar"
rm -f "${TMP}/compatible" "${CARD}/archr-update-r36s.tar" "${CARD}/archr-update-rk3562.tar"
bundle "${CARD}/archr-update.tar" 20261112.6
OUT=$(run)
check "offline scan: the installed id is not newer" "$(field newer <<<"${OUT}")|$(field changelog <<<"${OUT}")" "false|[]"
bundle "${CARD}/archr-update.tar" 20261111.2
check "offline scan: an older id is not newer" "$(field newer <<<"$(run)")" false
rm -f "${TMP}/state/update-id"
echo 20261113 >"${TMP}/state/version"
check "offline scan: an id recorded as version counts" "$(field current <<<"$(run)")" 20261113
rm -f "${TMP}/state/version"
bundle "${CARD}/archr-update.tar" 20261113.4
OUT=$(run)
check "offline scan: never updated: newer, the first id's notes" "$(field current <<<"${OUT}")|$(field newer <<<"${OUT}")|$(field changelog <<<"${OUT}")" \
  '|true|["- Launcher: \"temas\" novos.", "- System: fix."]'
ARGS=(offline)
check "offline scan: a human line" "$(run)" \
  "${CARD}/archr-update.tar brings update 20261113.4 (installed: none). Install it with: archr-update update --from ${CARD}/archr-update.tar"

# update --from: works with no network, and touches none.
offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4
SIZE=$(stat -c %s "${CARD}/archr-update.tar")
# The signature of the db the console had before.
mkdir -p "${TMP}/db/sync" && echo old >"${TMP}/db/sync/archr.db.sig"
ARGS=(update --from "${CARD}/archr-update.tar" --progress)
OUT=$(FAKE_PING=1 run)
check "update --from exits 0 without network" "$?" 0
check "update --from: every line is JSON" "$(printf '%s\n' "${OUT}" | python3 -c 'import json,sys; [json.loads(l) for l in sys.stdin]; print(1)' 2>&1)" 1
PHASES=$(printf '%s\n' "${OUT}" | python3 -c '
import json, sys
seen = []
for line in sys.stdin:
    phase = json.loads(line)["phase"]
    if not seen or seen[-1] != phase:
        seen.append(phase)
print(" ".join(seen))')
check "update --from: phases" "${PHASES}" "extract sync install hooks install hooks done"
check "update --from: extract reaches 100" "$(grep '"extract"' <<<"${OUT}" | field percent) $(grep '"extract"' <<<"${OUT}" | field total)" "100 ${SIZE}"
check "update --from: done" "$(field count <<<"${OUT}") $(field reboot_reason <<<"${OUT}") $(field new_version <<<"${OUT}")" "2 kernel 20261113.4"
check "update --from: no download, no curl" "$(grep -o '^pacman -S[a-zA-Z]*\|^curl' "${TMP}/calls" | tr '\n' ' ')" \
  "pacman -Syy pacman -Sup pacman -S pacman -Su "
check "update --from: [archr] served from the work dir" "$(sed -n '/^\[archr\]/,$p' "${TMP}/conf-used" | grep -v '^#' | grep -v '^$')" \
  "[archr]
Server = file://${TMP}/storage/.archr-update-offline"
check "update --from: cache in the work dir, SigLevel untouched" \
  "$(grep -c "^CacheDir = ${TMP}/storage/.archr-update-offline/\$" "${TMP}/conf-used") $(grep -c '^CacheDir' "${TMP}/conf-used") $(grep '^SigLevel' "${TMP}/conf-used")" \
  "1 1 SigLevel    = PackageNever DatabaseRequired"
check "update --from: the tar is deleted" "$(count "${CARD}")" 0
check "update --from: the work dir is removed" "$(count "${TMP}/storage")" 0
check "update --from: the bundle's db signature replaces the old one" "$(cat "${TMP}/db/sync/archr.db.sig" 2>/dev/null)" sig
check "update --from: id recorded" "$(cat "${TMP}/state/update-id") $(cat "${TMP}/state/version")" "20261113.4 20261113.4"
check "update --from: the progress file holds the same lines" "$(cat "${TMP}/run/progress")" "${OUT}"
check "update --from: a clock already past the file's date is left alone" "$(grep -c '^date\|^hwclock' "${TMP}/calls")" 0

# A console whose RTC lost its time (2024): the clock goes forward to when
# the file was made, the RTC keeps it, and the update goes on.
reset
offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4
OUT=$(FAKE_PING=1 run FAKE_NOW=1719300000)
check "clock in 2024: the update goes on" "$?|$(field phase <<<"${OUT}")" "0|done"
check "clock in 2024: set to the file's date, then the RTC" "$(grep '^date\|^hwclock' "${TMP}/calls" | tr '\n' ';')" \
  "date -u -s @$(/usr/bin/date -u -d 2026-11-13T12:00:00Z +%s);hwclock -w -u;"
check "clock in 2024: logged" "$(grep -c 'clock: was in the past; set to 2026-11-13T12:00:00Z' "${TMP}/log/archr-update.log")" 1
bundle "${CARD}/archr-update.tar" 20261113.4
ARGS=(offline --json)
check "after the update the same file is not newer" "$(run | field newer)" false
ARGS=(update --progress --from "${CARD}/archr-update.tar")
OUT=$(run)
check "update --from an old file: offline-old, exit 75" "$?|$(field reason <<<"${OUT}")|$(field message <<<"${OUT}")" \
  "75|offline-old|This update file (20261113.4) is not newer than the installed update (20261113.4)."
check "an old file stays" "$(ls "${CARD}")" archr-update.tar

offline_reset
echo junk >"${CARD}/archr-update.tar"
ARGS=(update --from "${CARD}/archr-update.tar")
OUT=$(run)
check "invalid tar: offline-invalid, exit 75 (the user's file, not a fault)" "$?|$(field reason <<<"${OUT}")|$(field changed <<<"${OUT}")" "75|offline-invalid|false"
check "invalid tar: pacman not run" "$(cat "${TMP}/calls" 2>/dev/null | grep -c 'pacman -S')" 0
check "invalid tar: the message names ArcherOS" "$(field message <<<"${OUT}")" \
  "This is not a readable ArcherOS update file; copy it again."
ARGS=(update --from "${TMP}/nowhere.tar")
check "no such file: offline-invalid" "$(run | field reason)" offline-invalid
# A tar with a path in it is refused before anything is extracted.
offline_reset
bundle "${TMP}/b.tar" 20261113.4
mkdir -p "${TMP}/stage2/sub"
echo x >"${TMP}/stage2/sub/evil"
(cd "${TMP}/stage" && command tar -cf "${CARD}/archr-update.tar" archr-update.txt changelog.txt archr.db archr.db.sig -C "${TMP}/stage2" sub/evil)
ARGS=(update --from "${CARD}/archr-update.tar")
check "a tar with a directory: offline-invalid, nothing extracted" "$(run | field reason) $(count "${TMP}/storage")" "offline-invalid 0"
offline_reset
bundle "${CARD}/archr-update.tar" 20261120.1 next
check "another channel: offline-invalid" "$(run | field message)" "This update file is for the next channel; this console is on stable."
# Another SoC family's file (its kernel) is refused both ways.
offline_reset
bundle "${CARD}/archr-update.tar" 20261120.1
printf 'aislpc,rg43v-pro\0rockchip,rk3562\0' >"${TMP}/compatible"
check "an RK3326 file on an RK3562: offline-invalid" "$(run | field message)" \
  "This update file is for the stable channel; this console is on stable-rk3562."
rm -f "${TMP}/compatible"
offline_reset
bundle "${CARD}/archr-update.tar" 20261120.1 stable-rk3562
check "an RK3562 file on an RK3326: offline-invalid" "$(run | field message)" \
  "This update file is for the stable-rk3562 channel; this console is on stable."

offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4
OUT=$(FAKE_SIG_FAIL=1 run)
check "db signature refused: offline-invalid" "$?|$(field reason <<<"${OUT}")|$(field line <<<"${OUT}")" \
  "75|offline-invalid|error: failed to synchronize all databases (invalid or corrupted database (PGP signature))"
check "db signature refused: nothing installed, tar kept, work dir removed" \
  "$(cat "${TMP}/calls" 2>/dev/null | grep -c 'pacman -Su ')|$(ls "${CARD}")|$(count "${TMP}/storage")" "0|archr-update.tar|0"
check "db signature refused: nothing recorded" "$(cat "${TMP}/state/update-id")" 20261112.6

offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4 stable retroarch
OUT=$(run)
check "missing package: offline-incomplete, exit 75" "$?|$(field reason <<<"${OUT}")|$(field line <<<"${OUT}")|$(field changed <<<"${OUT}")" \
  "75|offline-incomplete|missing: retroarch|false"
check "missing package: nothing installed, tar kept" "$(cat "${TMP}/calls" 2>/dev/null | grep -c 'pacman -Su ')|$(ls "${CARD}")" "0|archr-update.tar"

offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4
echo 20 >"${TMP}/power/battery/capacity"
OUT=$(run)
check "update --from, low battery: refused" "$?|$(field reason <<<"${OUT}")|$(count "${TMP}/storage")" "75|battery|0"
echo 80 >"${TMP}/power/battery/capacity"
OUT=$(FAKE_FREE_KB=10 run)
check "update --from, no room to unpack: space before extracting" "$?|$(field reason <<<"${OUT}")|$(grep -c '"extract","bytes":[1-9]' <<<"${OUT}")" "75|space|0"
flock -n 8
mkdir -p "${TMP}/storage/.archr-update-offline"
check "update --from while another runs: busy, its work dir kept" \
  "$(run | field reason) $(ls -A "${TMP}/storage")" "busy .archr-update-offline"
flock -u 8

# Cancel while extracting: by SIGTERM and by the cancel file.
offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4
run FAKE_TAR_SLOW=3 >"${TMP}/out" &
RUN=$!
wait_for '"extract"' "${TMP}/out"
sleep 0.5
kill -TERM "$(pgrep -P "${RUN}" -f "${SCRIPT}" || echo "${RUN}")" 2>/dev/null
wait "${RUN}"
check "cancel during the extract" "$(field reason <"${TMP}/out")" cancelled
check "cancel: nothing synced, tar kept, work dir removed" \
  "$(cat "${TMP}/calls" 2>/dev/null | grep -c 'pacman -S')|$(ls "${CARD}")|$(count "${TMP}/storage")" "0|archr-update.tar|0"
offline_reset
bundle "${CARD}/archr-update.tar" 20261113.4
run FAKE_TAR_SLOW=3 >"${TMP}/out" &
RUN=$!
wait_for '"extract"' "${TMP}/out"
touch "${TMP}/run/cancel"
wait "${RUN}"
check "cancel file during the extract" "$(field reason <"${TMP}/out") $([ -e "${TMP}/run/cancel" ] && echo left || echo gone)" "cancelled gone"
rm -f "${TMP}/state/update-id"

### A delta: only on its exact base, signed, every sha256 checked
# A fake gpg: a signature is "good:<sha256 of the file>"; the primary key
# it names is the Arch R key unless FAKE_SIGNER says otherwise.
cat >"${TMP}/bin/gpg" <<'EOF'
#!/bin/bash
echo "gpg $*" >>"${FAKE}/calls"
sig="${@: -2:1}" file="${@: -1}"
if [ "$(cat "${sig}")" = "good:$(sha256sum "${file}" | cut -c1-64)" ]; then
  echo "[GNUPG:] GOODSIG 8A762D5706C602A1 ArchR Master <keys@arch-r.io>"
  echo "[GNUPG:] VALIDSIG 1111111111111111111111110D6AC52FDF8F1252 2026-11-30 1 0 4 0 22 10 00 ${FAKE_SIGNER:-0CB282379EBB394EF380AEB98A762D5706C602A1}"
else
  echo "[GNUPG:] BADSIG 8A762D5706C602A1 ArchR Master <keys@arch-r.io>"
fi
EOF
chmod +x "${TMP}/bin/gpg"
# delta FILE ID BASE: a delta of the offered packages for consoles on BASE,
# whose packages are the installed ones. DELTA_* change one thing in it.
delta() {
  local stage="${TMP}/stage" n v s f
  rm -rf "${stage}"
  mkdir -p "${stage}"
  printf 'id=%s\nchannel=stable\ncreated=2026-11-13T12:00:00Z\nbase=%s\n' "$2" "${DELTA_TXT_BASE:-$3}" >"${stage}/archr-update.txt"
  printf '%s\n\n- Delta fix.\n%s\n\n- Older fix.\n' "$2" "$3" >"${stage}/changelog.txt"
  echo db >"${stage}/archr.db"
  echo sig >"${stage}/archr.db.sig"
  {
    printf 'format=1\nid=%s\nbase=%s\nchannel=stable\ncreated=2026-11-13T12:00:00Z\n' "$2" "$3"
    printf 'db=%s\n' "$(sha256sum "${stage}/archr.db" | cut -c1-64)"
    while read -r n v s; do
      f="${n}-${v}-aarch64.pkg.tar.zst"
      head -c $((s * 100)) /dev/zero >"${stage}/${f}"
      printf 'pkg %s %s\n' "$(sha256sum "${stage}/${f}" | cut -c1-64)" "${f}"
    done <"${TMP}/offered"
    awk '{ print "have", $1, $2 }' "${TMP}/installed"
  } >"${stage}/archr-delta.txt"
  echo "good:$(sha256sum "${stage}/archr-delta.txt" | cut -c1-64)" >"${stage}/archr-delta.txt.sig"
  [ -n "${DELTA_BAD_SIG:-}" ] && echo "good:0" >"${stage}/archr-delta.txt.sig"
  [ -n "${DELTA_EXTRA:-}" ] && echo x >"${stage}/extra-1-1-aarch64.pkg.tar.zst"
  [ -n "${DELTA_CORRUPT:-}" ] && echo corrupt >>"${stage}/retroarch-1.22.0-1-aarch64.pkg.tar.zst"
  (cd "${stage}" && command tar -cf "$1" archr-update.txt archr-delta.txt archr-delta.txt.sig changelog.txt archr.db archr.db.sig ./*.pkg.tar.zst --transform 's#^\./##')
}

ARGS=(offline --json)
offline_reset
delta "${CARD}/archr-update-20261113.4-from-20261112.6.tar" 20261113.4 20261112.6
OUT=$(run)
check "delta scan: on its base it installs" "$(field id <<<"${OUT}")|$(field newer <<<"${OUT}")|$(field base <<<"${OUT}")|$(field current <<<"${OUT}")" \
  "20261113.4|true|20261112.6|20261112.6"
offline_reset
delta "${CARD}/archr-update-20261113.4-from-20261112.5.tar" 20261113.4 20261112.5
OUT=$(run)
check "delta scan: another base does not install" "$(field newer <<<"${OUT}")|$(field base <<<"${OUT}")|$(field current <<<"${OUT}")" \
  "false|20261112.5|20261112.6"
bundle "${CARD}/archr-update-20261113.3.tar" 20261113.3
check "delta scan: a full file that installs wins over a newer delta that does not" \
  "$(field file <<<"$(run)")|$(field newer <<<"$(run)")" "${CARD}/archr-update-20261113.3.tar|true"
check "scan of a full file: base is empty" "$(field base <<<"$(run)")" ""
rm -f "${CARD}/archr-update-20261113.3.tar"
ARGS=(offline)
check "delta scan: a human line" "$(run)" \
  "${CARD}/archr-update-20261113.4-from-20261112.5.tar (update 20261113.4) is only for consoles on update 20261112.5; this console is on 20261112.6. Use the full file."

# The wrong base: refused at once, nothing read, unpacked or run.
offline_reset
delta "${CARD}/d.tar" 20261113.4 20261112.5
ARGS=(update --from "${CARD}/d.tar")
OUT=$(run)
check "delta, wrong base: offline-base, exit 75" "$?|$(field reason <<<"${OUT}")|$(field changed <<<"${OUT}")" "75|offline-base|false"
check "delta, wrong base: the message" "$(field message <<<"${OUT}")" \
  "This file is only for consoles on update 20261112.5. This console is on 20261112.6: download the full file."
check "delta, wrong base: no pacman, no gpg, nothing unpacked, file kept, id kept" \
  "$(cat "${TMP}/calls" 2>/dev/null | grep -c '^pacman\|^gpg')|$(count "${TMP}/storage")|$(ls "${CARD}")|$(cat "${TMP}/state/update-id")" \
  "0|0|d.tar|20261112.6"
offline_reset
rm -f "${TMP}/state/update-id"
delta "${CARD}/d.tar" 20261113.4 20261112.6
check "delta on a console never updated: offline-base" "$(run | field message)" \
  "This file is only for consoles on update 20261112.6. This console is on no recorded update: download the full file."

# The right base: installed.
offline_reset
delta "${CARD}/d.tar" 20261113.4 20261112.6
OUT=$(FAKE_PING=1 run)
check "delta on its base: done, exit 0" "$?|$(field phase <<<"${OUT}")|$(field count <<<"${OUT}")" "0|done|2"
check "delta on its base: signature checked with pacman's keyring" \
  "$(grep -c "^gpg --homedir /etc/pacman.d/gnupg .*--verify " "${TMP}/calls")" 1
check "delta on its base: id recorded, file and work dir gone" \
  "$(cat "${TMP}/state/update-id")|$(count "${CARD}")|$(count "${TMP}/storage")" "20261113.4|0|0"

# Every fault of the file: refused, nothing installed, the id kept.
refused() {
  check "$1" "$(field reason <<<"${OUT}")|$(cat "${TMP}/calls" 2>/dev/null | grep -c '^pacman -Su\|^pacman -S ')|$(count "${TMP}/storage")|$(cat "${TMP}/state/update-id")" \
    "$2|0|0|20261112.6"
}
offline_reset
DELTA_BAD_SIG=1 delta "${CARD}/d.tar" 20261113.4 20261112.6
OUT=$(run)
refused "delta, bad signature: offline-invalid, nothing done" offline-invalid
check "delta, bad signature: the message names ArcherOS" "$(field message <<<"${OUT}")" \
  "The update file was refused: its manifest is not signed by ArcherOS."
offline_reset
delta "${CARD}/d.tar" 20261113.4 20261112.6
OUT=$(run FAKE_SIGNER=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA)
refused "delta signed by another key of the keyring: offline-invalid" offline-invalid
offline_reset
DELTA_TXT_BASE=20261112.6 delta "${CARD}/d.tar" 20261113.4 20261112.5
OUT=$(run)
refused "delta whose archr-update.txt lies about the base: offline-invalid" offline-invalid
offline_reset
delta "${CARD}/d.tar" 20261113.4 20261112.6
cp "${TMP}/installed" "${TMP}/installed.saved"
printf 'linux 6.12.94-3\nretroarch 1.21.0-2\n' >"${TMP}/installed"
OUT=$(run)
refused "delta on a console with a package older than the base's: offline-mismatch" offline-mismatch
check "offline-mismatch names the package" "$(field line <<<"${OUT}")" "installed retroarch 1.21.0-2 (1.21.0-3)"
offline_reset
mv "${TMP}/installed.saved" "${TMP}/installed"
delta "${CARD}/d.tar" 20261113.4 20261112.6
cp "${TMP}/installed" "${TMP}/installed.saved"
printf 'linux 6.12.94-3\nretroarch 1.21.0-4\n' >"${TMP}/installed"
OUT=$(FAKE_PING=1 run)
check "a package newer than the base's (image built later) does not stop it" "$(field phase <<<"${OUT}")|$(cat "${TMP}/state/update-id")" "done|20261113.4"
echo 20261112.6 >"${TMP}/state/update-id"
mv "${TMP}/installed.saved" "${TMP}/installed"
offline_reset
DELTA_EXTRA=1 delta "${CARD}/d.tar" 20261113.4 20261112.6
OUT=$(run)
refused "delta with a package the manifest does not list: offline-invalid" offline-invalid
offline_reset
DELTA_CORRUPT=1 delta "${CARD}/d.tar" 20261113.4 20261112.6
OUT=$(run)
refused "delta with a damaged package: offline-invalid after unpacking, nothing installed" offline-invalid
check "damaged package: named" "$(field line <<<"${OUT}")" "sha256 mismatch: retroarch-1.22.0-1-aarch64.pkg.tar.zst"
# A full file carrying a delta's manifest files is not a valid file.
offline_reset
delta "${TMP}/d.tar" 20261113.4 20261112.6
(cd "${TMP}/stage" && sed -i '/^base=/d' archr-update.txt && command tar -cf "${CARD}/d.tar" archr-update.txt archr-delta.txt archr-delta.txt.sig changelog.txt archr.db archr.db.sig)
OUT=$(run)
refused "manifest files without base=: offline-invalid" offline-invalid
rm -f "${TMP}/state/update-id"

### version: the recorded one only when newer than the image's
ARGS=(version)
rm -rf "${TMP}/state"
check "version: image" "$(run)" 2.1.1
mkdir -p "${TMP}/state"
echo 2.1.10 >"${TMP}/state/version"
check "version: recorded newer" "$(run)" 2.1.10
printf 'VERSION="2.2.0"\nBUILD_ID="abc"\n' >"${TMP}/os-release"
check "version: newer image flashed" "$(run)" 2.2.0

### archr-fake-suspend refuses to suspend while the lock is held
eval "$(sed -n '/^check_update_running()/,/^}/p' "${HERE}/../sources/scripts/archr-fake-suspend")"
UPDATE_LOCK="${TMP}/run/archr-update.lock"
check "fake-suspend: free lock" "$(check_update_running && echo held || echo free)" free
flock -n 8
check "fake-suspend: held lock" "$(check_update_running && echo held || echo free)" held
flock -u 8

### release: the release the system has reached
# The images up to 3.0.3 name no release: the table says which update each
# release matches. A card flashed with 3.0.3 shows 3.0.3, and 3.1.0 once its
# updates reach 3.1.0's; an image from 3.1.0 on names its own in os-release.
reset
printf 'VERSION="2.1.1"\nBUILD_ID="abc"\n' >"${TMP}/os-release"
printf '# comment\n2.1.0 3.0.2\n2.1.1 3.0.3\n2.1.2 3.1.0\n' >"${TMP}/releases"
ARGS=(release)
check "release: the image's" "$(run RELEASES="${TMP}/releases")" 3.0.3
mkdir -p "${TMP}/state"
echo 2.1.1.4 >"${TMP}/state/version"
check "release: an update short of the next release" "$(run RELEASES="${TMP}/releases")" 3.0.3
echo 2.1.2 >"${TMP}/state/version"
check "release: updated to the next release's update" "$(run RELEASES="${TMP}/releases")" 3.1.0
echo 2.1.3.1 >"${TMP}/state/version"
check "release: and past it" "$(run RELEASES="${TMP}/releases")" 3.1.0
reset
cp "${TMP}/os-release" "${TMP}/os-release.saved"
echo 'ARCHR_RELEASE="3.1.0"' >>"${TMP}/os-release"
check "release: an image that names its own, before the table has it" "$(run RELEASES="${TMP}/releases.none")" 3.1.0
mv "${TMP}/os-release.saved" "${TMP}/os-release"
check "release: no table, no name: nothing" "$(run RELEASES="${TMP}/releases.none")" ""
# A label one device carries (RK3562 "Beta 1") follows the release it
# names, and not the next one.
printf '2.1.0 3.0.2\n2.1.1 3.1.1 Beta 1\n2.1.2 3.1.2\n' >"${TMP}/releases.label"
check "release: labeled in the table" "$(run RELEASES="${TMP}/releases.label")" "3.1.1 - Beta 1"
mkdir -p "${TMP}/state"
echo 2.1.2 >"${TMP}/state/version"
check "release: the next release has no label" "$(run RELEASES="${TMP}/releases.label")" 3.1.2
reset
cp "${TMP}/os-release" "${TMP}/os-release.saved"
printf 'ARCHR_RELEASE="3.1.1"\nARCHR_RELEASE_LABEL="Beta 1"\n' >>"${TMP}/os-release"
check "release: the image's label, before the table has it" "$(run RELEASES="${TMP}/releases.none")" "3.1.1 - Beta 1"
check "release: the image's label, the table without one" "$(run RELEASES="${TMP}/releases")" "3.1.1 - Beta 1"
mv "${TMP}/os-release.saved" "${TMP}/os-release"
ARGS=(info)
check "info: the release before the version" "$(run RELEASES="${TMP}/releases" | head -n 1)" "OS:         ArcherOS v3.0.3 · 2.1.1"

### ensure_key: a broken keyring (corrupt trustdb) loads nothing with
### --populate; with the clock right it is set aside and made again.
KR="${TMP}/keyring"
mkdir -p "${KR}/bin" "${KR}/gnupg"
echo broken >"${KR}/gnupg/trustdb.gpg"
cat >"${KR}/bin/pacman-key" <<EOF
#!/bin/bash
g="${KR}/gnupg"
case "\$1" in
  --init) mkdir -p "\$g"; [ -e "\$g/trustdb.gpg" ] || echo ok >"\$g/trustdb.gpg" ;;
  --populate) [ "\$(cat "\$g/trustdb.gpg" 2>/dev/null)" = ok ] && touch "\$g/key" ;;
  --list-keys) [ -e "\$g/key" ] ;;
esac
EOF
chmod +x "${KR}/bin/pacman-key"
printf '#!/bin/sh\nexit 0\n' >"${KR}/bin/gpgconf"
chmod +x "${KR}/bin/gpgconf"
ensure_out=$(
  PATH="${KR}/bin:${PATH}" PACMAN_GNUPG="${KR}/gnupg" UPDATE_LOG="${KR}/log"
  logf() { :; }
  fail() { echo "fail:$1"; exit 1; }
  eval "$(sed -n '/^ARCHR_KEY=/p;/^ARCHR_KEY_SINCE=/p;/^ensure_key()/,/^}/p' "${HERE}/../sources/scripts/archr-update")"
  ensure_key && echo loaded)
check "ensure_key: a broken keyring is made again" "${ensure_out}" loaded
check "ensure_key: the broken one is kept aside" "$(cat "${KR}/gnupg.broken/trustdb.gpg" 2>/dev/null)" broken

# The keyring that never loads: the message the user reads names ArcherOS.
rm -rf "${KR}/gnupg" "${KR}/gnupg.broken"
mkdir -p "${KR}/gnupg"
echo broken >"${KR}/gnupg/trustdb.gpg"
printf '#!/bin/bash\ncase "$1" in --list-keys) exit 1 ;; esac\nexit 0\n' >"${KR}/bin/pacman-key.never"
chmod +x "${KR}/bin/pacman-key.never"
ensure_msg=$(
  PATH="${KR}/bin:${PATH}" PACMAN_GNUPG="${KR}/gnupg" UPDATE_LOG="${KR}/log"
  pacman-key() { "${KR}/bin/pacman-key.never" "$@"; }
  logf() { :; }
  fail() { echo "$2"; exit 1; }
  eval "$(sed -n '/^ARCHR_KEY=/p;/^ARCHR_KEY_SINCE=/p;/^ensure_key()/,/^}/p' "${HERE}/../sources/scripts/archr-update")"
  ensure_key)
check "ensure_key: the key that never loads, said with ArcherOS" "${ensure_msg}" \
  "The ArcherOS package key could not be loaded."

exit ${FAILED}
