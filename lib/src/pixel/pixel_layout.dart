import 'dart:typed_data';

import 'dicom_frame.dart';
import 'dicom_image_exception.dart';
import 'dicom_window.dart';

/// Colour lookup tables of a `PALETTE COLOR` image, scaled to 8 bits.
class PaletteLut {
  /// Creates a palette. [first] is the first mapped stored value.
  PaletteLut(this.first, this.red, this.green, this.blue);

  /// Stored value mapped to entry 0.
  final int first;

  /// 8-bit red entries.
  final Uint8List red;

  /// 8-bit green entries.
  final Uint8List green;

  /// 8-bit blue entries.
  final Uint8List blue;
}

/// 2^[n] as an int that is exact on the VM and on the web.
int pow2(int n) {
  var r = 1;
  for (var i = 0; i < n; i++) {
    r *= 2;
  }
  return r;
}

/// How the samples of one frame are laid out in a byte buffer, and the
/// conversion of that buffer to a [DicomFrame].
class PixelLayout {
  /// Describes a frame of [width] x [height] pixels.
  PixelLayout({
    required this.width,
    required this.height,
    required this.bitsAllocated,
    required this.bitsStored,
    required this.highBit,
    required this.isSigned,
    required this.samples,
    required this.photometric,
    required this.planar,
    required this.bigEndian,
    required this.slope,
    required this.intercept,
    required this.voiFunction,
    this.paddingValue,
    this.palette,
  });

  /// Columns.
  final int width;

  /// Rows.
  final int height;

  /// Bits Allocated.
  final int bitsAllocated;

  /// Bits Stored.
  final int bitsStored;

  /// High Bit.
  final int highBit;

  /// Whether stored values are two's complement.
  final bool isSigned;

  /// Samples per pixel.
  final int samples;

  /// Photometric Interpretation.
  final String photometric;

  /// Planar Configuration (1: one plane after the other).
  final int planar;

  /// Whether 16 and 32 bit words are big endian.
  final bool bigEndian;

  /// Rescale Slope.
  final double slope;

  /// Rescale Intercept.
  final double intercept;

  /// VOI LUT function.
  final DicomVoiFunction voiFunction;

  /// Pixel Padding Value as stored in the dataset, if any.
  final int? paddingValue;

  /// Lookup tables for `PALETTE COLOR`.
  final PaletteLut? palette;

  /// Largest frame this package allocates, in bytes of decoded samples.
  static const int maxFrameBytes = 1 << 30;

  bool get _isYbr422 => photometric == 'YBR_FULL_422';

  /// Throws [DicomImageException] when this package cannot read the layout.
  void checkSupported() {
    if (bitsAllocated != 8 && bitsAllocated != 16 && bitsAllocated != 32) {
      throw DicomImageException(
        'Bits Allocated $bitsAllocated is not supported (8, 16 or 32)',
      );
    }
    switch (photometric) {
      case 'MONOCHROME1':
      case 'MONOCHROME2':
      case 'PALETTE COLOR':
        if (samples != 1) {
          throw DicomImageException(
            '$photometric needs 1 sample per pixel, found $samples',
          );
        }
      case 'RGB':
      case 'YBR_FULL':
      case 'YBR_FULL_422':
        if (samples != 3) {
          throw DicomImageException(
            '$photometric needs 3 samples per pixel, found $samples',
          );
        }
        if (photometric == 'YBR_FULL_422' && bitsAllocated != 8) {
          throw const DicomImageException(
            'YBR_FULL_422 needs 8 bits allocated',
          );
        }
      default:
        throw DicomImageException(
          'Photometric Interpretation $photometric is not supported',
        );
    }
    if (photometric == 'PALETTE COLOR' && palette == null) {
      throw const DicomImageException(
        'PALETTE COLOR needs 8 or 16 bit palette lookup tables',
      );
    }
    if (width * height * samples * (bitsAllocated ~/ 8) > maxFrameBytes) {
      throw DicomImageException('Frame of $width x $height is too large');
    }
  }

  /// Bytes of one native frame.
  int get frameBytes {
    if (_isYbr422) return height * ((width + 1) ~/ 2) * 4;
    return width * height * samples * (bitsAllocated ~/ 8);
  }

  /// Converts native [bytes] (at least [frameBytes] long) to a frame.
  DicomFrame build(Uint8List bytes) {
    if (bytes.length < frameBytes) {
      throw DicomImageException(
        'Pixel data is truncated: a frame needs $frameBytes bytes, '
        'found ${bytes.length}',
      );
    }
    return samples == 1 ? _gray(bytes) : _color(_to8Bit(bytes));
  }

  /// Color samples wider than 8 bits keep their 8 most significant stored
  /// bits; the layout of the samples does not change.
  Uint8List _to8Bit(Uint8List bytes) {
    if (bitsAllocated == 8) return bytes;
    final count = width * height * samples;
    final out = Uint8List(count);
    final endian = bigEndian ? Endian.big : Endian.little;
    final data = ByteData.sublistView(bytes, 0, count * (bitsAllocated ~/ 8));
    final low = highBit - bitsStored + 1; // bits below the stored value
    final modulus = pow2(bitsStored);
    final drop = pow2(bitsStored > 8 ? bitsStored - 8 : 0);
    final divisor = pow2(low);
    for (var i = 0; i < count; i++) {
      final raw = bitsAllocated == 16
          ? data.getUint16(i * 2, endian)
          : data.getUint32(i * 4, endian);
      final v = ((raw ~/ divisor) % modulus) ~/ drop;
      out[i] = v > 255 ? 255 : v;
    }
    return out;
  }

