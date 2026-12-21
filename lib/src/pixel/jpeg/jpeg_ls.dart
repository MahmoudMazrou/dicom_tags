import 'dart:typed_data';

import '../dicom_image_exception.dart';

/// A decoded JPEG-LS image.
class JpegLsImage {
  /// Creates a result.
  JpegLsImage(
      this.width, this.height, this.components, this.precision, this.bytes);

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Number of components (1 to 4).
  final int components;

  /// Sample precision in bits (2 to 16).
  final int precision;

  /// Interleaved samples, little endian: one byte per sample up to 8 bits of
  /// precision, otherwise two.
  final Uint8List bytes;

  /// Bytes per sample in [bytes].
  int get bytesPerSample => precision > 8 ? 2 : 1;
}

/// Largest image (width x height x components) this decoder allocates.
const int _maxSamples = 1 << 28;

const List<int> _runOrder = [
  0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, //
  4, 4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15,
];

/// Decodes a JPEG-LS codestream (ITU-T T.87): lossless and near-lossless,
/// 2 to 16 bits, one to four components, interleave modes none, line and
/// sample, default and custom preset parameters, restart markers.
JpegLsImage decodeJpegLs(Uint8List data) => _LsDecoder(data).decode();

class _LsDecoder {
  _LsDecoder(this.d);

  final Uint8List d;
  int pos = 2;
  int width = 0;
  int height = 0;
  int precision = 0;
  List<int>? ids;
  List<Uint16List>? planes;
  List<bool>? done;
  int restartInterval = 0;

  // Preset parameters from an LSE marker (0 = default).
  int presetMax = 0;
  int presetT1 = 0;
  int presetT2 = 0;
  int presetT3 = 0;
  int presetReset = 0;

  JpegLsImage decode() {
    final length = d.length;
    if (length < 4 || d[0] != 0xFF || d[1] != 0xD8) {
      throw const DicomImageException('Not a JPEG-LS codestream (no SOI)');
    }
    while (true) {
      final m = _findMarker(pos);
      if (m < 0) break;
      final code = d[m + 1];
      pos = m + 2;
      if (code == 0xD8 || (code >= 0xD0 && code <= 0xD7)) continue;
      if (code == 0xD9) break;
      final n = _segmentLength(pos);
      final body = pos + 2;
      final end = pos + n;
      switch (code) {
        case 0xF7:
          _readFrame(body, end);
        case 0xC0:
        case 0xC1:
        case 0xC2:
        case 0xC3:
        case 0xC9:
        case 0xCA:
        case 0xCB:
          throw const DicomImageException(
            'The codestream is JPEG, not JPEG-LS (no SOF55 marker)',
          );
        case 0xF8:
          _readPreset(body, end);
        case 0xDD:
          if (n != 4) {
            throw const DicomImageException('JPEG-LS restart interval is bad');
          }
          restartInterval = (d[body] << 8) | d[body + 1];
        case 0xDA:
          _decodeScan(body, end);
          continue; // pos was set by the scan
      }
      pos = end;
    }
    final list = planes;
    final flags = done;
    if (list == null || flags == null || flags.any((f) => !f)) {
      throw const DicomImageException('JPEG-LS has no complete image');
    }
    final count = list.length;
    final wide = precision > 8;
    final n = width * height;
    final out = Uint8List(n * count * (wide ? 2 : 1));
    for (var c = 0; c < count; c++) {
      final p = list[c];
      if (wide) {
        for (var i = 0, o = c * 2; i < n; i++, o += count * 2) {
          out[o] = p[i] & 0xFF;
          out[o + 1] = p[i] >> 8;
        }
      } else {
        for (var i = 0, o = c; i < n; i++, o += count) {
          out[o] = p[i];
        }
      }
    }
    return JpegLsImage(width, height, count, precision, out);
  }

  int _findMarker(int from) {
    var p = from;
    while (p + 1 < d.length) {
      if (d[p] == 0xFF && d[p + 1] != 0 && d[p + 1] != 0xFF) return p;
      p++;
    }
    return -1;
  }

  int _segmentLength(int at) {
    if (at + 2 > d.length) {
      throw const DicomImageException('JPEG-LS segment is truncated');
    }
    final n = (d[at] << 8) | d[at + 1];
    if (n < 2 || at + n > d.length) {
      throw const DicomImageException('JPEG-LS segment length is invalid');
    }
    return n;
  }

