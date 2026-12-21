import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

// The fixtures are 61 x 47 images with these patterns (see test/data/jpeg2000/README.md).
const width = 61;
const height = 47;

int texture(int x, int y, int c, int bits) =>
    ((x * 5 + y * 3 + c * 40) ^ ((x * y) >> 3 & 15)) & ((1 << bits) - 1);

int smooth(int x, int y, int c) => x * 2 + y + c * 20;

Uint8List data(String name) =>
    File('test/data/jpeg2000/$name').readAsBytesSync();

/// Expected interleaved samples as little endian bytes.
Uint8List expected(
  int components,
  int bytes,
  int Function(int x, int y, int c) sample,
) {
  final out = Uint8List(width * height * components * bytes);
  var o = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      for (var c = 0; c < components; c++) {
        final v = sample(x, y, c);
        out[o++] = v & 0xFF;
        if (bytes == 2) out[o++] = (v >> 8) & 0xFF;
      }
    }
  }
  return out;
}

DicomPixelInfo info({
  int spp = 1,
  int allocated = 8,
  int stored = 8,
  bool signed = false,
  String pi = 'MONOCHROME2',
  String ts = '1.2.840.10008.1.2.4.90',
  int rows = height,
  int columns = width,
}) => DicomPixelInfo(
  rows: rows,
  columns: columns,
  samplesPerPixel: spp,
  bitsAllocated: allocated,
  bitsStored: stored,
  highBit: stored - 1,
  isSigned: signed,
  photometricInterpretation: pi,
  transferSyntaxUid: ts,
);

