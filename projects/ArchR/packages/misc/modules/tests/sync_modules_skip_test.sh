#!/bin/bash
# 001-sync-modules: the Python sync (~0.6 s idle on an R36S, ~2 s in the
# boot) runs only when the built-in or the user's Tools changed since the
# last sync that worked.
#   bash projects/ArchR/packages/misc/modules/tests/sync_modules_skip_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WRAP="$(dirname "${HERE}")/autostart/001-sync-modules"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi; }
mkdir -p "${TMP}/src/tool" "${TMP}/dst" "${TMP}/cache"
echo a >"${TMP}/src/tool/run.sh"
cat >"${TMP}/sync" <<S
#!/bin/sh
echo run >>"${TMP}/calls"
[ -e "${TMP}/fail" ] && exit 1
cp -a "${TMP}/src/." "${TMP}/dst/"
echo '<gameList/>' >"${TMP}/dst/gamelist.xml"
S
chmod +x "${TMP}/sync"
: >"${TMP}/functions"
run() { SYNC_MODULES_BIN="${TMP}/sync" SYNC_MODULES_SRC="${TMP}/src" SYNC_MODULES_DST="${TMP}/dst" \
  SYNC_MODULES_STAMP="${TMP}/cache/stamp" SYNC_MODULES_FUNCTIONS="${TMP}/functions" sh "${WRAP}"; }
n() { [ -f "${TMP}/calls" ] && wc -l <"${TMP}/calls" || echo 0; }

run; check "first boot syncs" "[ \$(n) -eq 1 ]"
run; check "nothing changed: skipped" "[ \$(n) -eq 1 ]"
echo b >"${TMP}/src/tool/new.sh"
run; check "built-in added: syncs" "[ \$(n) -eq 2 ]"
run; check "then skipped again" "[ \$(n) -eq 2 ]"
rm -f "${TMP}/dst/tool/run.sh"
run; check "user removed a file: syncs" "[ \$(n) -eq 3 ]"
mkdir -p "${TMP}/dst/mine"; echo x >"${TMP}/dst/mine/x.sh"
run; check "user added a tool: syncs" "[ \$(n) -eq 4 ]"
touch -d '2020-01-01' "${TMP}/src/tool/run.sh"
run; check "built-in replaced (mtime): syncs" "[ \$(n) -eq 5 ]"
touch "${TMP}/fail"; echo c >"${TMP}/src/tool/c.sh"
run; check "failed sync runs" "[ \$(n) -eq 6 ]"
run; check "after a failure it runs again" "[ \$(n) -eq 7 ]"
rm -f "${TMP}/fail"
run; run; check "recovers, then skips" "[ \$(n) -eq 8 ]"
exit "${FAILED}"
