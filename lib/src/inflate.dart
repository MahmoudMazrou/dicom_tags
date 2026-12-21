import 'dart:typed_data';

/// Thrown by [inflate] for invalid or truncated DEFLATE data.
class InflateException implements Exception {
  /// Creates an exception with a [message].
  const InflateException(this.message);

  /// What is wrong with the data.
  final String message;

  @override
  String toString() => 'InflateException: $message';
}

/// Decompresses raw DEFLATE data (RFC 1951), in pure Dart so it also runs on
/// the web.
///
/// Throws [InflateException] for invalid data, or when the output would grow
/// beyond [maxOutput] bytes.
Uint8List inflate(Uint8List input, {int maxOutput = 1 << 30}) =>
    _Inflater(input, maxOutput).run();

// Base lengths and extra bits of length codes 257..285 and distance codes
// 0..29 (RFC 1951, 3.2.5).
const List<int> _lengthBase = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, //
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
];
const List<int> _lengthExtra = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, //
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const List<int> _distBase = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, //
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289,
  16385, 24577,
];
const List<int> _distExtra = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, //
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
];
// Order of the code length code lengths (RFC 1951, 3.2.7).
const List<int> _clOrder = [
  16,
  17,
  18,
  0,
  8,
  7,
  9,
  6,
  10,
  5,
  11,
  4,
  12,
  3,
  13,
  2,
  14,
  1,
  15,
];

/// A canonical Huffman code: the number of codes of each length and the
/// symbols sorted by code.
class _Huffman {
  _Huffman(List<int> lengths, int n)
    : count = Int32List(16),
      symbol = Int32List(n) {
    for (var s = 0; s < n; s++) {
      count[lengths[s]]++;
    }
    count[0] = 0;
    var left = 1;
    for (var len = 1; len < 16; len++) {
      left = (left << 1) - count[len];
      if (left < 0) {
        throw const InflateException('Over-subscribed Huffman code');
      }
    }
    incomplete = left > 0;
    var used = 0;
    for (var len = 1; len < 16; len++) {
      used += count[len];
    }
    codes = used;
    final offs = Int32List(16);
    for (var len = 1; len < 15; len++) {
      offs[len + 1] = offs[len] + count[len];
    }
    for (var s = 0; s < n; s++) {
      if (lengths[s] != 0) symbol[offs[lengths[s]]++] = s;
    }
  }

  final Int32List count;
  final Int32List symbol;
  late final bool incomplete;

  /// The number of symbols with a code.
  late final int codes;
}

class _Inflater {
  _Inflater(this._in, this._max)
    : _out = Uint8List(_initialSize(_in.length, _max));

  static int _initialSize(int inLength, int max) {
    final guess = inLength * 4 + 1024;
    return guess < max ? guess : max;
  }

  final Uint8List _in;
  final int _max;
  Uint8List _out;
  int _outLen = 0;
  int _inPos = 0;
  int _bitBuf = 0;
  int _bitCnt = 0;

  Uint8List run() {
    var last = false;
    while (!last) {
      last = _bits(1) == 1;
      switch (_bits(2)) {
        case 0:
          _stored();
        case 1:
          _codes(_fixedLit, _fixedDist);
        case 2:
          _dynamic();
        default:
          throw const InflateException('Invalid block type 3');
      }
    }
    return Uint8List.sublistView(_out, 0, _outLen);
  }

  int _bits(int need) {
    var val = _bitBuf;
    while (_bitCnt < need) {
      if (_inPos >= _in.length) {
        throw const InflateException('Unexpected end of deflated data');
      }
      val |= _in[_inPos++] << _bitCnt;
      _bitCnt += 8;
    }
    _bitBuf = val >> need;
    _bitCnt -= need;
    return val & ((1 << need) - 1);
  }

  void _ensure(int extra) {
    final need = _outLen + extra;
    if (need <= _out.length) return;
    if (need > _max) {
      throw InflateException('Inflated data exceeds $_max bytes');
    }
    var size = _out.length * 2;
    if (size < need) size = need;
    if (size > _max) size = _max;
    _out = Uint8List(size)..setRange(0, _outLen, _out);
  }

