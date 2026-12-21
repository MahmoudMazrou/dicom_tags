import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/jpeg_ls_encoder.dart';

const _lossless = '1.2.840.10008.1.2.4.80';
const _near = '1.2.840.10008.1.2.4.81';

final _random = Random(7);

/// Smooth gradients, flat areas (run mode) and some noise.
List<int> _samples(int w, int h, int precision, {int seed = 0}) {
  final max = (1 << precision) - 1;
  return [
    for (var y = 0; y < h; y++)
      for (var x = 0; x < w; x++)
        if ((x ~/ 7 + y ~/ 5 + seed) % 4 == 0)
          (max * 0.3).round()
        else if ((x ~/ 7 + y ~/ 5 + seed) % 4 == 1)
          ((x * 5 + y * 3) * (max + 1) ~/ 256 + _random.nextInt(3)).clamp(
            0,
            max,
          )
        else if ((x ~/ 7 + y ~/ 5 + seed) % 4 == 2)
          _random.nextInt(max + 1)
        else
          ((x + y) * (max + 1) ~/ 64) % (max + 1),
  ];
}

DicomImage _image(
  Uint8List jpeg, {
  required int w,
  required int h,
  required int precision,
  int comps = 1,
  String syntax = _lossless,
}) => encapsulatedImage(
  syntax,
  encapsulatedPixelData([jpeg], Enc.explicitLe),
  cols: w,
  rows: h,
  bitsAllocated: precision > 8 ? 16 : 8,
  bitsStored: precision,
  samplesPerPixel: comps,
  photometric: comps == 3 ? 'RGB' : 'MONOCHROME2',
);

