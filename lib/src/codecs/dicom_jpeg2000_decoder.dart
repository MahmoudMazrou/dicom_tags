import 'dart:typed_data';

import '../pixel/dicom_frame_decoder.dart';
import '../pixel/dicom_image_exception.dart';
import '../pixel/dicom_pixel_info.dart';

import 'jpeg2000.dart';
import 'jpeg2000_image.dart';

/// Decodes JPEG 2000 and High-Throughput JPEG 2000 frames with OpenJPEG.
///
/// Handles the transfer syntaxes `1.2.840.10008.1.2.4.90` to `.93` (JPEG 2000
/// lossless and lossy, with and without part 2 extensions) and
/// `1.2.840.10008.1.2.4.201` to `.203` (High-Throughput JPEG 2000).
///
/// The decoder holds no native state, so it is `const` and can be sent to
/// other isolates. The native library is opened lazily in each isolate that
/// decodes. On the web [canDecode] is always false: there is no `dart:ffi`.
///
/// ```dart
/// final image = DicomImage.parse(bytes);
/// final rgba = image.renderRgba(
///   0,
///   decoders: const [DicomJpeg2000Decoder()],
/// );
/// ```
class DicomJpeg2000Decoder extends DicomFrameDecoder {
  /// Creates a decoder. [threads] above 1 lets OpenJPEG decode one frame on
  /// that many threads; the default decodes on the calling thread.
  const DicomJpeg2000Decoder({this.threads = 1});

  /// Threads OpenJPEG may use for one frame.
  final int threads;

  /// The transfer syntax UIDs this decoder accepts.
  static const Set<String> transferSyntaxes = {
    '1.2.840.10008.1.2.4.90', // JPEG 2000 Image Compression (Lossless Only)
    '1.2.840.10008.1.2.4.91', // JPEG 2000 Image Compression
    '1.2.840.10008.1.2.4.92', // JPEG 2000 Part 2 Multi-component (Lossless)
    '1.2.840.10008.1.2.4.93', // JPEG 2000 Part 2 Multi-component
    '1.2.840.10008.1.2.4.201', // High-Throughput JPEG 2000 (Lossless Only)
    '1.2.840.10008.1.2.4.202', // High-Throughput JPEG 2000 with RPCL (Lossless)
    '1.2.840.10008.1.2.4.203', // High-Throughput JPEG 2000
  };

  @override
  String get name => 'OpenJPEG';

  @override
  bool canDecode(DicomPixelInfo info) =>
      isJpeg2000Supported &&
      transferSyntaxes.contains(info.transferSyntaxUid.trim());

  @override
  DicomDecodedPixels decode(DicomPixelInfo info, Uint8List encodedFrame) {
    final Jpeg2000Image image;
    try {
      image = decodeJpeg2000(
        encodedFrame,
        threads: threads,
        isSigned: info.isSigned,
      );
    } on Jpeg2000Exception catch (e) {
      throw DicomImageException(e.message);
    }
    if (image.width != info.columns || image.height != info.rows) {
      throw DicomImageException(
        'JPEG 2000 is ${image.width} x ${image.height}, the dataset says '
        '${info.columns} x ${info.rows}',
      );
    }
    if (image.components != info.samplesPerPixel) {
      throw DicomImageException(
        'JPEG 2000 has ${image.components} components, the dataset says '
        '${info.samplesPerPixel}',
      );
    }
    return DicomDecodedPixels(
      image.pixels,
      bitsAllocated: image.bytesPerSample * 8,
      samplesPerPixel: image.components,
      isSigned: image.isSigned,
      photometricInterpretation: _photometric(info, image),
    );
  }

  /// `RGB` when the data is now RGB: the codestream reversed a color transform
  /// (YBR_ICT, YBR_RCT), or the dataset says RGB or one of those. Null (same as
  /// the dataset) otherwise, for example `MONOCHROME2`, `PALETTE COLOR` or
  /// `YBR_FULL` without a codestream transform.
  static String? _photometric(DicomPixelInfo info, Jpeg2000Image image) {
    if (image.components != 3) return null;
    final pi = info.photometricInterpretation.trim();
    if (image.colorTransform == true ||
        pi == 'RGB' ||
        pi == 'YBR_ICT' ||
        pi == 'YBR_RCT') {
      return 'RGB';
    }
    return null;
  }
}

/// Registers the decoders of this package with `dicom_tags`.
abstract final class DicomTagsCodecs {
  /// Adds [DicomJpeg2000Decoder] to [DicomFrameDecoder.registered] in the
  /// current isolate, so `DicomImage.decodeFrame` and `renderRgba` decode JPEG
  /// 2000 without a `decoders` argument. Registering twice is harmless.
  ///
  /// The list is per isolate: call it again in each isolate that decodes.
  static void register() =>
      DicomFrameDecoder.register(const DicomJpeg2000Decoder());
}