  void _stored() {
    _bitBuf = 0;
    _bitCnt = 0;
    if (_inPos + 4 > _in.length) {
      throw const InflateException('Unexpected end of deflated data');
    }
    final len = _in[_inPos] | (_in[_inPos + 1] << 8);
    final nlen = _in[_inPos + 2] | (_in[_inPos + 3] << 8);
    _inPos += 4;
    if (len != (~nlen & 0xFFFF)) {
      throw const InflateException('Stored block length check failed');
    }
    if (_inPos + len > _in.length) {
      throw const InflateException('Unexpected end of deflated data');
    }
    _ensure(len);
    _out.setRange(_outLen, _outLen + len, _in, _inPos);
    _outLen += len;
    _inPos += len;
  }

  int _decode(_Huffman h) {
    var code = 0;
    var first = 0;
    var index = 0;
    for (var len = 1; len < 16; len++) {
      code |= _bits(1);
      final count = h.count[len];
      if (code - count < first) return h.symbol[index + (code - first)];
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw const InflateException('Invalid Huffman code');
  }

  void _codes(_Huffman lit, _Huffman dist) {
    while (true) {
      final sym = _decode(lit);
      if (sym < 256) {
        _ensure(1);
        _out[_outLen++] = sym;
      } else if (sym == 256) {
        return;
      } else {
        final i = sym - 257;
        if (i >= 29) throw const InflateException('Invalid length code');
        final len = _lengthBase[i] + _bits(_lengthExtra[i]);
        final d = _decode(dist);
        if (d >= 30) throw const InflateException('Invalid distance code');
        final distance = _distBase[d] + _bits(_distExtra[d]);
        if (distance > _outLen) {
          throw const InflateException('Distance too far back');
        }
        _ensure(len);
        var from = _outLen - distance;
        for (var k = 0; k < len; k++) {
          _out[_outLen++] = _out[from++];
        }
      }
    }
  }

  void _dynamic() {
    final nlen = _bits(5) + 257;
    final ndist = _bits(5) + 1;
    final ncode = _bits(4) + 4;
    if (nlen > 286 || ndist > 30) {
      throw const InflateException('Bad dynamic block counts');
    }
    final lengths = List<int>.filled(320, 0);
    for (var i = 0; i < ncode; i++) {
      lengths[_clOrder[i]] = _bits(3);
    }
    final lencode = _Huffman(lengths, 19);
    if (lencode.incomplete) {
      throw const InflateException('Incomplete code length code');
    }
    var index = 0;
    while (index < nlen + ndist) {
      var sym = _decode(lencode);
      if (sym < 16) {
        lengths[index++] = sym;
        continue;
      }
      var len = 0;
      if (sym == 16) {
        if (index == 0) throw const InflateException('Repeat with no length');
        len = lengths[index - 1];
        sym = 3 + _bits(2);
      } else if (sym == 17) {
        sym = 3 + _bits(3);
      } else {
        sym = 11 + _bits(7);
      }
      if (index + sym > nlen + ndist) {
        throw const InflateException('Too many code lengths');
      }
      while (sym-- > 0) {
        lengths[index++] = len;
      }
    }
    if (lengths[256] == 0) {
      throw const InflateException('No end-of-block code');
    }
    final lit = _Huffman(lengths, nlen);
    if (lit.incomplete && lit.codes != 1) {
      throw const InflateException('Incomplete literal/length code');
    }
    final dist = _Huffman(lengths.sublist(nlen, nlen + ndist), ndist);
    if (dist.incomplete && dist.codes != 1) {
      throw const InflateException('Incomplete distance code');
    }
    _codes(lit, dist);
  }

  static final _Huffman _fixedLit = _Huffman([
    for (var i = 0; i < 144; i++) 8,
    for (var i = 144; i < 256; i++) 9,
    for (var i = 256; i < 280; i++) 7,
    for (var i = 280; i < 288; i++) 8,
  ], 288);

  static final _Huffman _fixedDist = _Huffman(List<int>.filled(30, 5), 30);
}
