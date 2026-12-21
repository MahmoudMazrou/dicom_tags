import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags/src/inflate.dart';
import 'package:test/test.dart';

import 'support/builder.dart';

const _deflated = '1.2.840.10008.1.2.1.99';

/// Raw DEFLATE (no zlib header), as PS3.5 A.5 asks for.
Uint8List _deflate(List<int> data, {int level = 6}) =>
    Uint8List.fromList(ZLibEncoder(raw: true, level: level).convert(data));

/// A Part 10 file whose [dataset] (Explicit VR LE) is deflated.
Uint8List _deflatedFile(
  Uint8List dataset, {
  int level = 6,
  bool zlib = false,
}) => concat([
  Uint8List(128),
  'DICM'.codeUnits,
  metaGroup(_deflated),
  zlib
      ? ZLibEncoder(level: level).convert(dataset)
      : _deflate(dataset, level: level),
]);

void main() {
  group('inflate', () {
    test('round trips random and repetitive data at every level', () {
      final rnd = Random(3);
      final inputs = <Uint8List>[
        Uint8List(0),
        Uint8List.fromList([42]),
        Uint8List.fromList(List.generate(70000, (_) => rnd.nextInt(256))),
        Uint8List.fromList(List.generate(200000, (i) => (i * 7 ~/ 13) & 0xFF)),
        Uint8List.fromList(List.generate(100000, (i) => rnd.nextInt(4) + 65)),
      ];
      for (final input in inputs) {
        for (final level in [0, 1, 6, 9]) {
          expect(
            inflate(_deflate(input, level: level)),
            input,
            reason: '${input.length} bytes, level $level',
          );
        }
      }
    });

    test('invalid and truncated data throw InflateException', () {
      final good = _deflate(List.generate(5000, (i) => i % 251));
      expect(
        () => inflate(Uint8List.sublistView(good, 0, good.length ~/ 2)),
        throwsA(isA<InflateException>()),
      );
      expect(
        () => inflate(Uint8List.fromList([0xFF, 0xFF, 0xFF])),
        throwsA(isA<InflateException>()),
      );
      expect(() => inflate(Uint8List(0)), throwsA(isA<InflateException>()));
    });

    test('maxOutput stops a decompression bomb', () {
      final bomb = _deflate(Uint8List(1 << 20), level: 9);
      expect(bomb.length, lessThan(2000));
      expect(
        () => inflate(bomb, maxOutput: 1 << 16),
        throwsA(isA<InflateException>()),
      );
    });

    test('random damage never throws anything but InflateException', () {
      final rnd = Random(11);
      final good = _deflate(List.generate(20000, (i) => (i * i) & 0xFF));
      for (var i = 0; i < 2000; i++) {
        final bytes = Uint8List.fromList(good);
        for (var j = 0; j < 1 + rnd.nextInt(4); j++) {
          bytes[rnd.nextInt(bytes.length)] = rnd.nextInt(256);
        }
        try {
          inflate(bytes, maxOutput: 1 << 20);
        } on InflateException {
          // expected
        }
      }
    });
  });

  group('Deflated Explicit VR Little Endian', () {
    test('parses the same tags as the plain dataset', () {
      final dataset = sampleDataset(Enc.explicitLe);
      final plain = DicomTags.parse(part10('1.2.840.10008.1.2.1', dataset));
      for (final level in [0, 1, 9]) {
        final d = DicomTags.parse(_deflatedFile(dataset, level: level));
        expect(d.transferSyntaxUid, _deflated);
        expect(d.patientName.toString(), plain.patientName.toString());
        expect(d.modality, 'CT');
        expect(d.rows, 512);
        expect(d.pixelSpacing, [0.5, 0.25]);
        expect(
          d.elements.where((e) => e.tag >> 16 != 2).map((e) => e.tag),
          plain.elements.where((e) => e.tag >> 16 != 2).map((e) => e.tag),
        );
      }
    });

    test('accepts a zlib-wrapped stream', () {
      final d = DicomTags.parse(
        _deflatedFile(sampleDataset(Enc.explicitLe), zlib: true),
      );
      expect(d.studyDescription, 'Chest CT');
    });

    test('decodes native pixels from the inflated dataset', () {
      const e = Enc.explicitLe;
      final words = [0, 100, 200, 300, 400, 500];
      final dataset = concat([
        imageElements(e, rows: 2, cols: 3),
        nativePixelData(packSamples(words, 2), e),
      ]);
      final image = DicomImage.parse(_deflatedFile(dataset));
      expect(image.compression, DicomCompression.deflate);
      expect(image.canDecode, isTrue);
      final frame = image.decodeFrame(0);
      expect([
        for (var i = 0; i < 6; i++) frame.valueAt(i % 3, i ~/ 3),
      ], words.map((w) => w.toDouble()));
      expect(image.renderRgba(0), hasLength(2 * 3 * 4));
    });

    test('a damaged stream is a DicomParseException at the dataset start', () {
      final file = _deflatedFile(sampleDataset(Enc.explicitLe));
      final start = 132 + metaGroup(_deflated).length;
      final cut = Uint8List.sublistView(file, 0, start + 20);
      expect(
        () => DicomTags.parse(cut),
        throwsA(
          isA<DicomParseException>().having((e) => e.offset, 'offset', start),
        ),
      );
    });

    test('pydicom test file image_dfl.dcm', () {
      final bytes = File('test/data/deflate/image_dfl.dcm').readAsBytesSync();
      final d = DicomTags.parse(bytes);
      expect(d.transferSyntaxUid, _deflated);
      expect(d.modality, 'OT');
      expect([d.rows, d.columns], [512, 512]);

      final image = DicomImage.parse(bytes);
      final frame = image.decodeFrame(0);
      expect(frame.valueAt(0, 0), 213);
      expect(frame.valueAt(200, 100), 41);
      var sum = 0.0;
      for (var y = 0; y < 512; y++) {
        for (var x = 0; x < 512; x++) {
          sum += frame.valueAt(x, y);
        }
      }
      expect(sum, 33322688); // pydicom: pixel_array.sum()
      expect(frame.range, (min: 0.0, max: 255.0));
    });
  });
}
