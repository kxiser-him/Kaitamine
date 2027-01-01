#include "CKaiZIP.h"
#include <limits.h>
#include <zlib.h>

int kai_inflate_entry(const uint8_t *input, size_t length,
                      uint8_t *output, size_t capacity, size_t expected) {
    if (!input || !output || length > UINT_MAX || capacity > UINT_MAX || expected >= capacity)
        return 0;
    z_stream stream = {0};
    stream.next_in = (Bytef *)input;
    stream.avail_in = (uInt)length;
    stream.next_out = output;
    stream.avail_out = (uInt)capacity;
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK)
        return 0;
    int ok = inflate(&stream, Z_FINISH) == Z_STREAM_END &&
             stream.total_in == length && stream.total_out == expected;
    inflateEnd(&stream);
    return ok;
}

uint32_t kai_zip_crc32(const uint8_t *bytes, size_t length) {
    return (uint32_t)crc32_z(0, bytes, length);
}