  void _readFrame(int body, int end) {
    if (ids != null) {
      throw const DicomImageException('JPEG-LS has more than one frame header');
    }
    if (end - body < 6) {
      throw const DicomImageException('JPEG-LS frame header is too short');
    }
    precision = d[body];
    height = (d[body + 1] << 8) | d[body + 2];
    width = (d[body + 3] << 8) | d[body + 4];
    final count = d[body + 5];
    if (precision < 2 || precision > 16) {
      throw DicomImageException(
        'JPEG-LS precision $precision bits is not supported (2 to 16)',
      );
    }
    if (width < 1 || height < 1) {
      throw const DicomImageException(
        'JPEG-LS image size is zero (an LSE type 5 size is not supported)',
      );
    }
    if (count < 1 || count > 4 || end - body != 6 + 3 * count) {
      throw DicomImageException(
        'JPEG-LS has an invalid component count $count',
      );
    }
    if (width * height * count > _maxSamples) {
      throw DicomImageException('JPEG-LS of $width x $height is too large');
    }
    final list = <int>[];
    for (var i = 0; i < count; i++) {
      final at = body + 6 + 3 * i;
      if (list.contains(d[at])) {
        throw const DicomImageException('JPEG-LS repeats a component id');
      }
      if (d[at + 1] != 0x11) {
        throw const DicomImageException(
          'Subsampled JPEG-LS is not supported',
        );
      }
      list.add(d[at]);
    }
    ids = list;
    done = List<bool>.filled(count, false);
    planes = [
      for (var i = 0; i < count; i++) Uint16List(width * height),
    ];
  }

  void _readPreset(int body, int end) {
    if (end - body < 1) {
      throw const DicomImageException('JPEG-LS LSE marker is too short');
    }
    final type = d[body];
    if (type == 1) {
      if (end - body != 11) {
        throw const DicomImageException('JPEG-LS preset parameters are bad');
      }
      int word(int i) => (d[body + 1 + 2 * i] << 8) | d[body + 2 + 2 * i];
      presetMax = word(0);
      presetT1 = word(1);
      presetT2 = word(2);
      presetT3 = word(3);
      presetReset = word(4);
    } else if (type == 2 || type == 3) {
      // Mapping tables are only an error when a scan uses one.
    } else if (type == 4 || type == 5) {
      throw DicomImageException(
        'JPEG-LS LSE type $type (extended parameters) is not supported',
      );
    }
  }

  void _decodeScan(int body, int end) {
    final list = ids;
    final flags = done;
    final all = planes;
    if (list == null || flags == null || all == null) {
      throw const DicomImageException('JPEG-LS scan before the frame header');
    }
    final ns = d[body];
    if (ns < 1 || ns > list.length || end - body != 4 + 2 * ns) {
      throw const DicomImageException('JPEG-LS scan header is invalid');
    }
    final comps = <int>[];
    for (var i = 0; i < ns; i++) {
      final index = list.indexOf(d[body + 1 + 2 * i]);
      if (index < 0 || comps.contains(index) || flags[index]) {
        throw const DicomImageException('JPEG-LS scan names a bad component');
      }
      if (d[body + 2 + 2 * i] != 0) {
        throw const DicomImageException(
          'JPEG-LS mapping tables (palette) are not supported',
        );
      }
      comps.add(index);
    }
    final near = d[body + 1 + 2 * ns];
    final ilv = d[body + 2 + 2 * ns];
    final transform = d[body + 3 + 2 * ns];
    if (ilv > 2 || (ilv == 0 && ns != 1) || (ilv != 0 && ns < 2)) {
      throw const DicomImageException('JPEG-LS interleave mode is invalid');
    }
    if (transform != 0) {
      throw const DicomImageException(
        'JPEG-LS point transform is not supported',
      );
    }
    final defMax = (1 << precision) - 1;
    final maxVal = presetMax == 0 ? defMax : presetMax;
    if (maxVal < 1 || maxVal > 65535 || maxVal > defMax) {
      throw const DicomImageException('JPEG-LS MAXVAL is invalid');
    }
    if (near > (maxVal < 255 ? maxVal ~/ 2 : 255)) {
      throw const DicomImageException('JPEG-LS NEAR is invalid');
    }
    // Every line takes at least a bit per component; refuse impossible sizes.
    if (height * ns > (d.length - end) * 8 * 4096) {
      throw const DicomImageException(
        'JPEG-LS data is too short for the image size',
      );
    }
    final scan = _LsScan(
      d: d,
      start: end,
      width: width,
      height: height,
      precision: precision,
      maxVal: maxVal,
      near: near,
      ilv: ilv,
      planes: [for (final c in comps) all[c]],
      restartInterval: restartInterval,
      presets: [presetT1, presetT2, presetT3, presetReset],
    )..run();
    for (final c in comps) {
      flags[c] = true;
    }
    pos = scan.pos;
  }
}

