import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';

const explicitLe = '1.2.840.10008.1.2.1';
const implicitLe = '1.2.840.10008.1.2';
const explicitBe = '1.2.840.10008.1.2.2';

void expectSample(DicomTags d) {
  expect(d.patientName?.family, 'Doe');
  expect(d.patientName?.given, 'Jane');
  expect(d.patientName.toString(), 'Jane Doe');
  expect(d.patientId, 'PID-001');
  expect(d.studyDate, DateTime.utc(2024, 1, 31));
  expect(d.modality, 'CT');
  expect(d.studyDescription, 'Chest CT');
  expect(d.studyInstanceUid, '1.2.3.4');
  expect(d.seriesInstanceUid, '1.2.3.4.5');
  expect(d.sopInstanceUid, '1.2.3.4.5.6');
  expect(d.rows, 512);
  expect(d.columns, 256);
  expect(d.bitsAllocated, 16);
  expect(d.photometricInterpretation, 'MONOCHROME2');
  expect(d.pixelSpacing, [0.5, 0.25]);
  expect(d.windowCenter, 40);
  expect(d.windowWidth, 400);
  expect(d.numberOfFrames, isNull);
}

Uint8List f32(double v) =>
    (ByteData(4)..setFloat32(0, v, Endian.little)).buffer.asUint8List();

