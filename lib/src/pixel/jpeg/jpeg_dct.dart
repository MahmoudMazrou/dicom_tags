import 'dart:typed_data';

import '../dicom_image_exception.dart';

/// A decoded DCT based JPEG image (ITU-T T.81 baseline, extended sequential
/// and progressive Huffman).
class JpegDctImage {
  /// Creates a result.
  JpegDctImage(
    this.width,
    this.height,
    this.components,
    this.precision,
    this.bytes,
  );

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Number of components (1 to 4).
  final int components;

  /// Sample precision in bits (8 to 12).
  final int precision;

  /// Interleaved samples, little endian: one byte per sample up to 8 bits of
  /// precision, otherwise two. Three component images are RGB.
  final Uint8List bytes;

  /// Bytes per sample in [bytes].
  int get bytesPerSample => precision > 8 ? 2 : 1;
}

/// Where the colors of a three component JPEG come from when the stream does
/// not say so itself.
enum JpegColorHint {
  /// Convert YCbCr to RGB unless the stream says it is RGB.
  ycc,

  /// Keep the samples as RGB unless the stream says it is YCbCr.
  rgb,
}

/// Largest image (width x height x components) this decoder allocates.
const int _maxSamples = 1 << 27;

const List<int> _zigzag = [
  0, 1, 8, 16, 9, 2, 3, 10, //
  17, 24, 32, 25, 18, 11, 4, 5,
  12, 19, 26, 33, 40, 48, 41, 34,
  27, 20, 13, 6, 7, 14, 21, 28,
  35, 42, 49, 56, 57, 50, 43, 36,
  29, 22, 15, 23, 30, 37, 44, 51,
  58, 59, 52, 45, 38, 31, 39, 46,
  53, 60, 61, 54, 47, 55, 62, 63,
];

/// Decodes a Huffman coded DCT JPEG: baseline (SOF0), extended sequential
/// (SOF1, 8 to 12 bit) and progressive (SOF2), with restart intervals, any
/// sampling factors and one to four components.
///
/// Three component images are returned as RGB: YCbCr is converted unless an
/// Adobe APP14 marker with transform 0 (or component ids `R`, `G`, `B`) says
/// the samples already are RGB. Without any hint [hint] decides.
JpegDctImage decodeJpegDct(
  Uint8List data, {
  JpegColorHint hint = JpegColorHint.ycc,
}) => _JpegDecoder(data, hint).decode();

class _Comp {
  _Comp(this.id, this.h, this.v, this.quantId);
  final int id;
  final int h;
  final int v;
  final int quantId;

  /// Blocks per row / column of the stored (MCU padded) coefficient array.
  int blocksW = 0;
  int blocksH = 0;

  /// Real size of the component in samples.
  int width = 0;
  int height = 0;

  late Int16List coefs;
  Int32List? quant; // natural order, latched at the first scan
  bool seen = false;
  int pred = 0;
}

class _Huff {
  _Huff(this.fast, this.vals, this.maxCode, this.valPtr);

  /// 9 bit lookup: `(length << 8) | symbol`, 0 when the code is longer.
  final Uint16List fast;
  final Uint8List vals;
  final Int32List maxCode; // per length 1..16, -1 when none
  final Int32List valPtr; // index of the first symbol minus its first code
}

class _JpegDecoder {
  _JpegDecoder(this.d, this.hint);

  final Uint8List d;
  final JpegColorHint hint;

  int pos = 2;
  int width = 0;
  int height = 0;
  int precision = 0;
  bool progressive = false;
  List<_Comp>? comps;
  int hmax = 1;
  int vmax = 1;
  int mcusX = 0;
  int mcusY = 0;
  int restartInterval = 0;
  int? adobe; // transform flag of an Adobe APP14 marker
  bool jfif = false;
  final quant = List<Int32List?>.filled(4, null);
  final dcTables = List<_Huff?>.filled(4, null);
  final acTables = List<_Huff?>.filled(4, null);
  int eobRun = 0;

  /// Blocks visited by all scans so far, to bound the work a hostile file can
  /// ask for.
  int visited = 0;

