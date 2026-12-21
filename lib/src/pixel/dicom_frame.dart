import 'dart:math' as math;
import 'dart:typed_data';

import 'dicom_window.dart';
import 'windowing.dart';

/// One decoded frame of a DICOM image.
///
/// A monochrome frame keeps its stored values ([values]) plus the rescale
/// needed to turn them into modality values (Hounsfield units for CT). A color
/// frame keeps 8-bit RGB ([rgb]).
class DicomFrame {
  /// A monochrome frame from stored values, row by row.
  ///
  /// [paddingValue] is the stored value of Pixel Padding Value `(0028,0120)`;
  /// pixels with that value do not count for [range] and [autoWindow].
  /// Throws [ArgumentError] when [values] does not have `width * height`
  /// entries.
  DicomFrame.monochrome({
    required this.width,
    required this.height,
    required Int32List this.values,
    this.rescaleSlope = 1,
    this.rescaleIntercept = 0,
    this.isMonochrome1 = false,
    this.voiFunction = DicomVoiFunction.linear,
    this.paddingValue,
  }) : rgb = null {
    _checkSize(values!.length, 1);
  }

  /// A color frame from interleaved 8-bit RGB, row by row.
  ///
  /// Throws [ArgumentError] when [rgb] does not have `width * height * 3`
  /// entries.
  DicomFrame.color({
    required this.width,
    required this.height,
    required Uint8List this.rgb,
  })  : values = null,
        rescaleSlope = 1,
        rescaleIntercept = 0,
        isMonochrome1 = false,
        voiFunction = DicomVoiFunction.linear,
        paddingValue = null {
    _checkSize(rgb!.length, 3);
  }

  void _checkSize(int length, int samples) {
    if (width < 1 || height < 1) {
      throw ArgumentError('Frame size must be positive: $width x $height');
    }
    if (length != width * height * samples) {
      throw ArgumentError(
        'Expected ${width * height * samples} samples for a '
        '$width x $height frame, got $length',
      );
    }
  }

  /// Width in pixels (Columns).
  final int width;

  /// Height in pixels (Rows).
  final int height;

  /// Stored values of a monochrome frame (`width * height`), or `null` for a
  /// color frame.
  final Int32List? values;

  /// Interleaved RGB of a color frame (`width * height * 3`), or `null` for a
  /// monochrome frame.
  final Uint8List? rgb;

  /// Rescale Slope `(0028,1053)`.
  final double rescaleSlope;

  /// Rescale Intercept `(0028,1052)`.
  final double rescaleIntercept;

  /// Whether the photometric interpretation is `MONOCHROME1` (low values are
  /// white).
  final bool isMonochrome1;

  /// How windows map values to gray levels.
  final DicomVoiFunction voiFunction;

  /// Stored value of Pixel Padding Value `(0028,0120)`, or `null` when the
  /// image has none. Pixels with this value are left out of [range] and
  /// [autoWindow] (they are still rendered).
  final int? paddingValue;

  /// Whether this is a color frame.
  bool get isColor => rgb != null;

  /// Smallest and largest modality value in the frame. For color frames the
  /// range is 0 to 255.
  ({double min, double max}) get range {
    if (isColor) return (min: 0, max: 255);
    final s = _stats;
    final a = s.minValue * rescaleSlope + rescaleIntercept;
    final b = s.maxValue * rescaleSlope + rescaleIntercept;
    return (min: math.min(a, b), max: math.max(a, b));
  }

  /// A window that spans [range].
  DicomWindow get autoWindow {
    final r = range;
    return DicomWindow((r.min + r.max) / 2, r.max - r.min);
  }

  /// Modality value at pixel ([x], [y]), such as Hounsfield units for CT.
  /// For color frames, the luminance (0 to 255).
  double valueAt(int x, int y) {
    RangeError.checkValueInInterval(x, 0, width - 1, 'x');
    RangeError.checkValueInInterval(y, 0, height - 1, 'y');
    final i = y * width + x;
    final c = rgb;
    if (c != null) {
      return 0.299 * c[i * 3] + 0.587 * c[i * 3 + 1] + 0.114 * c[i * 3 + 2];
    }
    return values![i] * rescaleSlope + rescaleIntercept;
  }

