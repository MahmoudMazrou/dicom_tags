import 'dart:typed_data';

import '../dicom_image_exception.dart';

/// A decoded lossless JPEG image: interleaved samples.
class JpegLosslessImage {
  /// Creates a result.
  JpegLosslessImage(
    this.width,
    this.height,
    this.components,
    this.precision,
    this.samples,
  );

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Number of components.
  final int components;

  /// Sample precision in bits (2 to 16).
  final int precision;

  /// `width * height * components` samples, component by component for each
  /// pixel, with the point transform already undone.
  final Uint16List samples;
}

class _Component {
  _Component(this.id);
  final int id;
  bool decoded = false;
}

/// Decodes a lossless JPEG codestream (ITU-T T.81 Annex H, SOF3, Huffman
/// coding): predictors 1 to 7, point transform, restart intervals and one
/// to four components, interleaved in one scan or in several scans.
JpegLosslessImage decodeJpegLossless(Uint8List d) {
  final length = d.length;
  if (length < 4 || d[0] != 0xFF || d[1] != 0xD8) {
    throw const DicomImageException('Not a JPEG codestream (no SOI marker)');
  }

  var pos = 2;
  var width = 0;
  var height = 0;
  var precision = 0;
  List<_Component>? components;
  List<Uint16List>? planes;
  var restartInterval = 0;
  final tables = List<Uint16List?>.filled(4, null);
  var finished = false;

  /// Position of the next marker at or after [from], or -1.
  int findMarker(int from) {
    var p = from;
    while (p + 1 < length) {
      if (d[p] == 0xFF && d[p + 1] != 0 && d[p + 1] != 0xFF) return p;
      p++;
    }
    return -1;
  }

  int segmentLength(int at) {
    if (at + 2 > length) {
      throw const DicomImageException('JPEG segment is truncated');
    }
    final n = (d[at] << 8) | d[at + 1];
    if (n < 2 || at + n > length) {
      throw const DicomImageException('JPEG segment length is invalid');
    }
    return n;
  }

  while (!finished) {
    final m = findMarker(pos);
    if (m < 0) break;
    final code = d[m + 1];
    pos = m + 2;
    if (code == 0xD8 || code == 0x01 || (code >= 0xD0 && code <= 0xD7)) {
      continue; // markers without a segment
    }
    if (code == 0xD9) {
      finished = true;
      break;
    }
    final n = segmentLength(pos);
    final body = pos + 2; // first byte after the length field
    final end = pos + n;

    if (code == 0xC3) {
      if (components != null) {
        throw const DicomImageException('JPEG has more than one frame header');
      }
      if (n < 8) {
        throw const DicomImageException('JPEG frame header is too short');
      }
      precision = d[body];
      height = (d[body + 1] << 8) | d[body + 2];
      width = (d[body + 3] << 8) | d[body + 4];
      final count = d[body + 5];
      if (precision < 2 || precision > 16) {
        throw DicomImageException(
          'Lossless JPEG precision $precision bits '
          'is not supported (2 to 16)',
        );
      }
      if (width < 1 || height < 1) {
        throw const DicomImageException(
          'JPEG image size is zero (DNL is not supported)',
        );
      }
      if (count < 1 || count > 4 || n != 8 + 3 * count) {
        throw DicomImageException('JPEG has an invalid component count $count');
      }
      final list = <_Component>[];
      for (var i = 0; i < count; i++) {
        final at = body + 6 + 3 * i;
        final id = d[at];
        if (list.any((c) => c.id == id)) {
          throw const DicomImageException('JPEG repeats a component id');
        }
        if (d[at + 1] != 0x11) {
          throw const DicomImageException(
            'Subsampled lossless JPEG is not supported',
          );
        }
        list.add(_Component(id));
      }
      components = list;
    } else if (code >= 0xC0 &&
        code <= 0xCF &&
        code != 0xC4 &&
        code != 0xC8 &&
        code != 0xCC) {
      throw DicomImageException(
        'JPEG process SOF${code - 0xC0} is not lossless Huffman '
        '(only SOF3 is supported)',
      );
    } else if (code == 0xC4) {
      _readHuffmanTables(d, body, end, tables);
    } else if (code == 0xDD) {
      if (n != 4) {
        throw const DicomImageException('JPEG restart interval is invalid');
      }
      restartInterval = (d[body] << 8) | d[body + 1];
    } else if (code == 0xDA) {
      final comps = components;
      if (comps == null) {
        throw const DicomImageException('JPEG scan before the frame header');
      }
      final ns = d[body];
      if (ns < 1 || ns > comps.length || n != 6 + 2 * ns) {
        throw const DicomImageException('JPEG scan header is invalid');
      }
      final scanComps = <int>[]; // component indexes
      final scanTables = <Uint16List>[];
      for (var i = 0; i < ns; i++) {
        final id = d[body + 1 + 2 * i];
        final index = comps.indexWhere((c) => c.id == id);
        if (index < 0 || scanComps.contains(index) || comps[index].decoded) {
          throw const DicomImageException('JPEG scan names a bad component');
        }
        final table = tables[(d[body + 2 + 2 * i] >> 4) & 3];
        if (table == null) {
          throw const DicomImageException('JPEG scan uses a missing table');
        }
        scanComps.add(index);
        scanTables.add(table);
      }
      final ss = d[body + 1 + 2 * ns];
      final ah = d[body + 3 + 2 * ns] >> 4;
      final pointTransform = d[body + 3 + 2 * ns] & 0x0F;
      if (ss < 1 || ss > 7) {
        throw DicomImageException('JPEG predictor $ss is not valid');
      }
      if (ah != 0 || pointTransform >= precision) {
        throw const DicomImageException('JPEG scan parameters are invalid');
      }
      // Every sample takes at least one bit: refuse sizes the data cannot
      // hold before allocating.
      if (width * height * ns > (length - end) * 8) {
        throw const DicomImageException(
          'JPEG data is too short for the image size',
        );
      }
      planes ??= [
        for (var i = 0; i < comps.length; i++) Uint16List(width * height),
      ];
      final reader = _BitReader(d, end);
      _decodeScan(
        reader,
        planes,
        scanComps,
        scanTables,
        width,
        height,
        precision,
        ss,
        pointTransform,
        restartInterval,
      );
      for (final i in scanComps) {
        comps[i].decoded = true;
      }
      pos = reader.pos;
      continue;
    }
    pos = end;
  }

  final comps = components;
  final ready = planes;
  if (comps == null || ready == null || comps.any((c) => !c.decoded)) {
    throw const DicomImageException('JPEG has no complete lossless image');
  }
  final count = comps.length;
  final out = Uint16List(width * height * count);
  // _decodeScan has already undone the point transform.
  for (var c = 0; c < count; c++) {
    final plane = ready[c];
    for (var i = 0, o = c; i < plane.length; i++, o += count) {
      out[o] = plane[i];
    }
  }
  return JpegLosslessImage(width, height, count, precision, out);
}

