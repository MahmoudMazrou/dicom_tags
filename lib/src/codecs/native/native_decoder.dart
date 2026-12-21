import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../jpeg2000_image.dart';
import 'bindings.dart';

/// Whether the native library is available on this platform.
const bool nativeSupported = true;

/// Decodes [data] through the native library.
Jpeg2000Image decodeNative(Uint8List data, int threads, bool? isSigned) {
  if (data.isEmpty) {
    throw const Jpeg2000Exception('The frame is empty');
  }
  final input = malloc<Uint8>(data.length);
  final image = calloc<DtcImage>();
  try {
    input.asTypedList(data.length).setAll(0, data);
    final status = dtcDecode(
      input,
      data.length,
      threads,
      isSigned == null ? -1 : (isSigned ? 1 : 0),
      image,
    );
    final ref = image.ref;
    if (status != 0) {
      throw Jpeg2000Exception(_errorMessage(ref));
    }
    return Jpeg2000Image(
      width: ref.width,
      height: ref.height,
      components: ref.components,
      precision: ref.precision,
      isSigned: ref.isSigned != 0,
      colorTransform: ref.colorTransform < 0 ? null : ref.colorTransform != 0,
      pixels: Uint8List.fromList(ref.data.asTypedList(ref.dataLength)),
    );
  } finally {
    dtcRelease(image);
    calloc.free(image);
    malloc.free(input);
  }
}

/// The OpenJPEG version linked into the native library.
String nativeOpenJpegVersion() =>
    dtcOpenJpegVersion().cast<Utf8>().toDartString();

String _errorMessage(DtcImage image) {
  final bytes = <int>[];
  for (var i = 0; i < dtcErrorLength; i++) {
    final b = image.error[i];
    if (b == 0) break;
    bytes.add(b);
  }
  return bytes.isEmpty
      ? 'Could not decode the image'
      : String.fromCharCodes(bytes);
}