  JpegDctImage decode() {
    final length = d.length;
    if (length < 4 || d[0] != 0xFF || d[1] != 0xD8) {
      throw const DicomImageException('Not a JPEG codestream (no SOI marker)');
    }
    var scans = 0;
    while (true) {
      final m = _findMarker(pos);
      if (m < 0) break;
      final code = d[m + 1];
      pos = m + 2;
      if (code == 0xD8 || code == 0x01 || (code >= 0xD0 && code <= 0xD7)) {
        continue;
      }
      if (code == 0xD9) break;
      final n = _segmentLength(pos);
      final body = pos + 2;
      final end = pos + n;
      switch (code) {
        case 0xC0:
        case 0xC1:
        case 0xC2:
          _readFrame(code, body, end);
        case 0xC3:
        case 0xC5:
        case 0xC6:
        case 0xC7:
        case 0xC9:
        case 0xCA:
        case 0xCB:
        case 0xCD:
        case 0xCE:
        case 0xCF:
          throw DicomImageException(
            'JPEG process SOF${code - 0xC0} is not supported (only Huffman '
            'coded sequential and progressive DCT)',
          );
        case 0xC4:
          _readHuffman(body, end);
        case 0xDB:
          _readQuant(body, end);
        case 0xDD:
          if (n != 4) {
            throw const DicomImageException('JPEG restart interval is invalid');
          }
          restartInterval = (d[body] << 8) | d[body + 1];
        case 0xE0:
          if (n >= 7 &&
              d[body] == 0x4A &&
              d[body + 1] == 0x46 &&
              d[body + 2] == 0x49 &&
              d[body + 3] == 0x46 &&
              d[body + 4] == 0) {
            jfif = true;
          }
        case 0xEE:
          // "Adobe" followed by version, two flags words and the transform.
          if (n >= 14 &&
              d[body] == 0x41 &&
              d[body + 1] == 0x64 &&
              d[body + 2] == 0x6F &&
              d[body + 3] == 0x62 &&
              d[body + 4] == 0x65) {
            adobe = d[body + 11];
          }
        case 0xDC:
          throw const DicomImageException('JPEG DNL marker is not supported');
        case 0xDA:
          _decodeScan(body, end);
          scans++;
          continue; // pos was set by the scan
      }
      pos = end;
    }
    final list = comps;
    if (list == null || scans == 0 || list.any((c) => !c.seen)) {
      throw const DicomImageException('JPEG has no complete image');
    }
    return _finish(list);
  }

  int _findMarker(int from) {
    var p = from;
    final length = d.length;
    while (p + 1 < length) {
      if (d[p] == 0xFF && d[p + 1] != 0 && d[p + 1] != 0xFF) return p;
      p++;
    }
    return -1;
  }

  int _segmentLength(int at) {
    if (at + 2 > d.length) {
      throw const DicomImageException('JPEG segment is truncated');
    }
    final n = (d[at] << 8) | d[at + 1];
    if (n < 2 || at + n > d.length) {
      throw const DicomImageException('JPEG segment length is invalid');
    }
    return n;
  }

  void _readFrame(int code, int body, int end) {
    if (comps != null) {
      throw const DicomImageException('JPEG has more than one frame header');
    }
    if (end - body < 6) {
      throw const DicomImageException('JPEG frame header is too short');
    }
    progressive = code == 0xC2;
    precision = d[body];
    height = (d[body + 1] << 8) | d[body + 2];
    width = (d[body + 3] << 8) | d[body + 4];
    final count = d[body + 5];
    if (precision < 8 || precision > 12) {
      throw DicomImageException(
        'JPEG DCT precision $precision bits is not supported (8 to 12)',
      );
    }
    if (width < 1 || height < 1) {
      throw const DicomImageException(
        'JPEG image size is zero (DNL is not supported)',
      );
    }
    if (count < 1 || count > 4 || end - body != 6 + 3 * count) {
      throw DicomImageException('JPEG has an invalid component count $count');
    }
    if (width * height * count > _maxSamples) {
      throw DicomImageException('JPEG of $width x $height is too large');
    }
    final list = <_Comp>[];
    for (var i = 0; i < count; i++) {
      final at = body + 6 + 3 * i;
      final id = d[at];
      final h = d[at + 1] >> 4;
      final v = d[at + 1] & 0x0F;
      final q = d[at + 2];
      if (list.any((c) => c.id == id)) {
        throw const DicomImageException('JPEG repeats a component id');
      }
      if (h < 1 || h > 4 || v < 1 || v > 4 || q > 3) {
        throw const DicomImageException('JPEG component is invalid');
      }
      list.add(_Comp(id, h, v, q));
    }
    for (final c in list) {
      if (c.h > hmax) hmax = c.h;
      if (c.v > vmax) vmax = c.v;
    }
    mcusX = (width + 8 * hmax - 1) ~/ (8 * hmax);
    mcusY = (height + 8 * vmax - 1) ~/ (8 * vmax);
    for (final c in list) {
      c.blocksW = mcusX * c.h;
      c.blocksH = mcusY * c.v;
      c.width = (width * c.h + hmax - 1) ~/ hmax;
      c.height = (height * c.v + vmax - 1) ~/ vmax;
      c.coefs = Int16List(c.blocksW * c.blocksH * 64);
    }
    comps = list;
  }