void _readHuffmanTables(
  Uint8List d,
  int from,
  int end,
  List<Uint16List?> tables,
) {
  var p = from;
  while (p < end) {
    if (end - p < 17) {
      throw const DicomImageException('JPEG Huffman table is truncated');
    }
    final tcTh = d[p++];
    final isDc = (tcTh >> 4) == 0;
    final id = tcTh & 0x0F;
    if ((tcTh >> 4) > 1 || id > 3) {
      throw const DicomImageException('JPEG Huffman table id is invalid');
    }
    final counts = d.sublist(p, p + 16);
    p += 16;
    var total = 0;
    for (final c in counts) {
      total += c;
    }
    if (total > 256 || p + total > end) {
      throw const DicomImageException('JPEG Huffman table is truncated');
    }
    // Lookup indexed by the next 16 bits: (length << 8) | symbol, 0 = none.
    final lookup = Uint16List(65536);
    var code = 0;
    var k = 0;
    for (var len = 1; len <= 16; len++) {
      for (var i = 0; i < counts[len - 1]; i++) {
        if (code >= (1 << len)) {
          throw const DicomImageException('JPEG Huffman table is invalid');
        }
        final symbol = d[p + k++];
        final first = code << (16 - len);
        final entry = (len << 8) | symbol;
        lookup.fillRange(first, first + (1 << (16 - len)), entry);
        code++;
      }
      code <<= 1;
    }
    p += total;
    // Only DC tables are used by lossless scans; AC tables are ignored.
    if (isDc) tables[id] = lookup;
  }
}

