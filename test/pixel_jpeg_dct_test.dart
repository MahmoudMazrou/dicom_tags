import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/jpeg_dct_fixtures.dart';

const _baseline = '1.2.840.10008.1.2.4.50';
const _extended = '1.2.840.10008.1.2.4.51';

Matcher get _imageError => throwsA(isA<DicomImageException>());

DicomImage _image(
  Uint8List jpeg, {
  required int w,
  required int h,
  required int comps,
  int precision = 8,
  String? photometric,
  String? syntax,
}) =>
    encapsulatedImage(
      syntax ?? (precision > 8 ? _extended : _baseline),
      encapsulatedPixelData([jpeg], Enc.explicitLe),
      cols: w,
      rows: h,
      bitsAllocated: precision > 8 ? 16 : 8,
      bitsStored: precision,
      samplesPerPixel: comps,
      photometric: photometric ?? (comps == 3 ? 'YBR_FULL_422' : 'MONOCHROME2'),
    );

DicomImage _fixtureImage(JpegFixture f, {String? photometric}) => _image(
      f.jpeg,
      w: f.width,
      h: f.height,
      comps: f.components,
      precision: f.precision,
      photometric: photometric,
    );

/// [jpeg] without its APP0 (JFIF) segment.
Uint8List _withoutJfif(Uint8List jpeg) {
  if (jpeg[2] != 0xFF || jpeg[3] != 0xE0) throw StateError('no APP0');
  final n = (jpeg[4] << 8) | jpeg[5];
  return Uint8List.fromList([...jpeg.sublist(0, 2), ...jpeg.sublist(4 + n)]);
}

