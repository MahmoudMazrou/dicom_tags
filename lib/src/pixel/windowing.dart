import 'dart:math' as math;

import 'dicom_window.dart';

/// Gray level (0 to 255, as a double) that [function] gives to the modality
/// value [x] for a window of [center] and [width] (PS3.3 C.11.2.1).
///
/// The output range is `ymin = 0` to `ymax = 255`. A [width] below 1 counts as
/// 1.
double voiGray(
  double x,
  double center,
  double width,
  DicomVoiFunction function,
) {
  final w = width >= 1 ? width : 1.0;
  double y;
  switch (function) {
    case DicomVoiFunction.linear:
      // C.11.2.1.2.1
      final c = center - 0.5;
      final half = (w - 1) / 2;
      if (x <= c - half) {
        y = 0;
      } else if (x > c + half) {
        y = 255;
      } else {
        y = ((x - c) / (w - 1) + 0.5) * 255;
      }
    case DicomVoiFunction.linearExact:
      // C.11.2.1.3.2
      if (x <= center - w / 2) {
        y = 0;
      } else if (x > center + w / 2) {
        y = 255;
      } else {
        y = ((x - center) / w + 0.5) * 255;
      }
    case DicomVoiFunction.sigmoid:
      // C.11.2.1.3.1
      y = 255 / (1 + math.exp(-4 * (x - center) / w));
  }
  if (y.isNaN) return 0;
  return y < 0 ? 0 : (y > 255 ? 255 : y);
}