  /// Renders to 8-bit RGBA (`width * height * 4`), ready for
  /// `ui.decodeImageFromPixels` in Flutter.
  ///
  /// Monochrome frames use [window] (or [autoWindow]) and [voiFunction];
  /// `MONOCHROME1` is shown inverted, and [invert] inverts again. Color frames
  /// ignore [window] and only honor [invert].
  ///
  /// A window maps modality values to gray levels 0 to 255 as in PS3.3
  /// C.11.2.1 (the result is rounded to the nearest level). For frames of up
  /// to 16 bits a lookup table over the frame's stored values is built first,
  /// so every pixel costs one table read.
  Uint8List toRgba({DicomWindow? window, bool invert = false}) {
    final out = Uint8List(width * height * 4);
    final count = width * height;
    final colors = rgb;
    if (colors != null) {
      for (var i = 0, o = 0, c = 0; i < count; i++, o += 4, c += 3) {
        if (invert) {
          out[o] = 255 - colors[c];
          out[o + 1] = 255 - colors[c + 1];
          out[o + 2] = 255 - colors[c + 2];
        } else {
          out[o] = colors[c];
          out[o + 1] = colors[c + 1];
          out[o + 2] = colors[c + 2];
        }
        out[o + 3] = 255;
      }
      return out;
    }

    final stored = values!;
    final w = window ?? autoWindow;
    final flip = isMonochrome1 != invert;
    final slope = rescaleSlope;
    final intercept = rescaleIntercept;
    final center = w.center;
    final spread = w.width;
    final fn = voiFunction;

    int gray(int v) {
      final g = voiGray(v * slope + intercept, center, spread, fn).round();
      return flip ? 255 - g : g;
    }

    final s = _stats;
    final span = s.maxStored - s.minStored;
    if (span < 65536) {
      // One entry per stored value in the frame's actual range: each pixel is
      // a table read instead of a windowing computation.
      final lut = Uint8List(span + 1);
      for (var v = 0; v <= span; v++) {
        lut[v] = gray(s.minStored + v);
      }
      final base = s.minStored;
      for (var i = 0, o = 0; i < count; i++, o += 4) {
        final g = lut[stored[i] - base];
        out[o] = g;
        out[o + 1] = g;
        out[o + 2] = g;
        out[o + 3] = 255;
      }
    } else {
      // Wider than 16 bits: compute per pixel.
      for (var i = 0, o = 0; i < count; i++, o += 4) {
        final g = gray(stored[i]);
        out[o] = g;
        out[o + 1] = g;
        out[o + 2] = g;
        out[o + 3] = 255;
      }
    }
    return out;
  }

  /// A smaller copy whose longest side is at most [maxSize] pixels, for
  /// thumbnails. Returns this frame when it is already small enough.
  ///
  /// Every new pixel is the average of the block of source pixels it covers
  /// (box filter). Monochrome frames average stored values, so rescale,
  /// photometric interpretation and VOI function carry over. Pixels equal to
  /// [paddingValue] are left out of the average of a block that also has other
  /// pixels.
  DicomFrame downscale(int maxSize) {
    if (maxSize < 1) throw ArgumentError.value(maxSize, 'maxSize', 'below 1');
    final longest = math.max(width, height);
    if (longest <= maxSize) return this;
    final nw = math.max(1, width * maxSize ~/ longest);
    final nh = math.max(1, height * maxSize ~/ longest);

    final colors = rgb;
    if (colors != null) {
      final out = Uint8List(nw * nh * 3);
      for (var y = 0; y < nh; y++) {
        final y0 = y * height ~/ nh;
        final y1 = (y + 1) * height ~/ nh;
        for (var x = 0; x < nw; x++) {
          final x0 = x * width ~/ nw;
          final x1 = (x + 1) * width ~/ nw;
          var r = 0, g = 0, b = 0;
          for (var yy = y0; yy < y1; yy++) {
            for (var xx = x0; xx < x1; xx++) {
              final i = (yy * width + xx) * 3;
              r += colors[i];
              g += colors[i + 1];
              b += colors[i + 2];
            }
          }
          final n = (y1 - y0) * (x1 - x0);
          final o = (y * nw + x) * 3;
          out[o] = (r + n ~/ 2) ~/ n;
          out[o + 1] = (g + n ~/ 2) ~/ n;
          out[o + 2] = (b + n ~/ 2) ~/ n;
        }
      }
      return DicomFrame.color(width: nw, height: nh, rgb: out);
    }

    final stored = values!;
    final pad = paddingValue;
    final out = Int32List(nw * nh);
    for (var y = 0; y < nh; y++) {
      final y0 = y * height ~/ nh;
      final y1 = (y + 1) * height ~/ nh;
      for (var x = 0; x < nw; x++) {
        final x0 = x * width ~/ nw;
        final x1 = (x + 1) * width ~/ nw;
        var sum = 0;
        var n = 0;
        for (var yy = y0; yy < y1; yy++) {
          for (var xx = x0; xx < x1; xx++) {
            final v = stored[yy * width + xx];
            if (v != pad) {
              sum += v;
              n++;
            }
          }
        }
        out[y * nw + x] = n == 0 ? pad! : (sum / n).round();
      }
    }
    return DicomFrame.monochrome(
      width: nw,
      height: nh,
      values: out,
      rescaleSlope: rescaleSlope,
      rescaleIntercept: rescaleIntercept,
      isMonochrome1: isMonochrome1,
      voiFunction: voiFunction,
      paddingValue: pad,
    );
  }

  late final _Stats _stats = _computeStats();

  _Stats _computeStats() {
    final stored = values!;
    final pad = paddingValue;
    var minAll = stored[0];
    var maxAll = minAll;
    var minValue = 0;
    var maxValue = 0;
    var any = false;
    for (var i = 0; i < stored.length; i++) {
      final v = stored[i];
      if (v < minAll) minAll = v;
      if (v > maxAll) maxAll = v;
      if (v != pad) {
        if (!any) {
          minValue = maxValue = v;
          any = true;
        } else if (v < minValue) {
          minValue = v;
        } else if (v > maxValue) {
          maxValue = v;
        }
      }
    }
    // A frame made only of padding has no better range than its own values.
    return _Stats(
      minAll,
      maxAll,
      any ? minValue : minAll,
      any ? maxValue : maxAll,
    );
  }
}

class _Stats {
  const _Stats(this.minStored, this.maxStored, this.minValue, this.maxValue);

  /// Range of all stored values (what the rendering table must cover).
  final int minStored;
  final int maxStored;

  /// Range without padding pixels.
  final int minValue;
  final int maxValue;
}