void main() {
  group('JPEG DCT against libjpeg-turbo', () {
    for (final f in jpegFixtures) {
      test(f.name, () {
        final image = _fixtureImage(
          f,
          photometric: f.name == 'adobeRgb' ? 'RGB' : null,
        );
        expect(image.canDecode, isTrue);
        final frame = image.decodeFrame(0);
        final expected = f.expected;
        if (f.components == 3) {
          expect(frame.isColor, isTrue);
          final rgb = frame.rgb!;
          if (f.precision == 8) {
            expect(rgb.toList(), expected.toList());
          } else {
            // Color wider than 8 bits keeps its 8 most significant bits.
            final words = ByteData.sublistView(expected);
            expect(rgb.toList(), [
              for (var i = 0; i < rgb.length; i++)
                words.getUint16(i * 2, Endian.little) >> (f.precision - 8),
            ]);
          }
        } else if (f.precision == 8) {
          expect(storedValues(frame), expected.toList());
        } else {
          final words = ByteData.sublistView(expected);
          expect(storedValues(frame), [
            for (var i = 0; i < f.width * f.height; i++)
              words.getUint16(i * 2, Endian.little),
          ]);
        }
      });
    }
  });

  group('JPEG DCT color', () {
    final f = jpegFixtures.firstWhere((f) => f.name == 'baseline444');
    final plain = _withoutJfif(f.jpeg);

    DicomFrame decode(Uint8List jpeg, String photometric) => _image(
          jpeg,
          w: f.width,
          h: f.height,
          comps: 3,
          photometric: photometric,
        ).decodeFrame(0);

    test('JFIF streams are converted whatever the dataset says', () {
      for (final p in ['RGB', 'YBR_FULL', 'YBR_FULL_422']) {
        expect(decode(f.jpeg, p).rgb!.toList(), f.expected.toList(), reason: p);
      }
    });

    test('without hints the dataset decides', () {
      expect(decode(plain, 'YBR_FULL').rgb!.toList(), f.expected.toList());
      expect(decode(plain, 'YBR_FULL_422').rgb!.toList(), f.expected.toList());
      final kept = decode(plain, 'RGB').rgb!;
      expect(kept.toList(), isNot(f.expected.toList()));
      // Converting the kept samples by hand gives the converted image back.
      for (var i = 0; i < f.width * f.height; i++) {
        final want = ybrToRgb(kept[i * 3], kept[i * 3 + 1], kept[i * 3 + 2]);
        for (var c = 0; c < 3; c++) {
          expect((want[c] - f.expected[i * 3 + c]).abs(), lessThanOrEqualTo(1));
        }
      }
    });

    test('an Adobe marker with transform 0 keeps RGB', () {
      final rgbFixture = jpegFixtures.firstWhere((f) => f.name == 'adobeRgb');
      final a = decode(rgbFixture.jpeg, 'YBR_FULL');
      final b = decode(rgbFixture.jpeg, 'RGB');
      expect(a.rgb!.toList(), rgbFixture.expected.toList());
      expect(b.rgb!.toList(), rgbFixture.expected.toList());
    });
  });

  group('JPEG DCT errors', () {
    final f = jpegFixtures.firstWhere((f) => f.name == 'baseline420');
    final p = jpegFixtures.firstWhere((f) => f.name == 'progressive420');

    DicomImage image(Uint8List data, {int? w, int? h, int comps = 3}) =>
        _image(data, w: w ?? f.width, h: h ?? f.height, comps: comps);

    test('dataset mismatches', () {
      expect(() => image(f.jpeg, w: f.width + 1).decodeFrame(0), _imageError);
      expect(() => image(f.jpeg, h: f.height - 1).decodeFrame(0), _imageError);
      expect(() => image(f.jpeg, comps: 1).decodeFrame(0), _imageError);
    });

    test('truncated and garbage data', () {
      for (final src in [f.jpeg, p.jpeg]) {
        for (final cut in [src.length ~/ 2, src.length - 40, 20, 3]) {
          expect(() => image(src.sublist(0, cut)).decodeFrame(0), _imageError);
        }
      }
      expect(() => image(Uint8List.fromList([1, 2, 3, 4, 5, 6])).decodeFrame(0),
          _imageError);
    });

    Uint8List patch(
        Uint8List src, int marker, void Function(Uint8List, int) edit) {
      final d = Uint8List.fromList(src);
      for (var i = 2; i + 4 < d.length; i++) {
        if (d[i] == 0xFF && d[i + 1] == marker) {
          edit(d, i + 4);
          return d;
        }
      }
      throw StateError('marker not found');
    }

    test('arithmetic coding, lossless and hierarchical frames are refused', () {
      for (final code in [0xC9, 0xCA, 0xC3, 0xC5]) {
        final d = patch(f.jpeg, 0xC0, (b, at) {});
        for (var i = 2; i + 1 < d.length; i++) {
          if (d[i] == 0xFF && d[i + 1] == 0xC0) d[i + 1] = code;
        }
        expect(() => image(d).decodeFrame(0), _imageError, reason: '$code');
      }
    });

    test('huge images in tiny files do not allocate or hang', () {
      final d = patch(f.jpeg, 0xC0, (b, at) {
        b[at + 1] = 0xFF;
        b[at + 2] = 0xFF;
        b[at + 3] = 0xFF;
        b[at + 4] = 0xFF;
      });
      expect(() => image(d, w: 65535, h: 65535).decodeFrame(0), _imageError);
      final q = patch(p.jpeg, 0xC2, (b, at) {
        b[at + 1] = 0x7F;
        b[at + 2] = 0xFF;
        b[at + 3] = 0x7F;
        b[at + 4] = 0xFF;
      });
      expect(() => image(q, w: 32767, h: 32767).decodeFrame(0), _imageError);
    });

    test('invalid tables and parameters', () {
      // Quantization table id out of range in the frame header.
      final d = patch(f.jpeg, 0xC0, (b, at) => b[at + 8] = 9);
      expect(() => image(d).decodeFrame(0), _imageError);
      // Zero sampling factor.
      final e = patch(f.jpeg, 0xC0, (b, at) => b[at + 7] = 0x00);
      expect(() => image(e).decodeFrame(0), _imageError);
      // Precision 16.
      final g = patch(f.jpeg, 0xC0, (b, at) => b[at] = 16);
      expect(() => image(g).decodeFrame(0), _imageError);
    });

    test('corrupt streams only throw DicomImageException', () {
      final random = Random(5);
      for (final fixture in jpegFixtures) {
        for (var i = 0; i < 120; i++) {
          final data = Uint8List.fromList(fixture.jpeg);
          for (var k = 0; k < 1 + random.nextInt(5); k++) {
            data[random.nextInt(data.length)] = random.nextInt(256);
          }
          final cut = random.nextInt(4) == 0
              ? data.sublist(0, random.nextInt(data.length))
              : data;
          try {
            _image(
              cut,
              w: fixture.width,
              h: fixture.height,
              comps: fixture.components,
              precision: fixture.precision,
            ).decodeFrame(0);
          } on DicomImageException {
            // expected
          }
        }
      }
    });
  });
}
