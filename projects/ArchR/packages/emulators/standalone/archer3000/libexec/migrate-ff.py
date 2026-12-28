#!/usr/bin/python3
# Run once after seeding controls.ini, only on builds with shared-save protection.
import os
import stat
import sys
import tempfile
from pathlib import Path

LINE = b"Fast-forward = 1-61,10-196:10-4010"
TRIGGERS = {b"10-4010", b"10-4036"}  # SDL legacy and PPSSPP native positive R2


def migrate(data):
    bom = b"\xef\xbb\xbf" if data.startswith(b"\xef\xbb\xbf") else b""
    lines = data[len(bom):].splitlines(keepends=True)
    sections = [i for i, line in enumerate(lines) if line.strip().lower() == b"[controlmapping]"]
    if len(sections) != 1:
        return data
    start = sections[0]
    entries = {}
    for i in range(start + 1, len(lines)):
        line = lines[i].strip()
        if line.startswith(b"["):
            break
        if not line or line.startswith((b"#", b";")):
            continue
        key, sep, value = line.partition(b"=")
        key, value = key.strip().lower(), value.strip()
        if not sep or key in entries:
            return data
        if key != b"save state" and any(t.strip() in TRIGGERS for t in value.replace(b":", b",").split(b",")):
            return data
        entries[key] = (value, i)

    if entries.get(b"select", (None,))[0] != b"10-196" or entries.get(b"save state", (None,))[0] not in TRIGGERS:
        return data
    if b"fast-forward" in entries:
        value, i = entries[b"fast-forward"]
        if value != b"1-61":
            return data
        lines[i] = lines[i].replace(value, b"1-61,10-196:10-4010", 1)
    elif lines[0].strip() in (b"#R36S", b"#OGS", b"#RGB20S"):
        lines.insert(start + 1, LINE + (b"\r\n" if lines[start].endswith(b"\r\n") else b"\n"))
    else:
        return data
    return bom + b"".join(lines)


def main(path):
    mark = path.parent / ".archr-ff-v1"
    if mark.exists() or mark.is_symlink() or path.is_symlink() or not path.is_file():
        return
    old = path.read_bytes()
    if not old:
        return
    new = migrate(old)
    if new != old:
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
            try:
                tmp.write(new)
                os.fchmod(tmp.fileno(), stat.S_IMODE(path.stat().st_mode) & 0o777)
                tmp.flush()
                os.fsync(tmp.fileno())
                if path.is_symlink() or path.read_bytes() != old:
                    return
                os.replace(tmp.name, path)
            finally:
                if os.path.exists(tmp.name):
                    os.unlink(tmp.name)
    mark.touch(mode=0o600, exist_ok=False)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
