// SPDX-License-Identifier: GPL-2.0-or-later
// Read just the ISO9660 metadata needed to select a PSP launch profile.
// Use PPSSPP's own libchdr on the target, never extract a disc to storage.
#define _FILE_OFFSET_BITS 64
#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <zlib.h>
#ifdef HAVE_CHD
#include <libchdr/chd.h>
static chd_file *chd;
#endif

enum { SECTOR = 2048, MAX_BLOCK = 1024 * 1024 };
static FILE *image;
static uint8_t header[24], block[MAX_BLOCK], compressed[MAX_BLOCK];

static uint32_t le16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t le32(const uint8_t *p) { return le16(p) | le16(p + 2) << 16; }

static int read_at(uint64_t offset, void *data, size_t n) {
    return !fseeko(image, offset, SEEK_SET) && fread(data, 1, n, image) == n;
}

static int sector(uint32_t lba, uint8_t *out) {
#ifdef HAVE_CHD
    if (chd) {
        const chd_header *h = chd_get_header(chd);
        if (h->unitbytes < SECTOR || h->hunkbytes < h->unitbytes ||
            h->hunkbytes > MAX_BLOCK || lba >= h->unitcount) return 0;
        uint32_t units = h->hunkbytes / h->unitbytes;
        if (chd_read(chd, lba / units, block) != CHDERR_NONE) return 0;
        memcpy(out, block + (lba % units) * h->unitbytes, SECTOR);
        return 1;
    }
#endif
    uint64_t pos = (uint64_t)lba * SECTOR;
    if (memcmp(header, "CISO", 4)) return read_at(pos, out, SECTOR);

    // CSO v1 stores a pair of aligned offsets per frame. Bit 31 marks
    // uncompressed frames. Like PPSSPP, ignore the unreliable header_size.
    uint32_t size = le32(header + 16), shift = header[21];
    uint8_t index[8];
    if (header[20] > 1 || shift > 20 || size < SECTOR || size > MAX_BLOCK ||
        (size & (size - 1)) || !read_at(24 + (pos / size) * 4, index, 8)) return 0;
    uint64_t begin = (uint64_t)(le32(index) & 0x7fffffff) << shift;
    uint64_t end = (uint64_t)(le32(index + 4) & 0x7fffffff) << shift;
    if (begin >= end || end - begin > MAX_BLOCK) return 0;
    if (index[3] & 0x80)
        return end - begin >= pos % size + SECTOR && read_at(begin + pos % size, out, SECTOR);
    if (!read_at(begin, compressed, end - begin)) return 0;
    z_stream z = { .next_in = compressed, .avail_in = end - begin,
                   .next_out = block, .avail_out = size };
    if (inflateInit2(&z, -MAX_WBITS) != Z_OK) return 0;
    int status = inflate(&z, Z_FINISH);
    inflateEnd(&z);
    if (status != Z_STREAM_END || z.total_out < pos % size + SECTOR) return 0;
    memcpy(out, block + pos % size, SECTOR);
    return 1;
}

struct extent { uint32_t lba, bytes; };

static int lookup(struct extent dir, const char *name, struct extent *found) {
    uint8_t buf[SECTOR];
    // Both PSP directories are small. Bound the work even for malformed discs.
    for (unsigned i = 0; i < 16 && i * SECTOR < dir.bytes; ++i) {
        if (dir.lba > UINT32_MAX - i || !sector(dir.lba + i, buf)) return 0;
        for (unsigned off = 0; off < SECTOR && buf[off]; off += buf[off]) {
            const uint8_t *r = buf + off;
            if (r[0] < 34 || off + r[0] > SECTOR || 33 + r[32] > r[0]) return 0;
            size_t n = r[32];
            if (n >= 2 && !memcmp(r + 33 + n - 2, ";1", 2)) n -= 2;
            if (n == strlen(name) && !strncasecmp((const char *)r + 33, name, n)) {
                *found = (struct extent){le32(r + 2), le32(r + 10)};
                return 1;
            }
        }
    }
    return 0;
}

static int print_id(const uint8_t *p, size_t len) {
    if (len < 9) return 0;
    char id[10] = {0};
    for (int i = 0; i < 4; ++i) {
        if (p[i] < 'A' || p[i] > 'Z') return 0;
        id[i] = p[i];
    }
    if (p[4] == '-') { ++p; --len; }
    if (len < 9) return 0;
    for (int i = 4; i < 9; ++i) {
        if (p[i] < '0' || p[i] > '9') return 0;
        id[i] = p[i];
    }
    if (len > 9 && p[9] && p[9] != '|') return 0;
    puts(id);
    return 1;
}

static int identify(void) {
    uint8_t buf[SECTOR];
    if (!sector(16, buf) || memcmp(buf, "\1CD001\1", 7)) return 0;
    struct extent root = {le32(buf + 158), le32(buf + 166)}, game, file;
    if (lookup(root, "UMD_DATA.BIN", &file) && sector(file.lba, buf) &&
        print_id(buf, file.bytes < SECTOR ? file.bytes : SECTOR)) return 1;

    // Some repacks only retain PSP_GAME/PARAM.SFO. Read its DISC_ID field,
    // not arbitrary strings in other fields (titles, save IDs, etc.).
    if (!lookup(root, "PSP_GAME", &game) || !lookup(game, "PARAM.SFO", &file) ||
        !sector(file.lba, buf) || memcmp(buf, "\0PSF", 4)) return 0;
    size_t n = file.bytes < SECTOR ? file.bytes : SECTOR;
    uint32_t keys = le32(buf + 8), values = le32(buf + 12), count = le32(buf + 16);
    if (keys >= n || values >= n) return 0;
    for (unsigned i = 0; i < count && 20 + 16 * (i + 1) <= n; ++i) {
        const uint8_t *entry = buf + 20 + 16 * i;
        size_t key = keys + le16(entry);
        uint32_t offset = le32(entry + 12), len = le32(entry + 4);
        if (key + 8 <= n && !memcmp(buf + key, "DISC_ID", 8) &&
            offset < n - values && len <= n - values - offset)
            return print_id(buf + values + offset, len);
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2 || !(image = fopen(argv[1], "rb"))) return 1;
    if (!read_at(0, header, sizeof(header))) { fclose(image); return 1; }
#ifdef HAVE_CHD
    if (!memcmp(header, "MComprHD", 8)) {
        fclose(image);
        if (chd_open(argv[1], CHD_OPEN_READ, NULL, &chd) != CHDERR_NONE) return 1;
        int ok = identify();
        chd_close(chd);
        return !ok;
    }
#endif
    int ok = identify();
    fclose(image);
    return !ok;
}
