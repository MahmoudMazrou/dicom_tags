import 'dart:convert';
import 'dart:typed_data';

import 'dicom_dictionary.dart';
import 'dicom_element.dart';
import 'dicom_tags.dart';
import 'exceptions.dart';
import 'inflate.dart';
import 'person_name.dart';

const int _pixelTag = 0x7FE00010;
const int _itemTag = 0xFFFEE000;
const int _itemDelimTag = 0xFFFEE00D;
const int _seqDelimTag = 0xFFFEE0DD;
const int _specificCharacterSet = 0x00080005;
const int _transferSyntaxTag = 0x00020010;
const int _undefinedLength = 0xFFFFFFFF;

const Set<String> _longVrs = {
  'OB', 'OD', 'OF', 'OL', 'OV', 'OW', 'SQ', 'SV', 'UC', 'UN', 'UR', 'UT', //
  'UV',
};

const Set<String> _knownVrs = {
  'AE', 'AS', 'AT', 'CS', 'DA', 'DS', 'DT', 'FL', 'FD', 'IS', 'LO', 'LT', //
  'OB', 'OD', 'OF', 'OL', 'OV', 'OW', 'PN', 'SH', 'SL', 'SQ', 'SS', 'ST',
  'SV', 'TM', 'UC', 'UI', 'UL', 'UN', 'UR', 'US', 'UT', 'UV',
};

const Set<String> _plainTextVrs = {'LT', 'ST', 'UT', 'UR'};

const Set<String> _stringVrs = {
  'AE', 'AS', 'CS', 'DA', 'DS', 'DT', 'IS', 'LO', 'PN', 'SH', 'TM', 'UC', //
  'UI',
};

/// Internal parser. Use [DicomTags.parse].
class DicomParser {
  /// Creates a parser over [input].
  DicomParser(
    List<int> input, {
    required this.stopBeforePixelData,
    required this.maxDepth,
  }) : _bytes = input is Uint8List ? input : Uint8List.fromList(input) {
    _data = ByteData.sublistView(_bytes);
  }

  /// Stop when top-level Pixel Data is reached.
  final bool stopBeforePixelData;

  /// Maximum sequence nesting.
  final int maxDepth;

  Uint8List _bytes;
  late ByteData _data;

  int _pos = 0;
  bool _little = true;
  bool _explicit = true;
  bool _utf8 = false;
  bool _pixelReached = false;

  Endian get _endian => _little ? Endian.little : Endian.big;
  int get _len => _bytes.length;

  /// Parses the whole input.
  DicomTags parse() {
    if (_len == 0) throw const DicomParseException('Input is empty', 0);
    if (DicomTags.isDicom(_bytes)) _pos = 132;

    final elements = <DicomElement>[];
    // File meta group: always Explicit VR Little Endian.
    _little = true;
    _explicit = true;
    while (_pos + 8 <= _len && _data.getUint16(_pos, Endian.little) == 0x0002) {
      elements.add(_readElement(_len, 0));
    }

    String? syntax;
    for (final e in elements) {
      if (e.tag == _transferSyntaxTag && e.value is String) {
        syntax = e.value as String;
      }
    }
    switch (syntax) {
      case '1.2.840.10008.1.2':
        _explicit = false;
        _little = true;
      case '1.2.840.10008.1.2.2':
        _explicit = true;
        _little = false;
      case '1.2.840.10008.1.2.1.99':
        _inflateDataset();
        _explicit = true;
        _little = true;
      case null:
        _detectSyntax();
      default:
        _explicit = true;
        _little = true;
    }

    if (syntax != null) _checkFirstElement();
    _readDataset(elements, _len, 0, untilDelimiter: false);
    return DicomTags.fromElements(elements, hasPixelData: _pixelReached);
  }

  /// Deflated Explicit VR Little Endian (PS3.5 A.5): everything after the
  /// file meta group is raw DEFLATE. Replaces the input with the meta group
  /// followed by the inflated dataset, so offsets past [_pos] refer to the
  /// inflated bytes from here on.
  void _inflateDataset() {
    final start = _pos;
    final deflated = Uint8List.sublistView(_bytes, start);
    Uint8List dataset;
    try {
      dataset = inflate(deflated);
    } on InflateException catch (e) {
      // Some writers wrap the stream in a zlib header (RFC 1950) although the
      // standard asks for raw DEFLATE. Accept that too.
      final zlib =
          deflated.length > 2 &&
          deflated[0] & 0x0F == 8 &&
          ((deflated[0] << 8) | deflated[1]) % 31 == 0;
      if (!zlib) {
        throw DicomParseException(
          'Invalid deflated dataset: ${e.message}',
          start,
        );
      }
      try {
        dataset = inflate(Uint8List.sublistView(deflated, 2));
      } on InflateException {
        throw DicomParseException(
          'Invalid deflated dataset: ${e.message}',
          start,
        );
      }
    }
    _bytes = Uint8List(start + dataset.length)
      ..setRange(0, start, _bytes)
      ..setRange(start, start + dataset.length, dataset);
    _data = ByteData.sublistView(_bytes);
  }

