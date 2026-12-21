import 'dart:typed_data';

import '../dicom_image_exception.dart';

/// Decodes one RLE Lossless frame (PS3.5 Annex G) into planar little-endian
/// bytes.
///
/// [data] is the frame (a 64 byte header followed by the segments). The result
/// holds [samples] planes of [pixelCount] samples, each sample stored as
/// [bytesPerSample] little-endian bytes. The segments of a frame are ordered
/// sample by sample, most significant byte first.
Uint8List decodeRle(
  Uint8List data, {
  required int pixelCount,
  required int bytesPerSample,
  required int samples,
}) {
  final segmentCount = samples * bytesPerSample;
  if (data.length < 64) {
    throw const DicomImageException('RLE frame is shorter than its header');
  }
  final header = ByteData.sublistView(data, 0, 64);
  final declared = header.getUint32(0, Endian.little);
  if (declared != segmentCount) {
    throw DicomImageException(
      'RLE frame has $declared segments, expected $segmentCount',
    );
  }

  // Segment boundaries. Each segment runs to the start of the next one.
  final starts = List<int>.filled(segmentCount + 1, data.length);
  for (var k = 0; k < segmentCount; k++) {
    final offset = header.getUint32(4 + 4 * k, Endian.little);
    if (offset < 64 || offset > data.length) {
      throw DicomImageException('RLE segment $k starts outside the frame');
    }
    if (k > 0 && offset < starts[k - 1]) {
      throw DicomImageException(
        'RLE segment $k starts before segment ${k - 1}',
      );
    }
    starts[k] = offset;
  }
  for (var k = 0; k < segmentCount; k++) {
    // A PackBits segment expands at most 64 times (2 bytes give 128).
    if ((starts[k + 1] - starts[k]) * 64 < pixelCount) {
      throw DicomImageException(
        'RLE segment $k is too short for $pixelCount pixels',
      );
    }
  }

  final out = Uint8List(segmentCount * pixelCount);
  for (var k = 0; k < segmentCount; k++) {
    final sample = k ~/ bytesPerSample;
    final byteIndex = bytesPerSample - 1 - (k % bytesPerSample);
    _unpack(
      data,
      starts[k],
      starts[k + 1],
      out,
      sample * pixelCount * bytesPerSample + byteIndex,
      bytesPerSample,
      pixelCount,
      k,
    );
  }
  return out;
}

/// PackBits: writes [count] bytes to [out] from [first], [stride] apart.
void _unpack(
  Uint8List data,
  int from,
  int to,
  Uint8List out,
  int first,
  int stride,
  int count,
  int segment,
) {
  var i = from;
  var o = 0;
  while (o < count) {
    if (i >= to) {
      throw DicomImageException('RLE segment $segment ends early');
    }
    final n = data[i++];
    if (n < 128) {
      final run = n + 1; // literal bytes
      if (i + run > to) {
        throw DicomImageException('RLE segment $segment is truncated');
      }
      if (o + run > count) {
        throw DicomImageException('RLE segment $segment has too much data');
      }
      for (var j = 0; j < run; j++) {
        out[first + (o + j) * stride] = data[i + j];
      }
      i += run;
      o += run;
    } else if (n > 128) {
      final run = 257 - n; // one byte repeated
      if (i >= to) {
        throw DicomImageException('RLE segment $segment is truncated');
      }
      if (o + run > count) {
        throw DicomImageException('RLE segment $segment has too much data');
      }
      final b = data[i++];
      for (var j = 0; j < run; j++) {
        out[first + (o + j) * stride] = b;
      }
      o += run;
    }
    // 128 is a no-op.
  }
}
