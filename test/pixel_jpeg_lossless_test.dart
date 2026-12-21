import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/jpeg_lossless_encoder.dart';

final _random = Random(11);

/// A smooth image with noise, so differences of many sizes occur.
List<int> testSamples(
  int width,
  int height,
  int components,
  int precision, {
  int pointTransform = 0,
}) {
  final max = (1 << precision) - 1;
  return [
    for (var y = 0; y < height; y++)
      for (var x = 0; x < width; x++)
        for (var c = 0; c < components; c++)
          ((((x * 37 + y * 91 + c * 500 + _random.nextInt(90)) & max) >>
                  pointTransform) <<
              pointTransform),
  ];
}

/// A lossless JPEG image of one frame split into [fragments] fragments.
DicomImage jpegImage(
  Uint8List jpeg, {
  required int cols,
  required int rows,
  int bitsAllocated = 16,
  int? bitsStored,
  int pixelRepresentation = 0,
  int samplesPerPixel = 1,
  String photometric = 'MONOCHROME2',
  String syntax = jpegLosslessSyntax,
  int fragments = 1,
}) {
  final size = (jpeg.length / fragments).ceil();
  final parts = [
    for (var i = 0; i < jpeg.length; i += size)
      jpeg.sublist(i, min(i + size, jpeg.length)),
  ];
  return encapsulatedImage(
    syntax,
    encapsulatedPixelData(parts, Enc.explicitLe),
    cols: cols,
    rows: rows,
    bitsAllocated: bitsAllocated,
    bitsStored: bitsStored,
    pixelRepresentation: pixelRepresentation,
    samplesPerPixel: samplesPerPixel,
    photometric: photometric,
  );
}