  void _readQuant(int body, int end) {
    var p = body;
    while (p < end) {
      final pqTq = d[p++];
      final wide = (pqTq >> 4) != 0;
      final id = pqTq & 0x0F;
      if ((pqTq >> 4) > 1 || id > 3) {
        throw const DicomImageException('JPEG quantization table is invalid');
      }
      if (p + (wide ? 128 : 64) > end) {
        throw const DicomImageException('JPEG quantization table is truncated');
      }
      final table = Int32List(64);
      for (var i = 0; i < 64; i++) {
        final v = wide ? (d[p] << 8) | d[p + 1] : d[p];
        p += wide ? 2 : 1;
        table[_zigzag[i]] = v;
      }
      quant[id] = table;
    }
  }

  void _readHuffman(int body, int end) {
    var p = body;
    while (p < end) {
      if (end - p < 17) {
        throw const DicomImageException('JPEG Huffman table is truncated');
      }
      final tcTh = d[p++];
      final id = tcTh & 0x0F;
      if ((tcTh >> 4) > 1 || id > 3) {
        throw const DicomImageException('JPEG Huffman table id is invalid');
      }
      final counts = Uint8List.sublistView(d, p, p + 16);
      p += 16;
      var total = 0;
      for (final c in counts) {
        total += c;
      }
      if (total > 256 || p + total > end) {
        throw const DicomImageException('JPEG Huffman table is truncated');
      }
      final vals = Uint8List.fromList(d.sublist(p, p + total));
      p += total;
      final fast = Uint16List(512);
      final maxCode = Int32List(17)..fillRange(0, 17, -1);
      final valPtr = Int32List(17);
      var code = 0;
      var k = 0;
      for (var len = 1; len <= 16; len++) {
        final c = counts[len - 1];
        if (c > 0) {
          valPtr[len] = k - code;
          for (var i = 0; i < c; i++) {
            if (code >= (1 << len)) {
              throw const DicomImageException('JPEG Huffman table is invalid');
            }
            if (len <= 9) {
              final first = code << (9 - len);
              fast.fillRange(
                first,
                first + (1 << (9 - len)),
                (len << 8) | vals[k],
              );
            }
            code++;
            k++;
          }
          maxCode[len] = code - 1;
        }
        code <<= 1;
      }
      final table = _Huff(fast, vals, maxCode, valPtr);
      if ((tcTh >> 4) == 0) {
        dcTables[id] = table;
      } else {
        acTables[id] = table;
      }
    }
  }

  // ---- scans ----------------------------------------------------------------

  void _decodeScan(int body, int end) {
    final list = comps;
    if (list == null) {
      throw const DicomImageException('JPEG scan before the frame header');
    }
    final ns = d[body];
    if (ns < 1 || ns > list.length || end - body != 4 + 2 * ns) {
      throw const DicomImageException('JPEG scan header is invalid');
    }
    final scanComps = <_Comp>[];
    final dc = <_Huff?>[];
    final ac = <_Huff?>[];
    for (var i = 0; i < ns; i++) {
      final id = d[body + 1 + 2 * i];
      final index = list.indexWhere((c) => c.id == id);
      if (index < 0 || scanComps.contains(list[index])) {
        throw const DicomImageException('JPEG scan names a bad component');
      }
      final tables = d[body + 2 + 2 * i];
      if ((tables >> 4) > 3 || (tables & 15) > 3) {
        throw const DicomImageException('JPEG scan table id is invalid');
      }
      scanComps.add(list[index]);
      dc.add(dcTables[tables >> 4]);
      ac.add(acTables[tables & 15]);
    }
    var ss = d[body + 1 + 2 * ns];
    var se = d[body + 2 + 2 * ns];
    final ahAl = d[body + 3 + 2 * ns];
    var ah = ahAl >> 4;
    var al = ahAl & 15;
    if (progressive) {
      if (ss > se || se > 63 || al > 13 || (ss == 0 && se != 0) || ah > 13) {
        throw const DicomImageException('JPEG scan parameters are invalid');
      }
      if (ss > 0 && ns != 1) {
        throw const DicomImageException(
          'JPEG progressive AC scan has several components',
        );
      }
      if (ah != 0 && ah != al + 1) {
        throw const DicomImageException('JPEG scan parameters are invalid');
      }
    } else {
      ss = 0;
      se = 63;
      ah = 0;
      al = 0;
    }
    // Latch the quantization tables at the first scan of a component.
    for (final c in scanComps) {
      if (!c.seen) {
        final q = quant[c.quantId];
        if (q == null) {
          throw const DicomImageException(
            'JPEG uses a missing quantization '
            'table',
          );
        }
        c.quant = q;
        c.seen = true;
      }
    }
    // Check the tables the scan will use.
    for (var i = 0; i < ns; i++) {
      final needDc = !progressive || (ss == 0 && ah == 0);
      final needAc = !progressive || ss > 0;
      if ((needDc && dc[i] == null) || (needAc && ac[i] == null)) {
        throw const DicomImageException('JPEG scan uses a missing table');
      }
    }

    // Blocks of the scan grid.
    final interleaved = ns > 1;
    final gridW = interleaved ? mcusX : (scanComps[0].width + 7) >> 3;
    final gridH = interleaved ? mcusY : (scanComps[0].height + 7) >> 3;
    if (!progressive && gridW * gridH * ns * 2 > (d.length - end) * 8) {
      // Every block takes at least two bits: refuse impossible sizes.
      throw const DicomImageException(
        'JPEG data is too short for the image size',
      );
    }
    visited += gridW * gridH * ns;
    var budget = 0;
    for (final c in list) {
      budget += c.blocksW * c.blocksH;
    }
    if (visited > budget * 64) {
      throw const DicomImageException('JPEG has too many scans');
    }
    final reader = _Bits(d, end);
    for (final c in scanComps) {
      c.pred = 0;
    }
    eobRun = 0;
    var restartIndex = 0;
    var untilRestart = restartInterval;
    final total = gridW * gridH;
    for (var n = 0; n < total; n++) {
      if (restartInterval > 0) {
        if (untilRestart == 0) {
          reader.restart(restartIndex);
          restartIndex = (restartIndex + 1) & 7;
          untilRestart = restartInterval;
          for (final c in scanComps) {
            c.pred = 0;
          }
          eobRun = 0;
        }
        untilRestart--;
      }
      final mx = n % gridW;
      final my = n ~/ gridW;
      for (var i = 0; i < ns; i++) {
        final c = scanComps[i];
        if (interleaved) {
          for (var by = 0; by < c.v; by++) {
            for (var bx = 0; bx < c.h; bx++) {
              final block = (my * c.v + by) * c.blocksW + mx * c.h + bx;
              _decodeBlock(reader, c, block * 64, dc[i], ac[i], ss, se, ah, al);
            }
          }
        } else {
          _decodeBlock(
            reader,
            c,
            (my * c.blocksW + mx) * 64,
            dc[i],
            ac[i],
            ss,
            se,
            ah,
            al,
          );
        }
      }
    }
    pos = reader.pos;
  }