Uint8List i64(int lo, int hi, {bool signedHi = false}) {
  final b = ByteData(8)..setUint32(0, lo, Endian.little);
  if (signedHi) {
    b.setInt32(4, hi, Endian.little);
  } else {
    b.setUint32(4, hi, Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  group('isDicom', () {
    test('true for preamble + DICM', () {
      expect(DicomTags.isDicom(part10(explicitLe, Uint8List(0))), isTrue);
    });
    test('false for short, raw and wrong magic', () {
      expect(DicomTags.isDicom(Uint8List(10)), isFalse);
      expect(DicomTags.isDicom(Uint8List(200)), isFalse);
      expect(DicomTags.isDicom(sampleDataset(Enc.explicitLe)), isFalse);
      expect(DicomTags.isDicom(const []), isFalse);
    });
    test('works with List<int>', () {
      expect(
        DicomTags.isDicom(part10(explicitLe, Uint8List(0)).toList()),
        isTrue,
      );
    });
  });

  group('Explicit VR Little Endian', () {
    final bytes = part10(explicitLe, sampleDataset(Enc.explicitLe));
    test('reads common tags', () {
      final d = DicomTags.parse(bytes);
      expectSample(d);
      expect(d.transferSyntaxUid, explicitLe);
      expect(d.hasPixelData, isFalse);
    });
    test('elements are in file order, meta first', () {
      final tags = DicomTags.parse(bytes).elements.map((e) => e.tag).toList();
      expect(tags.first, DicomTag.fileMetaInformationGroupLength);
      expect(
        tags.indexOf(DicomTag.studyDate),
        greaterThan(tags.indexOf(DicomTag.transferSyntaxUid)),
      );
    });
    test('operator [] and value()', () {
      final d = DicomTags.parse(bytes);
      final e = d[DicomTag.patientName]!;
      expect(e.vr, 'PN');
      expect(e.keyword, 'PatientName');
      expect(e.tagString, '(0010,0010)');
      expect(e.rawBytes.length, 8);
      expect(e.value, isA<PersonName>());
      expect(d.value(0x00100020), 'PID-001');
      expect(d[0x99999999], isNull);
      expect(d.value(0x99999999), isNull);
      expect(d.contains(DicomTag.rows), isTrue);
    });
    test('accepts List<int> and offset views', () {
      expectSample(DicomTags.parse(bytes.toList()));
      final padded = Uint8List(bytes.length + 20)
        ..setRange(7, 7 + bytes.length, bytes);
      expectSample(
          DicomTags.parse(Uint8List.sublistView(padded, 7, 7 + bytes.length)));
    });
  });

  group('Implicit VR Little Endian', () {
    final bytes = part10(implicitLe, sampleDataset(Enc.implicitLe));
    test('uses the dictionary for VRs', () {
      final d = DicomTags.parse(bytes);
      expectSample(d);
      expect(d.transferSyntaxUid, implicitLe);
      expect(d[DicomTag.rows]!.vr, 'US');
    });
    test('unknown tags become UN, private creators LO, group length UL', () {
      const e = Enc.implicitLe;
      final ds = concat([
        ulEl(0x00090000, 8, e),
        strEl(0x00090010, 'LO', 'VENDOR', e),
        el(0x00091001, 'UN', [1, 2, 3, 4], e),
      ]);
      final d = DicomTags.parse(part10(implicitLe, ds));
      expect(d[0x00090000]!.vr, 'UL');
      expect(d[0x00090010]!.vr, 'LO');
      expect(d.value(0x00090010), 'VENDOR');
      expect(d[0x00091001]!.vr, 'UN');
      expect(d.value(0x00091001), Uint8List.fromList([1, 2, 3, 4]));
      expect(d[0x00091001]!.keyword, isNull);
    });
  });

  group('Explicit VR Big Endian', () {
    final bytes = part10(explicitBe, sampleDataset(Enc.explicitBe));
    test('decodes numbers big endian', () {
      final d = DicomTags.parse(bytes);
      expectSample(d);
      expect(d.transferSyntaxUid, explicitBe);
    });
    test('FD, SS and AT in big endian', () {
      const e = Enc.explicitBe;
      final ds = concat([
        fdEl(0x00181050, 2.5, e),
        el(0x00280106, 'SS', u16(0xFFFE, little: false), e),
        el(
            0x00209165,
            'AT',
            [
              ...u16(0x0010, little: false),
              ...u16(0x0020, little: false),
            ],
            e),
      ]);
      final d = DicomTags.parse(part10(explicitBe, ds));
      expect(d.value(0x00181050), 2.5);
      expect(d.value(0x00280106), -2);
      expect(d.value(0x00209165), 0x00100020);
    });
  });

  group('Encapsulated / compressed transfer syntaxes', () {
    const syntaxes = {
      'JPEG Baseline': '1.2.840.10008.1.2.4.50',
      'JPEG Extended': '1.2.840.10008.1.2.4.51',
      'JPEG Lossless': '1.2.840.10008.1.2.4.70',
      'JPEG-LS Lossless': '1.2.840.10008.1.2.4.80',
      'JPEG-LS Near-Lossless': '1.2.840.10008.1.2.4.81',
      'JPEG 2000 Lossless': '1.2.840.10008.1.2.4.90',
      'JPEG 2000': '1.2.840.10008.1.2.4.91',
      'RLE Lossless': '1.2.840.10008.1.2.5',
    };
    for (final entry in syntaxes.entries) {
      test('${entry.key} (${entry.value})', () {
        final bytes = part10(
          entry.value,
          concat([
            sampleDataset(Enc.explicitLe),
            encapsulatedPixelData([
              [1, 2, 3, 4],
              [5, 6],
            ], Enc.explicitLe),
          ]),
        );
        final d = DicomTags.parse(bytes);
        expectSample(d);
        expect(d.transferSyntaxUid, entry.value);
        expect(d.hasPixelData, isTrue);
        expect(d[DicomTag.pixelData], isNull);
      });
    }
    test('parses encapsulated pixel data when asked, and what follows', () {
      final bytes = part10(
        '1.2.840.10008.1.2.4.90',
        concat([
          sampleDataset(Enc.explicitLe),
          encapsulatedPixelData([
            [1, 2, 3, 4],
          ], Enc.explicitLe),
          strEl(0x00200013, 'IS', '9', Enc.explicitLe),
        ]),
      );
      final d = DicomTags.parse(bytes, stopBeforePixelData: false);
      expect(d.hasPixelData, isTrue);
      expect(d[DicomTag.pixelData]!.vr, 'OB');
      expect(d.value(DicomTag.instanceNumber), 9);
    });
    test('Deflated Explicit VR Little Endian is unsupported', () {
      final bytes = part10(
        '1.2.840.10008.1.2.1.99',
        sampleDataset(Enc.explicitLe),
      );
      expect(() => DicomTags.parse(bytes), throwsUnsupportedError);
    });
  });

  group('no preamble', () {
    test('raw explicit LE dataset', () {
      final d = DicomTags.parse(sampleDataset(Enc.explicitLe));
      expectSample(d);
      expect(d.transferSyntaxUid, isNull);
    });
    test('raw implicit LE dataset', () {
      expectSample(DicomTags.parse(sampleDataset(Enc.implicitLe)));
    });
    test('raw explicit BE dataset', () {
      expectSample(DicomTags.parse(sampleDataset(Enc.explicitBe)));
    });
    test('meta group without preamble', () {
      final d = DicomTags.parse(
        part10(implicitLe, sampleDataset(Enc.implicitLe), preamble: false),
      );
      expectSample(d);
      expect(d.transferSyntaxUid, implicitLe);
    });
    test('preamble with an empty dataset', () {
      final d = DicomTags.parse(part10(explicitLe, Uint8List(0)));
      expect(d.elements, isNotEmpty); // meta only
      expect(d.modality, isNull);
    });
  });

  group('sequences', () {
    const sq = 0x00081140; // ReferencedImageSequence
    Uint8List refItem(Enc e, String uid) => concat([
          strEl(0x00081150, 'UI', '1.2.840.10008.5.1.4.1.1.2', e),
          strEl(0x00081155, 'UI', uid, e),
        ]);

    final syntaxes = {
      'explicit LE': (explicitLe, Enc.explicitLe),
      'implicit LE': (implicitLe, Enc.implicitLe),
      'explicit BE': (explicitBe, Enc.explicitBe),
    };
    for (final syntax in syntaxes.entries) {
      final (ts, enc) = syntax.value;
      for (final undefSeq in [false, true]) {
        for (final undefItems in [false, true]) {
          test(
            '${syntax.key}: ${undefSeq ? 'undefined' : 'defined'} sequence, '
            '${undefItems ? 'undefined' : 'defined'} items',
            () {
              final ds = concat([
                strEl(0x00080060, 'CS', 'CT', enc),
                seqEl(
                  sq,
                  [refItem(enc, '1.1'), refItem(enc, '2.2')],
                  enc,
                  undefinedSeq: undefSeq,
                  undefinedItems: undefItems,
                ),
                strEl(0x00100020, 'LO', 'AFTER', enc),
              ]);
              final d = DicomTags.parse(part10(ts, ds));
              final e = d[sq]!;
              expect(e.vr, 'SQ');
              expect(e.isSequence, isTrue);
              expect(e.items, hasLength(2));
              expect(
                e.items[0].value(DicomTag.referencedSopInstanceUid),
                '1.1',
              );
              expect(
                d.sequence(sq)[1].value(DicomTag.referencedSopInstanceUid),
                '2.2',
              );
              expect(e.value, isA<List<DicomTags>>());
              expect(e.displayValue, '<2 items>');
              expect(d.patientId, 'AFTER');
              expect(d.modality, 'CT');
            },
          );
        }
      }
    }

    test('empty sequences', () {
      const e = Enc.explicitLe;
      final ds = concat([
        seqEl(sq, const [], e),
        seqEl(0x00081110, const [], e, undefinedSeq: true),
        strEl(0x00100020, 'LO', 'X', e),
      ]);
      final d = DicomTags.parse(part10(explicitLe, ds));
      expect(d.sequence(sq), isEmpty);
      expect(d.sequence(0x00081110), isEmpty);
      expect(d.patientId, 'X');
    });

    test('empty item', () {
      const e = Enc.explicitLe;
      final d = DicomTags.parse(
        part10(explicitLe, seqEl(sq, [Uint8List(0)], e, undefinedItems: true)),
      );
      expect(d.sequence(sq), hasLength(1));
      expect(d.sequence(sq).first.elements, isEmpty);
    });

    Uint8List nested(int levels, Enc e) {
      var inner = strEl(0x00100020, 'LO', 'DEEP', e);
      for (var i = 0; i < levels; i++) {
        inner = seqEl(
          sq,
          [inner],
          e,
          undefinedSeq: i.isEven,
          undefinedItems: i.isEven,
        );
      }
      return inner;
    }

    test('nested sequences', () {
      final d = DicomTags.parse(part10(explicitLe, nested(3, Enc.explicitLe)));
      final leaf = d.sequence(sq).first.sequence(sq).first.sequence(sq).first;
      expect(leaf.patientId, 'DEEP');
    });

    test('nesting depth is capped', () {
      final bytes = part10(explicitLe, nested(40, Enc.explicitLe));
      expect(
        () => DicomTags.parse(bytes),
        throwsA(isA<DicomParseException>()),
      );
      expect(
        DicomTags.parse(bytes, maxSequenceDepth: 64).sequence(sq),
        hasLength(1),
      );
    });

    test('UN element with undefined length is read as a sequence', () {
      const e = Enc.explicitLe;
      final inner = strEl(0x00100020, 'LO', 'UNSEQ', Enc.implicitLe);
      final ds = concat([
        el(0x00091002, 'UN', const [], e, length: undefinedLength),
        item(inner, Enc.implicitLe),
        [0xFE, 0xFF, 0xDD, 0xE0, 0, 0, 0, 0],
      ]);
      final d = DicomTags.parse(part10(explicitLe, ds));
      expect(d[0x00091002]!.vr, 'SQ');
      expect(d.sequence(0x00091002).first.patientId, 'UNSEQ');
    });
  });

  group('stop before pixel data', () {
    final ds = concat([
      sampleDataset(Enc.explicitLe),
      pixelData(16, Enc.explicitLe),
      strEl(0x00200013, 'IS', '5', Enc.explicitLe),
    ]);
    final bytes = part10(explicitLe, ds);

    test('default stops before pixel data', () {
      final d = DicomTags.parse(bytes);
      expect(d.hasPixelData, isTrue);
      expect(d[DicomTag.pixelData], isNull);
      expect(d.value(DicomTag.instanceNumber), isNull);
      expectSample(d);
    });
    test('stopBeforePixelData: false reads pixel data and the rest', () {
      final d = DicomTags.parse(bytes, stopBeforePixelData: false);
      expect(d.hasPixelData, isTrue);
      expect(d[DicomTag.pixelData]!.rawBytes, hasLength(16));
      expect(d.value(DicomTag.instanceNumber), 5);
    });
    test('hasPixelData is false when absent', () {
      final d = DicomTags.parse(
        part10(explicitLe, sampleDataset(Enc.explicitLe)),
      );
      expect(d.hasPixelData, isFalse);
    });
    test('never reads huge pixel data lengths when stopping', () {
      final huge = part10(
        explicitLe,
        concat([
          sampleDataset(Enc.explicitLe),
          el(0x7FE00010, 'OW', const [], Enc.explicitLe, length: 0xFFFFFFF0),
        ]),
      );
      expect(DicomTags.parse(huge).hasPixelData, isTrue);
      expect(
        () => DicomTags.parse(huge, stopBeforePixelData: false),
        throwsA(isA<DicomParseException>()),
      );
    });
    test('pixel data nested in a sequence does not stop parsing', () {
      const e = Enc.explicitLe;
      final icon = concat([usEl(0x00280010, 64, e), pixelData(8, e)]);
      final d = DicomTags.parse(
        part10(
          explicitLe,
          concat([
            seqEl(DicomTag.iconImageSequence, [icon], e),
            strEl(0x00100020, 'LO', 'AFTER', e),
          ]),
        ),
      );
      final first = d.sequence(DicomTag.iconImageSequence).first;
      expect(d.patientId, 'AFTER');
      expect(d.hasPixelData, isFalse);
      expect(first.hasPixelData, isFalse);
      expect(first[DicomTag.pixelData], isNotNull);
    });
  });

  group('value decoding', () {
    const e = Enc.explicitLe;
    DicomTags parseDs(List<Uint8List> els) =>
        DicomTags.parse(part10(explicitLe, concat(els)));

    test('multi-valued strings become lists, single values stay scalar', () {
      final d = parseDs([
        strEl(0x00080008, 'CS', 'ORIGINAL\\PRIMARY\\AXIAL', e),
        strEl(0x00080060, 'CS', 'MR', e),
      ]);
      expect(d.value(DicomTag.imageType), ['ORIGINAL', 'PRIMARY', 'AXIAL']);
      expect(d.value(DicomTag.modality), 'MR');
    });
    test('strings are trimmed; UI drops NUL padding', () {
      final d = parseDs([
        strEl(0x00100020, 'LO', ' ID 1 ', e),
        el(0x0020000D, 'UI', [0x31, 0x2E, 0x32, 0x00], e),
      ]);
      expect(d.patientId, 'ID 1');
      expect(d.studyInstanceUid, '1.2');
    });
    test('LT keeps backslashes and leading spaces', () {
      final d = parseDs([strEl(0x00204000, 'LT', ' a\\b ', e)]);
      expect(d.value(DicomTag.imageComments), ' a\\b');
    });
    test('numbers: US SS UL SL FL FD SV UV', () {
      final d = parseDs([
        el(0x00280002, 'US', [...u16(1), ...u16(65535)], e),
        el(0x00280106, 'SS', u16(0x8000), e),
        ulEl(0x00090001, 4000000000, e),
        el(0x00090002, 'SL', u32(0xFFFFFFFF), e),
        el(0x00090003, 'FL', f32(1.5), e),
        fdEl(0x00090004, -2.25, e),
        el(0x00090005, 'SV', i64(0xFFFFFFFB, -1, signedHi: true), e),
        el(0x00090006, 'UV', i64(7, 2), e),
      ]);
      expect(d.value(0x00280002), [1, 65535]);
      expect(d.value(0x00280106), -32768);
      expect(d.value(0x00090001), 4000000000);
      expect(d.value(0x00090002), -1);
      expect(d.value(0x00090003), 1.5);
      expect(d.value(0x00090004), -2.25);
      expect(d.value(0x00090005), -5);
      expect(d.value(0x00090006), 2 * 4294967296 + 7);
    });
    test('AT', () {
      final d = parseDs([
        el(0x00209165, 'AT', [0x10, 0, 0x20, 0, 0x08, 0, 0x60, 0], e),
      ]);
      expect(d.value(0x00209165), [0x00100020, 0x00080060]);
    });
    test('DA becomes DateTime, invalid dates stay strings', () {
      final d = parseDs([
        strEl(0x00080020, 'DA', '20240229', e),
        strEl(0x00080021, 'DA', '20230230', e),
        strEl(0x00100030, 'DA', '1980.05.06', e),
        strEl(0x00080022, 'DA', '', e),
      ]);
      expect(d.studyDate, DateTime.utc(2024, 2, 29));
      expect(d.value(DicomTag.seriesDate), '20230230');
      expect(d.value(DicomTag.patientBirthDate), DateTime.utc(1980, 5, 6));
      expect(d.value(DicomTag.acquisitionDate), isNull);
    });
    test('TM and DT stay strings', () {
      final d = parseDs([
        strEl(0x00080030, 'TM', '134501.123', e),
        strEl(0x0008002A, 'DT', '20240131134501', e),
      ]);
      expect(d.value(DicomTag.studyTime), '134501.123');
      expect(d.value(0x0008002A), '20240131134501');
    });
    test('DS and IS become numbers', () {
      final d = parseDs([
        strEl(0x00180050, 'DS', '2.5', e),
        strEl(0x00200032, 'DS', '-1.5\\0\\1e2', e),
        strEl(0x00280008, 'IS', '12', e),
        strEl(0x00200011, 'IS', 'x', e),
      ]);
      expect(d.value(DicomTag.sliceThickness), 2.5);
      expect(d.value(DicomTag.imagePositionPatient), [-1.5, 0.0, 100.0]);
      expect(d.numberOfFrames, 12);
      expect(d.value(DicomTag.seriesNumber), 'x');
    });
    test('PN with all components and several names', () {
      final d = parseDs([
        strEl(0x00100010, 'PN', 'Doe^John^Q^Dr^Jr', e),
        strEl(0x00080090, 'PN', 'A^B\\C^D', e),
      ]);
      final n = d.patientName!;
      expect(
        [n.family, n.given, n.middle, n.prefix, n.suffix],
        ['Doe', 'John', 'Q', 'Dr', 'Jr'],
      );
      expect(n.raw, 'Doe^John^Q^Dr^Jr');
      expect(n.toString(), 'Dr John Q Doe Jr');
      final refs = d.value(DicomTag.referringPhysicianName) as List;
      expect(refs, hasLength(2));
      expect((refs[1] as PersonName).family, 'C');
    });
    test('PN with ideographic group', () {
      final n = PersonName.parse('Yamada^Tarou=山田^太郎=やまだ^たろう');
      expect(n.family, 'Yamada');
      expect(n.ideographic, '山田^太郎');
      expect(n.phonetic, 'やまだ^たろう');
      expect(n, PersonName.parse('Yamada^Tarou=山田^太郎=やまだ^たろう'));
      expect(const PersonName(family: 'A', given: 'B').raw, 'A^B');
    });
    test('binary VRs keep bytes; empty values are null', () {
      final d = parseDs([
        el(0x00091001, 'OB', [1, 2, 3, 4], e),
        el(0x00091002, 'OW', const [], e),
        el(0x00091003, 'UN', [9, 9], e),
        strEl(0x00100020, 'LO', '', e),
      ]);
      expect(d.value(0x00091001), Uint8List.fromList([1, 2, 3, 4]));
      expect(d.value(0x00091002), isNull);
      expect(d[0x00091002]!.rawBytes, isEmpty);
      expect(d[0x00091003]!.vr, 'UN');
      expect(d.patientId, isNull);
      expect(d[0x00091001]!.displayValue, '<4 bytes>');
      expect(d[0x00091001]!.values, hasLength(1));
    });
    test('unknown tag with explicit VR keeps the VR from the file', () {
      final d = parseDs([strEl(0x00091020, 'SH', 'HELLO', e)]);
      expect(d[0x00091020]!.vr, 'SH');
      expect(d.value(0x00091020), 'HELLO');
    });
    test('toString of elements', () {
      final d = parseDs([strEl(0x00100020, 'LO', 'P1', e)]);
      expect(d[DicomTag.patientId].toString(), '(0010,0020) LO PatientID: P1');
    });
  });

  group('character sets', () {
    const e = Enc.explicitLe;
    test('ISO_IR 192 decodes as UTF-8', () {
      final d = DicomTags.parse(
        part10(
          explicitLe,
          concat([
            strEl(0x00080005, 'CS', 'ISO_IR 192', e),
            strEl(0x00100010, 'PN', 'محمود^علي', e, utf8: true),
            strEl(0x00081030, 'LO', '日本語 CT', e, utf8: true),
          ]),
        ),
      );
      expect(d.patientName?.family, 'محمود');
      expect(d.patientName?.given, 'علي');
      expect(d.studyDescription, '日本語 CT');
    });
    test('default decodes as latin1', () {
      final d = DicomTags.parse(
        part10(explicitLe, strEl(0x00100010, 'PN', 'Müller^Zoë', e)),
      );
      expect(d.patientName?.family, 'Müller');
      expect(d.patientName?.given, 'Zoë');
    });
    test('malformed UTF-8 does not throw', () {
      final d = DicomTags.parse(
        part10(
          explicitLe,
          concat([
            strEl(0x00080005, 'CS', 'ISO_IR 192', e),
            el(0x00100020, 'LO', [0xFF, 0xFE, 0x41, 0x20], e),
          ]),
        ),
      );
      expect(d.patientId, endsWith('A'));
    });
  });

  group('malformed input', () {
    final good = part10(
      explicitLe,
      concat([
        sampleDataset(Enc.explicitLe),
        seqEl(
          0x00081140,
          [sampleDataset(Enc.explicitLe)],
          Enc.explicitLe,
          undefinedSeq: true,
          undefinedItems: true,
        ),
        pixelData(32, Enc.explicitLe),
      ]),
    );
    final throwsParse = throwsA(isA<DicomParseException>());

    test('empty input', () {
      expect(() => DicomTags.parse(const []), throwsParse);
    });
    test('garbage input', () {
      expect(() => DicomTags.parse(Uint8List.fromList([1, 2, 3])), throwsParse);
    });
    test('truncated in the middle of a value reports an offset', () {
      final cut = good.sublist(0, good.length - 100);
      try {
        DicomTags.parse(cut, stopBeforePixelData: false);
        fail('expected a DicomParseException');
      } on DicomParseException catch (ex) {
        expect(ex.offset, inInclusiveRange(0, cut.length));
        expect(ex.toString(), contains('offset ${ex.offset}'));
      }
    });
    test('length larger than the file is rejected', () {
      final bad = part10(
        explicitLe,
        el(0x00100020, 'LO', const [], Enc.explicitLe, length: 0xFFFE),
      );
      expect(() => DicomTags.parse(bad), throwsParse);
      final bad4 = part10(
        explicitLe,
        el(0x00091001, 'OB', const [], Enc.explicitLe, length: 0xFFFFFFF0),
      );
      expect(() => DicomTags.parse(bad4), throwsParse);
    });
    test('undefined length on a plain VR is rejected', () {
      final bad = part10(
        explicitLe,
        el(0x00100020, 'LO', const [], Enc.explicitLe, length: 0xFFFFFFFF),
      );
      expect(() => DicomTags.parse(bad), throwsParse);
    });
    test('invalid VR is rejected', () {
      final bad = part10(
        explicitLe,
        Uint8List.fromList([0x10, 0, 0x20, 0, 0x7A, 0x7A, 0, 0]),
      );
      expect(() => DicomTags.parse(bad), throwsParse);
    });
    test('missing sequence delimitation', () {
      final seq = seqEl(
        0x00081140,
        [sampleDataset(Enc.explicitLe)],
        Enc.explicitLe,
        undefinedSeq: true,
      );
      final bad = part10(explicitLe, seq.sublist(0, seq.length - 8));
      expect(() => DicomTags.parse(bad), throwsParse);
    });
    test('every truncation either parses or throws DicomParseException', () {
      for (var n = 0; n < good.length; n++) {
        try {
          DicomTags.parse(good.sublist(0, n), stopBeforePixelData: false);
        } on DicomParseException {
          // expected
        }
      }
    });
    test('random garbage never crashes or hangs', () {
      final rnd = Random(42);
      for (var i = 0; i < 2000; i++) {
        final bytes = Uint8List.fromList(
          List.generate(rnd.nextInt(300), (_) => rnd.nextInt(256)),
        );
        try {
          DicomTags.parse(bytes, stopBeforePixelData: false);
        } on DicomParseException {
          // expected
        }
      }
    });
    test('random mutations of a valid file never crash or hang', () {
      final rnd = Random(7);
      for (var i = 0; i < 3000; i++) {
        final bytes = Uint8List.fromList(good);
        for (var j = 0; j < 1 + rnd.nextInt(4); j++) {
          bytes[132 + rnd.nextInt(bytes.length - 132)] = rnd.nextInt(256);
        }
        try {
          DicomTags.parse(bytes, stopBeforePixelData: i.isEven);
        } on DicomParseException {
          // expected
        } on UnsupportedError {
          // a mutation may select the deflated syntax
        }
      }
    });
  });

  group('dictionary and tags', () {
    test('lookup by number and keyword', () {
      expect(DicomDictionary.keywordOf(0x00100010), 'PatientName');
      expect(DicomDictionary.lookup(0x00280010)?.vr, 'US');
      expect(DicomDictionary.tagOf('Modality'), 0x00080060);
      expect(DicomDictionary.tagOf('Nope'), isNull);
      expect(DicomDictionary.lookup(0x00090001), isNull);
    });
    test('DicomTag constants match the dictionary', () {
      expect(DicomTag.patientName, 0x00100010);
      expect(DicomTag.studyInstanceUid, 0x0020000D);
      expect(DicomTag.sopInstanceUid, 0x00080018);
      expect(DicomTag.pixelData, 0x7FE00010);
      expect(DicomDictionary.keywordOf(DicomTag.windowCenter), 'WindowCenter');
    });
    test('formatTag', () {
      expect(DicomElement.formatTag(0x7FE00010), '(7FE0,0010)');
    });
    test('DicomTags.toString', () {
      final d = DicomTags.parse(
        part10(explicitLe, sampleDataset(Enc.explicitLe)),
      );
      expect(d.toString(), contains('CT'));
    });
  });
}
