/*
 * Copyright (c) 2026 Mahmoud Mazrou. MIT License (see LICENSE).
 */
#include "dicom_tags_codecs.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "openjpeg.h"

/* Largest image accepted, in samples (width * height * components). A guard
 * against streams that declare absurd sizes; OpenJPEG needs 4 bytes per sample
 * while decoding. */
#define DTC_MAX_SAMPLES ((uint64_t)1 << 28)

#define DTC_OK 0
#define DTC_ERR_FORMAT 1
#define DTC_ERR_DECODE 2
#define DTC_ERR_UNSUPPORTED 3
#define DTC_ERR_MEMORY 4

static void set_error(dtc_image* image, const char* format, ...) {
  va_list args;
  va_start(args, format);
  vsnprintf(image->error, DTC_ERROR_LENGTH, format, args);
  va_end(args);
}

/* ---- memory stream ----------------------------------------------------- */

typedef struct memory_source {
  const uint8_t* data;
  size_t length;
  size_t position;
} memory_source;

static OPJ_SIZE_T memory_read(void* buffer, OPJ_SIZE_T count, void* user) {
  memory_source* source = (memory_source*)user;
  size_t available = source->length - source->position;
  if (available == 0) return (OPJ_SIZE_T)-1;
  if (count > available) count = available;
  memcpy(buffer, source->data + source->position, count);
  source->position += count;
  return count;
}

static OPJ_OFF_T memory_skip(OPJ_OFF_T count, void* user) {
  memory_source* source = (memory_source*)user;
  if (count < 0) {
    size_t back = (size_t)(-count);
    if (back > source->position) back = source->position;
    source->position -= back;
    return -(OPJ_OFF_T)back;
  }
  size_t forward = source->length - source->position;
  if ((uint64_t)count < forward) forward = (size_t)count;
  source->position += forward;
  return (OPJ_OFF_T)forward;
}

static OPJ_BOOL memory_seek(OPJ_OFF_T offset, void* user) {
  memory_source* source = (memory_source*)user;
  if (offset < 0 || (uint64_t)offset > source->length) return OPJ_FALSE;
  source->position = (size_t)offset;
  return OPJ_TRUE;
}

/* ---- OpenJPEG messages ------------------------------------------------- */

static void on_error(const char* message, void* user) {
  dtc_image* image = (dtc_image*)user;
  if (image->error[0] != '\0') return; /* keep the first (root) cause */
  snprintf(image->error, DTC_ERROR_LENGTH, "%s", message);
  size_t n = strlen(image->error);
  while (n > 0 && (image->error[n - 1] == '\n' || image->error[n - 1] == '\r')) {
    image->error[--n] = '\0';
  }
}

static void on_ignored(const char* message, void* user) {
  (void)message;
  (void)user;
}

/* ---- codestream inspection --------------------------------------------- */

static uint32_t be32(const uint8_t* p) {
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) |
         (uint32_t)p[3];
}

/* Offset of the codestream (the SOC marker) inside data, or -1. */
static int64_t codestream_offset(const uint8_t* data, size_t length) {
  static const uint8_t j2k[4] = {0xFF, 0x4F, 0xFF, 0x51};
  static const uint8_t jp2[12] = {0x00, 0x00, 0x00, 0x0C, 0x6A, 0x50,
                                  0x20, 0x20, 0x0D, 0x0A, 0x87, 0x0A};
  if (length >= 4 && memcmp(data, j2k, 4) == 0) return 0;
  if (length < 12 || memcmp(data, jp2, 12) != 0) return -1;
  size_t pos = 0;
  while (pos + 8 <= length) {
    uint64_t size = be32(data + pos);
    size_t header = 8;
    if (size == 1) {
      if (pos + 16 > length) return -1;
      size = ((uint64_t)be32(data + pos + 8) << 32) | be32(data + pos + 12);
      header = 16;
    } else if (size == 0) {
      size = length - pos;
    }
    if (size < header) return -1;
    if (memcmp(data + pos + 4, "jp2c", 4) == 0) {
      return (int64_t)(pos + header);
    }
    if (size > length - pos) return -1;
    pos += (size_t)size;
  }
  return -1;
}

/* The multiple component transform flag of the main COD marker: 1, 0, or -1
 * when it cannot be read. */
