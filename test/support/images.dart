// Helpers that build small synthetic images for the pixel tests.
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';

import 'builder.dart';

const implicitLeSyntax = '1.2.840.10008.1.2';
const explicitLeSyntax = '1.2.840.10008.1.2.1';
const explicitBeSyntax = '1.2.840.10008.1.2.2';
const rleSyntax = '1.2.840.10008.1.2.5';
const jpegLosslessSyntax = '1.2.840.10008.1.2.4.70';
const jpegLosslessSv1Syntax = '1.2.840.10008.1.2.4.57';

/// The transfer syntax UID that goes with [enc].
String syntaxOf(Enc enc) {
  if (!enc.explicit) return implicitLeSyntax;
  return enc.little ? explicitLeSyntax : explicitBeSyntax;
}

/// A native (uncompressed) image of one or more frames. [samples] are the
/// raw sample words, frame after frame, in file order (planar or interleaved
/// as the caller arranges them).
DicomImage nativeImage(
  List<int> samples, {
  Enc enc = Enc.explicitLe,
  int cols = 2,
  int rows = 2,
  int bitsAllocated = 16,
  int? bitsStored,
  int? highBit,
  int pixelRepresentation = 0,
  int samplesPerPixel = 1,
  String photometric = 'MONOCHROME2',
  int? planar,
  int? frames,
  String? slope,
  String? intercept,
  String? windowCenter,
  String? windowWidth,
  String? explanation,
  String? voiFunction,
  int? padding,
  List<Uint8List> extra = const [],
  String vr = 'OW',
  bool swapPixelPairs = false,
}) {
  var bytes = packSamples(samples, bitsAllocated ~/ 8, little: enc.little);
  if (swapPixelPairs) bytes = swapPairs(bytes);
  final attributes = imageElements(
    enc,
    rows: rows,
    cols: cols,
    bitsAllocated: bitsAllocated,
    bitsStored: bitsStored,
    highBit: highBit,
    pixelRepresentation: pixelRepresentation,
    samples: samplesPerPixel,
    photometric: photometric,
    planar: planar,
    frames: frames,
    slope: slope,
    intercept: intercept,
    windowCenter: windowCenter,
    windowWidth: windowWidth,
    explanation: explanation,
    voiFunction: voiFunction,
    padding: padding,
    extra: extra,
  );
  return DicomImage.parse(
    imageFile(syntaxOf(enc), attributes, nativePixelData(bytes, enc, vr: vr)),
  );
}

/// An encapsulated image with the given [pixelElement].
DicomImage encapsulatedImage(
  String syntax,
  Uint8List pixelElement, {
  int cols = 2,
  int rows = 2,
  int bitsAllocated = 16,
  int? bitsStored,
  int pixelRepresentation = 0,
  int samplesPerPixel = 1,
  String photometric = 'MONOCHROME2',
  int? planar,
  int? frames,
  List<Uint8List> extra = const [],
}) {
  const enc = Enc.explicitLe;
  final attributes = imageElements(
    enc,
    rows: rows,
    cols: cols,
    bitsAllocated: bitsAllocated,
    bitsStored: bitsStored,
    pixelRepresentation: pixelRepresentation,
    samples: samplesPerPixel,
    photometric: photometric,
    planar: planar,
    frames: frames,
    extra: extra,
  );
  return DicomImage.parse(imageFile(syntax, attributes, pixelElement));
}

/// The stored values of [frame] as a plain list.
List<int> storedValues(DicomFrame frame) => frame.values!.toList();

/// YBR_FULL to RGB written out from PS3.3 C.7.6.3.1.2 for the expectations.
List<int> ybrToRgb(int y, int cb, int cr) {
  int clamp(double v) => v < 0 ? 0 : (v > 255 ? 255 : (v + 0.5).floor());
  return [
    clamp(y + 1.402 * (cr - 128)),
    clamp(y - 0.344136 * (cb - 128) - 0.714136 * (cr - 128)),
    clamp(y + 1.772 * (cb - 128)),
  ];
}
