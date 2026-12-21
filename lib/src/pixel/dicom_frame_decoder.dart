import 'dart:typed_data';

import 'dicom_pixel_info.dart';

/// Pixels produced by a [DicomFrameDecoder]: native layout, little endian,
/// samples interleaved, rows top to bottom.
///
/// Null fields mean "same as the dataset".
class DicomDecodedPixels {
  /// Creates a decoder result.
  const DicomDecodedPixels(
    this.pixels, {
    this.bitsAllocated,
    this.samplesPerPixel,
    this.isSigned,
    this.photometricInterpretation,
  });

  /// The samples of one frame.
  final Uint8List pixels;

  /// Bits per sample in [pixels] (8, 16 or 32), when it differs from the
  /// dataset.
  final int? bitsAllocated;

  /// Samples per pixel in [pixels], when it differs from the dataset.
  final int? samplesPerPixel;

  /// Whether the samples are signed, when it differs from the dataset.
  final bool? isSigned;

  /// Photometric Interpretation of [pixels], for example `RGB` after a color
  /// transform.
  final String? photometricInterpretation;
}

/// Decodes compressed frames the core cannot decode itself (for example
/// JPEG 2000 through a native library).
///
/// Implementations must be sendable to other isolates: keep no native handles
/// in fields and open them lazily.
///
/// ```dart
/// DicomFrameDecoder.register(const MyJpeg2000Decoder());
/// final frame = image.decodeFrame(0);
/// ```
abstract class DicomFrameDecoder {
  /// Creates a decoder.
  const DicomFrameDecoder();

  /// A short name used in error messages, for example `OpenJPEG`.
  String get name;

  /// Whether this decoder handles the frames described by [info], usually by
  /// looking at `info.compression` or `info.transferSyntaxUid`.
  bool canDecode(DicomPixelInfo info);

  /// Decodes [encodedFrame], the bytes `DicomImage.encodedFrame` returns.
  ///
  /// Throws on invalid data; the exception is wrapped in a
  /// `DicomImageException` that names the decoder.
  DicomDecodedPixels decode(DicomPixelInfo info, Uint8List encodedFrame);

  /// Decoders used in this isolate when none are passed explicitly.
  static List<DicomFrameDecoder> get registered =>
      List.unmodifiable(_registered);

  /// Adds [decoder] to [registered]. A decoder of the same runtime type that
  /// is already registered is kept and [decoder] is ignored.
  ///
  /// The list is per isolate: register again in each isolate that decodes.
  static void register(DicomFrameDecoder decoder) {
    final type = decoder.runtimeType;
    if (_registered.any((d) => d.runtimeType == type)) return;
    _registered.add(decoder);
  }

  static final List<DicomFrameDecoder> _registered = [];
}
