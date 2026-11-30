#!/bin/bash
# Host test for gen-offline-delta: from small fake repos, the delta holds
# exactly the packages whose version is not the base's, the new db and its
# signature, and a manifest signed by SIGNER naming the base, every
# package's sha256 and the base's packages; a base whose archr-update cannot
# read a delta is skipped; --auto picks the policy's bases.
#   bash scripts/repo/tests/gen_offline_delta_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
GEN="$(dirname "${HERE}")/gen-offline-delta"
UPDATE="${HERE}/../../../projects/ArchR/packages/archr/sources/scripts/archr-update"
TMP=$(mktemp -d)
trap 'gpgconf --homedir "${TMP}/gnupg" --kill all 2>/dev/null; rm -rf "${TMP}"' EXIT
FAILED=0
check() { # name got want
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}

bash -n "${GEN}" && echo "ok   bash -n" || { echo "FAIL bash -n"; FAILED=1; }

# A throwaway signing key.
export GNUPGHOME="${TMP}/gnupg"
mkdir -m 700 "${GNUPGHOME}"
gpg --batch --quiet --passphrase '' --quick-gen-key 'Test <test@example.invalid>' ed25519 sign never 2>/dev/null
export SIGNER
SIGNER=$(gpg --with-colons --list-keys test@example.invalid | awk -F: '$1 == "fpr" { print $10; exit }')

