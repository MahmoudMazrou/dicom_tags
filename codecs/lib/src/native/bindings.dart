// ignore_for_file: public_member_api_docs

// Bindings to src/dicom_tags_codecs.h. The library is built by hook/build.dart
// and resolved by the native assets system under this file's URI.
import 'dart:ffi';

/// `dtc_image` in `src/dicom_tags_codecs.h`.
final class DtcImage extends Struct {
  @Int32()
  external int width;

  @Int32()
  external int height;

  @Int32()
  external int components;

  @Int32()
  external int precision;

  @Int32()
  external int isSigned;

  @Int32()
  external int bytesPerSample;

  @Int32()
  external int colorTransform;

  @Int32()
  external int reserved;

  external Pointer<Uint8> data;

  @Size()
  external int dataLength;

  @Array(256)
  external Array<Uint8> error;
}

/// Length of [DtcImage.error].
const int dtcErrorLength = 256;

@Native<Int32 Function(Pointer<Uint8>, Size, Int32, Int32, Pointer<DtcImage>)>(
  symbol: 'dtc_decode',
)
external int dtcDecode(
  Pointer<Uint8> data,
  int length,
  int threads,
  int signedness,
  Pointer<DtcImage> image,
);

@Native<Void Function(Pointer<DtcImage>)>(symbol: 'dtc_release')
external void dtcRelease(Pointer<DtcImage> image);

@Native<Pointer<Uint8> Function()>(symbol: 'dtc_openjpeg_version')
external Pointer<Uint8> dtcOpenJpegVersion();