void main() {
  group('JPEG-LS lossless', () {
    for (final precision in [2, 5, 8, 10, 12, 15, 16]) {
      test('$precision bit gray', () {
        final s = _samples(37, 23, precision);
        final jpeg = encodeJpegLs(
          [s],
          width: 37,
          height: 23,
          precision: precision,
        );
        final image = _image(jpeg, w: 37, h: 23, precision: precision);
        expect(image.canDecode, isTrue);
        expect(storedValues(image.decodeFrame(0)), s);
      });
    }

    for (final ilv in [0, 1, 2]) {
      test('RGB with interleave mode $ilv', () {
        final planes = [
          for (var c = 0; c < 3; c++) _samples(41, 19, 8, seed: c),
        ];
        // Make the planes correlated so sample interleaved runs happen.
        planes[1] = [for (var i = 0; i < planes[0].length; i++) planes[0][i]];
        final jpeg = encodeJpegLs(planes, width: 41, height: 19, ilv: ilv);
        final frame = _image(
          jpeg,
          w: 41,
          h: 19,
          precision: 8,
          comps: 3,
        ).decodeFrame(0);
        expect(frame.isColor, isTrue);
        expect(frame.rgb!.toList(), [
          for (var i = 0; i < 41 * 19; i++)
            for (var c = 0; c < 3; c++) planes[c][i],
        ]);
      });
    }

    test('flat images use long runs', () {
      final s = List<int>.filled(300 * 4, 77);
      final jpeg = encodeJpegLs([s], width: 300, height: 4);
      expect(jpeg.length, lessThan(100));
      expect(
        storedValues(_image(jpeg, w: 300, h: 4, precision: 8).decodeFrame(0)),
        s,
      );
    });

    test('a single column and a single row', () {
      final col = _samples(1, 20, 8);
      expect(
        storedValues(
          _image(
            encodeJpegLs([col], width: 1, height: 20),
            w: 1,
            h: 20,
            precision: 8,
          ).decodeFrame(0),
        ),
        col,
      );
      final row = _samples(20, 1, 12);
      expect(
        storedValues(
          _image(
            encodeJpegLs([row], width: 20, height: 1, precision: 12),
            w: 20,
            h: 1,
            precision: 12,
          ).decodeFrame(0),
        ),
        row,
      );
    });

    test('custom thresholds, RESET and MAXVAL', () {
      final s = [for (final v in _samples(50, 30, 8)) v * 200 ~/ 255];
      for (final preset in [
        [0, 4, 12, 30, 32],
        [0, 0, 0, 0, 255],
        [200, 0, 0, 0, 0],
        [200, 2, 9, 40, 16],
      ]) {
        final jpeg = encodeJpegLs([s], width: 50, height: 30, preset: preset);
        expect(
          storedValues(_image(jpeg, w: 50, h: 30, precision: 8).decodeFrame(0)),
          s,
          reason: '$preset',
        );
      }
    });

    test('restart markers', () {
      final planes = [for (var c = 0; c < 3; c++) _samples(31, 25, 8, seed: c)];
      for (final ilv in [0, 1, 2]) {
        final jpeg = encodeJpegLs(
          planes,
          width: 31,
          height: 25,
          ilv: ilv,
          restartInterval: 4,
        );
        final frame = _image(
          jpeg,
          w: 31,
          h: 25,
          precision: 8,
          comps: 3,
        ).decodeFrame(0);
        expect(frame.rgb!.toList(), [
          for (var i = 0; i < 31 * 25; i++)
            for (var c = 0; c < 3; c++) planes[c][i],
        ]);
      }
    });
  });

  group('JPEG-LS near-lossless', () {
    for (final near in [1, 2, 3, 7]) {
      for (final ilv in [0, 1, 2]) {
        test('NEAR $near, interleave $ilv', () {
          final planes = [
            for (var c = 0; c < 3; c++) _samples(43, 21, 8, seed: c),
          ];
          final recon = <List<int>>[];
          final jpeg = encodeJpegLs(
            planes,
            width: 43,
            height: 21,
            near: near,
            ilv: ilv,
            reconstructed: recon,
          );
          final frame = _image(
            jpeg,
            w: 43,
            h: 21,
            precision: 8,
            comps: 3,
            syntax: _near,
          ).decodeFrame(0);
          final rgb = frame.rgb!;
          for (var i = 0; i < 43 * 21; i++) {
            for (var c = 0; c < 3; c++) {
              expect(rgb[i * 3 + c], recon[c][i]);
              expect(
                (rgb[i * 3 + c] - planes[c][i]).abs(),
                lessThanOrEqualTo(near),
              );
            }
          }
        });
      }
    }

    test('16 bit with NEAR 5', () {
      final s = _samples(30, 30, 16);
      final recon = <List<int>>[];
      final jpeg = encodeJpegLs(
        [s],
        width: 30,
        height: 30,
        precision: 16,
        near: 5,
        reconstructed: recon,
      );
      expect(
        storedValues(
          _image(
            jpeg,
            w: 30,
            h: 30,
            precision: 16,
            syntax: _near,
          ).decodeFrame(0),
        ),
        recon[0],
      );
    });
  });

  group('JPEG-LS errors', () {
    final s = _samples(20, 10, 8);
    final jpeg = encodeJpegLs([s], width: 20, height: 10);

    DicomImage image(Uint8List data, {int w = 20, int h = 10, int comps = 1}) =>
        _image(data, w: w, h: h, precision: 8, comps: comps);

    test('size and component mismatches', () {
      expect(
        () => image(jpeg, w: 21).decodeFrame(0),
        throwsA(isA<DicomImageException>()),
      );
      expect(
        () => image(jpeg, comps: 3).decodeFrame(0),
        throwsA(isA<DicomImageException>()),
      );
    });

    test('truncated and garbage data', () {
      expect(
        () => image(jpeg.sublist(0, jpeg.length ~/ 2)).decodeFrame(0),
        throwsA(isA<DicomImageException>()),
      );
      expect(
        () => image(Uint8List.fromList([1, 2, 3, 4, 5])).decodeFrame(0),
        throwsA(isA<DicomImageException>()),
      );
      expect(
        () => image(Uint8List(0)).decodeFrame(0),
        throwsA(isA<Exception>()),
      );
    });

    test('a JPEG stream is refused', () {
      final bad = Uint8List.fromList([
        0xFF,
        0xD8,
        0xFF,
        0xC0,
        0,
        11,
        8,
        0,
        1,
        0,
        1,
        1,
        1,
        0x11,
        0,
        0xFF,
        0xD9,
      ]);
      expect(
        () => image(bad, w: 1, h: 1).decodeFrame(0),
        throwsA(isA<DicomImageException>()),
      );
    });

    test('corrupt streams only throw DicomImageException', () {
      final planes = [for (var c = 0; c < 3; c++) _samples(20, 10, 8, seed: c)];
      for (final ilv in [0, 1, 2]) {
        final base = encodeJpegLs(
          planes,
          width: 20,
          height: 10,
          ilv: ilv,
          near: ilv,
        );
        for (var i = 0; i < 300; i++) {
          final data = Uint8List.fromList(base);
          for (var k = 0; k < 1 + _random.nextInt(4); k++) {
            data[_random.nextInt(data.length)] = _random.nextInt(256);
          }
          final cut = _random.nextBool()
              ? data
              : data.sublist(0, _random.nextInt(data.length));
          try {
            image(cut, comps: 3).decodeFrame(0);
          } on DicomImageException {
            // expected
          }
        }
      }
    });
  });
}
