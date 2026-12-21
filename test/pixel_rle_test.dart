import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/rle_encoder.dart';

/// An RLE image whose frames are one fragment each.
DicomImage rleImage(
  List<Uint8List> frames, {
  int cols = 4,
  int rows = 3,
  int bitsAllocated = 8,
  int? bitsStored,
  int pixelRepresentation = 0,
  int samplesPerPixel = 1,
  String photometric = 'MONOCHROME2',
}) => encapsulatedImage(
  rleSyntax,
  encapsulatedPixelData(frames, Enc.explicitLe),
  cols: cols,
  rows: rows,
  bitsAllocated: bitsAllocated,
  bitsStored: bitsStored,
  pixelRepresentation: pixelRepresentation,
  samplesPerPixel: samplesPerPixel,
  photometric: photometric,
  frames: frames.length > 1 ? frames.length : null,
);

void main() {
  final random = Random(3);

  group('PackBits', () {
    test('literal runs, repeat runs and the no-op code', () {
      // 12 pixels: literal 3, repeat 5 x 7, no-op, literal 4.
      final segment = Uint8List.fromList([
        2, 10, 20, 30, //
        257 - 5, 7,
        128,
        3, 1, 2, 3, 4,
      ]);
      final image = rleImage([
        rleFromSegments([segment]),
      ]);
      expect(storedValues(image.decodeFrame(0)), [
        10,
        20,
        30,
        7,
        7,
        7,
        7,
        7,
        1,
        2,
        3,
        4,
      ]);
    });

    test('the longest literal (128) and repeat (128) runs', () {
      final literal = [for (var i = 0; i < 128; i++) i + 1];
      final image = rleImage(
        [
          rleFromSegments([
            Uint8List.fromList([127, ...literal, 129, 9]), // 128 + 128
          ]),
        ],
        cols: 16,
        rows: 16,
      );
      expect(storedValues(image.decodeFrame(0)), [
        ...literal,
        ...List.filled(128, 9),
      ]);
    });

    test('packBits and the decoder agree on random bytes', () {
      for (var round = 0; round < 20; round++) {
        final pixels = [
          for (var i = 0; i < 300; i++)
            random.nextInt(4) == 0 ? 7 : random.nextInt(256),
        ];
        final image = rleImage(
          [
            rleFrame([pixels], 1),
          ],
          cols: 30,
          rows: 10,
        );
        expect(storedValues(image.decodeFrame(0)), pixels);
      }
    });
  });

  group('RLE decoding', () {
    test('8 bit gray', () {
      final pixels = [for (var i = 0; i < 12; i++) i < 6 ? 200 : i * 3];
      final image = rleImage([
        rleFrame([pixels], 1),
      ]);
      expect(image.compression, DicomCompression.rle);
      expect(image.canDecode, isTrue);
      expect(storedValues(image.decodeFrame(0)), pixels);
    });

    test('16 bit gray: segments are most significant byte first', () {
      final pixels = [
        0, 1, 255, 256, 257, 4660, 32768, 65535, 1000, 1000, 1000, 1000, //
      ];
      final image = rleImage([
        rleFrame([pixels], 2),
      ], bitsAllocated: 16);
      expect(storedValues(image.decodeFrame(0)), pixels);
    });

    test('16 bit signed gray', () {
      final pixels = [-32768, -1, 0, 1, 32767, -2, 5, 5, 5, 5, -1000, 1000];
      final image = rleImage(
        [
          rleFrame([pixels], 2),
        ],
        bitsAllocated: 16,
        pixelRepresentation: 1,
      );
      expect(storedValues(image.decodeFrame(0)), pixels);
    });

    test('12 bits stored in 16: garbage high bits are masked', () {
      final pixels = [
        for (var i = 0; i < 12; i++) (random.nextInt(16) << 12) | i * 300,
      ];
      final image = rleImage(
        [
          rleFrame([pixels], 2),
        ],
        bitsAllocated: 16,
        bitsStored: 12,
      );
      expect(storedValues(image.decodeFrame(0)), [
        for (final v in pixels) v & 0xFFF,
      ]);
    });

    test('32 bit gray (four segments)', () {
      final pixels = [
        0, 1, 70000, 16777216, 2147483647, 123456789, 5, 5, 5, 5, 6, 7, //
      ];
      final image = rleImage([
        rleFrame([pixels], 4),
      ], bitsAllocated: 32);
      expect(storedValues(image.decodeFrame(0)), pixels);
    });

    test('8 bit RGB: one segment per color plane', () {
      final r = [for (var i = 0; i < 12; i++) i];
      final g = [for (var i = 0; i < 12; i++) 100 + i];
      final b = [for (var i = 0; i < 12; i++) 255 - i];
      final image = rleImage(
        [
          rleFrame([r, g, b], 1),
        ],
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.isColor, isTrue);
      final rgb = image.decodeFrame(0).rgb!;
      expect(rgb.length, 36);
      for (var i = 0; i < 12; i++) {
        expect(rgb.sublist(i * 3, i * 3 + 3), [r[i], g[i], b[i]]);
      }
    });

    test('16 bit RGB is reduced to 8 bits', () {
      final r = List.filled(12, 0xFFFF);
      final g = [for (var i = 0; i < 12; i++) i * 0x100];
      final b = List.filled(12, 0x0080);
      final image = rleImage(
        [
          rleFrame([r, g, b], 2),
        ],
        bitsAllocated: 16,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      final rgb = image.decodeFrame(0).rgb!;
      expect(rgb.sublist(0, 3), [255, 0, 0]);
      expect(rgb.sublist(3, 6), [255, 1, 0]);
    });

    test('YBR_FULL is converted to RGB', () {
      final image = rleImage(
        [
          rleFrame([
            List.filled(12, 76),
            List.filled(12, 85),
            List.filled(12, 255),
          ], 1),
        ],
        samplesPerPixel: 3,
        photometric: 'YBR_FULL',
      );
      expect(image.decodeFrame(0).rgb!.sublist(0, 3), [254, 0, 0]);
    });

    test('multi-frame gray: every frame is decoded on its own', () {
      final a = [for (var i = 0; i < 12; i++) i * 20];
      final b = [for (var i = 0; i < 12; i++) 255 - i * 20];
      final image = rleImage([
        rleFrame([a], 1),
        rleFrame([b], 1),
      ]);
      expect(image.frameCount, 2);
      expect(storedValues(image.decodeFrame(0)), a);
      expect(storedValues(image.decodeFrame(1)), b);
    });

    test('multi-frame 16 bit RGB', () {
      List<List<int>> planes(int base) => [
        for (var c = 0; c < 3; c++)
          [for (var i = 0; i < 12; i++) (base + c * 40 + i) << 8],
      ];
      final image = rleImage(
        [rleFrame(planes(10), 2), rleFrame(planes(100), 2)],
        bitsAllocated: 16,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.decodeFrame(1).rgb!.sublist(0, 6), [
        100,
        140,
        180,
        101,
        141,
        181,
      ]);
      expect(image.decodeFrame(0).rgb!.sublist(0, 3), [10, 50, 90]);
    });

    test(
      'the frame header counts segments, a trailing pad byte is ignored',
      () {
        final frame = rleFrame([List.filled(12, 3)], 1);
        final image = rleImage([
          Uint8List.fromList([...frame, 0, 0, 0, 0]),
        ]);
        expect(storedValues(image.decodeFrame(0)), List.filled(12, 3));
      },
    );

    test('renders through the image', () {
      final image = rleImage([
        rleFrame([
          [0, 50, 100, 150, 200, 250, 0, 50, 100, 150, 200, 250],
        ], 1),
      ]);
      final rgba = image.renderRgba(0, window: const DicomWindow(125, 250));
      expect(rgba.length, 12 * 4);
      expect(rgba[3], 255);
    });
  });

  group('corrupt RLE', () {
    void expectInvalid(DicomImage image, [Object? message]) {
      expect(
        () => image.decodeFrame(0),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            message == null
                ? isNotEmpty
                : (message is String ? contains(message) : message),
          ),
        ),
      );
    }

    final good = rleFrame([List.filled(12, 3)], 1);

    test('frame shorter than the header', () {
      expectInvalid(rleImage([Uint8List(20)]), 'header');
    });

    test('wrong segment count', () {
      expectInvalid(
        rleImage([
          rleFrame([List.filled(12, 3), List.filled(12, 4)], 1),
        ]),
        'segments',
      );
    });

    test('zero segments', () {
      expectInvalid(rleImage([Uint8List(64)]), 'segments');
    });

    test('segment offset beyond the frame', () {
      final bad = Uint8List.fromList(good);
      ByteData.sublistView(bad).setUint32(4, 5000, Endian.little);
      expectInvalid(rleImage([bad]), 'outside');
    });

    test('segment offset inside the header', () {
      final bad = Uint8List.fromList(good);
      ByteData.sublistView(bad).setUint32(4, 10, Endian.little);
      expectInvalid(rleImage([bad]), 'outside');
    });

    test('offsets that go backwards', () {
      final frame = rleFrame([
        List.filled(12, 1),
        List.filled(12, 2),
        List.filled(12, 3),
      ], 1);
      final bad = Uint8List.fromList(frame);
      final d = ByteData.sublistView(bad);
      final second = d.getUint32(8, Endian.little);
      d.setUint32(12, second - 2, Endian.little);
      expectInvalid(
        rleImage([bad], samplesPerPixel: 3, photometric: 'RGB'),
        'before',
      );
    });

    test('literal run longer than the segment', () {
      final frame = rleFromSegments([
        Uint8List.fromList([11, 1, 2, 3]),
      ]);
      expectInvalid(rleImage([frame]), 'truncated');
    });

    test('repeat run without its byte', () {
      final frame = rleFromSegments([
        Uint8List.fromList([8, 1, 2, 3, 4, 5, 6, 7, 8, 9, 250]),
      ]);
      expectInvalid(rleImage([frame]), isNotEmpty);
    });

    test('segment that ends before the image does', () {
      final frame = rleFromSegments([
        Uint8List.fromList([5, 1, 2, 3, 4, 5, 6, 128]),
      ]);
      expectInvalid(rleImage([frame]), 'ends early');
    });

    test('segment that makes more pixels than the image has', () {
      final frame = rleFromSegments([
        Uint8List.fromList([255 - 14, 1]), // 16 pixels
      ]);
      expectInvalid(rleImage([frame]), 'too much');
    });

    test('a frame above the size limit is refused', () {
      final image = rleImage([good], cols: 60000, rows: 60000);
      expectInvalid(image, 'too large');
    });

    test('image size far beyond what the data could produce', () {
      final image = rleImage([good], cols: 30000, rows: 30000);
      expectInvalid(image, 'too short');
    });

    test('a segment of only no-op codes does not loop forever', () {
      final frame = rleFromSegments([Uint8List.fromList(List.filled(40, 128))]);
      expectInvalid(rleImage([frame]), 'ends early');
    });

    test('random damage only ever gives DicomImageException', () {
      final frame = rleFrame([
        [for (var i = 0; i < 12; i++) i * 7],
      ], 1);
      for (var round = 0; round < 500; round++) {
        final bad = Uint8List.fromList(frame);
        for (var k = 0; k < 1 + random.nextInt(4); k++) {
          bad[random.nextInt(bad.length)] = random.nextInt(256);
        }
        final cut = random.nextBool() ? bad.length : random.nextInt(bad.length);
        final image = rleImage([Uint8List.sublistView(bad, 0, cut)]);
        try {
          image.decodeFrame(0);
        } on DicomImageException {
          // fine
        }
      }
    });
  });
}