void _decodeScan(
  _BitReader r,
  List<Uint16List> planes,
  List<int> comps,
  List<Uint16List> tables,
  int width,
  int height,
  int precision,
  int predictor,
  int pointTransform,
  int restartInterval,
) {
  final total = width * height;
  final initial = 1 << (precision - pointTransform - 1);
  final ns = comps.length;
  var intervalStart = 0;
  var restartIndex = 0;
  var x = 0;
  for (var n = 0; n < total; n++) {
    if (restartInterval > 0 && n > 0 && n % restartInterval == 0) {
      r.restart(restartIndex);
      restartIndex = (restartIndex + 1) & 7;
      intervalStart = n;
    }
    for (var c = 0; c < ns; c++) {
      final plane = planes[comps[c]];
      int pred;
      if (n == intervalStart) {
        pred = initial;
      } else if (n - intervalStart < width) {
        pred = plane[n - 1]; // first line: left neighbour
      } else if (x == 0) {
        pred = plane[n - width]; // first column: neighbour above
      } else {
        final a = plane[n - 1];
        final b = plane[n - width];
        final cc = plane[n - width - 1];
        switch (predictor) {
          case 1:
            pred = a;
          case 2:
            pred = b;
          case 3:
            pred = cc;
          case 4:
            pred = a + b - cc;
          case 5:
            pred = a + ((b - cc) >> 1);
          case 6:
            pred = b + ((a - cc) >> 1);
          default:
            pred = (a + b) >> 1;
        }
      }
      final s = r.decode(tables[c]);
      int diff;
      if (s == 0) {
        diff = 0;
      } else if (s == 16) {
        diff = 32768;
      } else {
        final bits = r.bits(s);
        diff = bits < (1 << (s - 1)) ? bits - (1 << s) + 1 : bits;
      }
      plane[n] = (pred + diff) & 0xFFFF;
    }
    if (++x == width) x = 0;
  }
  if (pointTransform > 0) {
    for (final c in comps) {
      final plane = planes[c];
      for (var i = 0; i < plane.length; i++) {
        plane[i] = (plane[i] << pointTransform) & 0xFFFF;
      }
    }
  }
}

/// Reads entropy-coded data: removes byte stuffing and stops at markers.
class _BitReader {
  _BitReader(this._d, this.pos);

  final Uint8List _d;

  /// Position of the next unread byte.
  int pos;

  int _acc = 0;
  int _count = 0;

  /// Bits at the end of [_acc] that were not in the data (zeros added after
  /// a marker or the end of the data).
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

  /// Decodes one Huffman symbol with [lookup].
  int decode(Uint16List lookup) {
    _fill();
    final entry = lookup[(_acc >> (_count - 16)) & 0xFFFF];
    if (entry == 0) {
      throw const DicomImageException('JPEG has an invalid Huffman code');
    }
    _take(entry >> 8);
    final symbol = entry & 0xFF;
    if (symbol > 16) {
      throw const DicomImageException('JPEG has an invalid difference size');
    }
    return symbol;
  }

  /// Reads [n] bits (1 to 15).
  int bits(int n) {
    _fill();
    final v = (_acc >> (_count - n)) & ((1 << n) - 1);
    _take(n);
    return v;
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
