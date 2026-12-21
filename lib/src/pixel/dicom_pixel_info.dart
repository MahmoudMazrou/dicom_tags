import 'dart:math' as math;
import 'dart:typed_data';

import '../codecs/dicom_jpeg2000_decoder.dart';
import 'codecs/jpeg_lossless.dart';
import 'codecs/rle.dart';
import 'jpeg/jpeg_dct.dart';
import 'jpeg/jpeg_ls.dart';
import 'dicom_compression.dart';
import 'dicom_frame.dart';
import 'dicom_frame_decoder.dart';
import 'dicom_image_exception.dart';
import 'dicom_window.dart';
import 'pixel_layout.dart';

/// Everything needed to decode the frames of one image, without the dataset.
///
/// Get it from [DicomImage.pixelInfo]. It is immutable and holds no view into
/// the file it came from (palette tables are copies), so it is cheap to send to
/// another isolate together with a copy of one encoded frame:
///
/// ```dart
/// final info = image.pixelInfo;
/// final bytes = Uint8List.fromList(image.encodedFrame(0)); // copy
/// final frame = await Isolate.run(() => info.decode(bytes));
/// ```
///
/// [decode] gives the same frame as `DicomImage.decodeFrame`.
class DicomPixelInfo {
  /// Creates the description of an image.
  ///
  /// Throws [DicomImageException] when the attributes are invalid. Palette
  /// tables must not be views of other buffers if the object is to be sent
  /// between isolates cheaply.
  DicomPixelInfo({
    required this.rows,
    required this.columns,
    required this.samplesPerPixel,
    required this.bitsAllocated,
    required this.bitsStored,
    required this.highBit,
    required this.isSigned,
    required this.photometricInterpretation,
    required this.transferSyntaxUid,
    this.planarConfiguration = 0,
    this.rescaleSlope = 1,
    this.rescaleIntercept = 0,
    this.voiFunction = DicomVoiFunction.linear,
    this.paddingValue,
    this.isBigEndian = false,
    this.paletteFirst = 0,
    this.paletteRed,
    this.paletteGreen,
    this.paletteBlue,
  }) : compression = DicomCompression.fromTransferSyntax(transferSyntaxUid) {
    if (rows < 1 || columns < 1 || samplesPerPixel < 1 || bitsAllocated < 1) {
      throw const DicomImageException('Image size or sample layout is invalid');
    }
    if (bitsStored < 1 ||
        bitsStored > bitsAllocated ||
        highBit < bitsStored - 1 ||
        highBit >= bitsAllocated) {
      throw DicomImageException(
        'Bits Stored $bitsStored and High Bit $highBit do not fit Bits '
        'Allocated $bitsAllocated',
      );
    }
  }

  /// Rows `(0028,0010)`.
  final int rows;

  /// Columns `(0028,0011)`.
  final int columns;

  /// Samples per Pixel `(0028,0002)`.
  final int samplesPerPixel;

  /// Bits Allocated `(0028,0100)`.
  final int bitsAllocated;

  /// Bits Stored `(0028,0101)`.
  final int bitsStored;

  /// High Bit `(0028,0102)`.
  final int highBit;

  /// Whether stored values are signed.
  final bool isSigned;

  /// Photometric Interpretation `(0028,0004)`.
  final String photometricInterpretation;

  /// Planar Configuration `(0028,0006)`.
  final int planarConfiguration;

  /// Rescale Slope `(0028,1053)`.
  final double rescaleSlope;

  /// Rescale Intercept `(0028,1052)`.
  final double rescaleIntercept;

  /// VOI LUT Function `(0028,1056)`.
  final DicomVoiFunction voiFunction;

  /// Pixel Padding Value `(0028,0120)` as stored in the dataset, if any.
  final int? paddingValue;

  /// Transfer Syntax UID.
  final String transferSyntaxUid;

  /// Pixel encoding from [transferSyntaxUid].
  final DicomCompression compression;

