// tinyAccent (Apache-2.0): Ukrainian word stress, in context. scripts/tinyaccent-ffi/src/lib.rs.
#pragma once
#include <stddef.h>
#include <stdint.h>

typedef struct TinyAccent TinyAccent;

/// A .tacc model's bytes (copied) to an accentuator; NULL if they aren't one.
TinyAccent *tinyaccent_new(const uint8_t *model, size_t len);
/// UTF-8 text in, the text with U+0301 after each stressed vowel out (free with tinyaccent_string_free); NULL on error.
/// Safe to call from several threads on one accentuator.
char *tinyaccent_accentuate(const TinyAccent *ta, const char *text);
void tinyaccent_string_free(char *s);
void tinyaccent_free(TinyAccent *ta);