  /// Guesses explicit/implicit VR and byte order of a dataset without a
  /// transfer syntax.
  void _detectSyntax() {
    final p = _pos;
    if (_len - p >= 6) {
      final vr = String.fromCharCodes([_bytes[p + 4], _bytes[p + 5]]);
      if (_knownVrs.contains(vr)) {
        _explicit = true;
        _little = !(_bytes[p] == 0 && _bytes[p + 1] != 0);
        return;
      }
    }
    _explicit = false;
    _little = true;
  }

  /// Whether bytes 4 and 5 after [p] spell a known VR.
  bool _vrAt(int p) =>
      _knownVrs.contains(String.fromCharCodes([_bytes[p + 4], _bytes[p + 5]]));

  /// Some files declare Explicit VR in the meta header but store an Implicit
  /// VR dataset (or the other way round), or the wrong byte order. Look at
  /// the first element, as mature toolkits do, and follow the data.
  void _checkFirstElement() {
    final p = _pos;
    if (_len - p < 8) return;
    final looksExplicit = _vrAt(p);
    if (looksExplicit == _explicit) {
      // Same VR style; check the byte order from the group number.
      final here = _u16(p);
      final other = _little ? _bytesSwapped(p) : _littleAt(p);
      if (here > 0xFF && other <= 0xFF) _little = !_little;
      return;
    }
    _explicit = looksExplicit;
    _little = !(_bytes[p] == 0 && _bytes[p + 1] != 0);
  }

  int _bytesSwapped(int p) => (_bytes[p] << 8) | _bytes[p + 1];
  int _littleAt(int p) => (_bytes[p + 1] << 8) | _bytes[p];

  int _u16(int p) => _data.getUint16(p, _endian);
  int _u32(int p) => _data.getUint32(p, _endian);
  int _tagAt(int p) => (_u16(p) << 16) | _u16(p + 2);
  Uint8List _view(int from, int to) => Uint8List.sublistView(_bytes, from, to);

  /// Reads elements until [limit]. Returns `true` if parsing stopped at
  /// Pixel Data.
  bool _readDataset(
    List<DicomElement> out,
    int limit,
    int depth, {
    required bool untilDelimiter,
  }) {
    while (_pos < limit) {
      if (limit - _pos < 8) {
        throw DicomParseException('Truncated data element header', _pos);
      }
      final tag = _tagAt(_pos);
      if (tag == _itemDelimTag) {
        if (!untilDelimiter) {
          throw DicomParseException('Unexpected item delimitation', _pos);
        }
        _pos += 8;
        return false;
      }
      if ((tag >> 16) == 0xFFFE) {
        throw DicomParseException(
          'Unexpected tag ${DicomElement.formatTag(tag)}',
          _pos,
        );
      }
      if (tag == _pixelTag && depth == 0 && stopBeforePixelData) {
        _pixelReached = true;
        return true;
      }
      out.add(_readElement(limit, depth));
    }
    if (untilDelimiter) {
      throw DicomParseException('Missing item delimitation', _pos);
    }
    return false;
  }

