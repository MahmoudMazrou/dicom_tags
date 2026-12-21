import 'dart:typed_data';

import 'dicom_writer.dart';
import 'phantoms.dart';

export 'dicom_writer.dart';
export 'phantoms.dart';

/// A small CT-like series, in reverse slice order.
List<Uint8List> smallCtSeries({int slices = 6}) =>
    buildCtSeries(size: 32, slices: slices);

/// A small 8-bit cine loop file.
Uint8List smallCine({int frames = 8}) =>
    buildCineLoop(size: 32, frames: frames);

/// A small RGB file.
Uint8List smallRgb() => buildRgbImage(size: 32);

/// A CT file with a window stored in the file.
Uint8List ctWithWindow() {
  final pixels = Int16List(16 * 16);
  for (var i = 0; i < pixels.length; i++) {
    pixels[i] = i * 8;
  }
  return writeDicomImage(
    rows: 16,
    columns: 16,
    pixelData: pixels.buffer.asUint8List(),
    modality: 'CT',
    patientName: 'Test^Patient',
    patientId: 'ID-1',
    isSigned: true,
    rescaleIntercept: -1024,
    rescaleSlope: 1,
    windowCenter: 100,
    windowWidth: 200,
    pixelSpacing: [1, 2],
  );
}

/// A file whose transfer syntax (JPEG 2000) cannot be shown yet.
Uint8List jpeg2000File() => writeDicomImage(
      rows: 4,
      columns: 4,
      pixelData: Uint8List(0),
      transferSyntax: '1.2.840.10008.1.2.4.90',
      encapsulatedFrames: [Uint8List(16)],
      modality: 'CT',
    );

/// Waits (in real time) until [condition] holds.
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      throw StateError('Condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