class _LsScan {
  _LsScan({
    required this.d,
    required int start,
    required this.width,
    required this.height,
    required int precision,
    required this.maxVal,
    required this.near,
    required this.ilv,
    required this.planes,
    required this.restartInterval,
    required List<int> presets,
  })  : _r = _LsBits(d, start),
        count = planes.length {
    range = (maxVal + 2 * near) ~/ (2 * near + 1) + 1;
    var q = 0;
    while ((1 << q) < range) {
      q++;
    }
    qbpp = q;
    var b = 0;
    while ((1 << b) < maxVal + 1) {
      b++;
    }
    final bpp = b < 2 ? 2 : b;
    limit = 2 * (bpp + (bpp > 8 ? bpp : 8));
    _thresholds(presets);
    _runIndex = List<int>.filled(count, 0);
    _initContexts();
    _buildQuantizer();
    prev = [for (var i = 0; i < count; i++) Int32List(width + 3)];
    cur = [for (var i = 0; i < count; i++) Int32List(width + 3)];
  }

  final Uint8List d;
  final int width;
  final int height;
  final int maxVal;
  final int near;
  final int ilv;
  final List<Uint16List> planes;
  final int restartInterval;
  final int count;
  final _LsBits _r;

  int range = 0;
  int qbpp = 0;
  int limit = 0;
  int t1 = 0;
  int t2 = 0;
  int t3 = 0;
  int reset = 64;

  late List<int> _runIndex;
  final a = Int32List(365);
  final b = Int32List(365);
  final c = Int32List(365);
  final n = Int32List(365);
  final ar = Int32List(2);
  final nr = Int32List(2);
  final nn = Int32List(2);
  late Int8List _quant; // gradient + maxVal -> -4..4

  /// Line buffers with two guard cells: index x + 1 holds column x.
  late List<Int32List> prev;
  late List<Int32List> cur;

  int get pos => _r.pos;

  void _thresholds(List<int> presets) {
    const basic1 = 3;
    const basic2 = 7;
    const basic3 = 21;
    int clamp(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);
    int d1;
    int d2;
    int d3;
    if (maxVal >= 128) {
      final factor = ((maxVal < 4095 ? maxVal : 4095) + 128) ~/ 256;
      d1 = clamp(factor * (basic1 - 2) + 2 + 3 * near, near + 1, maxVal);
      d2 = clamp(factor * (basic2 - 3) + 3 + 5 * near, d1, maxVal);
      d3 = clamp(factor * (basic3 - 4) + 4 + 7 * near, d2, maxVal);
    } else {
      final factor = 256 ~/ (maxVal + 1);
      int m(int a, int b) => a > b ? a : b;
      d1 = clamp(m(2, basic1 ~/ factor + 3 * near), near + 1, maxVal);
      d2 = clamp(m(3, basic2 ~/ factor + 5 * near), d1, maxVal);
      d3 = clamp(m(4, basic3 ~/ factor + 7 * near), d2, maxVal);
    }
    // Custom values replace the defaults when non-zero (and valid).
    t1 = presets[0] != 0 ? presets[0] : d1;
    t2 = presets[1] != 0 ? presets[1] : d2;
    t3 = presets[2] != 0 ? presets[2] : d3;
    reset = presets[3] != 0 ? presets[3] : 64;
    if (t1 < near + 1 ||
        t1 > maxVal ||
        t2 < t1 ||
        t2 > maxVal ||
        t3 < t2 ||
        t3 > maxVal) {
      throw const DicomImageException('JPEG-LS thresholds are invalid');
    }
    if (reset < 3 || reset > (maxVal > 255 ? maxVal : 255)) {
      throw const DicomImageException('JPEG-LS RESET is invalid');
    }
  }

