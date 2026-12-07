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
