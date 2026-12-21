// Builds synthetic DICOM bytes for tests. No real patient data is used.
import 'dart:convert';
import 'dart:typed_data';

/// Encoding of a dataset.
class Enc {
  const Enc(this.explicit, this.little);

  final bool explicit;
  final bool little;

  static const implicitLe = Enc(false, true);
  static const explicitLe = Enc(true, true);
  static const explicitBe = Enc(true, false);
}

const undefinedLength = 0xFFFFFFFF;
const _longVrs = {
  'OB', 'OD', 'OF', 'OL', 'OV', 'OW', 'SQ', 'SV', 'UC', 'UN', 'UR', 'UT', //
  'UV',
};

Uint8List u16(int v, {bool little = true}) =>
    (ByteData(2)..setUint16(0, v, little ? Endian.little : Endian.big))
        .buffer
        .asUint8List();

Uint8List u32(int v, {bool little = true}) =>
    (ByteData(4)..setUint32(0, v, little ? Endian.little : Endian.big))
        .buffer
        .asUint8List();

Uint8List concat(Iterable<List<int>> parts) {
  final b = BytesBuilder(copy: false);
  parts.forEach(b.add);
  return b.toBytes();
}

Uint8List _tag(int tag, Enc enc) => concat([
      u16(tag >> 16, little: enc.little),
      u16(tag & 0xFFFF, little: enc.little),
    ]);

/// Element with an arbitrary (already even-length) value.
Uint8List el(int tag, String vr, List<int> value, Enc enc, {int? length}) {
  final len = length ?? value.length;
  return concat([
    _tag(tag, enc),
    if (!enc.explicit)
      u32(len, little: enc.little)
    else ...[
      ascii.encode(vr),
      if (_longVrs.contains(vr)) ...[
        [0, 0],
        u32(len, little: enc.little),
      ] else
        u16(len, little: enc.little),
    ],
    value,
  ]);
}

/// String element, padded to even length (NUL for UI, space otherwise).
Uint8List strEl(int tag, String vr, String s, Enc enc, {bool utf8 = false}) {
  final bytes = utf8 ? const Utf8Encoder().convert(s) : latin1.encode(s);
  final padded = [...bytes, if (bytes.length.isOdd) vr == 'UI' ? 0 : 0x20];
  return el(tag, vr, padded, enc);
}

Uint8List usEl(int tag, int v, Enc enc) =>
    el(tag, 'US', u16(v, little: enc.little), enc);

Uint8List ulEl(int tag, int v, Enc enc) =>
    el(tag, 'UL', u32(v, little: enc.little), enc);

Uint8List fdEl(int tag, double v, Enc enc) => el(
      tag,
      'FD',
      (ByteData(8)..setFloat64(0, v, enc.little ? Endian.little : Endian.big))
          .buffer
          .asUint8List(),
      enc,
    );

/// An item holding [content] (an encoded dataset).
Uint8List item(Uint8List content, Enc enc, {bool undefined = false}) => concat([
      u16(0xFFFE, little: enc.little),
      u16(0xE000, little: enc.little),
      u32(undefined ? undefinedLength : content.length, little: enc.little),
      content,
      if (undefined) ...[
        u16(0xFFFE, little: enc.little),
        u16(0xE00D, little: enc.little),
        u32(0, little: enc.little),
      ],
    ]);

/// Sequence element made of [datasets], each encoded as one item.
Uint8List seqEl(
  int tag,
  List<Uint8List> datasets,
  Enc enc, {
  bool undefinedSeq = false,
  bool undefinedItems = false,
}) {
  final body = concat([
    for (final d in datasets) item(d, enc, undefined: undefinedItems),
  ]);
  if (!undefinedSeq) return el(tag, 'SQ', body, enc);
  return concat([
    el(tag, 'SQ', const [], enc, length: undefinedLength),
    body,
    u16(0xFFFE, little: enc.little),
    u16(0xE0DD, little: enc.little),
    u32(0, little: enc.little),
  ]);
}

