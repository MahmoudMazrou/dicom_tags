// A small JPEG-LS (ITU-T T.87) encoder for the tests. It is written for
// clarity, not speed.
import 'dart:typed_data';

const _runOrder = [
  0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, //
  4, 4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15,
];

class _BitWriter {
  final List<int> bytes = [];
  int _cur = 0;
  int _room = 8;

  void bit(int b) {
    _room--;
    _cur |= b << _room;
    if (_room == 0) _flushByte();
  }

  void _flushByte() {
    bytes.add(_cur);
    _room = _cur == 0xFF ? 7 : 8;
    _cur = 0;
  }

  void bits(int value, int n) {
    for (var i = n - 1; i >= 0; i--) {
      bit((value >> i) & 1);
    }
  }

  /// Pads to a byte boundary (and never ends with 0xFF).
  void align() {
    final full = _room == (bytes.isNotEmpty && bytes.last == 0xFF ? 7 : 8);
    if (!full) _flushByte();
    if (bytes.isNotEmpty && bytes.last == 0xFF) bytes.add(0);
    _room = 8;
    _cur = 0;
  }
}

/// Encodes [planes] (one list of `width * height` samples per component).
///
/// [ilv] is 0 (none), 1 (line) or 2 (sample). [preset] writes an LSE marker
/// with `[maxVal, t1, t2, t3, reset]` (zeros mean default). With
/// [restartInterval] > 0 a DRI marker is written and the coder restarts every
/// that many lines. [reconstructed] receives what a decoder must produce.
Uint8List encodeJpegLs(
  List<List<int>> planes, {
  required int width,
  required int height,
  int precision = 8,
  int near = 0,
  int ilv = 0,
  List<int>? preset,
  int restartInterval = 0,
  List<List<int>>? reconstructed,
}) {
  final count = planes.length;
  final defMax = (1 << precision) - 1;
  final maxVal = (preset != null && preset[0] != 0) ? preset[0] : defMax;
  final range = (maxVal + 2 * near) ~/ (2 * near + 1) + 1;
  var qbpp = 0;
  while ((1 << qbpp) < range) {
    qbpp++;
  }
  var bpp = 0;
  while ((1 << bpp) < maxVal + 1) {
    bpp++;
  }
  if (bpp < 2) bpp = 2;
  final limit = 2 * (bpp + (bpp > 8 ? bpp : 8));

  int clamp(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);
  int t1;
  int t2;
  int t3;
  if (maxVal >= 128) {
    final f = ((maxVal < 4095 ? maxVal : 4095) + 128) ~/ 256;
    t1 = clamp(f * 1 + 2 + 3 * near, near + 1, maxVal);
    t2 = clamp(f * 4 + 3 + 5 * near, t1, maxVal);
    t3 = clamp(f * 17 + 4 + 7 * near, t2, maxVal);
  } else {
    final f = 256 ~/ (maxVal + 1);
    t1 = clamp(((3 ~/ f) + 3 * near).clamp(2, 1 << 30), near + 1, maxVal);
    t2 = clamp(((7 ~/ f) + 5 * near).clamp(3, 1 << 30), t1, maxVal);
    t3 = clamp(((21 ~/ f) + 7 * near).clamp(4, 1 << 30), t2, maxVal);
  }
  var reset = 64;
  if (preset != null) {
    if (preset[1] != 0) t1 = preset[1];
    if (preset[2] != 0) t2 = preset[2];
    if (preset[3] != 0) t3 = preset[3];
    if (preset[4] != 0) reset = preset[4];
  }

  final a = List<int>.filled(365, 0);
  final b = List<int>.filled(365, 0);
  final c = List<int>.filled(365, 0);
  final n = List<int>.filled(365, 1);
  final ar = [0, 0];
  final nr = [1, 1];
  final nn = [0, 0];
  final runIndex = List<int>.filled(count, 0);
  void init() {
    final v = ((range + 32) >> 6) < 2 ? 2 : (range + 32) >> 6;
    for (var i = 0; i < 365; i++) {
      a[i] = v;
      b[i] = 0;
      c[i] = 0;
      n[i] = 1;
    }
    ar[0] = ar[1] = v;
    nr[0] = nr[1] = 1;
    nn[0] = nn[1] = 0;
    runIndex.fillRange(0, count, 0);
  }

  init();

  int quant(int g) {
    if (g <= -t3) return -4;
    if (g <= -t2) return -3;
    if (g <= -t1) return -2;
    if (g < -near) return -1;
    if (g <= near) return 0;
    if (g < t1) return 1;
    if (g < t2) return 2;
    if (g < t3) return 3;
    return 4;
  }

  final w = _BitWriter();

  void golomb(int m, int k, int lim) {
    final escape = lim - qbpp - 1;
    final q = m >> k;
    if (q < escape) {
      for (var i = 0; i < q; i++) {
        w.bit(0);
      }
      w.bit(1);
      if (k > 0) w.bits(m & ((1 << k) - 1), k);
    } else {
      for (var i = 0; i < escape; i++) {
        w.bit(0);
      }
      w.bit(1);
      w.bits(m - 1, qbpp);
    }
  }

  int quantizeError(int e) => near == 0
      ? e
      : (e > 0
            ? (e + near) ~/ (2 * near + 1)
            : -((near - e) ~/ (2 * near + 1)));

  int reduce(int e) {
    if (e < 0) e += range;
    if (e >= (range + 1) ~/ 2) e -= range;
    return e;
  }

  int reconstruct(int v) {
    final step = range * (2 * near + 1);
    if (v < -near) {
      v += step;
    } else if (v > maxVal + near) {
      v -= step;
    }
    return clamp(v, 0, maxVal);
  }

  // Line buffers of reconstructed samples (index x + 1 is column x).
  var prev = [for (var i = 0; i < count; i++) List<int>.filled(width + 3, 0)];
  var cur = [for (var i = 0; i < count; i++) List<int>.filled(width + 3, 0)];
  final recon = [
    for (var i = 0; i < count; i++) List<int>.filled(width * height, 0),
  ];

  int regular(
    int comp,
    int x,
    int y,
    int q1,
    int q2,
    int q3,
    int ra,
    int rb,
    int rc,
  ) {
    var sign = 1;
    if (q1 < 0 || (q1 == 0 && (q2 < 0 || (q2 == 0 && q3 < 0)))) {
      sign = -1;
      q1 = -q1;
      q2 = -q2;
      q3 = -q3;
    }
    final q = 81 * q1 + 9 * q2 + q3;
    final hi = ra > rb ? ra : rb;
    final lo = ra > rb ? rb : ra;
    int px;
    if (rc >= hi) {
      px = lo;
    } else if (rc <= lo) {
      px = hi;
    } else {
      px = ra + rb - rc;
    }
    px = clamp(px + (sign > 0 ? c[q] : -c[q]), 0, maxVal);
    final ix = planes[comp][y * width + x];
    var err = quantizeError(sign * (ix - px));
    final rx = reconstruct(px + sign * err * (2 * near + 1));
    err = reduce(err);
    var k = 0;
    while ((n[q] << k) < a[q]) {
      k++;
    }
    int m;
    if (near == 0 && k == 0 && 2 * b[q] <= -n[q]) {
      m = err >= 0 ? 2 * err + 1 : -2 * (err + 1);
    } else {
      m = err >= 0 ? 2 * err : -2 * err - 1;
    }
    golomb(m, k, limit);
    b[q] += err * (2 * near + 1);
    a[q] += err.abs();
    if (n[q] == reset) {
      a[q] >>= 1;
      b[q] = (b[q] / 2).floor(); // not >>: dart2js shifts negatives unsigned
      n[q] >>= 1;
    }
    n[q]++;
    if (b[q] <= -n[q]) {
      b[q] += n[q];
      if (c[q] > -128) c[q]--;
      if (b[q] <= -n[q]) b[q] = -n[q] + 1;
    } else if (b[q] > 0) {
      b[q] -= n[q];
      if (c[q] < 127) c[q]++;
      if (b[q] > 0) b[q] = 0;
    }
    return rx;
  }

  int runInterruption(
    int comp,
    int ri,
    int x,
    int y,
    int ra,
    int rb,
    int ritype,
  ) {
    final ix = planes[comp][y * width + x];
    var err = ritype == 1 ? ix - ra : (ra > rb ? -(ix - rb) : ix - rb);
    err = quantizeError(err);
    final rx = reconstruct(
      ritype == 1
          ? ra + err * (2 * near + 1)
          : rb + (ra > rb ? -err : err) * (2 * near + 1),
    );
    err = reduce(err);
    final temp = ar[ritype] + (ritype == 1 ? nr[ritype] >> 1 : 0);
    var k = 0;
    while ((nr[ritype] << k) < temp) {
      k++;
    }
    int map;
    if (k == 0 && err > 0 && 2 * nn[ritype] < nr[ritype]) {
      map = 1;
    } else if (err < 0 && 2 * nn[ritype] >= nr[ritype]) {
      map = 1;
    } else if (err < 0 && k != 0) {
      map = 1;
    } else {
      map = 0;
    }
    final em = 2 * err.abs() - ritype - map;
    golomb(em, k, limit - _runOrder[ri] - 1);
    if (err < 0) nn[ritype]++;
    ar[ritype] += (em + 1 - ritype) >> 1;
    if (nr[ritype] == reset) {
      ar[ritype] >>= 1;
      nr[ritype] >>= 1;
      nn[ritype] >>= 1;
    }
    nr[ritype]++;
    return rx;
  }

  /// Writes the run of [len] samples and returns the new run index.
  int writeRun(int ri, int len, bool toEnd) {
    var run = len;
    while (run >= (1 << _runOrder[ri])) {
      w.bit(1);
      run -= 1 << _runOrder[ri];
      if (ri < 31) ri++;
    }
    if (toEnd) {
      if (run > 0) w.bit(1);
    } else {
      w.bit(0);
      if (_runOrder[ri] > 0) w.bits(run, _runOrder[ri]);
    }
    return ri;
  }

  void lineScan(int comp, int y) {
    final p = prev[comp];
    final cl = cur[comp];
    var x = 0;
    while (x < width) {
      final ra = cl[x];
      final rb = p[x + 1];
      final rc = p[x];
      final rd = p[x + 2];
      final q1 = quant(rd - rb);
      final q2 = quant(rb - rc);
      final q3 = quant(rc - ra);
      if (q1 == 0 && q2 == 0 && q3 == 0) {
        var len = 0;
        while (x + len < width &&
            (planes[comp][y * width + x + len] - ra).abs() <= near) {
          len++;
        }
        final toEnd = x + len == width;
        final ri = runIndex[comp];
        final after = writeRun(ri, len, toEnd);
        for (var j = 0; j < len; j++) {
          cl[x + j + 1] = ra;
        }
        runIndex[comp] = after;
        x += len;
        if (!toEnd) {
          final rbi = p[x + 1];
          final ritype = (ra - rbi).abs() <= near ? 1 : 0;
          cl[x + 1] = runInterruption(comp, after, x, y, ra, rbi, ritype);
          if (runIndex[comp] > 0) runIndex[comp]--;
          x++;
        }
      } else {
        cl[x + 1] = regular(comp, x, y, q1, q2, q3, ra, rb, rc);
        x++;
      }
    }
  }

  void sampleScan(int y) {
    var x = 0;
    while (x < width) {
      final qs = <List<int>>[];
      var allZero = true;
      for (var k = 0; k < count; k++) {
        final ra = cur[k][x];
        final rb = prev[k][x + 1];
        final rc = prev[k][x];
        final rd = prev[k][x + 2];
        final q = [quant(rd - rb), quant(rb - rc), quant(rc - ra)];
        qs.add(q);
        if (q.any((e) => e != 0)) allZero = false;
      }
      if (!allZero) {
        for (var k = 0; k < count; k++) {
          cur[k][x + 1] = regular(
            k,
            x,
            y,
            qs[k][0],
            qs[k][1],
            qs[k][2],
            cur[k][x],
            prev[k][x + 1],
            prev[k][x],
          );
        }
        x++;
        continue;
      }
      var len = 0;
      while (x + len < width) {
        var ok = true;
        for (var k = 0; k < count; k++) {
          if ((planes[k][y * width + x + len] - cur[k][x]).abs() > near) {
            ok = false;
          }
        }
        if (!ok) break;
        len++;
      }
      final toEnd = x + len == width;
      final after = writeRun(runIndex[0], len, toEnd);
      for (var k = 0; k < count; k++) {
        for (var j = 0; j < len; j++) {
          cur[k][x + j + 1] = cur[k][x];
        }
      }
      runIndex[0] = after;
      x += len;
      if (!toEnd) {
        for (var k = 0; k < count; k++) {
          cur[k][x + 1] = runInterruption(
            k,
            after,
            x,
            y,
            cur[k][x - len],
            prev[k][x + 1],
            0,
          );
        }
        if (runIndex[0] > 0) runIndex[0]--;
        x++;
      }
    }
  }

  // Header and scan(s).
  final out = BytesBuilder();
  void marker(int code, List<int> body) {
    out.add([0xFF, code, (body.length + 2) >> 8, (body.length + 2) & 0xFF]);
    out.add(body);
  }

  out.add([0xFF, 0xD8]);
  marker(0xF7, [
    precision,
    height >> 8,
    height & 0xFF,
    width >> 8,
    width & 0xFF,
    count,
    for (var i = 0; i < count; i++) ...[i + 1, 0x11, 0],
  ]);
  if (preset != null) {
    marker(0xF8, [
      1,
      for (final v in preset) ...[v >> 8, v & 0xFF],
    ]);
  }
  if (restartInterval > 0) {
    marker(0xDD, [restartInterval >> 8, restartInterval & 0xFF]);
  }

  void runLines(List<int> comps) {
    prev = [for (var i = 0; i < count; i++) List<int>.filled(width + 3, 0)];
    cur = [for (var i = 0; i < count; i++) List<int>.filled(width + 3, 0)];
    var restart = 0;
    var until = restartInterval;
    for (var y = 0; y < height; y++) {
      if (restartInterval > 0 && y > 0 && until == 0) {
        w.align();
        w.bytes.addAll([0xFF, 0xD0 + restart]);
        w._room = 8;
        restart = (restart + 1) & 7;
        until = restartInterval;
        init();
        prev = [for (var i = 0; i < count; i++) List<int>.filled(width + 3, 0)];
      }
      if (restartInterval > 0) until--;
      for (final k in comps) {
        prev[k][width + 1] = prev[k][width];
        cur[k][0] = prev[k][1];
      }
      if (ilv == 2) {
        sampleScan(y);
      } else {
        for (final k in comps) {
          lineScan(k, y);
        }
      }
      for (final k in comps) {
        for (var x = 0; x < width; x++) {
          recon[k][y * width + x] = cur[k][x + 1];
        }
        final t = prev[k];
        prev[k] = cur[k];
        cur[k] = t;
      }
    }
    w.align();
  }

  void sos(List<int> comps) {
    marker(0xDA, [
      comps.length,
      for (final k in comps) ...[k + 1, 0],
      near,
      ilv,
      0,
    ]);
  }

  if (ilv == 0) {
    for (var k = 0; k < count; k++) {
      w.bytes.clear();
      w._cur = 0;
      w._room = 8;
      init();
      sos([k]);
      runLines([k]);
      out.add(w.bytes);
    }
  } else {
    sos([for (var k = 0; k < count; k++) k]);
    runLines([for (var k = 0; k < count; k++) k]);
    out.add(w.bytes);
  }
  out.add([0xFF, 0xD9]);
  if (reconstructed != null) {
    reconstructed
      ..clear()
      ..addAll(recon);
  }
  return out.takeBytes();
}