void main() {
  group('JPEG Lossless', () {
    for (final predictor in [1, 2, 3, 4, 5, 6, 7]) {
      test('selection value $predictor, 16 bit', () {
        final samples = testSamples(37, 23, 1, 16);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 37,
            height: 23,
            predictor: predictor,
          ),
          cols: 37,
          rows: 23,
        );
        expect(image.compression, DicomCompression.jpegLossless);
        expect(image.canDecode, isTrue);
        expect(storedValues(image.decodeFrame(0)), samples);
      });

      test('selection value $predictor, 12 bit stored in 16', () {
        final samples = testSamples(19, 17, 1, 12);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 19,
            height: 17,
            precision: 12,
            predictor: predictor,
          ),
          cols: 19,
          rows: 17,
          bitsStored: 12,
        );
        expect(storedValues(image.decodeFrame(0)), samples);
      });

      test('selection value $predictor, 8 bit RGB', () {
        final samples = testSamples(21, 11, 3, 8);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 21,
            height: 11,
            components: 3,
            precision: 8,
            predictor: predictor,
          ),
          cols: 21,
          rows: 11,
          bitsAllocated: 8,
          samplesPerPixel: 3,
          photometric: 'RGB',
        );
        expect(image.decodeFrame(0).rgb, samples);
      });
    }

    test('both lossless transfer syntaxes are recognised', () {
      final samples = testSamples(5, 5, 1, 16);
      final jpeg = encodeJpegLossless(samples, width: 5, height: 5);
      for (final syntax in [jpegLosslessSyntax, jpegLosslessSv1Syntax]) {
        final image = jpegImage(jpeg, cols: 5, rows: 5, syntax: syntax);
        expect(image.compression, DicomCompression.jpegLossless);
        expect(storedValues(image.decodeFrame(0)), samples);
      }
    });

    test('differences of 32768 (category 16) and the extremes', () {
      for (final lengths in [skewedLengths, flatLengths]) {
        final samples = [
          for (var i = 0; i < 16 * 9; i++) _random.nextBool() ? 0 : 65535,
          ...[0, 32768, 0, 32768, 65535, 0, 32767, 32768, 1, 65534, 0, 65535],
          ...[0, 0, 0, 0],
        ];
        expect(samples.length, 16 * 10);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 16,
            height: 10,
            codeLengths: lengths,
            predictor: 2,
          ),
          cols: 16,
          rows: 10,
        );
        expect(storedValues(image.decodeFrame(0)), samples);
      }
    });

    test('a 5 bit flat table and a skewed table decode the same', () {
      final samples = testSamples(15, 15, 1, 16);
      for (final lengths in [skewedLengths, flatLengths]) {
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 15,
            height: 15,
            predictor: 3,
            codeLengths: lengths,
          ),
          cols: 15,
          rows: 15,
        );
        expect(storedValues(image.decodeFrame(0)), samples);
      }
    });

    for (final pt in [1, 3, 8, 15]) {
      test('point transform $pt', () {
        final samples = testSamples(29, 13, 1, 16, pointTransform: pt);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 29,
            height: 13,
            predictor: 4,
            pointTransform: pt,
          ),
          cols: 29,
          rows: 13,
        );
        expect(storedValues(image.decodeFrame(0)), samples);
      });
    }

    test('point transform with 8 bit precision', () {
      final samples = testSamples(11, 7, 1, 8, pointTransform: 2);
      final image = jpegImage(
        encodeJpegLossless(
          samples,
          width: 11,
          height: 7,
          precision: 8,
          pointTransform: 2,
        ),
        cols: 11,
        rows: 7,
        bitsAllocated: 8,
      );
      expect(storedValues(image.decodeFrame(0)), samples);
    });

    for (final interval in [20, 40, 60]) {
      test('restart interval of ${interval ~/ 20} row(s)', () {
        final samples = testSamples(20, 12, 1, 12);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 20,
            height: 12,
            precision: 12,
            predictor: 6,
            restartInterval: interval,
          ),
          cols: 20,
          rows: 12,
          bitsStored: 12,
        );
        expect(storedValues(image.decodeFrame(0)), samples);
      });
    }

    test('more than eight restart intervals (marker numbers wrap)', () {
      final samples = testSamples(6, 40, 1, 16);
      final image = jpegImage(
        encodeJpegLossless(
          samples,
          width: 6,
          height: 40,
          predictor: 5,
          restartInterval: 6,
        ),
        cols: 6,
        rows: 40,
      );
      expect(storedValues(image.decodeFrame(0)), samples);
    });

    test('restart intervals with three components', () {
      final samples = testSamples(10, 12, 3, 8);
      final image = jpegImage(
        encodeJpegLossless(
          samples,
          width: 10,
          height: 12,
          components: 3,
          precision: 8,
          predictor: 7,
          restartInterval: 20,
        ),
        cols: 10,
        rows: 12,
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.decodeFrame(0).rgb, samples);
    });

    test('three components in separate scans', () {
      final samples = testSamples(13, 7, 3, 8);
      final image = jpegImage(
        encodeJpegLossless(
          samples,
          width: 13,
          height: 7,
          components: 3,
          precision: 8,
          predictor: 2,
          interleaved: false,
        ),
        cols: 13,
        rows: 7,
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.decodeFrame(0).rgb, samples);
    });

    test('precision 2 to 16', () {
      for (var precision = 2; precision <= 16; precision++) {
        final samples = testSamples(9, 8, 1, precision);
        final image = jpegImage(
          encodeJpegLossless(
            samples,
            width: 9,
            height: 8,
            precision: precision,
            predictor: 1 + precision % 7,
          ),
          cols: 9,
          rows: 8,
          bitsAllocated: precision <= 8 ? 8 : 16,
          bitsStored: precision,
        );
        expect(
          storedValues(image.decodeFrame(0)),
          samples,
          reason: '$precision',
        );
      }
    });

    test('signed 16 bit samples', () {
      final signed = [-32768, -1, 0, 1, 32767, -300, 300, -2];
      final samples = [for (final v in signed) v & 0xFFFF];
      final image = jpegImage(
        encodeJpegLossless(samples, width: 4, height: 2),
        cols: 4,
        rows: 2,
        pixelRepresentation: 1,
      );
      expect(storedValues(image.decodeFrame(0)), signed);
    });

    test('signed 12 bit samples with garbage above the stored bits', () {
      final signed = [-2048, -1, 0, 2047, 100, -100, 5, -5];
      final samples = [
        for (final v in signed) ((_random.nextInt(16)) << 12) | (v & 0xFFF),
      ];
      final image = jpegImage(
        encodeJpegLossless(samples, width: 4, height: 2),
        cols: 4,
        rows: 2,
        bitsStored: 12,
        pixelRepresentation: 1,
      );
      expect(storedValues(image.decodeFrame(0)), signed);
    });

    test('YBR_FULL color is converted to RGB', () {
      final samples = [76, 85, 255, 150, 44, 21, 128, 128, 128, 0, 0, 0];
      final image = jpegImage(
        encodeJpegLossless(
          samples,
          width: 2,
          height: 2,
          components: 3,
          precision: 8,
        ),
        cols: 2,
        rows: 2,
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL',
      );
      expect(image.decodeFrame(0).rgb, [
        ...ybrToRgb(76, 85, 255),
        ...ybrToRgb(150, 44, 21),
        ...ybrToRgb(128, 128, 128),
        ...ybrToRgb(0, 0, 0),
      ]);
    });

    test('the codestream split over several fragments is joined', () {
      final samples = testSamples(30, 20, 1, 16);
      final jpeg = encodeJpegLossless(samples, width: 30, height: 20);
      for (final fragments in [1, 2, 3, 7]) {
        final image = jpegImage(jpeg, cols: 30, rows: 20, fragments: fragments);
        expect(storedValues(image.decodeFrame(0)), samples);
        expect(image.encodedFrame(0), jpeg);
      }
    });

    test('APPn, COM and fill bytes between segments are skipped', () {
      final samples = testSamples(8, 4, 1, 16);
      final jpeg = encodeJpegLossless(samples, width: 8, height: 4);
      final padded = Uint8List.fromList([
        ...jpeg.sublist(0, 2),
        0xFF, 0xE0, 0, 6, 1, 2, 3, 4, // APP0
        0xFF, 0xFE, 0, 5, 65, 66, 67, // COM
        0xFF, 0xFF, 0xFF, // fill bytes
        ...jpeg.sublist(2),
        0, 0, // padding after EOI
      ]);
      final image = jpegImage(padded, cols: 8, rows: 4);
      expect(storedValues(image.decodeFrame(0)), samples);
    });

    test('a stream without EOI still decodes when the scan is complete', () {
      final samples = testSamples(8, 4, 1, 16);
      final jpeg = encodeJpegLossless(samples, width: 8, height: 4);
      final image = jpegImage(
        jpeg.sublist(0, jpeg.length - 2),
        cols: 8,
        rows: 4,
      );
      expect(storedValues(image.decodeFrame(0)), samples);
    });

    test('two frames, each its own codestream', () {
      final a = testSamples(7, 5, 1, 16);
      final b = testSamples(7, 5, 1, 16);
      final image = encapsulatedImage(
        jpegLosslessSyntax,
        encapsulatedPixelData([
          encodeJpegLossless(a, width: 7, height: 5),
          encodeJpegLossless(b, width: 7, height: 5, predictor: 4),
        ], Enc.explicitLe),
        cols: 7,
        rows: 5,
        frames: 2,
      );
      expect(storedValues(image.decodeFrame(0)), a);
      expect(storedValues(image.decodeFrame(1)), b);
    });

    test('renders', () {
      final samples = testSamples(16, 16, 1, 16);
      final image = jpegImage(
        encodeJpegLossless(samples, width: 16, height: 16),
        cols: 16,
        rows: 16,
      );
      final rgba = image.renderRgba(0);
      expect(rgba.length, 16 * 16 * 4);
    });
  });

  group('corrupt JPEG Lossless', () {
    final samples = testSamples(12, 10, 1, 16);
    final good = encodeJpegLossless(samples, width: 12, height: 10);

    void expectInvalid(Uint8List jpeg, {String? message, int cols = 12}) {
      final image = jpegImage(jpeg, cols: cols, rows: 10);
      expect(
        () => image.decodeFrame(0),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            message == null ? isNotEmpty : contains(message),
          ),
        ),
      );
    }

    test('no SOI', () {
      expectInvalid(Uint8List.fromList([1, 2, 3, 4, 5, 6]), message: 'SOI');
    });

    test('too short', () {
      expectInvalid(Uint8List.fromList([0xFF, 0xD8]), message: 'SOI');
    });

    test('only SOI and EOI', () {
      expectInvalid(
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        message: 'no complete',
      );
    });

    test('truncated in the middle of the entropy-coded data', () {
      expectInvalid(Uint8List.sublistView(good, 0, good.length ~/ 2));
    });

    test('truncated in a header', () {
      expectInvalid(Uint8List.sublistView(good, 0, 12));
    });

    test('baseline JPEG is not lossless', () {
      final bad = Uint8List.fromList(good);
      final sof = bad.indexOf(0xC3, 2); // the SOF3 marker code
      bad[sof] = 0xC0;
      expectInvalid(bad, message: 'SOF0');
    });

    test('arithmetic coded lossless JPEG is refused', () {
      final bad = Uint8List.fromList(good);
      bad[bad.indexOf(0xC3, 2)] = 0xCB;
      expectInvalid(bad, message: 'SOF11');
    });

    test('image size differs from the dataset', () {
      expectInvalid(good, cols: 13, message: 'dataset says');
    });

    test('component count differs from the dataset', () {
      final rgb = encodeJpegLossless(
        testSamples(12, 10, 3, 8),
        width: 12,
        height: 10,
        components: 3,
        precision: 8,
      );
      expectInvalid(rgb, message: 'components');
    });

    test('precision above Bits Allocated', () {
      final image = jpegImage(good, cols: 12, rows: 10, bitsAllocated: 8);
      expect(() => image.decodeFrame(0), throwsA(isA<DicomImageException>()));
    });

    test('scan without a Huffman table', () {
      final bad = Uint8List.fromList(good);
      final dht = _findMarker(bad, 0xC4);
      bad[dht + 1] = 0xFE; // turn the DHT into a comment
      expectInvalid(bad, message: 'missing table');
    });

    test('predictor 0 is not valid', () {
      final bad = Uint8List.fromList(good);
      final sos = _findMarker(bad, 0xDA);
      bad[sos + 2 + 2 + 1 + 2] = 0;
      expectInvalid(bad, message: 'predictor');
    });

    test('a bad restart marker', () {
      final jpeg = encodeJpegLossless(
        samples,
        width: 12,
        height: 10,
        restartInterval: 12,
      );
      final bad = Uint8List.fromList(jpeg);
      final rst = _findMarker(bad, 0xD0, from: 30);
      bad[rst + 1] = 0xD5;
      expectInvalid(bad, message: 'restart');
    });

    test('a missing restart marker', () {
      final jpeg = encodeJpegLossless(
        samples,
        width: 12,
        height: 10,
        restartInterval: 12,
      );
      final bad = Uint8List.fromList(jpeg);
      final rst = _findMarker(bad, 0xD0, from: 30);
      bad[rst] = 0;
      bad[rst + 1] = 0;
      expectInvalid(bad);
    });

    test('a Huffman table with too many codes', () {
      final bad = Uint8List.fromList(good);
      final dht = _findMarker(bad, 0xC4);
      // 200 codes of length 1.
      bad[dht + 2 + 2 + 1] = 200;
      expectInvalid(bad);
    });

    test(
      'an absurd image size with little data is refused before allocating',
      () {
        final bad = Uint8List.fromList(good);
        final sof = _findMarker(bad, 0xC3);
        // Height and width 65535.
        bad.setRange(sof + 5, sof + 9, [0xFF, 0xFF, 0xFF, 0xFF]);
        final image = jpegImage(bad, cols: 12, rows: 10);
        expect(
          () => image.decodeFrame(0),
          throwsA(
            isA<DicomImageException>().having(
              (e) => e.message,
              'message',
              contains('too short'),
            ),
          ),
        );
      },
    );

    test('random damage and truncation only give DicomImageException', () {
      final base = encodeJpegLossless(
        testSamples(12, 10, 3, 8),
        width: 12,
        height: 10,
        components: 3,
        precision: 8,
        predictor: 5,
        restartInterval: 12,
      );
      for (var round = 0; round < 800; round++) {
        final bad = Uint8List.fromList(base);
        for (var k = 0; k < 1 + _random.nextInt(5); k++) {
          bad[_random.nextInt(bad.length)] = _random.nextInt(256);
        }
        final cut = _random.nextInt(4) == 0
            ? _random.nextInt(bad.length)
            : bad.length;
        final image = jpegImage(
          Uint8List.sublistView(bad, 0, cut),
          cols: 12,
          rows: 10,
          bitsAllocated: 8,
          samplesPerPixel: 3,
          photometric: 'RGB',
        );
        try {
          image.decodeFrame(0);
        } on DicomImageException {
          // expected for most inputs
        }
      }
    });
  });
}

/// Index of the 0xFF of the first marker with code [code] at or after [from].
int _findMarker(Uint8List d, int code, {int from = 0}) {
  for (var i = from; i + 1 < d.length; i++) {
    if (d[i] == 0xFF && d[i + 1] == code) return i;
  }
  throw StateError('marker not found');
}