static int32_t read_color_transform(const uint8_t* data, size_t length) {
  int64_t start = codestream_offset(data, length);
  if (start < 0) return -1;
  size_t pos = (size_t)start + 2; /* after SOC */
  while (pos + 4 <= length) {
    if (data[pos] != 0xFF) return -1;
    uint8_t marker = data[pos + 1];
    if (marker == 0x90 || marker == 0x93) return -1; /* SOT or SOD: no COD */
    size_t segment = ((size_t)data[pos + 2] << 8) | data[pos + 3];
    if (segment < 2) return -1;
    if (marker == 0x52) { /* COD: Lcod Scod prog layers(2) mct */
      if (segment < 12 || pos + 9 > length) return -1;
      return data[pos + 8] != 0 ? 1 : 0;
    }
    pos += 2 + segment;
  }
  return -1;
}

/* ---- sample conversion ------------------------------------------------- */

/* Value of a sample as the output representation sees it. When the dataset
 * and the codestream disagree about signedness, the sample is reinterpreted
 * as a two's complement number of `precision` bits (unsigned to signed) or
 * masked to its bit pattern (signed to unsigned), which is what DICOM readers
 * do. */
static inline uint32_t convert_sample(OPJ_INT32 value, int32_t mode,
                                      uint32_t mask, uint32_t sign_bit) {
  uint32_t v = (uint32_t)value;
  if (mode == 0) return v;
  v &= mask;
  if (mode == 1 && (v & sign_bit) != 0) v |= ~mask; /* sign extend */
  return v;
}

/* mode: 0 as coded, 1 unsigned -> signed, 2 signed -> unsigned. */
static void pack_samples(const opj_image_t* source, int32_t bytes, int32_t mode,
                         uint8_t* out, size_t pixels) {
  const uint32_t n = source->numcomps;
  const uint32_t precision = source->comps[0].prec;
  const uint32_t mask = precision >= 32 ? 0xFFFFFFFFu : ((1u << precision) - 1u);
  const uint32_t sign_bit = 1u << (precision - 1u);
  for (uint32_t c = 0; c < n; c++) {
    const OPJ_INT32* a = source->comps[c].data;
    if (bytes == 1) {
      for (size_t i = 0; i < pixels; i++) {
        out[i * n + c] = (uint8_t)convert_sample(a[i], mode, mask, sign_bit);
      }
    } else {
      /* 16 bit, little endian whatever the host. */
      for (size_t i = 0; i < pixels; i++) {
        uint32_t v = convert_sample(a[i], mode, mask, sign_bit);
        size_t o = (i * n + c) * 2;
        out[o] = (uint8_t)(v & 0xFF);
        out[o + 1] = (uint8_t)((v >> 8) & 0xFF);
      }
    }
  }
}

/* ---- public API -------------------------------------------------------- */