/// Encapsulated (undefined length) pixel data with the given fragments.
Uint8List encapsulatedPixelData(List<List<int>> fragments, Enc enc) => concat([
      el(0x7FE00010, 'OB', const [], enc, length: undefinedLength),
      item(Uint8List(0), enc), // empty basic offset table
      for (final f in fragments) item(Uint8List.fromList(f), enc),
      u16(0xFFFE, little: enc.little),
      u16(0xE0DD, little: enc.little),
      u32(0, little: enc.little),
    ]);

/// File meta group for [transferSyntax], with a group length element.
Uint8List metaGroup(String transferSyntax) {
  const e = Enc.explicitLe;
  final rest = concat([
    el(0x00020001, 'OB', const [0, 1], e),
    strEl(0x00020002, 'UI', '1.2.840.10008.5.1.4.1.1.7', e),
    strEl(0x00020003, 'UI', '1.2.826.0.1.3680043.10.999.1', e),
    strEl(0x00020010, 'UI', transferSyntax, e),
    strEl(0x00020012, 'UI', '1.2.826.0.1.3680043.10.999', e),
  ]);
  return concat([ulEl(0x00020000, rest.length, e), rest]);
}

/// A Part 10 file (preamble, DICM, meta group, dataset).
Uint8List part10(String transferSyntax, Uint8List dataset,
        {bool preamble = true}) =>
    concat([
      if (preamble) ...[Uint8List(128), ascii.encode('DICM')],
      metaGroup(transferSyntax),
      dataset,
    ]);

/// A typical dataset used by many tests.
Uint8List sampleDataset(Enc enc) => concat([
      strEl(0x00080020, 'DA', '20240131', enc),
      strEl(0x00080060, 'CS', 'CT', enc),
      strEl(0x00081030, 'LO', 'Chest CT', enc),
      strEl(0x00100010, 'PN', 'Doe^Jane', enc),
      strEl(0x00100020, 'LO', 'PID-001', enc),
      strEl(0x0020000D, 'UI', '1.2.3.4', enc),
      strEl(0x0020000E, 'UI', '1.2.3.4.5', enc),
      strEl(0x00080018, 'UI', '1.2.3.4.5.6', enc),
      usEl(0x00280010, 512, enc),
      usEl(0x00280011, 256, enc),
      usEl(0x00280100, 16, enc),
      strEl(0x00280004, 'CS', 'MONOCHROME2', enc),
      strEl(0x00280030, 'DS', '0.5\\0.25', enc),
      strEl(0x00281050, 'DS', '40', enc),
      strEl(0x00281051, 'DS', '400', enc),
    ]);

/// Pixel Data element with a defined length.
Uint8List pixelData(int byteCount, Enc enc) =>
    el(0x7FE00010, 'OW', List<int>.filled(byteCount, 7), enc);

/// Little or big endian words of [bytesPerSample] bytes (1, 2 or 4) holding
/// [values] (negative values are written as two's complement).
Uint8List packSamples(
  List<int> values,
  int bytesPerSample, {
  bool little = true,
}) {
  final endian = little ? Endian.little : Endian.big;
  final d = ByteData(values.length * bytesPerSample);
  for (var i = 0; i < values.length; i++) {
    switch (bytesPerSample) {
      case 1:
        d.setUint8(i, values[i] & 0xFF);
      case 2:
        d.setUint16(i * 2, values[i] & 0xFFFF, endian);
      default:
        d.setUint32(i * 4, values[i] & 0xFFFFFFFF, endian);
    }
  }
  return d.buffer.asUint8List();
}

/// [bytes] with every pair of bytes swapped, as 8-bit data in an `OW` element
/// of a Big Endian dataset.
Uint8List swapPairs(List<int> bytes) {
  final out = Uint8List.fromList(bytes);
  for (var i = 0; i + 1 < out.length; i += 2) {
    out[i] = bytes[i + 1];
    out[i + 1] = bytes[i];
  }
  return out;
}

