/* OpenJPEG private build configuration for dicom_tags_codecs. Written for this
 * package; OpenJPEG itself is vendored unmodified in ../third_party. */
#ifndef OPJ_CONFIG_PRIVATE_H_INCLUDED
#define OPJ_CONFIG_PRIVATE_H_INCLUDED

#define OPJ_PACKAGE_VERSION "2.5.4"

#if defined(_WIN32)
/* Windows (MSVC and MinGW): _aligned_malloc from <malloc.h>. */
#define OPJ_HAVE_MALLOC_H
#define OPJ_HAVE__ALIGNED_MALLOC
#else
/* Android, iOS, macOS and Linux provide posix_memalign and fseeko. */
#define OPJ_HAVE_POSIX_MEMALIGN
#define OPJ_HAVE_FSEEKO
#if !defined(_POSIX_C_SOURCE) && !defined(__APPLE__)
#define _POSIX_C_SOURCE 200112L
#endif
#endif

/* Every supported target (arm, arm64, x86, x86_64) is little endian, so
 * OPJ_BIG_ENDIAN stays undefined. */

#endif