  /// Whether native 16 and 32 bit words are big endian.
  final bool isBigEndian;

  /// Stored value mapped to the first palette entry.
  final int paletteFirst;

  /// Red palette entries scaled to 8 bits, for `PALETTE COLOR`.
  final Uint8List? paletteRed;

  /// Green palette entries scaled to 8 bits, for `PALETTE COLOR`.
  final Uint8List? paletteGreen;

  /// Blue palette entries scaled to 8 bits, for `PALETTE COLOR`.
  final Uint8List? paletteBlue;

  /// A copy with another rescale and VOI LUT function (the values of another
  /// frame of an enhanced image).
  DicomPixelInfo withRescale({
    required double slope,
    required double intercept,
    required DicomVoiFunction voiFunction,
  }) => DicomPixelInfo(
    rows: rows,
    columns: columns,
    samplesPerPixel: samplesPerPixel,
    bitsAllocated: bitsAllocated,
    bitsStored: bitsStored,
    highBit: highBit,
    isSigned: isSigned,
    photometricInterpretation: photometricInterpretation,
    transferSyntaxUid: transferSyntaxUid,
    planarConfiguration: planarConfiguration,
    rescaleSlope: slope,
    rescaleIntercept: intercept,
    voiFunction: voiFunction,
    paddingValue: paddingValue,
    isBigEndian: isBigEndian,
    paletteFirst: paletteFirst,
    paletteRed: paletteRed,
    paletteGreen: paletteGreen,
    paletteBlue: paletteBlue,
  );

  /// Whether the built-in codecs decode this image: uncompressed (also from a
  /// deflated dataset), RLE Lossless,
  /// JPEG Lossless, JPEG Baseline, JPEG Extended, JPEG-LS, and JPEG 2000 and
  /// HTJ2K where the native OpenJPEG library is available (not on the web).
  bool get canDecode => _builtIn || _openJpeg.canDecode(this);

  /// The built-in JPEG 2000 decoder, used after any explicit or registered
  /// decoder that accepts the image.
  static const DicomFrameDecoder _openJpeg = DicomJpeg2000Decoder();

  bool get _builtIn =>
      compression == DicomCompression.none ||
      compression == DicomCompression.deflate ||
      compression == DicomCompression.rle ||
      compression == DicomCompression.jpegLossless ||
      compression == DicomCompression.jpegBaseline ||
      compression == DicomCompression.jpegExtended ||
      compression == DicomCompression.jpegLs;

  /// Whether [decode] works with [decoders] (default
  /// [DicomFrameDecoder.registered]): a built-in codec or one of the decoders
  /// accepts this image.
  bool canDecodeWith(List<DicomFrameDecoder>? decoders) =>
      _builtIn || _pick(decoders) != null;

  DicomFrameDecoder? _pick(List<DicomFrameDecoder>? decoders) {
    for (final d in decoders ?? DicomFrameDecoder.registered) {
      if (d.canDecode(this)) return d;
    }
    return _openJpeg.canDecode(this) ? _openJpeg : null;
  }

  /// Decodes one frame from exactly the bytes `DicomImage.encodedFrame`
  /// returns. Throws [DicomImageException] when no codec handles the image or
  /// the data is invalid.
  ///
  /// Built-in codecs are tried first, then the first of [decoders] (default
  /// [DicomFrameDecoder.registered]) whose `canDecode` is true.
  DicomFrame decode(
    Uint8List encodedFrame, {
    List<DicomFrameDecoder>? decoders,
  }) {
    switch (compression) {
      case DicomCompression.none:
      // The dataset was inflated when parsing: the pixels are native.
      case DicomCompression.deflate:
        final layout = pixelLayout(this)..checkSupported();
        return layout.build(encodedFrame);
      case DicomCompression.rle:
        return _decodeRle(encodedFrame);
      case DicomCompression.jpegLossless:
        return _decodeJpegLossless(encodedFrame);
      case DicomCompression.jpegBaseline:
      case DicomCompression.jpegExtended:
        return _decodeJpegDct(encodedFrame);
      case DicomCompression.jpegLs:
        return _decodeJpegLs(encodedFrame);
      case DicomCompression.jpeg2000:
      case DicomCompression.other:
        final decoder = _pick(decoders);
        if (decoder == null) {
          throw DicomImageException(
            '${_syntaxName(compression)} ($transferSyntaxUid) is not decoded '
            'by this package: register a DicomFrameDecoder, or decode '
            'encodedFrame externally and pass the pixels to frameFromPixels',
          );
        }
        return _decodeWith(decoder, encodedFrame);
    }
  }