  DicomElement _readElement(int limit, int depth) {
    final start = _pos;
    if (limit - start < 8) {
      throw DicomParseException('Truncated data element header', start);
    }
    final tag = _tagAt(start);
    var p = start + 4;
    var vr = 'UN';
    int length;
    // An element whose VR bytes are not a known VR is read as Implicit VR
    // (dictionary VR, 4 byte length), like mature toolkits do.
    final explicit =
        _explicit &&
        _knownVrs.contains(String.fromCharCodes([_bytes[p], _bytes[p + 1]]));
    if (explicit) {
      vr = String.fromCharCodes([_bytes[p], _bytes[p + 1]]);
      p += 2;
      if (_longVrs.contains(vr)) {
        if (limit - p < 6) {
          throw DicomParseException('Truncated data element header', start);
        }
        p += 2; // reserved
        length = _u32(p);
        p += 4;
      } else {
        length = _u16(p);
        p += 2;
      }
    } else {
      vr = _implicitVr(tag);
      length = _u32(p);
      p += 4;
    }
    _pos = p;

    final isPixel = tag == _pixelTag;
    if (isPixel && depth == 0) _pixelReached = true;

    var items = const <DicomTags>[];
    Object? value;
    Uint8List raw;

    if (length == _undefinedLength) {
      if (vr == 'SQ' || vr == 'UN' || (!explicit && !isPixel)) {
        _checkDepth(depth, start);
        // UN with undefined length holds an Implicit VR LE sequence.
        final savedExplicit = _explicit;
        final savedLittle = _little;
        if (vr == 'UN' || !explicit) {
          _explicit = false;
          _little = true;
        }
        try {
          items = _readItems(limit, depth + 1, undefined: true);
        } finally {
          _explicit = savedExplicit;
          _little = savedLittle;
        }
        vr = 'SQ';
        raw = _view(p, _pos);
        value = items;
      } else if (isPixel || vr == 'OB' || vr == 'OW') {
        raw = _skipEncapsulated(limit, p);
        value = raw.isEmpty ? null : raw;
      } else {
        throw DicomParseException(
          'Undefined length is not allowed for VR $vr',
          start,
        );
      }
    } else {
      if (length > limit - p) {
        throw DicomParseException(
          'Value length $length exceeds the available data',
          start,
        );
      }
      final end = p + length;
      if (vr == 'SQ') {
        _checkDepth(depth, start);
        items = _readItems(end, depth + 1, undefined: false);
        _pos = end;
        raw = _view(p, end);
        value = items;
      } else {
        raw = _view(p, end);
        _pos = end;
        value = _decode(vr, raw);
      }
    }

    if (tag == _specificCharacterSet) {
      final v = value;
      _utf8 = v == 'ISO_IR 192' || (v is List && v.contains('ISO_IR 192'));
    }

    return DicomElement(
      tag: tag,
      vr: vr,
      value: value,
      rawBytes: raw,
      offset: start,
      items: items,
    );
  }

  void _checkDepth(int depth, int offset) {
    if (depth + 1 > maxDepth) {
      throw DicomParseException(
        'Sequence nesting deeper than $maxDepth levels',
        offset,
      );
    }
  }

  /// Reads sequence items. For a defined-length sequence [limit] is its end;
  /// for an undefined-length one it is the end of the enclosing data.
  List<DicomTags> _readItems(int limit, int depth, {required bool undefined}) {
    final items = <DicomTags>[];
    while (true) {
      if (!undefined && _pos >= limit) break;
      if (limit - _pos < 8) {
        throw DicomParseException('Truncated sequence', _pos);
      }
      final at = _pos;
      final tag = _tagAt(at);
      if (tag == _seqDelimTag) {
        if (!undefined) {
          throw DicomParseException('Unexpected sequence delimitation', at);
        }
        _pos = at + 8;
        break;
      }
      if (tag != _itemTag) {
        throw DicomParseException(
          'Expected sequence item, found ${DicomElement.formatTag(tag)}',
          at,
        );
      }
      final length = _u32(at + 4);
      _pos = at + 8;
      final content = <DicomElement>[];
      if (length == _undefinedLength) {
        _readDataset(content, limit, depth, untilDelimiter: true);
      } else {
        if (length > limit - _pos) {
          throw DicomParseException('Item length exceeds the sequence', at);
        }
        _readDataset(content, _pos + length, depth, untilDelimiter: false);
      }
      items.add(DicomTags.fromElements(content));
    }
    return items;
  }

  /// Skips encapsulated fragments starting at [dataStart]; returns their bytes.
  Uint8List _skipEncapsulated(int limit, int dataStart) {
    while (true) {
      if (limit - _pos < 8) {
        throw DicomParseException('Truncated encapsulated pixel data', _pos);
      }
      final at = _pos;
      final tag = _tagAt(at);
      final length = _u32(at + 4);
      if (tag == _seqDelimTag) {
        _pos = at + 8;
        return _view(dataStart, at);
      }
      if (tag != _itemTag || length == _undefinedLength) {
        throw DicomParseException('Invalid pixel data fragment', at);
      }
      if (length > limit - (at + 8)) {
        throw DicomParseException('Pixel data fragment exceeds the data', at);
      }
      _pos = at + 8 + length;
    }
  }

  String _implicitVr(int tag) {
    final entry = DicomDictionary.lookup(tag);
    if (entry != null) return entry.vr;
    final element = tag & 0xFFFF;
    if (element == 0) return 'UL';
    if ((tag >> 16).isOdd && element >= 0x10 && element <= 0xFF) return 'LO';
    return 'UN';
  }

