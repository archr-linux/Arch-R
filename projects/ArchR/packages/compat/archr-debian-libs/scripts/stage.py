#!/usr/bin/env python3
# Takes the listed sonames out of official Debian .debs, unchanged, into
# usr/lib/debian (arm64) and usr/lib32/debian (armhf), with each package's
# copyright file and a SOURCES.txt naming the exact .deb.
#   stage.py <debs.list> <dir with the .debs> <install root>
import os, re, shutil, subprocess, sys, tempfile
os.environ['LC_ALL'] = 'C'
listing, debs, root = sys.argv[1:4]
SAMBA = ('samba-libs', 'libldb2', 'libwbclient0', 'libsmbclient0')
dst = {'arm64': root + '/usr/lib/debian', 'armhf': root + '/usr/lib32/debian'}
for d in dst.values():
    os.makedirs(d, exist_ok=True)
doc = root + '/usr/share/licenses/archr-debian-libs'
os.makedirs(doc, exist_ok=True)
rows, missing = [], []
for line in open(listing):
    if line.startswith('#') or not line.strip():
        continue
    pkg, arch, rel, ver, url, sha, libs = line.split()
    want = set(libs.split(','))
    deb = os.path.join(debs, arch + '_' + os.path.basename(url))
    t = tempfile.mkdtemp()
    subprocess.run(['bsdtar', '-xf', deb, '-C', t], check=True)
    data = [f for f in os.listdir(t) if f.startswith('data.tar')][0]
    r = t + '/r'
    os.makedirs(r)
    subprocess.run(['bsdtar', '-xf', t + '/' + data, '-C', r], check=True)
    got = set()
    for dp, dn, fn in os.walk(r):
        for n in fn:
            f = os.path.join(dp, n)
            if os.path.islink(f) or '.so' not in n:
                continue
            out = subprocess.run(['readelf', '-dW', f], capture_output=True, text=True).stdout
            m = re.search(r'\(SONAME\)\s+Library soname: \[([^\]]+)\]', out)
            if not m:
                continue
            so = m.group(1)
            if so not in want and not (pkg in SAMBA and ('private-samba' in so or 'private-ldb' in so)):
                continue
            d = dst[arch]
            shutil.copy2(f, os.path.join(d, n))
            if n != so and not os.path.lexists(os.path.join(d, so)):
                os.symlink(n, os.path.join(d, so))
            got.add(so)
    missing += [arch + ':' + so for so in want - got]
    for dp, dn, fn in os.walk(r + '/usr/share/doc'):
        if 'copyright' in fn:
            pd = os.path.join(doc, pkg + '_' + arch)
            os.makedirs(pd, exist_ok=True)
            shutil.copy2(os.path.join(dp, 'copyright'), pd + '/copyright')
            break
    rows.append(f'{pkg} {ver} {arch} {rel} {url} sha256:{sha}')
    shutil.rmtree(t)
with open(doc + '/SOURCES.txt', 'w') as f:
    f.write('Libraries taken unchanged from these official Debian packages.\n'
            'Source code: https://snapshot.debian.org/ by package and version,\n'
            'or deb-src of the release named.\n\n' + '\n'.join(rows) + '\n')
if missing:
    sys.exit('missing sonames: ' + ' '.join(missing))