  void _decodeBlock(
    _Bits r,
    _Comp c,
    int at,
    _Huff? dc,
    _Huff? ac,
    int ss,
    int se,
    int ah,
    int al,
  ) {
    final coefs = c.coefs;
    if (!progressive) {
      final s = r.huff(dc!);
      if (s > 15) {
        throw const DicomImageException('JPEG has an invalid DC size');
      }
      if (s != 0) c.pred += r.extend(s);
      coefs[at] = c.pred;
      final table = ac!;
      for (var k = 1; k < 64;) {
        final rs = r.huff(table);
        final run = rs >> 4;
        final size = rs & 15;
        if (size == 0) {
          if (run != 15) break;
          k += 16;
          continue;
        }
        k += run;
        if (k > 63) {
          throw const DicomImageException(
            'JPEG block has too many '
            'coefficients',
          );
        }
        coefs[at + _zigzag[k]] = r.extend(size);
        k++;
      }
      return;
    }

    if (ss == 0) {
      if (ah == 0) {
        final s = r.huff(dc!);
        if (s > 15) {
          throw const DicomImageException('JPEG has an invalid DC size');
        }
        if (s != 0) c.pred += r.extend(s);
        coefs[at] = c.pred * (1 << al);
      } else if (r.bit() != 0) {
        coefs[at] |= 1 << al;
      }
      return;
    }

    final table = ac!;
    if (ah == 0) {
      // First AC scan of a band.
      if (eobRun > 0) {
        eobRun--;
        return;
      }
      for (var k = ss; k <= se;) {
        final rs = r.huff(table);
        final run = rs >> 4;
        final size = rs & 15;
        if (size == 0) {
          if (run == 15) {
            k += 16;
            continue;
          }
          eobRun = 1 << run;
          if (run > 0) eobRun += r.bits(run);
          eobRun--;
          break;
        }
        k += run;
        if (k > se) {
          throw const DicomImageException(
            'JPEG block has too many '
            'coefficients',
          );
        }
        coefs[at + _zigzag[k]] = r.extend(size) * (1 << al);
        k++;
      }
      return;
    }

    // AC refinement.
    final p1 = 1 << al;
    final m1 = -p1;
    var k = ss;
    if (eobRun == 0) {
      while (k <= se) {
        final rs = r.huff(table);
        var run = rs >> 4;
        final size = rs & 15;
        var value = 0;
        if (size != 0) {
          if (size != 1) {
            throw const DicomImageException('JPEG refinement size is invalid');
          }
          value = r.bit() != 0 ? p1 : m1;
        } else if (run != 15) {
          eobRun = 1 << run;
          if (run > 0) eobRun += r.bits(run);
          break;
        }
        // Skip [run] zero coefficients, refining the non-zero ones passed.
        while (k <= se) {
          final i = at + _zigzag[k];
          final v = coefs[i];
          if (v != 0) {
            if (r.bit() != 0 && (v & p1) == 0) {
              coefs[i] = v >= 0 ? v + p1 : v + m1;
            }
          } else {
            if (--run < 0) break;
          }
          k++;
        }
        if (value != 0) {
          if (k > se) {
            throw const DicomImageException(
              'JPEG block has too many '
              'coefficients',
            );
          }
          coefs[at + _zigzag[k]] = value;
        }
        k++;
      }
    }
    if (eobRun > 0) {
      for (; k <= se; k++) {
        final i = at + _zigzag[k];
        final v = coefs[i];
        if (v != 0 && r.bit() != 0 && (v & p1) == 0) {
          coefs[i] = v >= 0 ? v + p1 : v + m1;
        }
      }
      eobRun--;
    }
  }