/// The image attributes of a dataset (everything except Pixel Data).
Uint8List imageElements(
  Enc enc, {
  int? rows = 2,
  int cols = 2,
  int bitsAllocated = 16,
  int? bitsStored,
  int? highBit,
  int pixelRepresentation = 0,
  int samples = 1,
  String photometric = 'MONOCHROME2',
  int? planar,
  int? frames,
  String? slope,
  String? intercept,
  String? windowCenter,
  String? windowWidth,
  String? explanation,
  String? voiFunction,
  int? padding,
  List<Uint8List> extra = const [],
}) {
  final stored = bitsStored ?? bitsAllocated;
  return concat([
    usEl(0x00280002, samples, enc),
    strEl(0x00280004, 'CS', photometric, enc),
    if (planar != null) usEl(0x00280006, planar, enc),
    if (frames != null) strEl(0x00280008, 'IS', '$frames', enc),
    if (rows != null) usEl(0x00280010, rows, enc),
    usEl(0x00280011, cols, enc),
    usEl(0x00280100, bitsAllocated, enc),
    usEl(0x00280101, stored, enc),
    usEl(0x00280102, highBit ?? stored - 1, enc),
    usEl(0x00280103, pixelRepresentation, enc),
    if (padding != null)
      pixelRepresentation == 1
          ? el(0x00280120, 'SS', u16(padding & 0xFFFF, little: enc.little), enc)
          : usEl(0x00280120, padding & 0xFFFF, enc),
    if (windowCenter != null) strEl(0x00281050, 'DS', windowCenter, enc),
    if (windowWidth != null) strEl(0x00281051, 'DS', windowWidth, enc),
    if (intercept != null) strEl(0x00281052, 'DS', intercept, enc),
    if (slope != null) strEl(0x00281053, 'DS', slope, enc),
    if (explanation != null) strEl(0x00281055, 'LO', explanation, enc),
    if (voiFunction != null) strEl(0x00281056, 'CS', voiFunction, enc),
    ...extra,
  ]);
}

/// Native Pixel Data element holding [bytes].
Uint8List nativePixelData(List<int> bytes, Enc enc, {String vr = 'OW'}) =>
    el(0x7FE00010, vr, bytes, enc);

/// Encapsulated Pixel Data with a Basic Offset Table of [offsets] (empty for
/// none), then [fragments].
Uint8List encapsulatedWithTable(
  List<List<int>> fragments,
  List<int> offsets,
  Enc enc,
) =>
    concat([
      el(0x7FE00010, 'OB', const [], enc, length: undefinedLength),
      item(concat([for (final o in offsets) u32(o)]), enc),
      for (final f in fragments) item(Uint8List.fromList(f), enc),
      u16(0xFFFE, little: enc.little),
      u16(0xE0DD, little: enc.little),
      u32(0, little: enc.little),
    ]);

/// Item header plus content size, for computing offset table entries.
int itemSize(List<int> fragment) => 8 + fragment.length;

/// Palette Color lookup table elements: descriptor and data for each of
/// [red], [green] and [blue]. [bits] is 8 or 16; 8-bit entries are written
/// packed two per word unless [wordPerEntry] is set.
Uint8List paletteElements(
  Enc enc, {
  required List<int> red,
  required List<int> green,
  required List<int> blue,
  required int first,
  int bits = 16,
  bool wordPerEntry = false,
  int? declaredEntries,
}) {
  Uint8List data(List<int> v) {
    if (bits == 8 && !wordPerEntry) {
      return packSamples([...v, if (v.length.isOdd) 0], 1);
    }
    return packSamples(v, 2, little: enc.little);
  }

  final n = declaredEntries ?? red.length;
  Uint8List desc(int tag) => el(
        tag,
        'US',
        concat([
          u16(n, little: enc.little),
          u16(first, little: enc.little),
          u16(bits, little: enc.little),
        ]),
        enc,
      );
  return concat([
    desc(0x00281101),
    desc(0x00281102),
    desc(0x00281103),
    el(0x00281201, 'OW', data(red), enc),
    el(0x00281202, 'OW', data(green), enc),
    el(0x00281203, 'OW', data(blue), enc),
  ]);
}

/// A Part 10 image file in one call.
Uint8List imageFile(
  String syntax,
  Uint8List attributes,
  Uint8List pixelElement, {
  Uint8List? extraAfter,
}) =>
    part10(syntax,
        concat([attributes, pixelElement, if (extraAfter != null) extraAfter]));