  DicomFrame _decodeWith(DicomFrameDecoder decoder, Uint8List data) {
    final DicomDecodedPixels out;
    try {
      out = decoder.decode(this, data);
    } on DicomImageException catch (e) {
      throw DicomImageException('${decoder.name}: ${e.message}');
    } catch (e) {
      throw DicomImageException('${decoder.name} failed: $e');
    }
    final layout = pixelLayout(
      this,
      bitsAllocated: out.bitsAllocated,
      samples: out.samplesPerPixel,
      isSigned: out.isSigned,
      photometric: out.photometricInterpretation,
      planar: 0,
      bigEndian: false,
    )..checkSupported();
    return layout.build(out.pixels);
  }

  static String _syntaxName(DicomCompression c) {
    switch (c) {
      case DicomCompression.deflate:
        return 'Deflated Explicit VR Little Endian';
      case DicomCompression.jpegBaseline:
        return 'JPEG Baseline';
      case DicomCompression.jpegExtended:
        return 'JPEG Extended';
      case DicomCompression.jpegLs:
        return 'JPEG-LS';
      case DicomCompression.jpeg2000:
        return 'JPEG 2000';
      case DicomCompression.none:
      case DicomCompression.rle:
      case DicomCompression.jpegLossless:
      case DicomCompression.other:
        return 'Transfer syntax';
    }
  }

  DicomFrame _decodeRle(Uint8List data) {
    final layout = pixelLayout(this, planar: 1)..checkSupported();
    if (photometricInterpretation == 'YBR_FULL_422') {
      throw const DicomImageException('YBR_FULL_422 cannot be RLE encoded');
    }
    final planes = decodeRle(
      data,
      pixelCount: rows * columns,
      bytesPerSample: bitsAllocated ~/ 8,
      samples: samplesPerPixel,
    );
    return layout.build(planes);
  }

  DicomFrame _decodeJpegDct(Uint8List data) {
    final jpeg = decodeJpegDct(
      data,
      hint: photometricInterpretation == 'RGB'
          ? JpegColorHint.rgb
          : JpegColorHint.ycc,
    );
    if (jpeg.width != columns || jpeg.height != rows) {
      throw DicomImageException(
        'JPEG is ${jpeg.width} x ${jpeg.height}, the dataset says '
        '$columns x $rows',
      );
    }
    if (jpeg.components != samplesPerPixel) {
      throw DicomImageException(
        'JPEG has ${jpeg.components} components, the dataset says '
        '$samplesPerPixel',
      );
    }
    // Color JPEGs come out as RGB; samples are unsigned, little endian.
    final layout = pixelLayout(
      this,
      bitsAllocated: jpeg.bytesPerSample * 8,
      isSigned: false,
      photometric: jpeg.components == 3 ? 'RGB' : null,
      planar: 0,
      bigEndian: false,
    )..checkSupported();
    return layout.build(jpeg.bytes);
  }