  void _initContexts() {
    final init = ((range + 32) >> 6) < 2 ? 2 : ((range + 32) >> 6);
    a.fillRange(0, 365, init);
    n.fillRange(0, 365, 1);
    b.fillRange(0, 365, 0);
    c.fillRange(0, 365, 0);
    ar[0] = ar[1] = init;
    nr[0] = nr[1] = 1;
    nn[0] = nn[1] = 0;
    for (var i = 0; i < count; i++) {
      _runIndex[i] = 0;
    }
  }

  void _buildQuantizer() {
    _quant = Int8List(2 * maxVal + 1);
    for (var g = -maxVal; g <= maxVal; g++) {
      int q;
      if (g <= -t3) {
        q = -4;
      } else if (g <= -t2) {
        q = -3;
      } else if (g <= -t1) {
        q = -2;
      } else if (g < -near) {
        q = -1;
      } else if (g <= near) {
        q = 0;
      } else if (g < t1) {
        q = 1;
      } else if (g < t2) {
        q = 2;
      } else if (g < t3) {
        q = 3;
      } else {
        q = 4;
      }
      _quant[g + maxVal] = q;
    }
  }

  void run() {
    var untilRestart = restartInterval;
    var restartIndex = 0;
    for (var y = 0; y < height; y++) {
      if (restartInterval > 0 && y > 0) {
        if (untilRestart == 0) {
          _r.restart(restartIndex);
          restartIndex = (restartIndex + 1) & 7;
          untilRestart = restartInterval;
          _initContexts();
          for (final l in prev) {
            l.fillRange(0, l.length, 0);
          }
        }
      }
      if (restartInterval > 0) untilRestart--;
      // Rd of the last column is Rb; Ra of the first column is Rb.
      for (var k = 0; k < count; k++) {
        final p = prev[k];
        p[width + 1] = p[width];
        cur[k][0] = p[1];
      }
      if (ilv == 2) {
        _sampleLine();
      } else {
        for (var k = 0; k < count; k++) {
          _line(k);
        }
      }
      for (var k = 0; k < count; k++) {
        final cl = cur[k];
        final plane = planes[k];
        final o = y * width;
        for (var x = 0; x < width; x++) {
          plane[o + x] = cl[x + 1];
        }
        final t = prev[k];
        prev[k] = cl;
        cur[k] = t;
      }
    }
    _r.finish();
  }

  // ---- one component line ----------------------------------------------------

  void _line(int k) {
    final p = prev[k];
    final cl = cur[k];
    var x = 0;
    while (x < width) {
      final ra = cl[x];
      final rb = p[x + 1];
      final rc = p[x];
      final rd = p[x + 2];
      final q1 = _quant[rd - rb + maxVal];
      final q2 = _quant[rb - rc + maxVal];
      final q3 = _quant[rc - ra + maxVal];
      if (q1 == 0 && q2 == 0 && q3 == 0) {
        x = _runMode(k, cl, p, x, ra);
      } else {
        cl[x + 1] = _regular(q1, q2, q3, ra, rb, rc);
        x++;
      }
    }
  }

  /// Decodes a run starting at column [x] and the interruption sample that
  /// ends it. Returns the next column.
  int _runMode(int k, Int32List cl, Int32List p, int x, int ra) {
    final end = width;
    var i = x;
    var ri = _runIndex[k];
    while (_r.bit() != 0) {
      final full = 1 << _runOrder[ri];
      final cnt = full < end - i ? full : end - i;
      i += cnt;
      if (cnt == full && ri < 31) ri++;
      if (i == end) break;
    }
    if (i != end) {
      final bits = _runOrder[ri];
      final extra = bits > 0 ? _r.bits(bits) : 0;
      if (i + extra >= end) {
        throw const DicomImageException('JPEG-LS run exceeds the line');
      }
      i += extra;
    }
    for (var j = x; j < i; j++) {
      cl[j + 1] = ra;
    }
    _runIndex[k] = ri;
    if (i == end) return end;
    // Run interruption sample.
    final rb = p[i + 1];
    final ritype = (ra - rb).abs() <= near ? 1 : 0;
    final err = _runError(ritype, k);
    int rx;
    if (ritype == 1) {
      rx = _reconstruct(ra + err * (2 * near + 1));
    } else {
      rx = _reconstruct(rb + (ra > rb ? -err : err) * (2 * near + 1));
    }
    cl[i + 1] = rx;
    if (_runIndex[k] > 0) _runIndex[k]--;
    return i + 1;
  }

  int _reconstruct(int v) {
    final step = range * (2 * near + 1);
    if (v < -near) {
      v += step;
    } else if (v > maxVal + near) {
      v -= step;
    }
    return v < 0 ? 0 : (v > maxVal ? maxVal : v);
  }