  // ---- reconstruction ---------------------------------------------------------

  JpegDctImage _finish(List<_Comp> list) {
    final planes = <Uint16List>[]; // full size planes, width x height
    for (final c in list) {
      planes.add(_reconstruct(c));
    }
    final count = list.length;
    final maxVal = (1 << precision) - 1;
    final wide = precision > 8;
    final bytes = Uint8List(width * height * count * (wide ? 2 : 1));
    var convert = false;
    if (count == 3) {
      final a = adobe;
      if (a != null) {
        convert = a != 0;
      } else if (jfif) {
        convert = true;
      } else if (list[0].id == 0x52 &&
          list[1].id == 0x47 &&
          list[2].id == 0x42) {
        convert = false; // 'R', 'G', 'B'
      } else {
        convert = hint == JpegColorHint.ycc;
      }
    }
    final n = width * height;
    if (convert) {
      _yccToRgb(planes, n, maxVal, wide, bytes);
    } else {
      for (var c = 0; c < count; c++) {
        final p = planes[c];
        if (wide) {
          for (var i = 0, o = c * 2; i < n; i++, o += count * 2) {
            bytes[o] = p[i] & 0xFF;
            bytes[o + 1] = p[i] >> 8;
          }
        } else {
          for (var i = 0, o = c; i < n; i++, o += count) {
            bytes[o] = p[i];
          }
        }
      }
    }
    return JpegDctImage(width, height, count, precision, bytes);
  }

  /// IJG style fixed point YCbCr to RGB (T.871).
  static void _yccToRgbTables(
    int maxVal,
    Int32List crR,
    Int32List cbB,
    Int32List crG,
    Int32List cbG,
  ) {
    final half = (maxVal + 1) >> 1;
    for (var i = 0; i <= maxVal; i++) {
      final x = i - half;
      crR[i] = _sar(91881 * x + 32768, 16);
      cbB[i] = _sar(116130 * x + 32768, 16);
      crG[i] = -46802 * x;
      cbG[i] = -22554 * x + 32768;
    }
  }

  void _yccToRgb(
    List<Uint16List> planes,
    int n,
    int maxVal,
    bool wide,
    Uint8List out,
  ) {
    final crR = Int32List(maxVal + 1);
    final cbB = Int32List(maxVal + 1);
    final crG = Int32List(maxVal + 1);
    final cbG = Int32List(maxVal + 1);
    _yccToRgbTables(maxVal, crR, cbB, crG, cbG);
    final py = planes[0];
    final pcb = planes[1];
    final pcr = planes[2];
    int clip(int v) => v < 0 ? 0 : (v > maxVal ? maxVal : v);
    for (var i = 0, o = 0; i < n; i++) {
      final y = py[i];
      final cb = pcb[i];
      final cr = pcr[i];
      final r = clip(y + crR[cr]);
      final g = clip(y + _sar(cbG[cb] + crG[cr], 16));
      final b = clip(y + cbB[cb]);
      if (wide) {
        out[o++] = r & 0xFF;
        out[o++] = r >> 8;
        out[o++] = g & 0xFF;
        out[o++] = g >> 8;
        out[o++] = b & 0xFF;
        out[o++] = b >> 8;
      } else {
        out[o++] = r;
        out[o++] = g;
        out[o++] = b;
      }
    }
  }

