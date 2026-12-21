import 'dart:typed_data';

import 'jpeg2000_image.dart';
import 'native/native_decoder_stub.dart'
    if (dart.library.ffi) 'native/native_decoder.dart'
    as native;

/// Whether JPEG 2000 can be decoded on this platform: true wherever `dart:ffi`
/// exists (Android, iOS, macOS, Windows, Linux and the Dart VM), false on the
/// web.
bool get isJpeg2000Supported => native.nativeSupported;

/// The version of the OpenJPEG library built into this package, for example
/// `2.5.4`. Throws [UnsupportedError] on the web.
String get openJpegVersion => native.nativeOpenJpegVersion();

/// Decodes a JPEG 2000 codestream (a frame of encapsulated DICOM pixel data,
/// starting with `FF 4F FF 51`) or a JP2 file. High-Throughput JPEG 2000
/// (HTJ2K) is decoded the same way.
///
/// Samples are returned interleaved, 8 bits each when the precision is at most
/// 8 and 16 bits little endian otherwise. Signed data is two's complement.
/// The call blocks while decoding: run it in an isolate for large images.
///
/// [threads] above 1 lets OpenJPEG decode code blocks on that many threads.
///
/// [isSigned] asks for signed or unsigned samples whatever the codestream says
/// (null keeps the codestream's choice). DICOM files sometimes code signed
/// pixels as unsigned; the samples are then reinterpreted as two's complement
/// numbers of [Jpeg2000Image.precision] bits, as other DICOM readers do.
///
/// Throws [Jpeg2000Exception] when the data is invalid or unsupported, and
/// [UnsupportedError] on the web.
Jpeg2000Image decodeJpeg2000(
  Uint8List data, {
  int threads = 1,
  bool? isSigned,
}) => native.decodeNative(data, threads, isSigned);