DTC_EXPORT int32_t dtc_decode(const uint8_t* data, size_t length,
                              int32_t threads, int32_t signedness,
                              dtc_image* image) {
  if (image == NULL) return DTC_ERR_FORMAT;
  memset(image, 0, sizeof(*image));
  image->color_transform = -1;

  if (data == NULL || length == 0) {
    set_error(image, "The frame is empty");
    return DTC_ERR_FORMAT;
  }
  OPJ_CODEC_FORMAT format;
  if (codestream_offset(data, length) < 0) {
    set_error(image, "Not a JPEG 2000 codestream or JP2 file");
    return DTC_ERR_FORMAT;
  }
  format = data[0] == 0xFF ? OPJ_CODEC_J2K : OPJ_CODEC_JP2;

  int32_t status = DTC_ERR_DECODE;
  memory_source source = {data, length, 0};
  opj_stream_t* stream = NULL;
  opj_codec_t* codec = NULL;
  opj_image_t* decoded = NULL;

  stream = opj_stream_create(
      length < OPJ_J2K_STREAM_CHUNK_SIZE ? length : OPJ_J2K_STREAM_CHUNK_SIZE,
      OPJ_TRUE);
  codec = opj_create_decompress(format);
  if (stream == NULL || codec == NULL) {
    set_error(image, "Out of memory");
    status = DTC_ERR_MEMORY;
    goto done;
  }
  opj_stream_set_user_data(stream, &source, NULL);
  opj_stream_set_user_data_length(stream, length);
  opj_stream_set_read_function(stream, memory_read);
  opj_stream_set_skip_function(stream, memory_skip);
  opj_stream_set_seek_function(stream, memory_seek);

  opj_set_error_handler(codec, on_error, image);
  opj_set_warning_handler(codec, on_ignored, NULL);
  opj_set_info_handler(codec, on_ignored, NULL);

  opj_dparameters_t parameters;
  opj_set_default_decoder_parameters(&parameters);
  /* The palette and channel definitions of a JP2 wrapper are not used by
   * DICOM: the dataset carries them. */
  parameters.flags |= OPJ_DPARAMETERS_IGNORE_PCLR_CMAP_CDEF_FLAG;
  if (!opj_setup_decoder(codec, &parameters)) {
    set_error(image, "Could not set up the decoder");
    goto done;
  }
  if (threads > 1) opj_codec_set_threads(codec, threads);

  if (!opj_read_header(stream, codec, &decoded) || decoded == NULL) {
    if (image->error[0] == '\0') set_error(image, "Invalid JPEG 2000 header");
    goto done;
  }

  /* Validate before allocating the sample buffers. */
  const OPJ_UINT32 n = decoded->numcomps;
  if (n < 1 || n > 4 || decoded->comps == NULL) {
    set_error(image, "%u components are not supported (1 to 4)", (unsigned)n);
    status = DTC_ERR_UNSUPPORTED;
    goto done;
  }
  const opj_image_comp_t* first = &decoded->comps[0];
  uint64_t width = decoded->x1 > decoded->x0 ? decoded->x1 - decoded->x0 : 0;
  uint64_t height = decoded->y1 > decoded->y0 ? decoded->y1 - decoded->y0 : 0;
  if (width == 0 || height == 0 || width > INT32_MAX || height > INT32_MAX) {
    set_error(image, "Invalid image size %llu x %llu", (unsigned long long)width,
              (unsigned long long)height);
    goto done;
  }
  for (OPJ_UINT32 c = 0; c < n; c++) {
    const opj_image_comp_t* comp = &decoded->comps[c];
    if (comp->dx != 1 || comp->dy != 1) {
      set_error(image,
                "Component %u is subsampled (%ux%u): not supported", (unsigned)c,
                (unsigned)comp->dx, (unsigned)comp->dy);
      status = DTC_ERR_UNSUPPORTED;
      goto done;
    }
    if (comp->prec != first->prec || comp->sgnd != first->sgnd) {
      set_error(image,
                "Components differ in precision or signedness: not supported");
      status = DTC_ERR_UNSUPPORTED;
      goto done;
    }
  }
  if (first->prec < 1 || first->prec > 16) {
    set_error(image, "Precision %u bits is not supported (1 to 16)",
              (unsigned)first->prec);
    status = DTC_ERR_UNSUPPORTED;
    goto done;
  }
  if (width * height * n > DTC_MAX_SAMPLES) {
    set_error(image, "Image %llu x %llu x %u is too large",
              (unsigned long long)width, (unsigned long long)height,
              (unsigned)n);
    status = DTC_ERR_UNSUPPORTED;
    goto done;
  }

  if (!opj_decode(codec, stream, decoded) ||
      !opj_end_decompress(codec, stream)) {
    if (image->error[0] == '\0') set_error(image, "Could not decode the image");
    goto done;
  }

  /* After decoding, check the buffers again: the component sizes are final. */
  for (OPJ_UINT32 c = 0; c < n; c++) {
    const opj_image_comp_t* comp = &decoded->comps[c];
    if (comp->data == NULL || comp->w != width || comp->h != height) {
      set_error(image, "The decoded components have inconsistent sizes");
      status = DTC_ERR_UNSUPPORTED;
      goto done;
    }
  }

  int32_t bytes = first->prec <= 8 ? 1 : 2;
  size_t pixels = (size_t)width * (size_t)height;
  size_t total = pixels * n * (size_t)bytes;
  uint8_t* out = (uint8_t*)malloc(total);
  if (out == NULL) {
    set_error(image, "Out of memory");
    status = DTC_ERR_MEMORY;
    goto done;
  }
  int32_t coded_signed = first->sgnd ? 1 : 0;
  int32_t output_signed = signedness < 0 ? coded_signed : (signedness ? 1 : 0);
  int32_t mode = output_signed == coded_signed ? 0 : (output_signed ? 1 : 2);
  pack_samples(decoded, bytes, mode, out, pixels);

  image->width = (int32_t)width;
  image->height = (int32_t)height;
  image->components = (int32_t)n;
  image->precision = (int32_t)first->prec;
  image->is_signed = output_signed;
  image->bytes_per_sample = bytes;
  image->color_transform = read_color_transform(data, length);
  image->data = out;
  image->data_length = total;
  image->error[0] = '\0';
  status = DTC_OK;

done:
  if (decoded != NULL) opj_image_destroy(decoded);
  if (codec != NULL) opj_destroy_codec(codec);
  if (stream != NULL) opj_stream_destroy(stream);
  if (status != DTC_OK && image->error[0] == '\0') {
    set_error(image, "Could not decode the image");
  }
  return status;
}

DTC_EXPORT void dtc_release(dtc_image* image) {
  if (image == NULL) return;
  free(image->data);
  memset(image, 0, sizeof(*image));
}

DTC_EXPORT const char* dtc_openjpeg_version(void) { return opj_version(); }
