import 'dart:typed_data';

import '../jpeg2000_image.dart';

/// Whether the native library is available on this platform.
const bool nativeSupported = false;

/// Not available without `dart:ffi`.
Jpeg2000Image decodeNative(Uint8List data, int threads, bool? isSigned) =>
    throw UnsupportedError(
      'JPEG 2000 decoding needs dart:ffi, which is not available on the web',
    );

/// Not available without `dart:ffi`.
String nativeOpenJpegVersion() => throw UnsupportedError(
  'JPEG 2000 decoding needs dart:ffi, which is not available on the web',
);
