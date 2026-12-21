// A small lossless JPEG encoder (ITU-T T.81 Annex H, Huffman) for round-trip
// tests. It follows the standard directly and is independent of the decoder.
import 'dart:typed_data';

/// Code lengths for the difference categories 0 to 16. The code is not
/// complete, so no code is all ones.
const List<int> skewedLengths = [
  2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, //
];

/// Every category with a 5 bit code.
final List<int> flatLengths = List<int>.filled(17, 5);

class _Writer {
  final List<int> bytes = [];
  int _acc = 0;
  int _count = 0;

  void bits(int value, int n) {
    for (var i = n - 1; i >= 0; i--) {
      _acc = (_acc << 1) | ((value >> i) & 1);
      _count++;
      if (_count == 8) {
        bytes.add(_acc);
        if (_acc == 0xFF) bytes.add(0);
        _acc = 0;
        _count = 0;
      }
    }
  }

  /// Pads the last byte with ones.
  void flush() {
    while (_count != 0) {
      bits(1, 1);
    }
  }
}

void _u16(List<int> out, int v) => out
  ..add((v >> 8) & 0xFF)
  ..add(v & 0xFF);

/// Encodes [samples] (interleaved, `width * height * components` values below
/// `2^precision`) as one lossless JPEG codestream.
///
/// [predictor] is the selection value (1 to 7). [pointTransform] drops that
/// many low bits. With [restartInterval] above 0 a DRI segment and RSTn
/// markers are written. [interleaved] false writes one scan per component.
/// [codeLengths] gives the Huffman code length of each category 0 to 16.
Uint8List encodeJpegLossless(
  List<int> samples, {
  required int width,
  required int height,
  int components = 1,
  int precision = 16,
  int predictor = 1,
  int pointTransform = 0,
  int restartInterval = 0,
  bool interleaved = true,
  List<int> codeLengths = skewedLengths,
}) {
  // Canonical Huffman codes (Annex C): ordered by length, then symbol.
  final order = List<int>.generate(17, (i) => i)
    ..sort(
      (a, b) => codeLengths[a] != codeLengths[b]
          ? codeLengths[a].compareTo(codeLengths[b])
          : a.compareTo(b),
    );
  final counts = List<int>.filled(17, 0);
  for (final l in codeLengths) {
    counts[l]++;
  }
  final codes = List<int>.filled(17, 0);
  var code = 0;
  var k = 0;
  for (var len = 1; len <= 16; len++) {
    for (var i = 0; i < counts[len]; i++) {
      codes[order[k++]] = code++;
    }
    code <<= 1;
  }

  final out = <int>[0xFF, 0xD8];
  // SOF3
  out
    ..addAll([0xFF, 0xC3])
    ..addAll([0, 8 + 3 * components, precision]);
  _u16(out, height);
  _u16(out, width);
  out.add(components);
  for (var c = 0; c < components; c++) {
    out.addAll([c + 1, 0x11, 0]);
  }
  // DHT: table 0, class DC
  out.addAll([0xFF, 0xC4]);
  _u16(out, 2 + 1 + 16 + 17);
  out.add(0x00);
  for (var len = 1; len <= 16; len++) {
    out.add(counts[len]);
  }
  out.addAll(order);
  if (restartInterval > 0) {
    out.addAll([0xFF, 0xDD, 0, 4]);
    _u16(out, restartInterval);
  }

  final planes = [
    for (var c = 0; c < components; c++)
      [
        for (var i = 0; i < width * height; i++)
          samples[i * components + c] >> pointTransform,
      ],
  ];
  final initial = 1 << (precision - pointTransform - 1);

  void scan(List<int> comps) {
    out.addAll([0xFF, 0xDA]);
    _u16(out, 6 + 2 * comps.length);
    out.add(comps.length);
    for (final c in comps) {
      out.addAll([c + 1, 0x00]);
    }
    out.addAll([predictor, 0, pointTransform]);

    final w = _Writer();
    var intervalStart = 0;
    var restartIndex = 0;
    for (var n = 0; n < width * height; n++) {
      if (restartInterval > 0 && n > 0 && n % restartInterval == 0) {
        w.flush();
        out.addAll(w.bytes);
        w.bytes.clear();
        out.addAll([0xFF, 0xD0 + restartIndex]);
        restartIndex = (restartIndex + 1) & 7;
        intervalStart = n;
      }
      final x = n % width;
      for (final c in comps) {
        final p = planes[c];
        int pred;
        if (n == intervalStart) {
          pred = initial;
        } else if (n - intervalStart < width) {
          pred = p[n - 1];
        } else if (x == 0) {
          pred = p[n - width];
        } else {
          final a = p[n - 1];
          final b = p[n - width];
          final cc = p[n - width - 1];
          pred = switch (predictor) {
            1 => a,
            2 => b,
            3 => cc,
            4 => a + b - cc,
            5 => a + ((b - cc) >> 1),
            6 => b + ((a - cc) >> 1),
            _ => (a + b) >> 1,
          };
        }
        var diff = (p[n] - pred) & 0xFFFF;
        if (diff >= 32768) diff -= 65536;
        final magnitude = diff.abs();
        final s = magnitude == 0 ? 0 : magnitude.bitLength;
        w.bits(codes[s], codeLengths[s]);
        if (s > 0 && s < 16) {
          w.bits(diff > 0 ? diff : diff + (1 << s) - 1, s);
        }
      }
    }
    w.flush();
    out.addAll(w.bytes);
  }

  if (interleaved) {
    scan([for (var c = 0; c < components; c++) c]);
  } else {
    for (var c = 0; c < components; c++) {
      scan([c]);
    }
  }
  out.addAll([0xFF, 0xD9]);
  return Uint8List.fromList(out);
}
