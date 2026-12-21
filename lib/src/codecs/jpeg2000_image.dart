import 'dart:typed_data';

/// A JPEG 2000 frame decoded by [decodeJpeg2000].
class Jpeg2000Image {
  /// Creates a decoded image. [pixels] holds `width * height * components`
  /// samples, interleaved, rows top to bottom.
  const Jpeg2000Image({
    required this.width,
    required this.height,
    required this.components,
    required this.precision,
    required this.isSigned,
    required this.colorTransform,
    required this.pixels,
  });

  /// Columns.
  final int width;

  /// Rows.
  final int height;

  /// Samples per pixel.
  final int components;

  /// Bits per sample in the codestream (1 to 16).
  final int precision;

  /// Whether the samples are signed (two's complement).
  final bool isSigned;

  /// Whether the codestream carried a multiple component transform (RCT or
  /// ICT, that is `YBR_RCT` or `YBR_ICT` in DICOM), which the decoder has
  /// already reversed. Null when it could not be determined.
  final bool? colorTransform;

  /// The samples: 8 bits each when [precision] is at most 8, otherwise 16 bits
  /// little endian.
  final Uint8List pixels;

  /// Bytes per sample in [pixels].
  int get bytesPerSample => precision <= 8 ? 1 : 2;

  @override
  String toString() =>
      'Jpeg2000Image(${width}x$height, $components x $precision bit'
      '${isSigned ? ' signed' : ''})';
}

/// The JPEG 2000 data is invalid or uses a feature this package does not
/// support (for example subsampled components or more than 16 bits).
class Jpeg2000Exception implements Exception {
  /// Creates an exception with [message].
  const Jpeg2000Exception(this.message);

  /// What went wrong, in English.
  final String message;

  @override
  String toString() => 'Jpeg2000Exception: $message';
}