  // ---- value decoding ----------------------------------------------------

  Object? _decode(String vr, Uint8List b) {
    if (b.isEmpty) return null;
    switch (vr) {
      case 'US':
        return _numbers<int>(b, 2, (d, o, e) => d.getUint16(o, e));
      case 'SS':
        return _numbers<int>(b, 2, (d, o, e) => d.getInt16(o, e));
      case 'UL':
        return _numbers<int>(b, 4, (d, o, e) => d.getUint32(o, e));
      case 'SL':
        return _numbers<int>(b, 4, (d, o, e) => d.getInt32(o, e));
      case 'FL':
        return _numbers<double>(b, 4, (d, o, e) => d.getFloat32(o, e));
      case 'FD':
        return _numbers<double>(b, 8, (d, o, e) => d.getFloat64(o, e));
      case 'SV':
        return _numbers<int>(b, 8, (d, o, e) => _int64(d, o, e, true));
      case 'UV':
        return _numbers<int>(b, 8, (d, o, e) => _int64(d, o, e, false));
      case 'AT':
        return _numbers<int>(
          b,
          4,
          (d, o, e) => (d.getUint16(o, e) << 16) | d.getUint16(o + 2, e),
        );
    }
    if (_plainTextVrs.contains(vr)) {
      final t = _trim(_text(b), leading: false);
      return t.isEmpty ? null : t;
    }
    if (_stringVrs.contains(vr)) return _decodeString(vr, _text(b));
    return b; // OB, OW, OF, OD, OL, OV, UN: undecoded bytes
  }

  Object? _numbers<T extends num>(
    Uint8List b,
    int size,
    T Function(ByteData, int, Endian) read,
  ) {
    final count = b.length ~/ size;
    if (count == 0) return null;
    final data = ByteData.sublistView(b);
    final endian = _endian;
    if (count == 1) return read(data, 0, endian);
    return List<T>.generate(count, (i) => read(data, i * size, endian));
  }

  // 64-bit reads built from two 32-bit reads so they also work on the web
  // (where values above 2^53 lose precision).
  static int _int64(ByteData d, int o, Endian e, bool signed) {
    final little = e == Endian.little;
    final lo = d.getUint32(little ? o : o + 4, e);
    final hiOffset = little ? o + 4 : o;
    final hi = signed ? d.getInt32(hiOffset, e) : d.getUint32(hiOffset, e);
    return hi * 4294967296 + lo;
  }

  String _text(Uint8List b) => _utf8
      ? utf8.decode(b, allowMalformed: true)
      : latin1.decode(b, allowInvalid: true);

  static String _trim(String s, {bool leading = true}) {
    var start = 0;
    var end = s.length;
    bool pad(int c) => c == 0x20 || c == 0x00;
    while (end > 0 && pad(s.codeUnitAt(end - 1))) {
      end--;
    }
    while (leading && start < end && pad(s.codeUnitAt(start))) {
      start++;
    }
    return s.substring(start, end);
  }

  Object? _decodeString(String vr, String text) {
    final parts = [for (final p in text.split('\\')) _trim(p)];
    if (parts.length == 1 && parts.first.isEmpty) return null;

    List<Object>? converted;
    switch (vr) {
      case 'DS':
        converted = _convertAll<double>(parts, double.tryParse);
      case 'IS':
        converted = _convertAll<int>(parts, int.tryParse);
      case 'DA':
        converted = _convertAll<DateTime>(parts, _parseDate);
      case 'PN':
        converted = [for (final p in parts) PersonName.parse(p)];
    }
    final result = converted ?? parts;
    return result.length == 1 ? result.first : result;
  }

  /// Converts every part, or returns `null` if any part fails.
  static List<Object>? _convertAll<T extends Object>(
    List<String> parts,
    T? Function(String) convert,
  ) {
    final out = <T>[];
    for (final p in parts) {
      final v = convert(p);
      if (v == null) return null;
      out.add(v);
    }
    return out;
  }

  static final RegExp _eightDigits = RegExp(r'^\d{8}$');

  static DateTime? _parseDate(String s) {
    var t = s;
    if (t.length == 10 && t[4] == '.' && t[7] == '.') {
      t = t.replaceAll('.', ''); // old ACR-NEMA format YYYY.MM.DD
    }
    if (!_eightDigits.hasMatch(t)) return null;
    final y = int.parse(t.substring(0, 4));
    final m = int.parse(t.substring(4, 6));
    final d = int.parse(t.substring(6, 8));
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime.utc(y, m, d);
    return date.month == m ? date : null;
  }
}
