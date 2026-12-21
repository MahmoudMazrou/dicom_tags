import 'dart:convert';
import 'dart:typed_data';

/// Explicit VR Little Endian.
const String explicitVrLittleEndian = '1.2.840.10008.1.2.1';

/// A minimal DICOM Part 10 writer for synthetic images: Explicit VR Little
/// Endian by default, with native or encapsulated pixel data.
///
/// It only writes the attributes needed to show an image. It does not produce
/// clinically valid objects.
Uint8List writeDicomImage({
  required int rows,
  required int columns,
  required Uint8List pixelData,
  String transferSyntax = explicitVrLittleEndian,
  String sopClassUid = '1.2.840.10008.5.1.4.1.1.7',
  String? sopInstanceUid,
  String? seriesInstanceUid,
  String? modality,
  String? patientName,
  String? patientId,
  int? instanceNumber,
  List<double>? imagePosition,
  List<double>? imageOrientation,
  List<double>? pixelSpacing,
  int bitsAllocated = 16,
  int? bitsStored,
  bool isSigned = false,
  int samplesPerPixel = 1,
  String photometricInterpretation = 'MONOCHROME2',
  int? numberOfFrames,
  double? rescaleIntercept,
  double? rescaleSlope,
  double? windowCenter,
  double? windowWidth,
  List<Uint8List>? encapsulatedFrames,
}) {
  final stored = bitsStored ?? bitsAllocated;
  final elements = <int, Uint8List>{};

  void put(int tag, String vr, Uint8List value) {
    elements[tag] = _element(tag, vr, value);
  }

  void text(int tag, String vr, String? value) {
    if (value != null) put(tag, vr, _text(value, vr == 'UI' ? 0 : 0x20));
  }

  void us(int tag, int value) {
    put(
      tag,
      'US',
      Uint8List(2)..buffer.asByteData().setUint16(0, value, Endian.little),
    );
  }

  String join(List<double> values) => values.join(r'\');

  text(0x00080016, 'UI', sopClassUid);
  text(0x00080018, 'UI', sopInstanceUid ?? '1.2.826.0.1.3680043.8.498.1');
  text(0x00080060, 'CS', modality);
  text(0x00100010, 'PN', patientName);
  text(0x00100020, 'LO', patientId);
  text(0x0020000E, 'UI', seriesInstanceUid);
  text(0x00200013, 'IS', instanceNumber?.toString());
  text(0x00200032, 'DS', imagePosition == null ? null : join(imagePosition));
  text(
    0x00200037,
    'DS',
    imageOrientation == null ? null : join(imageOrientation),
  );
  us(0x00280002, samplesPerPixel);
  text(0x00280004, 'CS', photometricInterpretation);
  if (samplesPerPixel > 1) us(0x00280006, 0);
  text(0x00280008, 'IS', numberOfFrames?.toString());
  us(0x00280010, rows);
  us(0x00280011, columns);
  text(0x00280030, 'DS', pixelSpacing == null ? null : join(pixelSpacing));
  us(0x00280100, bitsAllocated);
  us(0x00280101, stored);
  us(0x00280102, stored - 1);
  us(0x00280103, isSigned ? 1 : 0);
  text(0x00281050, 'DS', windowCenter?.toString());
  text(0x00281051, 'DS', windowWidth?.toString());
  text(0x00281052, 'DS', rescaleIntercept?.toString());
  text(0x00281053, 'DS', rescaleSlope?.toString());
  elements[0x7FE00010] = encapsulatedFrames == null
      ? _element(0x7FE00010, bitsAllocated == 8 ? 'OB' : 'OW', pixelData)
      : _encapsulated(encapsulatedFrames);

  final meta = <int, Uint8List>{
    0x00020001: _element(0x00020001, 'OB', Uint8List.fromList([0, 1])),
    0x00020002: _element(0x00020002, 'UI', _text(sopClassUid, 0)),
    0x00020003: _element(
      0x00020003,
      'UI',
      _text(sopInstanceUid ?? '1.2.826.0.1.3680043.8.498.1', 0),
    ),
    0x00020010: _element(0x00020010, 'UI', _text(transferSyntax, 0)),
    0x00020012: _element(
      0x00020012,
      'UI',
      _text('1.2.826.0.1.3680043.8.498', 0),
    ),
  };

  final out = BytesBuilder();
  out.add(Uint8List(128));
  out.add(ascii.encode('DICM'));
  final metaBytes = _concat(meta);
  out.add(
    _element(
      0x00020000,
      'UL',
      Uint8List(4)
        ..buffer.asByteData().setUint32(0, metaBytes.length, Endian.little),
    ),
  );
  out.add(metaBytes);
  out.add(_concat(elements));
  return out.toBytes();
}

Uint8List _concat(Map<int, Uint8List> elements) {
  final builder = BytesBuilder();
  for (final tag in elements.keys.toList()..sort()) {
    builder.add(elements[tag]!);
  }
  return builder.toBytes();
}

Uint8List _text(String value, int pad) {
  final bytes = ascii.encode(value);
  if (bytes.length.isEven) return Uint8List.fromList(bytes);
  return Uint8List.fromList([...bytes, pad]);
}

const _longVrs = {'OB', 'OW', 'OD', 'OF', 'OL', 'SQ', 'UC', 'UN', 'UR', 'UT'};

Uint8List _element(int tag, String vr, Uint8List value) {
  assert(value.length.isEven, 'Value of ${tag.toRadixString(16)} is odd');
  final long = _longVrs.contains(vr);
  final header = ByteData(long ? 12 : 8)
    ..setUint16(0, tag >> 16, Endian.little)
    ..setUint16(2, tag & 0xFFFF, Endian.little);
  final vrBytes = ascii.encode(vr);
  header.setUint8(4, vrBytes[0]);
  header.setUint8(5, vrBytes[1]);
  if (long) {
    header.setUint32(8, value.length, Endian.little);
  } else {
    header.setUint16(6, value.length, Endian.little);
  }
  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(value))
      .toBytes();
}

/// Pixel Data with undefined length: an empty offset table, one fragment per
/// frame, then the sequence delimiter.
Uint8List _encapsulated(List<Uint8List> frames) {
  final out = BytesBuilder();
  void tag(int group, int element, int length) {
    final d = ByteData(8)
      ..setUint16(0, group, Endian.little)
      ..setUint16(2, element, Endian.little)
      ..setUint32(4, length, Endian.little);
    out.add(d.buffer.asUint8List());
  }

  final header = ByteData(12)
    ..setUint16(0, 0x7FE0, Endian.little)
    ..setUint16(2, 0x0010, Endian.little)
    ..setUint8(4, 0x4F) // O
    ..setUint8(5, 0x42) // B
    ..setUint32(8, 0xFFFFFFFF, Endian.little);
  out.add(header.buffer.asUint8List());
  tag(0xFFFE, 0xE000, 0);
  for (final frame in frames) {
    final padded = frame.length.isEven
        ? frame
        : Uint8List.fromList([...frame, 0]);
    tag(0xFFFE, 0xE000, padded.length);
    out.add(padded);
  }
  tag(0xFFFE, 0xE0DD, 0);
  return out.toBytes();
}