  /// Dequantizes and transforms [c], then upsamples to a width x height plane.
  Uint16List _reconstruct(_Comp c) {
    final stride = c.blocksW * 8;
    final plane = Uint16List(stride * c.blocksH * 8);
    final q = c.quant!;
    final maxVal = (1 << precision) - 1;
    final center = 1 << (precision - 1);
    final pass1 = precision > 8 ? 1 : 2;
    final ws = Int32List(64);
    final coefs = c.coefs;
    final realBlocksW = (c.width + 7) >> 3;
    final realBlocksH = (c.height + 7) >> 3;
    for (var by = 0; by < realBlocksH; by++) {
      for (var bx = 0; bx < realBlocksW; bx++) {
        _idct(
          coefs,
          (by * c.blocksW + bx) * 64,
          q,
          ws,
          plane,
          by * 8 * stride + bx * 8,
          stride,
          pass1,
          center,
          maxVal,
        );
      }
    }
    return _upsample(plane, stride, c);
  }

  Uint16List _upsample(Uint16List plane, int stride, _Comp c) {
    final out = Uint16List(width * height);
    final w = width;
    final h = height;
    final cw = c.width;
    final ch = c.height;
    if (c.h == hmax && c.v == vmax) {
      for (var y = 0; y < h; y++) {
        out.setRange(y * w, y * w + w, plane, y * stride);
      }
      return out;
    }
    final hr = hmax ~/ c.h;
    final vr = vmax ~/ c.v;
    final exact = hmax % c.h == 0 && vmax % c.v == 0;
    if (exact && hr == 2 && vr == 1 && cw > 1) {
      _fancyH2V1(plane, stride, out, w, h, cw);
    } else if (exact && hr == 1 && vr == 2) {
      _fancyH1V2(plane, stride, out, w, h, ch);
    } else if (exact && hr == 2 && vr == 2 && cw > 1) {
      _fancyH2V2(plane, stride, out, w, h, cw, ch);
    } else {
      for (var y = 0; y < h; y++) {
        final sy = y * c.v ~/ vmax;
        for (var x = 0; x < w; x++) {
          out[y * w + x] = plane[sy * stride + x * c.h ~/ hmax];
        }
      }
    }
    return out;
  }

  static void _fancyH2V1(
    Uint16List p,
    int stride,
    Uint16List out,
    int w,
    int h,
    int cw,
  ) {
    for (var y = 0; y < h; y++) {
      final row = y * stride;
      final o = y * w;
      for (var x = 0; x < w; x++) {
        final i = x >> 1;
        final cur = p[row + i];
        int v;
        if ((x & 1) == 0) {
          v = i == 0 ? cur : (cur * 3 + p[row + i - 1] + 1) >> 2;
        } else {
          v = i == cw - 1 ? cur : (cur * 3 + p[row + i + 1] + 2) >> 2;
        }
        out[o + x] = v;
      }
    }
  }

  static void _fancyH1V2(
    Uint16List p,
    int stride,
    Uint16List out,
    int w,
    int h,
    int ch,
  ) {
    for (var y = 0; y < h; y++) {
      final i0 = y >> 1;
      final up = (y & 1) == 0;
      var i1 = up ? i0 - 1 : i0 + 1;
      if (i1 < 0) i1 = 0;
      if (i1 > ch - 1) i1 = ch - 1;
      final r0 = i0 * stride;
      final r1 = i1 * stride;
      final bias = up ? 1 : 2;
      for (var x = 0; x < w; x++) {
        out[y * w + x] = (p[r0 + x] * 3 + p[r1 + x] + bias) >> 2;
      }
    }
  }

  static void _fancyH2V2(
    Uint16List p,
    int stride,
    Uint16List out,
    int w,
    int h,
    int cw,
    int ch,
  ) {
    for (var y = 0; y < h; y++) {
      final i0 = y >> 1;
      var i1 = (y & 1) == 0 ? i0 - 1 : i0 + 1;
      if (i1 < 0) i1 = 0;
      if (i1 > ch - 1) i1 = ch - 1;
      final r0 = i0 * stride;
      final r1 = i1 * stride;
      final o = y * w;
      for (var x = 0; x < w; x++) {
        final i = x >> 1;
        final cur = p[r0 + i] * 3 + p[r1 + i];
        int v;
        if ((x & 1) == 0) {
          if (i == 0) {
            v = (cur * 4 + 8) >> 4;
          } else {
            v = (cur * 3 + p[r0 + i - 1] * 3 + p[r1 + i - 1] + 8) >> 4;
          }
        } else {
          if (i == cw - 1) {
            v = (cur * 4 + 7) >> 4;
          } else {
            v = (cur * 3 + p[r0 + i + 1] * 3 + p[r1 + i + 1] + 7) >> 4;
          }
        }
        out[o + x] = v;
      }
    }
  }
}

// ---- inverse DCT ------------------------------------------------------------

// Fixed point constants of the IJG accurate integer IDCT (jidctint.c).
const int _f0298 = 2446;
const int _f0390 = 3196;
const int _f0541 = 4433;
const int _f0765 = 6270;
const int _f0899 = 7373;
const int _f1175 = 9633;
const int _f1501 = 12299;
const int _f1847 = 15137;
const int _f1961 = 16069;
const int _f2053 = 16819;
const int _f2562 = 20995;
const int _f3072 = 25172;

