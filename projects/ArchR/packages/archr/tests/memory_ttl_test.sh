#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
# Host test for archr-memory-ttl (how soon the kernel closes a game that
# filled the memory, by how fast the card reads):
#   bash projects/ArchR/packages/archr/tests/memory_ttl_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
exec python3 -I - "$(dirname "${HERE}")" <<'PY'
import importlib.machinery, importlib.util, os, re, sys, tempfile
pkg = sys.argv[1]
sys.dont_write_bytecode = True
path = pkg + '/sources/scripts/archr-memory-ttl'
loader = importlib.machinery.SourceFileLoader('ttl', path)
ttl = importlib.util.module_from_spec(importlib.util.spec_from_loader('ttl', loader))
loader.exec_module(ttl)
failed = 0
def check(name, got, want):
    global failed
    print('ok  ' if got == want else 'FAIL', name, '' if got == want else f': got {got!r}, want {want!r}')
    failed |= got != want

def run(speeds, start='1000'):
    """The answers of the card, one per try: what is in the kernel file at the end, the waits."""
    with tempfile.NamedTemporaryFile('w', delete=False) as f:
        f.write(start)
    waits, left = [], list(speeds)
    def speed():
        v = left.pop(0)
        if isinstance(v, Exception):
            raise v
        return v
    ttl.settle(f.name, speed, waits.append)
    got = open(f.name).read().strip()
    os.unlink(f.name)
    return got, len(waits), len(left)

check('a fast card: the short limit, at the first try', run([36.9, 1, 1]), ('100', 0, 2))
check('a slow card keeps the long one after every try', run([1.7, 1.6, 1.8]), ('1000', 2, 0))
check('a card busy at first is asked again', run([3, 40, 1]), ('100', 1, 1))
check('just under the limit is slow', run([24.9, 24.9, 24.9]), ('1000', 2, 0))
check('at the limit is fast', run([25, 1, 1])[0], '100')
check('a card that does not read is slow', run([OSError(5, 'EIO')] * 3), ('1000', 2, 0))
check('a slow card after a fast one (run again) goes back', run([1, 1, 1], '100')[0], '1000')
check('a kernel without the setting: nothing to do', ttl.settle('/nonexistent/min_ttl_ms', lambda: 1 / 0, None), None)

# The reads themselves, on a real file, and the time they may take.
with tempfile.NamedTemporaryFile(dir=pkg) as f:
    f.write(os.urandom(4 << 20)); f.flush(); os.fsync(f.fileno())
    check('the reads give a speed', ttl.card_speed(f.name) > 0, True)
clock = iter(range(1000))
with tempfile.NamedTemporaryFile(dir=pkg) as f:
    f.write(os.urandom(4 << 20)); f.flush(); os.fsync(f.fileno())
    check('a slow card is not read to the end (1 s)', ttl.card_speed(f.name, lambda: next(clock)) < 0.2, True)

# What the package starts with is the long limit, and both ends agree on it.
conf = open(pkg + '/tmpfiles.d/archr-mglru.conf').read()
check('the boot value is the slow card one', re.search(r'^w- (\S+) - - - - (\d+)$', conf, re.M).groups(), (ttl.TTL_FILE, str(ttl.SLOW_MS)))
unit = open(pkg + '/system.d/archr-memory-ttl.service').read()
check('the unit runs it', 'ExecStart=/usr/bin/archr-memory-ttl\n' in unit, True)
check('the timer is on', os.path.exists(pkg + '/system.d/timers.target.wants/archr-memory-ttl.timer'), True)
hook = open(pkg + '/sources/pacman-hooks/60-archr-services-restart.hook').read()
check('an update applies it without a reboot', 'archr-memory-ttl.service' in hook, True)
check('the script can run', os.access(path, os.X_OK), True)
sys.exit(failed)
PY
