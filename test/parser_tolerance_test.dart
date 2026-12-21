import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';

const _explicitLe = '1.2.840.10008.1.2.1';
const _explicitBe = '1.2.840.10008.1.2.2';
const _implicitLe = '1.2.840.10008.1.2';

void _expectSample(DicomTags t) {
  expect(t.patientName?.toString(), contains('Doe'));
  expect(t[DicomTag.patientId]?.value, 'PID-001');
  expect(t[DicomTag.rows]?.value, 512);
  expect(t[DicomTag.columns]?.value, 256);
  expect(t[DicomTag.windowWidth]?.value, isNotNull);
}

void main() {
  group('tolerant parsing', () {
    test('an implicit element inside an Explicit VR dataset', () {
      const e = Enc.explicitLe;
      const i = Enc.implicitLe;
      final bytes = part10(
        _explicitLe,
        concat([
          strEl(0x00080020, 'DA', '20240131', e),
          strEl(0x00100010, 'PN', 'Doe^Jane', i), // implicit: no VR
          strEl(0x00100020, 'LO', 'PID-001', e),
          usEl(0x00280010, 512, e),
          usEl(0x00280011, 256, e),
          strEl(0x00281051, 'DS', '400', e),
        ]),
      );
      final t = DicomTags.parse(bytes);
      _expectSample(t);
      expect(t[DicomTag.patientName]?.vr, 'PN');
    });

    test('VR bytes that are not letters', () {
      const e = Enc.explicitLe;
      // Length 10 as an implicit element: bytes 4..7 = 0A 00 00 00.
      final implicit = Uint8List.fromList([
        0x10,
        0x00,
        0x10,
        0x00,
        0x0A,
        0x00,
        0x00,
        0x00,
        ...'Doe^Jane  '.codeUnits,
      ]);
      final t = DicomTags.parse(
        part10(
          _explicitLe,
          concat([
            strEl(0x00080020, 'DA', '20240131', e),
            implicit,
            usEl(0x00280010, 512, e),
            usEl(0x00280011, 256, e),
            strEl(0x00280004, 'CS', 'MONOCHROME2', e),
          ]),
        ),
      );
      expect(t.patientName?.toString(), contains('Doe'));
      expect(t[DicomTag.rows]?.value, 512);
    });

    test('Explicit VR declared, Implicit VR stored', () {
      final t = DicomTags.parse(
        part10(_explicitLe, sampleDataset(Enc.implicitLe)),
      );
      _expectSample(t);
    });

    test('Implicit VR declared, Explicit VR stored', () {
      final t = DicomTags.parse(
        part10(_implicitLe, sampleDataset(Enc.explicitLe)),
      );
      _expectSample(t);
    });

    test('Explicit BE declared, Explicit LE stored and the reverse', () {
      _expectSample(
        DicomTags.parse(part10(_explicitBe, sampleDataset(Enc.explicitLe))),
      );
      _expectSample(
        DicomTags.parse(part10(_explicitLe, sampleDataset(Enc.explicitBe))),
      );
    });

    test('an encapsulated image in a mislabeled dataset still opens', () {
      final bytes = part10(
        _explicitLe,
        concat([sampleDataset(Enc.implicitLe), pixelData(8, Enc.implicitLe)]),
      );
      expect(
        DicomTags.parse(bytes, stopBeforePixelData: false).hasPixelData,
        isTrue,
      );
    });

    test('well formed files are unaffected', () {
      for (final (syntax, enc) in [
        (_explicitLe, Enc.explicitLe),
        (_implicitLe, Enc.implicitLe),
        (_explicitBe, Enc.explicitBe),
      ]) {
        _expectSample(DicomTags.parse(part10(syntax, sampleDataset(enc))));
      }
    });
  });

  group('broken data still throws', () {
    test('truncated and overlong values', () {
      final good = part10(_explicitLe, sampleDataset(Enc.implicitLe));
      for (final cut in [good.length - 3, good.length - 20, 140 + 130]) {
        expect(
          () => DicomTags.parse(good.sublist(0, cut)),
          throwsA(isA<DicomParseException>()),
          reason: '$cut',
        );
      }
      final over = part10(
        _explicitLe,
        concat([
          [0x08, 0x00, 0x20, 0x00, 0xFF, 0x00, 0x00, 0x00, 0x41, 0x42],
        ]),
      );
      expect(() => DicomTags.parse(over), throwsA(isA<DicomParseException>()));
    });

    test('random damage only ever gives DicomParseException', () {
      final random = Random(21);
      for (final base in [
        part10(_explicitLe, sampleDataset(Enc.implicitLe)),
        part10(_implicitLe, sampleDataset(Enc.explicitLe)),
        part10(_explicitBe, sampleDataset(Enc.explicitLe)),
      ]) {
        for (var i = 0; i < 400; i++) {
          final d = Uint8List.fromList(base);
          for (var k = 0; k < 1 + random.nextInt(6); k++) {
            d[random.nextInt(d.length)] = random.nextInt(256);
          }
          final cut = random.nextBool()
              ? d
              : d.sublist(0, random.nextInt(d.length));
          try {
            DicomTags.parse(cut, stopBeforePixelData: false);
          } on DicomParseException {
            // expected
          }
        }
      }
    });
  });
}
