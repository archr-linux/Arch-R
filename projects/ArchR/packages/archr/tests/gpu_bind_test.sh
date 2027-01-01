#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-gpu-bind lifts and puts back the driver's mounts around a pacman
# transaction, on panfrost too.
set -u
here=$(cd "$(dirname "$0")" && pwd)
script=$(find "${here}/../sources" -name archr-gpu-bind | head -n 1)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "${tmp:?}"' EXIT
fail=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi; }

icds="${tmp}/usr/share/vulkan/icd.d"
mkdir -p "${tmp}/bin" "${tmp}/run" "${icds}" "${tmp}"/usr/lib{,32}/{mali,mali-mesa}
for d in lib lib32; do
  echo blob >"${tmp}/usr/${d}/libmali.so.1.10.0"
  ln -s libmali.so.1.10.0 "${tmp}/usr/${d}/libmali.so.1"
  echo stub >"${tmp}/usr/${d}/mali-mesa/libmali.so.1"
done
touch "${icds}/mali.json" "${icds}/mali_32.json"
# mount and umount edit a mountinfo of our own (field 4 source, 5 target).
cat >"${tmp}/bin/mount" <<E
#!/bin/bash
src=\${2#${tmp}}; [ "\$2" = /dev/null ] && src=/null
echo "1 1 0:1 \${src} \$(readlink -f "\$3") rw" >>"${tmp}/mi"
E
cat >"${tmp}/bin/umount" <<E
#!/bin/bash
grep -vF " \$2 rw" "${tmp}/mi" >"${tmp}/mi.n"; mv "${tmp}/mi.n" "${tmp}/mi"
E
chmod +x "${tmp}/bin/"*
sed -e "s#/proc/self/mountinfo#${tmp}/mi#g; s#^STATE=.*#STATE=${tmp}/run/mode#; s#^ICDS=.*#ICDS=${icds}#" \
  -e "s#for dir in /usr/lib /usr/lib32#for dir in ${tmp}/usr/lib ${tmp}/usr/lib32#g" \
  -e "s#\\^(/usr/lib(32)?/libGL#^(${tmp}/usr/lib(32)?/libGL#; s#|/usr/share/vulkan#|${tmp}/usr/share/vulkan#" \
  "${script}" >"${tmp}/gpu-bind"
run() { PATH="${tmp}/bin:${PATH}" sh "${tmp}/gpu-bind" "$1"; }
has() { grep -qE " $1 ${tmp}$2 rw" "${tmp}/mi"; }

: >"${tmp}/mi"
for d in lib lib32; do "${tmp}/bin/mount" --bind "${tmp}/usr/${d}/mali-mesa/libmali.so.1" "${tmp}/usr/${d}/libmali.so.1"; done
"${tmp}/bin/mount" --bind /dev/null "${icds}/mali.json"
"${tmp}/bin/mount" --bind /dev/null "${icds}/mali_32.json"
run unbind
check "panfrost: every mount is lifted for pacman" '[ ! -s "${tmp}/mi" ]'
run bind
check "panfrost: the blob is covered again, 64-bit" 'has /usr/lib/mali-mesa/libmali.so.1 /usr/lib/libmali.so.1.10.0'
check "panfrost: the blob is covered again, 32-bit" 'has /usr/lib32/mali-mesa/libmali.so.1 /usr/lib32/libmali.so.1.10.0'
check "panfrost: both mali ICDs are masked again" 'has /null /usr/share/vulkan/icd.d/mali.json && has /null /usr/share/vulkan/icd.d/mali_32.json'

: >"${tmp}/mi"
echo lib >"${tmp}/usr/lib/mali/libEGL.so.1"; echo lib >"${tmp}/usr/lib/libEGL.so.1"
"${tmp}/bin/mount" --bind "${tmp}/usr/lib/mali/libEGL.so.1" "${tmp}/usr/lib/libEGL.so.1"
run unbind; run bind
check "libmali: its libraries are back" 'has /usr/lib/mali/libEGL.so.1 /usr/lib/libEGL.so.1'
check "libmali: the blob is not covered" '! grep -q mali-mesa "${tmp}/mi"'
exit "${fail}"