/// Dequantizes the block at [at] in [coefs], transforms it and writes the
/// 8 x 8 samples to [out] at [o] (row [stride]).
void _idct(
  Int16List coefs,
  int at,
  Int32List q,
  Int32List ws,
  Uint16List out,
  int o,
  int stride,
  int pass1,
  int center,
  int maxVal,
) {
  const constBits = 13;
  // Pass 1: columns.
  for (var c = 0; c < 8; c++) {
    final i = at + c;
    if (coefs[i + 8] == 0 &&
        coefs[i + 16] == 0 &&
        coefs[i + 24] == 0 &&
        coefs[i + 32] == 0 &&
        coefs[i + 40] == 0 &&
        coefs[i + 48] == 0 &&
        coefs[i + 56] == 0) {
      final dc = coefs[i] * q[c] * (1 << pass1);
      for (var r = 0; r < 8; r++) {
        ws[r * 8 + c] = dc;
      }
      continue;
    }
    var z2 = coefs[i + 16] * q[c + 16];
    var z3 = coefs[i + 48] * q[c + 48];
    var z1 = (z2 + z3) * _f0541;
    var tmp2 = z1 - z3 * _f1847;
    var tmp3 = z1 + z2 * _f0765;
    z2 = coefs[i] * q[c];
    z3 = coefs[i + 32] * q[c + 32];
    var tmp0 = (z2 + z3) * _one;
    var tmp1 = (z2 - z3) * _one;
    final tmp10 = tmp0 + tmp3;
    final tmp13 = tmp0 - tmp3;
    final tmp11 = tmp1 + tmp2;
    final tmp12 = tmp1 - tmp2;
    tmp0 = coefs[i + 56] * q[c + 56];
    tmp1 = coefs[i + 40] * q[c + 40];
    tmp2 = coefs[i + 24] * q[c + 24];
    tmp3 = coefs[i + 8] * q[c + 8];
    z1 = tmp0 + tmp3;
    z2 = tmp1 + tmp2;
    z3 = tmp0 + tmp2;
    var z4 = tmp1 + tmp3;
    final z5 = (z3 + z4) * _f1175;
    tmp0 *= _f0298;
    tmp1 *= _f2053;
    tmp2 *= _f3072;
    tmp3 *= _f1501;
    z1 *= -_f0899;
    z2 *= -_f2562;
    z3 = z3 * -_f1961 + z5;
    z4 = z4 * -_f0390 + z5;
    tmp0 += z1 + z3;
    tmp1 += z2 + z4;
    tmp2 += z2 + z3;
    tmp3 += z1 + z4;
    const shift = constBits;
    final s = shift - pass1;
    final round = 1 << (s - 1);
    ws[c] = _sar(tmp10 + tmp3 + round, s);
    ws[56 + c] = _sar(tmp10 - tmp3 + round, s);
    ws[8 + c] = _sar(tmp11 + tmp2 + round, s);
    ws[48 + c] = _sar(tmp11 - tmp2 + round, s);
    ws[16 + c] = _sar(tmp12 + tmp1 + round, s);
    ws[40 + c] = _sar(tmp12 - tmp1 + round, s);
    ws[24 + c] = _sar(tmp13 + tmp0 + round, s);
    ws[32 + c] = _sar(tmp13 - tmp0 + round, s);
  }

  // Pass 2: rows.
  final s2 = constBits + pass1 + 3;
  final round2 = 1 << (s2 - 1);
  for (var r = 0; r < 8; r++) {
    final w = r * 8;
    final dst = o + r * stride;
    var z2 = ws[w + 2];
    var z3 = ws[w + 6];
    var z1 = (z2 + z3) * _f0541;
    var tmp2 = z1 - z3 * _f1847;
    var tmp3 = z1 + z2 * _f0765;
    var tmp0 = (ws[w] + ws[w + 4]) * _one;
    var tmp1 = (ws[w] - ws[w + 4]) * _one;
    final tmp10 = tmp0 + tmp3;
    final tmp13 = tmp0 - tmp3;
    final tmp11 = tmp1 + tmp2;
    final tmp12 = tmp1 - tmp2;
    tmp0 = ws[w + 7];
    tmp1 = ws[w + 5];
    tmp2 = ws[w + 3];
    tmp3 = ws[w + 1];
    z1 = tmp0 + tmp3;
    z2 = tmp1 + tmp2;
    z3 = tmp0 + tmp2;
    var z4 = tmp1 + tmp3;
    final z5 = (z3 + z4) * _f1175;
    tmp0 *= _f0298;
    tmp1 *= _f2053;
    tmp2 *= _f3072;
    tmp3 *= _f1501;
    z1 *= -_f0899;
    z2 *= -_f2562;
    z3 = z3 * -_f1961 + z5;
    z4 = z4 * -_f0390 + z5;
    tmp0 += z1 + z3;
    tmp1 += z2 + z4;
    tmp2 += z2 + z3;
    tmp3 += z1 + z4;
    out[dst] = _clip(_sar(tmp10 + tmp3 + round2, s2) + center, maxVal);
    out[dst + 7] = _clip(_sar(tmp10 - tmp3 + round2, s2) + center, maxVal);
    out[dst + 1] = _clip(_sar(tmp11 + tmp2 + round2, s2) + center, maxVal);
    out[dst + 6] = _clip(_sar(tmp11 - tmp2 + round2, s2) + center, maxVal);
    out[dst + 2] = _clip(_sar(tmp12 + tmp1 + round2, s2) + center, maxVal);
    out[dst + 5] = _clip(_sar(tmp12 - tmp1 + round2, s2) + center, maxVal);
    out[dst + 3] = _clip(_sar(tmp13 + tmp0 + round2, s2) + center, maxVal);
    out[dst + 4] = _clip(_sar(tmp13 - tmp0 + round2, s2) + center, maxVal);
  }
}

