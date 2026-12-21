import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dicom_tags/dicom_tags.dart';

/// Names of common transfer syntaxes, for error messages.
const Map<String, String> _syntaxNames = {
  '1.2.840.10008.1.2': 'Implicit VR Little Endian',
  '1.2.840.10008.1.2.1': 'Explicit VR Little Endian',
  '1.2.840.10008.1.2.1.99': 'Deflated Explicit VR Little Endian',
  '1.2.840.10008.1.2.2': 'Explicit VR Big Endian',
  '1.2.840.10008.1.2.4.50': 'JPEG Baseline (Process 1)',
  '1.2.840.10008.1.2.4.51': 'JPEG Extended (Process 2 and 4)',
  '1.2.840.10008.1.2.4.57': 'JPEG Lossless (Process 14)',
  '1.2.840.10008.1.2.4.70': 'JPEG Lossless (Process 14, SV1)',
  '1.2.840.10008.1.2.4.80': 'JPEG-LS Lossless',
  '1.2.840.10008.1.2.4.81': 'JPEG-LS Near-Lossless',
  '1.2.840.10008.1.2.4.90': 'JPEG 2000 Lossless',
  '1.2.840.10008.1.2.4.91': 'JPEG 2000',
  '1.2.840.10008.1.2.4.201': 'High-Throughput JPEG 2000 Lossless',
  '1.2.840.10008.1.2.4.202': 'High-Throughput JPEG 2000 RPCL Lossless',
  '1.2.840.10008.1.2.4.203': 'High-Throughput JPEG 2000',
  '1.2.840.10008.1.2.4.100': 'MPEG-2 Main Profile',
  '1.2.840.10008.1.2.4.101': 'MPEG-2 High Profile',
  '1.2.840.10008.1.2.4.102': 'MPEG-4 AVC/H.264 High Profile',
  '1.2.840.10008.1.2.4.103': 'MPEG-4 AVC/H.264 BD-compatible',
  '1.2.840.10008.1.2.4.107': 'HEVC/H.265 Main Profile',
  '1.2.840.10008.1.2.4.108': 'HEVC/H.265 Main 10 Profile',
  '1.2.840.10008.1.2.5': 'RLE Lossless',
};

/// The error raised for pixel data this package cannot show.
DicomImageException unsupportedSyntax(DicomImage image) {
  final uid = image.transferSyntaxUid;
  final name = _syntaxNames[uid] ?? image.compression.name;
  return DicomImageException(
    'Transfer syntax $uid ($name) is not supported yet',
  );
}

/// Whether [image] can be shown through the platform JPEG codec: JPEG
/// Baseline and 8-bit JPEG Extended.
bool canDecodeWithCodec(DicomImage image) {
  switch (image.compression) {
    case DicomCompression.jpegBaseline:
      return true;
    case DicomCompression.jpegExtended:
      return image.bitsStored <= 8 && image.bitsAllocated == 8;
    case DicomCompression.none:
    case DicomCompression.deflate:
    case DicomCompression.rle:
    case DicomCompression.jpegLossless:
    case DicomCompression.jpegLs:
    case DicomCompression.jpeg2000:
    case DicomCompression.other:
      return false;
  }
}

/// Decodes frame [index] of a JPEG-compressed [image] with the engine codec
/// and wraps the pixels in a [DicomFrame]. Must run on the UI isolate.
Future<DicomFrame> decodeWithCodec(DicomImage image, int index) async {
  final ui.Codec codec;
  try {
    codec = await ui.instantiateImageCodec(image.encodedFrame(index));
  } on Exception catch (e) {
    throw DicomImageException('Could not decode JPEG frame $index: $e');
  }
  try {
    final info = await codec.getNextFrame();
    final decoded = info.image;
    try {
      final data = await decoded.toByteData();
      if (data == null) {
        throw DicomImageException('Could not read pixels of JPEG frame $index');
      }
      final rgba = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final count = decoded.width * decoded.height;
      if (image.isColor) {
        final rgb = Uint8List(count * 3);
        for (var i = 0, o = 0; i < count; i++) {
          rgb[o++] = rgba[i * 4];
          rgb[o++] = rgba[i * 4 + 1];
          rgb[o++] = rgba[i * 4 + 2];
        }
        return image.frameFromPixels(
          rgb,
          bitsAllocated: 8,
          samplesPerPixel: 3,
          isSigned: false,
          photometricInterpretation: 'RGB',
        );
      }
      final gray = Uint8List(count);
      for (var i = 0; i < count; i++) {
        gray[i] = rgba[i * 4];
      }
      final mono1 = image.photometricInterpretation == 'MONOCHROME1';
      return image.frameFromPixels(
        gray,
        bitsAllocated: 8,
        samplesPerPixel: 1,
        isSigned: false,
        photometricInterpretation: mono1 ? 'MONOCHROME1' : 'MONOCHROME2',
      );
    } finally {
      decoded.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Decodes frame [index] of an [image] that the package decoders cannot
/// handle: with the engine codec when it is JPEG that the codec can do.
///
/// Throws [DicomImageException] for anything else.
Future<DicomFrame> decodeWithFallback(DicomImage image, int index) async {
  if (canDecodeWithCodec(image)) return decodeWithCodec(image, index);
  throw unsupportedSyntax(image);
}