  DicomFrame _gray(Uint8List bytes) {
    final count = width * height;
    final out = Int32List(count);
    final endian = bigEndian ? Endian.big : Endian.little;
    final shift = highBit - bitsStored + 1;
    final modulus = pow2(bitsStored);
    final signBit = modulus ~/ 2;
    final full = shift == 0 && bitsStored == bitsAllocated;

    if (bitsAllocated == 32) {
      final data = ByteData.sublistView(bytes, 0, count * 4);
      final divisor = pow2(shift);
      for (var i = 0; i < count; i++) {
        int v;
        if (full) {
          v = isSigned
              ? data.getInt32(i * 4, endian)
              : _clip32(data.getUint32(i * 4, endian));
        } else {
          v = (data.getUint32(i * 4, endian) ~/ divisor) % modulus;
          if (isSigned && v >= signBit) v -= modulus;
        }
        out[i] = v;
      }
    } else if (bitsAllocated == 16) {
      final data = ByteData.sublistView(bytes, 0, count * 2);
      if (full && !isSigned) {
        for (var i = 0; i < count; i++) {
          out[i] = data.getUint16(i * 2, endian);
        }
      } else if (full) {
        for (var i = 0; i < count; i++) {
          out[i] = data.getInt16(i * 2, endian);
        }
      } else {
        final mask = modulus - 1;
        for (var i = 0; i < count; i++) {
          var v = (data.getUint16(i * 2, endian) >> shift) & mask;
          if (isSigned && v >= signBit) v -= modulus;
          out[i] = v;
        }
      }
    } else {
      if (full && !isSigned) {
        for (var i = 0; i < count; i++) {
          out[i] = bytes[i];
        }
      } else {
        final mask = modulus - 1;
        for (var i = 0; i < count; i++) {
          var v = (bytes[i] >> shift) & mask;
          if (isSigned && v >= signBit) v -= modulus;
          out[i] = v;
        }
      }
    }

    final lut = palette;
    if (photometric == 'PALETTE COLOR' && lut != null) {
      final rgb = Uint8List(count * 3);
      final last = lut.red.length - 1;
      for (var i = 0, o = 0; i < count; i++, o += 3) {
        var k = out[i] - lut.first;
        if (k < 0) {
          k = 0;
        } else if (k > last) {
          k = last;
        }
        rgb[o] = lut.red[k];
        rgb[o + 1] = lut.green[k];
        rgb[o + 2] = lut.blue[k];
      }
      return DicomFrame.color(width: width, height: height, rgb: rgb);
    }

    return DicomFrame.monochrome(
      width: width,
      height: height,
      values: out,
      rescaleSlope: slope,
      rescaleIntercept: intercept,
      isMonochrome1: photometric == 'MONOCHROME1',
      voiFunction: voiFunction,
      paddingValue: _storedPadding(modulus, signBit),
    );
  }

  /// Pixel Padding Value in the same form as the decoded stored values.
  int? _storedPadding(int modulus, int signBit) {
    final p = paddingValue;
    if (p == null) return null;
    if (bitsAllocated == 32 && bitsStored == 32 && !isSigned) {
      return _clip32(p < 0 ? p + modulus : p);
    }
    var v = p % modulus; // also maps negative values to unsigned
    if (isSigned && v >= signBit) v -= modulus;
    return v;
  }

  /// Unsigned 32-bit samples above 2^31 - 1 do not fit the Int32List of a
  /// frame and saturate.
  static int _clip32(int v) => v > 0x7FFFFFFF ? 0x7FFFFFFF : v;

  DicomFrame _color(Uint8List b) {
    final n = width * height;
    final rgb = Uint8List(n * 3);
    if (_isYbr422) {
      final rowBytes = ((width + 1) ~/ 2) * 4;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x += 2) {
          final s = y * rowBytes + (x ~/ 2) * 4;
          final o = (y * width + x) * 3;
          _ybrToRgb(b[s], b[s + 2], b[s + 3], rgb, o);
          if (x + 1 < width) {
            _ybrToRgb(b[s + 1], b[s + 2], b[s + 3], rgb, o + 3);
          }
        }
      }
      return DicomFrame.color(width: width, height: height, rgb: rgb);
    }

    if (planar == 1) {
      for (var i = 0, o = 0; i < n; i++, o += 3) {
        rgb[o] = b[i];
        rgb[o + 1] = b[n + i];
        rgb[o + 2] = b[2 * n + i];
      }
    } else {
      rgb.setRange(0, n * 3, b);
    }
    if (photometric == 'YBR_FULL') {
      for (var o = 0; o < rgb.length; o += 3) {
        _ybrToRgb(rgb[o], rgb[o + 1], rgb[o + 2], rgb, o);
      }
    }
    return DicomFrame.color(width: width, height: height, rgb: rgb);
  }

  /// YBR_FULL to RGB, PS3.3 C.7.6.3.1.2, written to [out] at [o].
  static void _ybrToRgb(int y, int cb, int cr, Uint8List out, int o) {
    final u = cb - 128;
    final v = cr - 128;
    out[o] = _clamp8(y + 1.402 * v);
    out[o + 1] = _clamp8(y - 0.344136 * u - 0.714136 * v);
    out[o + 2] = _clamp8(y + 1.772 * u);
  }

  static int _clamp8(double v) =>
      v <= 0 ? 0 : (v >= 255 ? 255 : (v + 0.5).floor());
}