/// 1 in the fixed point format of the constants above (`1 << 13`). Shifts of
/// negative values are written as products: dart2js can return them unsigned.
const int _one = 8192;

/// Arithmetic shift right. `>>` on a negative value is not safe in dart2js,
/// which can return it as an unsigned number.
int _sar(int v, int n) => v >= 0 ? v >> n : -((-v - 1) >> n) - 1;

int _clip(int v, int maxVal) => v < 0 ? 0 : (v > maxVal ? maxVal : v);

// ---- entropy coded data -------------------------------------------------------

/// Reads entropy-coded data: removes byte stuffing and stops at markers.
class _Bits {
  _Bits(this._d, this.pos);

  final Uint8List _d;

  /// Position of the next unread byte.
  int pos;

  int _acc = 0;
  int _count = 0;
  int _pad = 0;
  bool _atMarker = false;

  void _fill() {
    while (_count <= 16) {
      var b = 0;
      if (_atMarker || pos >= _d.length) {
        _pad += 8;
      } else {
        final v = _d[pos];
        if (v != 0xFF) {
          b = v;
          pos++;
        } else if (pos + 1 >= _d.length) {
          _atMarker = true;
          _pad += 8;
        } else {
          final next = _d[pos + 1];
          if (next == 0) {
            b = 0xFF;
            pos += 2;
          } else if (next == 0xFF) {
            pos++; // fill byte
            continue;
          } else {
            _atMarker = true;
            _pad += 8;
          }
        }
      }
      _acc = (_acc << 8) | b;
      _count += 8;
    }
  }

  void _take(int n) {
    _count -= n;
    _acc &= (1 << _count) - 1;
    if (_count < _pad) {
      throw const DicomImageException('JPEG data ends before the image does');
    }
  }

  /// Decodes one Huffman symbol.
  int huff(_Huff t) {
    _fill();
    final entry = t.fast[(_acc >> (_count - 9)) & 0x1FF];
    if (entry != 0) {
      _take(entry >> 8);
      return entry & 0xFF;
    }
    for (var len = 10; len <= 16; len++) {
      final code = (_acc >> (_count - len)) & ((1 << len) - 1);
      final max = t.maxCode[len];
      if (max >= 0 && code <= max) {
        final index = t.valPtr[len] + code;
        if (index < 0 || index >= t.vals.length) break;
        _take(len);
        return t.vals[index];
      }
    }
    throw const DicomImageException('JPEG has an invalid Huffman code');
  }

  /// Reads [n] bits (1 to 16).
  int bits(int n) {
    _fill();
    final v = (_acc >> (_count - n)) & ((1 << n) - 1);
    _take(n);
    return v;
  }

  int bit() {
    _fill();
    final v = (_acc >> (_count - 1)) & 1;
    _take(1);
    return v;
  }

  /// Reads [n] bits (1 to 15) and sign extends them (T.81 F.2.2.1).
  int extend(int n) {
    final v = bits(n);
    return v < (1 << (n - 1)) ? v - (1 << n) + 1 : v;
  }

  /// Skips to the restart marker with number [index] (0 to 7).
  void restart(int index) {
    _acc = 0;
    _count = 0;
    _pad = 0;
    var p = pos;
    while (p + 1 < _d.length) {
      if (_d[p] == 0xFF && _d[p + 1] != 0 && _d[p + 1] != 0xFF) break;
      p++;
    }
    if (p + 1 >= _d.length || _d[p + 1] != 0xD0 + index) {
      throw const DicomImageException('JPEG restart marker is missing');
    }
    pos = p + 2;
    _atMarker = false;
  }
}