  DicomFrame _decodeJpegLs(Uint8List data) {
    if (photometricInterpretation == 'YBR_FULL_422') {
      throw const DicomImageException('YBR_FULL_422 cannot be JPEG-LS encoded');
    }
    final jpeg = decodeJpegLs(data);
    if (jpeg.width != columns || jpeg.height != rows) {
      throw DicomImageException(
        'JPEG-LS is ${jpeg.width} x ${jpeg.height}, the dataset says '
        '$columns x $rows',
      );
    }
    if (jpeg.components != samplesPerPixel) {
      throw DicomImageException(
        'JPEG-LS has ${jpeg.components} components, the dataset says '
        '$samplesPerPixel',
      );
    }
    final layout = pixelLayout(
      this,
      bitsAllocated: jpeg.bytesPerSample * 8,
      planar: 0,
      bigEndian: false,
    )..checkSupported();
    return layout.build(jpeg.bytes);
  }

  DicomFrame _decodeJpegLossless(Uint8List data) {
    final layout = pixelLayout(this, planar: 0)..checkSupported();
    if (photometricInterpretation == 'YBR_FULL_422') {
      throw const DicomImageException(
        'YBR_FULL_422 cannot be lossless JPEG encoded',
      );
    }
    if (bitsAllocated != 8 && bitsAllocated != 16) {
      throw DicomImageException(
        'Lossless JPEG with Bits Allocated $bitsAllocated is not supported',
      );
    }
    final jpeg = decodeJpegLossless(data);
    if (jpeg.width != columns || jpeg.height != rows) {
      throw DicomImageException(
        'JPEG is ${jpeg.width} x ${jpeg.height}, the dataset says '
        '$columns x $rows',
      );
    }
    if (jpeg.components != samplesPerPixel) {
      throw DicomImageException(
        'JPEG has ${jpeg.components} components, the dataset says '
        '$samplesPerPixel',
      );
    }
    if (jpeg.precision > bitsAllocated) {
      throw DicomImageException(
        'JPEG precision ${jpeg.precision} exceeds Bits Allocated '
        '$bitsAllocated',
      );
    }
    final samples = jpeg.samples;
    final bytes = Uint8List(samples.length * (bitsAllocated ~/ 8));
    if (bitsAllocated == 8) {
      for (var i = 0; i < samples.length; i++) {
        bytes[i] = samples[i];
      }
    } else {
      for (var i = 0; i < samples.length; i++) {
        bytes[2 * i] = samples[i] & 0xFF;
        bytes[2 * i + 1] = samples[i] >> 8;
      }
    }
    return layout.build(bytes);
  }
}

/// The native layout of [info]'s frames, optionally with some attributes
/// replaced (used for pixels that an external decoder produced).
PixelLayout pixelLayout(
  DicomPixelInfo info, {
  int? bitsAllocated,
  int? samples,
  bool? isSigned,
  String? photometric,
  int? planar,
  bool? bigEndian,
}) {
  final bits = bitsAllocated ?? info.bitsAllocated;
  var stored = info.bitsStored;
  var high = info.highBit;
  if (bits != info.bitsAllocated) {
    stored = math.min(info.bitsStored, bits);
    high = stored - 1;
  }
  final colorSpace =
      photometric?.toUpperCase() ?? info.photometricInterpretation;
  final red = info.paletteRed;
  final green = info.paletteGreen;
  final blue = info.paletteBlue;
  return PixelLayout(
    width: info.columns,
    height: info.rows,
    bitsAllocated: bits,
    bitsStored: stored,
    highBit: high,
    isSigned: isSigned ?? info.isSigned,
    samples: samples ?? info.samplesPerPixel,
    photometric: colorSpace,
    planar: planar ?? info.planarConfiguration,
    bigEndian: bigEndian ?? info.isBigEndian,
    slope: info.rescaleSlope,
    intercept: info.rescaleIntercept,
    voiFunction: info.voiFunction,
    paddingValue: info.paddingValue,
    palette:
        colorSpace == 'PALETTE COLOR' &&
            red != null &&
            green != null &&
            blue != null
        ? PaletteLut(info.paletteFirst, red, green, blue)
        : null,
  );
}