  int _runError(int ritype, int k) {
    final nc = nr[ritype];
    final temp = ar[ritype] + (ritype == 1 ? nc >> 1 : 0);
    var kk = 0;
    while ((nc << kk) < temp) {
      kk++;
    }
    final em = _golomb(kk, limit - _runOrder[_runIndex[k]] - 1);
    final t = em + ritype;
    final map = t & 1;
    final abs = (t + map) >> 1;
    final negative = (kk != 0 || 2 * nn[ritype] >= nc) == (map == 1);
    final err = negative ? -abs : abs;
    if (err < 0) nn[ritype]++;
    ar[ritype] += (em + 1 - ritype) >> 1;
    if (nr[ritype] == reset) {
      ar[ritype] >>= 1;
      nr[ritype] >>= 1;
      nn[ritype] >>= 1;
    }
    nr[ritype]++;
    return err;
  }

  int _golomb(int k, int lim) {
    final escape = lim - qbpp - 1;
    var z = 0;
    while (_r.bit() == 0) {
      if (++z > escape) {
        throw const DicomImageException('JPEG-LS has an invalid code');
      }
    }
    if (z < escape) {
      return (z << k) + (k > 0 ? _r.bits(k) : 0);
    }
    return _r.bits(qbpp) + 1;
  }

  /// Decodes a regular mode sample from the quantized gradients.
  int _regular(int q1, int q2, int q3, int ra, int rb, int rc) {
    var sign = 1;
    if (q1 < 0 || (q1 == 0 && (q2 < 0 || (q2 == 0 && q3 < 0)))) {
      sign = -1;
      q1 = -q1;
      q2 = -q2;
      q3 = -q3;
    }
    final q = 81 * q1 + 9 * q2 + q3;
    return _regularAt(q, sign, ra, rb, rc);
  }

  int _regularAt(int q, int sign, int ra, int rb, int rc) {
    int px;
    final hi = ra > rb ? ra : rb;
    final lo = ra > rb ? rb : ra;
    if (rc >= hi) {
      px = lo;
    } else if (rc <= lo) {
      px = hi;
    } else {
      px = ra + rb - rc;
    }
    px += sign > 0 ? c[q] : -c[q];
    px = px < 0 ? 0 : (px > maxVal ? maxVal : px);

    final nq = n[q];
    final aq = a[q];
    var k = 0;
    while ((nq << k) < aq) {
      k++;
    }
    final m = _golomb(k, limit);
    var err = (m & 1) == 0 ? m >> 1 : -((m + 1) >> 1);
    if (near == 0 && k == 0 && 2 * b[q] <= -nq) err = -err - 1;

    // Update the context (A.6).
    b[q] += err * (2 * near + 1);
    a[q] += err < 0 ? -err : err;
    if (n[q] == reset) {
      a[q] >>= 1;
      b[q] = b[q] >= 0 ? b[q] >> 1 : -((-b[q] - 1) >> 1) - 1; // floor(b / 2)
      n[q] >>= 1;
    }
    n[q]++;
    final nv = n[q];
    if (b[q] <= -nv) {
      b[q] += nv;
      if (c[q] > -128) c[q]--;
      if (b[q] <= -nv) b[q] = -nv + 1;
    } else if (b[q] > 0) {
      b[q] -= nv;
      if (c[q] < 127) c[q]++;
      if (b[q] > 0) b[q] = 0;
    }
    return _reconstruct(px + sign * err * (2 * near + 1));
  }

  // ---- sample interleaved ------------------------------------------------------