# repo DIR ID "name version"...: a repo-out with those packages, an archr
# package whose archr-update reads deltas unless OLD_ARCHR is set.
repo() {
    local dir=$1 id=$2 p name version file
    shift 2
    mkdir -p "${dir}" "${TMP}/db-$$"
    rm -rf "${TMP}/db-$$"/*
    for p in "$@"; do
        set -- ${p}
        name=$1 version=$2
        file="${name}-${version#*:}-aarch64.pkg.tar.zst"
        mkdir -p "${TMP}/db-$$/${name}-${version}"
        printf '%%FILENAME%%\n%s\n\n%%NAME%%\n%s\n\n%%VERSION%%\n%s\n\n' "${file}" "${name}" "${version}" \
            >"${TMP}/db-$$/${name}-${version}/desc"
        if [ "${name}" = archr ]; then
            mkdir -p "${TMP}/pkg/usr/bin"
            if [ -n "${OLD_ARCHR:-}" ]; then echo 'old script' >"${TMP}/pkg/usr/bin/archr-update"
            else echo 'reads archr-delta.txt' >"${TMP}/pkg/usr/bin/archr-update"; fi
            tar --zstd -C "${TMP}/pkg" -cf "${dir}/${file}" usr/bin/archr-update
        else
            echo "${name} ${version}" >"${dir}/${file}"
        fi
    done
    tar -C "${TMP}/db-$$" -czf "${dir}/archr.db.tar.gz" .
    ln -sf archr.db.tar.gz "${dir}/archr.db"
    echo "db signature" >"${dir}/archr.db.tar.gz.sig"
    printf '%s\n\n- fix.\n' "${id}" >"${dir}/changelog.txt"
}

repo "${TMP}/base" 20261130.1 "archr 20261130-1" "a 1.0-1" "b 2.0-1" "e 1:0.git1.abc-1"
repo "${TMP}/new" 20261130.2 "archr 20261130-2" "a 1.0-1" "b 2.0-2" "c 1.0-1" "e 1:0.git1.abc-1"
OUT="${TMP}/out/archr-update-20261130.2-from-20261130.1.tar"
MSG=$(bash "${GEN}" "${TMP}/new" "${TMP}/base" "${OUT}" 2>&1)
check "generator exits 0" "$?" 0
check "it prints the base, the id and the count" "$(grep -o '20261130.1 -> 20261130.2 (stable), 3 packages' <<<"${MSG}")" \
    "20261130.1 -> 20261130.2 (stable), 3 packages"
check "entries: manifests first, the db, then only the changed packages" "$(tar -tf "${OUT}" | tr '\n' ' ')" \
    "archr-update.txt archr-delta.txt archr-delta.txt.sig changelog.txt archr.db archr.db.sig archr-20261130-2-aarch64.pkg.tar.zst b-2.0-2-aarch64.pkg.tar.zst c-1.0-1-aarch64.pkg.tar.zst "
check "all entries are regular files" "$(tar -tvf "${OUT}" | cut -c1 | sort -u | tr -d '\n')" "-"
check "archr-update.txt names the base" \
    "$(tar -xOf "${OUT}" archr-update.txt | sed 's/^created=.*Z$/created=OK/' | tr '\n' ' ')" \
    "id=20261130.2 channel=stable created=OK base=20261130.1 "
tar -xOf "${OUT}" archr-delta.txt >"${TMP}/manifest"
tar -xOf "${OUT}" archr-delta.txt.sig >"${TMP}/manifest.sig"
check "manifest header" "$(head -n 4 "${TMP}/manifest" | tr '\n' ' ')" "format=1 id=20261130.2 base=20261130.1 channel=stable "
check "manifest: the db's sha256" "$(sed -n 's/^db=//p' "${TMP}/manifest")" "$(sha256sum "${TMP}/new/archr.db.tar.gz" | cut -c1-64)"
check "manifest: each package's sha256" "$(grep '^pkg ' "${TMP}/manifest" | sed -n '2p')" \
    "pkg $(sha256sum "${TMP}/new/b-2.0-2-aarch64.pkg.tar.zst" | cut -c1-64) b-2.0-2-aarch64.pkg.tar.zst"
check "manifest: the base's packages" "$(grep '^have ' "${TMP}/manifest" | tr '\n' ' ')" \
    "have a 1.0-1 have archr 20261130-1 have b 2.0-1 have e 1:0.git1.abc-1 "
check "manifest: signed by SIGNER" \
    "$(LC_ALL=C gpg --batch --status-fd 1 --verify "${TMP}/manifest.sig" "${TMP}/manifest" 2>/dev/null | awk '$2 == "VALIDSIG" { print $3 }')" "${SIGNER}"
check "archr.db is the new db itself" "$(tar -xOf "${OUT}" archr.db | cmp - "${TMP}/new/archr.db.tar.gz" && echo same)" same
eval "$(grep '^BUNDLE_ENTRY=' "${UPDATE}")"
bad=""
while read -r e; do [[ ${e} =~ ${BUNDLE_ENTRY} ]] || bad="${bad} ${e}"; done < <(tar -tf "${OUT}")
check "archr-update accepts every entry" "${bad}" ""
check "no temporary file left" "$(ls -A "${TMP}/out" | tr '\n' ' ')" "archr-update-20261130.2-from-20261130.1.tar "

MSG=$(bash "${GEN}" "${TMP}/base" "${TMP}/new" "${TMP}/back.tar" 2>&1)
check "a base not older than the update: fails, no file" "$?|$(ls "${TMP}" | grep -c back.tar)" "1|0"
MSG=$(SIGNER=0000000000000000000000000000000000000000 bash "${GEN}" "${TMP}/new" "${TMP}/base" "${TMP}/nokey.tar" 2>&1)
check "no signing key: fails, no file" "$?|$(ls "${TMP}" | grep -c nokey.tar)" "1|0"
OLD_ARCHR=1 repo "${TMP}/old" 20261129.3 "archr 20261129-1" "a 1.0-1"
MSG=$(bash "${GEN}" "${TMP}/new" "${TMP}/old" "${TMP}/old.tar" 2>&1)
check "a base whose archr-update cannot read deltas: skipped (3), no file" "$?|$(ls "${TMP}" | grep -c old.tar)" "3|0"
ALLOW_OLD_BASE=1 bash "${GEN}" "${TMP}/new" "${TMP}/old" "${TMP}/old.tar" >/dev/null 2>&1
check "ALLOW_OLD_BASE=1 makes it anyway" "$?|$(ls "${TMP}" | grep -c old.tar)" "0|1"

# --auto: the update right before, then the last of each of the two earlier days.
for id in 20261127.5 20261128.2 20261128.4 20261129 20261129.7 20261130 20261130.1 20261130.3; do
    repo "${TMP}/r-${id}" "${id}" "archr ${id}-1" "a ${id}-1"
done
MSG=$(bash "${GEN}" --auto "${TMP}/r-20261130.3" "${TMP}/auto" "${TMP}"/r-* 2>&1)
check "--auto exits 0" "$?" 0
check "--auto: the previous update, the last of each of the two earlier days" "$(ls "${TMP}/auto" | tr '\n' ' ')" \
    "archr-update-20261130.3-from-20261128.4.tar archr-update-20261130.3-from-20261129.7.tar archr-update-20261130.3-from-20261130.1.tar "
rm -rf "${TMP}/auto"
bash "${GEN}" --auto "${TMP}/r-20261129" "${TMP}/auto" "${TMP}"/r-* >/dev/null 2>&1
check "--auto: the first of a day, no repeats, never a newer base" "$(ls "${TMP}/auto" | tr '\n' ' ')" \
    "archr-update-20261129-from-20261127.5.tar archr-update-20261129-from-20261128.4.tar "
rm -rf "${TMP}/auto"
OLD_ARCHR=1 repo "${TMP}/r-20261130.1" 20261130.1 "archr 20261130.1-1" "a 1-1"
MSG=$(bash "${GEN}" --auto "${TMP}/r-20261130.3" "${TMP}/auto" "${TMP}"/r-* 2>&1)
check "--auto skips a base that cannot read deltas" "$?|$(ls "${TMP}/auto" | wc -l)|$(grep -c 'skipping base 20261130.1' <<<"${MSG}")" "0|2|1"

exit ${FAILED}
