// A minimal baseline JPEG encoder for the benchmarks: one or three
// components, 4:2:2 chroma for color, a flat quantization table and simple
// (not optimal) Huffman tables.
import 'dart:math' as math;
import 'dart:typed_data';

const _zigzag = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, //
  12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
  35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
  58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
];

class _Table {
  _Table(List<int> counts, this.symbols) {
    var code = 0;
    var k = 0;
    for (var len = 1; len <= 16; len++) {
      for (var i = 0; i < counts[len - 1]; i++) {
        codes[symbols[k]] = code;
        lengths[symbols[k]] = len;
        code++;
        k++;
      }
      code <<= 1;
    }
    this.counts = counts;
  }
  late final List<int> counts;
  final List<int> symbols;
  final codes = List<int>.filled(256, 0);
  final lengths = List<int>.filled(256, 0);
}

_Table _dcTable() {
  final counts = List<int>.filled(16, 0)..[3] = 12;
  return _Table(counts, [for (var i = 0; i < 12; i++) i]);
}

_Table _acTable() {
  final all =
      <int>[
        for (var s = 1; s <= 10; s++)
          for (var r = 0; r < 16; r++) (r << 4) | s,
        0xF0,
      ]..sort((a, b) {
        int rank(int v) => (v >> 4) + (v & 15);
        return rank(a).compareTo(rank(b));
      });
  final symbols = [0x00, ...all];
  final counts = List<int>.filled(16, 0)
    ..[4] = 8
    ..[6] = 32
    ..[7] = symbols.length - 40;
  return _Table(counts, symbols);
}

class _Bits {
  final out = BytesBuilder();
  int _acc = 0;
  int _n = 0;
  void put(int value, int bits) {
    for (var i = bits - 1; i >= 0; i--) {
      _acc = (_acc << 1) | ((value >> i) & 1);
      if (++_n == 8) {
        out.addByte(_acc);
        if (_acc == 0xFF) out.addByte(0);
        _acc = 0;
        _n = 0;
      }
    }
  }

  void flush() {
    while (_n != 0) {
      put(1, 1);
    }
  }
}

final _cos = [
  for (var x = 0; x < 8; x++)
    for (var u = 0; u < 8; u++)
      (u == 0 ? 1 / math.sqrt2 : 1.0) *
          0.5 *
          math.cos((2 * x + 1) * u * math.pi / 16),
];

/// Encodes 8-bit [planes] (one `width * height` list per component: Y, or
/// Y, Cb, Cr) as baseline JPEG. Three components use 2x1 sampling.
Uint8List encodeJpegBaseline(
  List<List<int>> planes, {
  required int width,
  required int height,
  int quant = 12,
}) {
  final color = planes.length == 3;
  final dc = _dcTable();
  final ac = _acTable();
  final out = BytesBuilder();
  void seg(int marker, List<int> body) {
    out.add([0xFF, marker, (body.length + 2) >> 8, (body.length + 2) & 0xFF]);
    out.add(body);
  }

  out.add([0xFF, 0xD8]);
  seg(0xE0, [0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
  seg(0xDB, [0, for (var i = 0; i < 64; i++) quant]);
  seg(0xC0, [
    8,
    height >> 8,
    height & 0xFF,
    width >> 8,
    width & 0xFF,
    planes.length,
    if (color) ...[1, 0x21, 0, 2, 0x11, 0, 3, 0x11, 0] else ...[1, 0x11, 0],
  ]);
  for (final t in [(0x00, dc), (0x10, ac)]) {
    seg(0xC4, [t.$1, ...t.$2.counts, ...t.$2.symbols]);
  }
  seg(0xDA, [
    planes.length,
    for (var i = 1; i <= planes.length; i++) ...[i, 0],
    0,
    63,
    0,
  ]);

  final bits = _Bits();
  final pred = List<int>.filled(3, 0);
  final block = List<double>.filled(64, 0);
  final tmp = List<double>.filled(64, 0);

  void encodeBlock(
    int comp,
    int Function(int x, int y) sample,
    int bx,
    int by,
  ) {
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        block[y * 8 + x] = sample(bx * 8 + x, by * 8 + y) - 128.0;
      }
    }
    for (var y = 0; y < 8; y++) {
      for (var u = 0; u < 8; u++) {
        var s = 0.0;
        for (var x = 0; x < 8; x++) {
          s += _cos[x * 8 + u] * block[y * 8 + x];
        }
        tmp[y * 8 + u] = s;
      }
    }
    final q = List<int>.filled(64, 0);
    for (var v = 0; v < 8; v++) {
      for (var u = 0; u < 8; u++) {
        var s = 0.0;
        for (var y = 0; y < 8; y++) {
          s += _cos[y * 8 + v] * tmp[y * 8 + u];
        }
        q[v * 8 + u] = (s / quant).round();
      }
    }
    void size(int v, _Table t, int symbolHigh) {
      var a = v.abs();
      var n = 0;
      while (a > 0) {
        n++;
        a >>= 1;
      }
      bits.put(t.codes[symbolHigh | n], t.lengths[symbolHigh | n]);
      if (n > 0) bits.put(v < 0 ? v - 1 + (1 << n) : v, n);
    }

    final diff = q[0] - pred[comp];
    pred[comp] = q[0];
    size(diff, dc, 0);
    var run = 0;
    for (var k = 1; k < 64; k++) {
      final v = q[_zigzag[k]];
      if (v == 0) {
        run++;
        continue;
      }
      while (run > 15) {
        bits.put(ac.codes[0xF0], ac.lengths[0xF0]);
        run -= 16;
      }
      size(v, ac, run << 4);
      run = 0;
    }
    if (run > 0) bits.put(ac.codes[0], ac.lengths[0]);
  }

  int at(List<int> p, int x, int y) =>
      p[(y < height ? y : height - 1) * width + (x < width ? x : width - 1)];
  // Chroma plane subsampled horizontally by averaging pairs.
  int chroma(List<int> p, int x, int y) =>
      (at(p, 2 * x, y) + at(p, 2 * x + 1, y) + 1) >> 1;

  if (!color) {
    for (var by = 0; by < (height + 7) ~/ 8; by++) {
      for (var bx = 0; bx < (width + 7) ~/ 8; bx++) {
        encodeBlock(0, (x, y) => at(planes[0], x, y), bx, by);
      }
    }
  } else {
    final mcusX = (width + 15) ~/ 16;
    for (var by = 0; by < (height + 7) ~/ 8; by++) {
      for (var m = 0; m < mcusX; m++) {
        encodeBlock(0, (x, y) => at(planes[0], x, y), 2 * m, by);
        encodeBlock(0, (x, y) => at(planes[0], x, y), 2 * m + 1, by);
        encodeBlock(1, (x, y) => chroma(planes[1], x, y), m, by);
        encodeBlock(2, (x, y) => chroma(planes[2], x, y), m, by);
      }
    }
  }
  bits.flush();
  out.add(bits.out.takeBytes());
  out.add([0xFF, 0xD9]);
  return out.takeBytes();
}