  void _sampleLine() {
    final qs = List<int>.filled(count * 3, 0);
    var x = 0;
    while (x < width) {
      var allZero = true;
      for (var k = 0; k < count; k++) {
        final p = prev[k];
        final cl = cur[k];
        final ra = cl[x];
        final rb = p[x + 1];
        final rc = p[x];
        final rd = p[x + 2];
        final q1 = _quant[rd - rb + maxVal];
        final q2 = _quant[rb - rc + maxVal];
        final q3 = _quant[rc - ra + maxVal];
        qs[3 * k] = q1;
        qs[3 * k + 1] = q2;
        qs[3 * k + 2] = q3;
        if (q1 != 0 || q2 != 0 || q3 != 0) allZero = false;
      }
      if (!allZero) {
        for (var k = 0; k < count; k++) {
          final cl = cur[k];
          cl[x + 1] = _regular(
            qs[3 * k],
            qs[3 * k + 1],
            qs[3 * k + 2],
            cl[x],
            prev[k][x + 1],
            prev[k][x],
          );
        }
        x++;
        continue;
      }
      // Run of identical pixels, for all components together.
      var i = x;
      var ri = _runIndex[0];
      while (_r.bit() != 0) {
        final full = 1 << _runOrder[ri];
        final cnt = full < width - i ? full : width - i;
        i += cnt;
        if (cnt == full && ri < 31) ri++;
        if (i == width) break;
      }
      if (i != width) {
        final bits = _runOrder[ri];
        final extra = bits > 0 ? _r.bits(bits) : 0;
        if (i + extra >= width) {
          throw const DicomImageException('JPEG-LS run exceeds the line');
        }
        i += extra;
      }
      for (var k = 0; k < count; k++) {
        final cl = cur[k];
        final ra = cl[x];
        for (var j = x; j < i; j++) {
          cl[j + 1] = ra;
        }
      }
      _runIndex[0] = ri;
      if (i == width) {
        x = width;
        continue;
      }
      for (var k = 0; k < count; k++) {
        final cl = cur[k];
        final ra = cl[x];
        final rb = prev[k][i + 1];
        final err = _runError(0, 0);
        cl[i + 1] = _reconstruct(rb + (ra > rb ? -err : err) * (2 * near + 1));
      }
      if (_runIndex[0] > 0) _runIndex[0]--;
      x = i + 1;
    }
  }
}

// ---- entropy coded data ---------------------------------------------------------

/// Reads JPEG-LS entropy-coded data: after an 0xFF byte the next byte carries
/// only 7 bits, and a marker (0xFF followed by a value of 0x80 or more) ends
/// the data.
class _LsBits {
  _LsBits(this._d, this.pos);

  final Uint8List _d;

  /// Position of the next unread byte.
  int pos;

  int _acc = 0;
  int _count = 0;
  int _pad = 0;
  bool _atMarker = false;
  bool _afterFf = false;

  void _fill() {
    while (_count <= 16) {
      if (_atMarker || pos >= _d.length) {
        _atMarker = true;
        _acc <<= 8;
        _count += 8;
        _pad += 8;
        continue;
      }
      final v = _d[pos];
      if (_afterFf) {
        if (v >= 0x80) {
          _atMarker = true; // the 0xFF was the start of a marker
          continue;
        }
        _acc = (_acc << 7) | v;
        _count += 7;
        pos++;
        _afterFf = false;
      } else if (v == 0xFF) {
        if (pos + 1 >= _d.length || _d[pos + 1] >= 0x80) {
          _atMarker = true;
          continue;
        }
        _acc = (_acc << 8) | 0xFF;
        _count += 8;
        pos++;
        _afterFf = true;
      } else {
        _acc = (_acc << 8) | v;
        _count += 8;
        pos++;
      }
    }
  }

  void _take(int n) {
    _count -= n;
    _acc &= (1 << _count) - 1;
    if (_count < _pad) {
      throw const DicomImageException(
          'JPEG-LS data ends before the image does');
    }
  }

  int bit() {
    if (_count < 1) _fill();
    final v = (_acc >> (_count - 1)) & 1;
    _take(1);
    return v;
  }

  /// Reads [n] bits (1 to 16).
  int bits(int n) {
    if (_count < n) _fill();
    final v = (_acc >> (_count - n)) & ((1 << n) - 1);
    _take(n);
    return v;
  }

  /// Skips to the restart marker number [index] (0 to 7).
  void restart(int index) {
    _acc = 0;
    _count = 0;
    _pad = 0;
    _afterFf = false;
    var p = pos;
    while (p + 1 < _d.length) {
      if (_d[p] == 0xFF && _d[p + 1] >= 0x80) break;
      p++;
    }
    if (p + 1 >= _d.length || _d[p + 1] != 0xD0 + index) {
      throw const DicomImageException('JPEG-LS restart marker is missing');
    }
    pos = p + 2;
    _atMarker = false;
  }

  /// Positions [pos] at the marker that ends the scan.
  void finish() {
    var p = pos;
    while (p + 1 < _d.length) {
      if (_d[p] == 0xFF && _d[p + 1] >= 0x80) break;
      p++;
    }
    pos = p;
  }
}
