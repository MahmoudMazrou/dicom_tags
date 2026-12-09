// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';

/// Measures `DicomTags.parse` on a synthetic dataset of 512 elements.
///
/// Run with: `dart run benchmark/parse_benchmark.dart`
/// (use `dart compile exe` for AOT numbers).
void main() {
  const elementCount = 512;
  final bytes = _buildDataset(elementCount);

  const warmup = 2000;
  const runs = 20000;

  var sink = 0;
  for (var i = 0; i < warmup; i++) {
    sink += DicomTags.parse(bytes).elements.length;
  }

  final watch = Stopwatch()..start();
  for (var i = 0; i < runs; i++) {
    sink += DicomTags.parse(bytes).elements.length;
  }
  watch.stop();

  final perParseUs = watch.elapsedMicroseconds / runs;
  print('Dataset : $elementCount elements, ${bytes.length} bytes');
  print('Runs    : $runs (after $warmup warm-up runs)');
  print('Mean    : ${perParseUs.toStringAsFixed(1)} us per parse');
  print(
      'Per elem: ${(perParseUs * 1000 / elementCount).toStringAsFixed(0)} ns');
  if (sink < 0) print(sink); // Keeps the loop from being optimised away.
}

/// Explicit VR Little Endian dataset: a mix of LO, US and DS elements.
Uint8List _buildDataset(int count) {
  final out = BytesBuilder(copy: false);

  void header(int tag, String vr, int length) {
    final h = ByteData(8)
      ..setUint16(0, tag >> 16, Endian.little)
      ..setUint16(2, tag & 0xFFFF, Endian.little)
      ..setUint16(6, length, Endian.little);
    final b = h.buffer.asUint8List();
    b.setRange(4, 6, ascii.encode(vr));
    out.add(b);
  }

  for (var i = 0; i < count; i++) {
    // Unregistered private-style tags in group 0x0011, in ascending order.
    final tag = (0x0011 << 16) | (i * 2 + 0x0010);
    switch (i % 3) {
      case 0:
        final text = ascii.encode('Value number ${i.toString().padLeft(4)}');
        final padded = text.length.isOdd ? [...text, 0x20] : text;
        header(tag, 'LO', padded.length);
        out.add(padded);
      case 1:
        header(tag, 'US', 2);
        out.add(
            (ByteData(2)..setUint16(0, i, Endian.little)).buffer.asUint8List());
      default:
        final text = ascii.encode('$i.25 ');
        final padded = text.length.isOdd ? [...text, 0x20] : text;
        header(tag, 'DS', padded.length);
        out.add(padded);
    }
  }
  return out.toBytes();
}