void main() {
  test('reports the OpenJPEG version and platform support', () {
    expect(openJpegVersion, '2.5.4');
    expect(isJpeg2000Supported, isTrue);
  });

  group('decodeJpeg2000 lossless', () {
    test('8 bit gray', () {
      final r = decodeJpeg2000(data('gray8_lossless.j2k'));
      expect([r.width, r.height, r.components, r.precision], [61, 47, 1, 8]);
      expect(r.isSigned, isFalse);
      expect(r.bytesPerSample, 1);
      expect(r.pixels, expected(1, 1, (x, y, c) => texture(x, y, c, 8)));
    });

    test('12 bit gray in 16 bit little endian samples', () {
      final r = decodeJpeg2000(data('gray12_lossless.j2k'));
      expect(r.precision, 12);
      expect(r.bytesPerSample, 2);
      expect(r.pixels, expected(1, 2, (x, y, c) => texture(x, y, c, 12)));
    });

    test('12 bit signed gray is two\'s complement', () {
      final r = decodeJpeg2000(data('gray12s_lossless.j2k'));
      expect(r.isSigned, isTrue);
      expect(
        r.pixels,
        expected(1, 2, (x, y, c) => (texture(x, y, c, 12) - 2048) & 0xFFFF),
      );
      final words = r.pixels.buffer.asInt16List(
        r.pixels.offsetInBytes,
        61 * 47,
      );
      expect(words.any((v) => v < 0), isTrue);
    });

    test('RGB with the reversible color transform', () {
      final r = decodeJpeg2000(data('rgb8_rct.j2k'));
      expect(r.components, 3);
      expect(r.colorTransform, isTrue);
      expect(r.pixels, expected(3, 1, (x, y, c) => texture(x, y, c, 8)));
    });

    test('RGB without a color transform', () {
      final r = decodeJpeg2000(data('rgb8_nomct.j2k'));
      expect(r.colorTransform, isFalse);
      expect(r.pixels, expected(3, 1, (x, y, c) => texture(x, y, c, 8)));
    });

    test('JP2 file', () {
      final r = decodeJpeg2000(data('gray8_lossless.jp2'));
      expect(r.pixels, expected(1, 1, (x, y, c) => texture(x, y, c, 8)));
    });

    test('High-Throughput JPEG 2000', () {
      expect(
        decodeJpeg2000(data('ht_gray8_lossless.j2c')).pixels,
        expected(1, 1, (x, y, c) => texture(x, y, c, 8)),
      );
      final g12 = decodeJpeg2000(data('ht_gray12_lossless.j2c'));
      expect(g12.pixels, expected(1, 2, (x, y, c) => texture(x, y, c, 12)));
      final rgb = decodeJpeg2000(data('ht_rgb8_lossless.j2c'));
      expect(rgb.components, 3);
      expect(rgb.pixels, expected(3, 1, (x, y, c) => texture(x, y, c, 8)));
    });

    test('threads give the same pixels', () {
      final bytes = data('rgb8_rct.j2k');
      expect(
        decodeJpeg2000(bytes, threads: 4).pixels,
        decodeJpeg2000(bytes).pixels,
      );
    });

    test('isSigned reinterprets samples as two\'s complement', () {
      final bytes = data('gray12_lossless.j2k');
      final r = decodeJpeg2000(bytes, isSigned: true);
      expect(r.isSigned, isTrue);
      expect(
        r.pixels,
        expected(1, 2, (x, y, c) {
          final v = texture(x, y, c, 12);
          return (v >= 2048 ? v - 4096 : v) & 0xFFFF;
        }),
      );
      final back = decodeJpeg2000(
        data('gray12s_lossless.j2k'),
        isSigned: false,
      );
      expect(back.isSigned, isFalse);
      expect(
        back.pixels,
        expected(1, 2, (x, y, c) => (texture(x, y, c, 12) - 2048) & 0xFFF),
      );
    });
  });

  test('lossy stays close to the source', () {
    final r = decodeJpeg2000(data('rgb8_ict_lossy.j2k'));
    expect(r.colorTransform, isTrue);
    final want = expected(3, 1, smooth);
    var worst = 0;
    for (var i = 0; i < want.length; i++) {
      worst = max(worst, (r.pixels[i] - want[i]).abs());
    }
    expect(worst, lessThan(12));
  });

  group('invalid input', () {
    test('empty and unknown data', () {
      expect(
        () => decodeJpeg2000(Uint8List(0)),
        throwsA(isA<Jpeg2000Exception>()),
      );
      expect(
        () => decodeJpeg2000(Uint8List.fromList([1, 2, 3, 4, 5, 6])),
        throwsA(isA<Jpeg2000Exception>()),
      );
    });

    test('every truncation either decodes or throws, never crashes', () {
      final bytes = data('rgb8_rct.j2k');
      for (var n = 1; n < bytes.length; n += 37) {
        try {
          decodeJpeg2000(Uint8List.sublistView(bytes, 0, n));
        } on Jpeg2000Exception {
          // expected
        }
      }
    });

    test('random corruption never crashes', () {
      final random = Random(7);
      for (final name in [
        'gray8_lossless.j2k',
        'rgb8_rct.j2k',
        'gray12s_lossless.j2k',
        'rgb8_ict_lossy.j2k',
        'ht_gray12_lossless.j2c',
        'gray8_lossless.jp2',
      ]) {
        final original = data(name);
        for (var i = 0; i < 150; i++) {
          final copy = Uint8List.fromList(original);
          for (var k = 0; k < 1 + random.nextInt(6); k++) {
            copy[random.nextInt(copy.length)] = random.nextInt(256);
          }
          try {
            decodeJpeg2000(copy);
          } on Jpeg2000Exception {
            // expected for most
          }
        }
      }
    });
  });

  group('DicomJpeg2000Decoder', () {
    const decoder = DicomJpeg2000Decoder();

    test('canDecode follows the transfer syntax', () {
      for (final suffix in ['90', '91', '92', '93', '201', '202', '203']) {
        expect(
          decoder.canDecode(info(ts: '1.2.840.10008.1.2.4.$suffix')),
          isTrue,
          reason: suffix,
        );
      }
      for (final ts in [
        '1.2.840.10008.1.2.1',
        '1.2.840.10008.1.2.4.50',
        '1.2.840.10008.1.2.4.70',
        '1.2.840.10008.1.2.4.80',
        '1.2.840.10008.1.2.5',
      ]) {
        expect(decoder.canDecode(info(ts: ts)), isFalse, reason: ts);
      }
      expect(decoder.name, 'OpenJPEG');
    });

    test('RGB result for YBR_RCT, RGB and codestream transforms', () {
      final rct = decoder.decode(
        info(spp: 3, pi: 'YBR_RCT'),
        data('rgb8_rct.j2k'),
      );
      expect(rct.photometricInterpretation, 'RGB');
      expect(rct.samplesPerPixel, 3);
      expect(rct.bitsAllocated, 8);
      final rgb = decoder.decode(
        info(spp: 3, pi: 'RGB'),
        data('rgb8_nomct.j2k'),
      );
      expect(rgb.photometricInterpretation, 'RGB');
      // YBR_FULL data that the codestream did not transform stays YBR_FULL.
      final ybr = decoder.decode(
        info(spp: 3, pi: 'YBR_FULL'),
        data('rgb8_nomct.j2k'),
      );
      expect(ybr.photometricInterpretation, isNull);
      final gray = decoder.decode(info(), data('gray8_lossless.j2k'));
      expect(gray.photometricInterpretation, isNull);
    });

    test('follows the dataset signedness and the codestream bit depth', () {
      final out = decoder.decode(
        info(allocated: 16, stored: 12, signed: true),
        data('gray12_lossless.j2k'),
      );
      expect(out.isSigned, isTrue);
      expect(out.bitsAllocated, 16);
      // 8 bit samples in a dataset that allocates 16 bits.
      final narrow = decoder.decode(
        info(allocated: 16, stored: 8),
        data('gray8_lossless.j2k'),
      );
      expect(narrow.bitsAllocated, 8);
    });

    test('rejects frames that do not match the dataset', () {
      expect(
        () => decoder.decode(info(rows: 10), data('gray8_lossless.j2k')),
        throwsA(isA<DicomImageException>()),
      );
      expect(
        () => decoder.decode(info(spp: 3), data('gray8_lossless.j2k')),
        throwsA(isA<DicomImageException>()),
      );
      expect(
        () => decoder.decode(info(), Uint8List.fromList([0, 1, 2, 3])),
        throwsA(isA<DicomImageException>()),
      );
    });

    test('is built in: decodes with no registration and no decoders', () {
      // Runs in its own test isolate state before any registration below.
      final image = DicomImage.parse(data('dicom_gray12.dcm'));
      expect(image.canDecode, isTrue);
      expect(image.pixelInfo.canDecode, isTrue);
      expect(
        image.decodeFrame(0).valueAt(5, 7),
        texture(5, 7, 0, 12).toDouble(),
      );
      expect(image.renderRgba(0), hasLength(width * height * 4));
    });

    test('register is idempotent and used without decoders argument', () {
      DicomTagsCodecs.register();
      DicomTagsCodecs.register();
      expect(
        DicomFrameDecoder.registered.whereType<DicomJpeg2000Decoder>(),
        hasLength(1),
      );
      final image = DicomImage.parse(data('dicom_gray12.dcm'));
      expect(image.canDecodeWith(null), isTrue);
      expect(
        image.decodeFrame(0).valueAt(5, 7),
        texture(5, 7, 0, 12).toDouble(),
      );
    });

    test('decodes whole DICOM files through DicomImage', () {
      const decoders = [DicomJpeg2000Decoder()];
      final gray = DicomImage.parse(data('dicom_gray12.dcm'));
      final frame = gray.decodeFrame(0, decoders: decoders);
      for (var y = 0; y < height; y += 5) {
        for (var x = 0; x < width; x += 3) {
          expect(frame.valueAt(x, y), texture(x, y, 0, 12).toDouble());
        }
      }
      final rgba = DicomImage.parse(
        data('dicom_rgb8_rct.dcm'),
      ).renderRgba(0, decoders: decoders);
      expect(rgba.length, width * height * 4);
      for (var y = 0; y < height; y += 4) {
        for (var x = 0; x < width; x += 3) {
          final o = (y * width + x) * 4;
          expect(
            [rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3]],
            [
              texture(x, y, 0, 8),
              texture(x, y, 1, 8),
              texture(x, y, 2, 8),
              255,
            ],
          );
        }
      }
      final ht = DicomImage.parse(
        data('dicom_ht_gray8.dcm'),
      ).decodeFrame(0, decoders: decoders);
      expect(ht.valueAt(10, 20), texture(10, 20, 0, 8).toDouble());
    });

    test('works in another isolate', () async {
      final bytes = data('rgb8_rct.j2k');
      final pixels = await Isolate.run(() {
        const d = DicomJpeg2000Decoder();
        return d.decode(info(spp: 3, pi: 'YBR_RCT'), bytes).pixels;
      });
      expect(pixels, expected(3, 1, (x, y, c) => texture(x, y, c, 8)));
    });
  });
}
