## 0.1.0

First release.

- `DicomJpeg2000Decoder`: a `DicomFrameDecoder` for `dicom_tags` that decodes
  JPEG 2000 (transfer syntaxes `.4.90` to `.4.93`) and High-Throughput JPEG 2000
  (`.4.201` to `.4.203`) with OpenJPEG 2.5.4 through `dart:ffi`.
- `DicomTagsCodecs.register()` to use it without a `decoders` argument.
- `decodeJpeg2000`: decodes a bare codestream or JP2 file to interleaved 8 or 16
  bit samples (up to 16 bits, 1 to 4 components, signed or unsigned).
- Built by build hooks (native assets): no manual setup on Android, iOS, macOS,
  Windows and Linux. Android libraries are 16 KB page aligned.
- Compiles for the web, where nothing is decoded (`canDecode` is false).
