// A small RLE Lossless encoder (PS3.5 Annex G) for round-trip tests.
import 'dart:typed_data';

import 'builder.dart';

/// PackBits of [data]: runs of three or more equal bytes become repeat codes,
/// everything else literal runs of at most 128 bytes.
Uint8List packBits(List<int> data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length) {
    var run = 1;
    while (i + run < data.length && data[i + run] == data[i] && run < 128) {
      run++;
    }
    if (run >= 3) {
      out
        ..add(257 - run)
        ..add(data[i]);
      i += run;
      continue;
    }
    final start = i;
    var count = 0;
    while (i < data.length && count < 128) {
      if (i + 2 < data.length &&
          data[i] == data[i + 1] &&
          data[i] == data[i + 2]) {
        break;
      }
      i++;
      count++;
    }
    out.add(count - 1);
    out.addAll(data.sublist(start, i));
  }
  return Uint8List.fromList(out);
}

/// One RLE frame. [samples] holds one list of sample values per image sample
/// (one list for gray, three for RGB), row by row. Each value is split into
/// [bytesPerSample] bytes, most significant first, one segment per byte.
Uint8List rleFrame(List<List<int>> samples, int bytesPerSample) {
  final segments = <Uint8List>[];
  for (final plane in samples) {
    for (var j = 0; j < bytesPerSample; j++) {
      final shift = 8 * (bytesPerSample - 1 - j);
      segments.add(
        packBits([
          for (final v in plane) ((v & 0xFFFFFFFF) ~/ (1 << shift)) & 0xFF,
        ]),
      );
    }
  }
  return rleFromSegments(segments);
}

/// Builds the header and joins already encoded [segments] (each padded to an
/// even length as the standard asks).
Uint8List rleFromSegments(List<Uint8List> segments) {
  final padded = [
    for (final s in segments)
      s.length.isOdd ? Uint8List.fromList([...s, 0]) : s,
  ];
  final header = ByteData(64)..setUint32(0, padded.length, Endian.little);
  var offset = 64;
  for (var i = 0; i < padded.length; i++) {
    header.setUint32(4 + 4 * i, offset, Endian.little);
    offset += padded[i].length;
  }
  return concat([header.buffer.asUint8List(), ...padded]);
}
