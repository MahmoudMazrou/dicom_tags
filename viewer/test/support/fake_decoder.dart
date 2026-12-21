import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';

/// A sendable decoder for JPEG 2000 that ignores the data and returns a frame
/// filled with [value]. It lets tests check that the explicit decoder list
/// reaches the decoding isolate (registrations do not cross isolates).
class FakeJpeg2000Decoder extends DicomFrameDecoder {
  /// Creates a decoder whose frames are filled with [value].
  const FakeJpeg2000Decoder(this.value);

  /// The 16-bit value of every pixel.
  final int value;

  @override
  String get name => 'Fake';

  @override
  bool canDecode(DicomPixelInfo info) =>
      info.compression == DicomCompression.jpeg2000;

  @override
  DicomDecodedPixels decode(DicomPixelInfo info, Uint8List encodedFrame) {
    final words = Uint16List(info.rows * info.columns)
      ..fillRange(0, info.rows * info.columns, value);
    return DicomDecodedPixels(words.buffer.asUint8List());
  }
}
