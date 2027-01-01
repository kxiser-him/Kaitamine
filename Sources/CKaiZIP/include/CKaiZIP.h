#ifndef CKAI_ZIP_H
#define CKAI_ZIP_H
#include <stdint.h>
#include <stddef.h>

/// Accept exactly one raw DEFLATE stream with no trailing bytes.
/// Returns 0 on malformed input or when the decoded length differs.
int kai_inflate_entry(const uint8_t *input, size_t length,
                      uint8_t *output, size_t capacity, size_t expected);
uint32_t kai_zip_crc32(const uint8_t *bytes, size_t length);
#endif
