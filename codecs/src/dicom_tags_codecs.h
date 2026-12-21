/*
 * dicom_tags_codecs: a small C layer over OpenJPEG for decoding JPEG 2000 and
 * High-Throughput JPEG 2000 from memory.
 *
 * Copyright (c) 2026 Mahmoud Mazrou. MIT License (see LICENSE). OpenJPEG is
 * distributed under its own BSD 2-Clause license (see THIRD_PARTY_NOTICES.md).
 */
#ifndef DICOM_TAGS_CODECS_H_
#define DICOM_TAGS_CODECS_H_

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
#define DTC_EXPORT __declspec(dllexport)
#else
#define DTC_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

#define DTC_ERROR_LENGTH 256

/* Result of dtc_decode. The caller allocates (and zeroes) it; the layout is
 * mirrored by the Dart bindings in lib/src/native/bindings.dart. */
typedef struct dtc_image {
  /* Samples per row and number of rows. */
  int32_t width;
  int32_t height;
  /* Number of components (samples per pixel). */
  int32_t components;
  /* Bits per sample in the codestream (1 to 16). */
  int32_t precision;
  /* 1 when the samples in data are signed (two's complement). */
  int32_t is_signed;
  /* Bytes per sample in data: 1 when precision <= 8, otherwise 2. */
  int32_t bytes_per_sample;
  /* 1 when the codestream carries a multiple component transform (RCT or
   * ICT), which the decoder has already reversed, 0 when it does not, -1 when
   * it could not be determined. */
  int32_t color_transform;
  int32_t reserved;
  /* width * height * components samples, interleaved, rows top to bottom,
   * little endian. Allocated by dtc_decode, released by dtc_release. */
  uint8_t* data;
  size_t data_length;
  /* NUL-terminated message when dtc_decode failed. */
  char error[DTC_ERROR_LENGTH];
} dtc_image;

/* Decodes a JPEG 2000 codestream (starting FF 4F FF 51) or a JP2 file held in
 * memory. threads <= 1 decodes on the calling thread.
 *
 * signedness: -1 keeps the signedness of the codestream; 0 or 1 asks for
 * unsigned or signed output. When it differs from the codestream, the samples
 * are reinterpreted as `precision` bit two's complement numbers (some DICOM
 * files code signed pixels as unsigned).
 *
 * Returns 0 on success and fills image; returns a non-zero code on failure and
 * fills image->error. Never aborts on corrupt input. */
DTC_EXPORT int32_t dtc_decode(const uint8_t* data, size_t length,
                              int32_t threads, int32_t signedness,
                              dtc_image* image);

/* Frees image->data and clears the structure. Safe to call twice. */
DTC_EXPORT void dtc_release(dtc_image* image);

/* The OpenJPEG version this library was built with, for example "2.5.4". */
DTC_EXPORT const char* dtc_openjpeg_version(void);

#endif /* DICOM_TAGS_CODECS_H_ */
