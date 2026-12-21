import 'dart:math' as math;
import 'dart:typed_data';

import 'dicom_writer.dart';

const String _uidRoot = '1.2.826.0.1.3680043.8.498';

/// A CT-like series of [slices] images of [size] x [size] pixels: signed
/// 16-bit, Rescale Intercept -1024, with air, lung, fat, water, soft tissue
/// and bone regions that change from slice to slice.
///
/// The files are returned in reverse slice order: Image Position (Patient)
/// and Image Orientation (Patient) let `DicomSeries.group` sort them.
List<Uint8List> buildCtSeries({int size = 512, int slices = 40}) {
  final files = <Uint8List>[];
  for (var z = 0; z < slices; z++) {
    final t = slices == 1 ? 0.5 : z / (slices - 1);
    final pixels = Int16List(size * size);
    _fillCtSlice(pixels, size, t);
    files.add(
      writeDicomImage(
        rows: size,
        columns: size,
        pixelData: pixels.buffer.asUint8List(),
        sopInstanceUid: '$_uidRoot.1.${z + 1}',
        seriesInstanceUid: '$_uidRoot.1',
        modality: 'CT',
        patientName: 'Phantom^Synthetic',
        patientId: 'PHANTOM-CT',
        instanceNumber: z + 1,
        imagePosition: [-200, -200, z * 5.0],
        imageOrientation: [1, 0, 0, 0, 1, 0],
        pixelSpacing: [0.78, 0.78],
        bitsAllocated: 16,
        isSigned: true,
        rescaleIntercept: -1024,
        rescaleSlope: 1,
      ),
    );
  }
  return files.reversed.toList();
}

bool _inEllipse(
  double u,
  double v,
  double cx,
  double cy,
  double rx,
  double ry,
) {
  final a = (u - cx) / rx;
  final b = (v - cy) / ry;
  return a * a + b * b <= 1;
}

void _fillCtSlice(Int16List out, int size, double t) {
  final half = size / 2;
  final breathing = math.sin(math.pi * t);
  final bodyScale = 0.9 + 0.04 * breathing;
  final lungScale = math.sin(math.pi * (0.12 + 0.76 * t));
  final noduleDz = (t - 0.5) * 0.6;
  final noduleR2 = 0.075 * 0.075 - noduleDz * noduleDz;
  final noduleR = noduleR2 > 0 ? math.sqrt(noduleR2) : 0.0;
  final cystX = -0.12 + 0.1 * t;

  for (var y = 0; y < size; y++) {
    final v = (y - half) / half;
    for (var x = 0; x < size; x++) {
      final u = (x - half) / half;
      var hu = -1000.0;
      if (_inEllipse(u, v, 0, 0, 0.85 * bodyScale, 0.62 * bodyScale)) {
        hu = -100; // Subcutaneous fat.
        if (_inEllipse(u, v, 0, 0, 0.78 * bodyScale, 0.55 * bodyScale)) {
          hu = 40; // Soft tissue.
          if (lungScale > 0.05) {
            final rx = 0.25 * lungScale;
            final ry = 0.34 * lungScale;
            if (_inEllipse(u, v, -0.34, -0.04, rx, ry) ||
                _inEllipse(u, v, 0.34, -0.04, rx, ry)) {
              hu = -800;
            }
          }
          if (_inEllipse(u, v, cystX, 0.2, 0.09, 0.09)) hu = 0; // Water.
          if (noduleR > 0 && _inEllipse(u, v, 0.36, -0.08, noduleR, noduleR)) {
            hu = 35;
          }
        }
        // Ribs: a thin band just inside the fat.
        final rib =
            _inEllipse(u, v, 0, 0, 0.78 * bodyScale, 0.55 * bodyScale) &&
            !_inEllipse(u, v, 0, 0, 0.73 * bodyScale, 0.50 * bodyScale);
        if (rib && (x + y) % 40 < 14) hu = 650;
        // Spine with a spinal canal.
        if (_inEllipse(u, v, 0, 0.42, 0.11, 0.11)) {
          hu = _inEllipse(u, v, 0, 0.42, 0.035, 0.035) ? 30 : 900;
        }
      }
      final noise =
          ((x * 73856093) ^ (y * 19349663) ^ (t * 1000).toInt()) % 9 - 4;
      final stored = (hu + noise + 1024).round().clamp(0, 4095);
      out[y * size + x] = stored;
    }
  }
}

/// An 8-bit multi-frame cine loop: a bright dot orbiting inside a pulsing
/// ring.
Uint8List buildCineLoop({int size = 256, int frames = 48}) {
  final pixels = Uint8List(size * size * frames);
  final c = size / 2;
  for (var f = 0; f < frames; f++) {
    final angle = 2 * math.pi * f / frames;
    final dotX = c + math.cos(angle) * size * 0.28;
    final dotY = c + math.sin(angle) * size * 0.28;
    final ringR = size * (0.4 + 0.04 * math.sin(2 * angle));
    final offset = f * size * size;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final dx = x - dotX;
        final dy = y - dotY;
        final dr = math.sqrt((x - c) * (x - c) + (y - c) * (y - c));
        var value = 24 + (y * 40 ~/ size);
        if (dx * dx + dy * dy < size * size * 0.0036) value = 235;
        if ((dr - ringR).abs() < 2.5) value = 170;
        pixels[offset + y * size + x] = value;
      }
    }
  }
  return writeDicomImage(
    rows: size,
    columns: size,
    pixelData: pixels,
    sopInstanceUid: '$_uidRoot.2.1',
    seriesInstanceUid: '$_uidRoot.2',
    modality: 'US',
    patientName: 'Phantom^Cine',
    patientId: 'PHANTOM-US',
    bitsAllocated: 8,
    numberOfFrames: frames,
  );
}

/// A color image: a gradient with a few shapes.
Uint8List buildRgbImage({int size = 256}) {
  final pixels = Uint8List(size * size * 3);
  final c = size / 2;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final o = (y * size + x) * 3;
      var r = 255 * x ~/ size;
      var g = 255 * y ~/ size;
      var b = 255 - r;
      final dr = math.sqrt((x - c) * (x - c) + (y - c) * (y - c));
      if (dr < size * 0.25) {
        r = 240;
        g = 200;
        b = 40;
      }
      if (dr > size * 0.3 && dr < size * 0.34) {
        r = 255;
        g = 255;
        b = 255;
      }
      pixels[o] = r;
      pixels[o + 1] = g;
      pixels[o + 2] = b;
    }
  }
  return writeDicomImage(
    rows: size,
    columns: size,
    pixelData: pixels,
    sopInstanceUid: '$_uidRoot.3.1',
    seriesInstanceUid: '$_uidRoot.3',
    modality: 'OT',
    patientName: 'Phantom^Color',
    patientId: 'PHANTOM-RGB',
    bitsAllocated: 8,
    samplesPerPixel: 3,
    photometricInterpretation: 'RGB',
  );
}
