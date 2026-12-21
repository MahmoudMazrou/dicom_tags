import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';

void main() {
  group('native gray', () {
    test('8 bit unsigned', () {
      final image = nativeImage([0, 1, 127, 255], bitsAllocated: 8, vr: 'OB');
      expect(image.bitsAllocated, 8);
      expect(image.canDecode, isTrue);
      final frame = image.decodeFrame(0);
      expect(frame.isColor, isFalse);
      expect(frame.width, 2);
      expect(frame.height, 2);
      expect(storedValues(frame), [0, 1, 127, 255]);
    });

    test('8 bit signed', () {
      final image = nativeImage(
        [0x80, 0xFF, 0x00, 0x7F],
        bitsAllocated: 8,
        pixelRepresentation: 1,
        vr: 'OB',
      );
      expect(image.isSigned, isTrue);
      expect(storedValues(image.decodeFrame(0)), [-128, -1, 0, 127]);
    });

    for (final enc in [Enc.implicitLe, Enc.explicitLe, Enc.explicitBe]) {
      final name = !enc.explicit
          ? 'implicit LE'
          : (enc.little ? 'explicit LE' : 'explicit BE');
      test('16 bit unsigned, $name', () {
        final image = nativeImage([0, 1, 256, 65535], enc: enc);
        expect(storedValues(image.decodeFrame(0)), [0, 1, 256, 65535]);
      });
      test('16 bit signed, $name', () {
        final image = nativeImage(
          [-32768, -1, 0, 32767],
          enc: enc,
          pixelRepresentation: 1,
        );
        expect(storedValues(image.decodeFrame(0)), [-32768, -1, 0, 32767]);
      });
      test('32 bit signed, $name', () {
        final image = nativeImage(
          [-2147483648, -1, 0, 2147483647],
          enc: enc,
          bitsAllocated: 32,
          pixelRepresentation: 1,
        );
        expect(storedValues(image.decodeFrame(0)), [
          -2147483648,
          -1,
          0,
          2147483647,
        ]);
      });
    }

    test(
      '32 bit unsigned: values up to 2^31 - 1 are exact, larger saturate',
      () {
        final image = nativeImage([
          0,
          70000,
          2147483647,
          4294967295,
        ], bitsAllocated: 32);
        expect(storedValues(image.decodeFrame(0)), [
          0,
          70000,
          2147483647,
          2147483647,
        ]);
      },
    );

    test('32 bit with 24 bits stored masks and sign extends', () {
      final image = nativeImage(
        [0xAB800000, 0xAB7FFFFF, 0x00000001, 0xFFFFFFFF],
        bitsAllocated: 32,
        bitsStored: 24,
        pixelRepresentation: 1,
      );
      expect(storedValues(image.decodeFrame(0)), [-8388608, 8388607, 1, -1]);
    });

    test(
      '12 bits stored in 16: garbage in the unused high bits is ignored',
      () {
        final image = nativeImage([
          0xF000 | 0,
          0xA000 | 1,
          0x5000 | 2047,
          0xFFFF,
        ], bitsStored: 12);
        expect(image.bitsStored, 12);
        expect(image.highBit, 11);
        expect(storedValues(image.decodeFrame(0)), [0, 1, 2047, 4095]);
      },
    );

    test('12 bits stored, signed: sign extension ignores garbage', () {
      // -2048, -1, 0, 2047 in 12 bits, with other bits set around them.
      final image = nativeImage(
        [0x3000 | 0x800, 0xF000 | 0xFFF, 0xA000, 0x5000 | 0x7FF],
        bitsStored: 12,
        pixelRepresentation: 1,
      );
      expect(storedValues(image.decodeFrame(0)), [-2048, -1, 0, 2047]);
    });

    test('8 bits stored in 8 allocated, signed', () {
      final image = nativeImage(
        [0x80, 0x01],
        bitsAllocated: 8,
        cols: 2,
        rows: 1,
        pixelRepresentation: 1,
        vr: 'OB',
      );
      expect(storedValues(image.decodeFrame(0)), [-128, 1]);
    });

    test('high bit above bits stored shifts the value down', () {
      // 10 bits stored in bits 2..11.
      final image = nativeImage(
        [(1023 << 2) | 3, (5 << 2) | 1, 0xF003, 0x0FFC],
        bitsStored: 10,
        highBit: 11,
      );
      expect(storedValues(image.decodeFrame(0)), [1023, 5, 0, 1023]);
    });

    test('big endian with masking', () {
      final image = nativeImage(
        [0xF000 | 5, 0x0800 | 0x7FF, 0xFFFF, 0],
        enc: Enc.explicitBe,
        bitsStored: 12,
        pixelRepresentation: 1,
      );
      expect(storedValues(image.decodeFrame(0)), [5, -1, -1, 0]);
    });

    test('rescale, windows, VOI function and padding attributes', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        slope: '2',
        intercept: '-1024',
        windowCenter: '40\\300',
        windowWidth: '400\\1500',
        explanation: 'Soft\\Lung',
        voiFunction: 'SIGMOID',
        padding: 3,
      );
      expect(image.rescaleSlope, 2);
      expect(image.rescaleIntercept, -1024);
      expect(image.windows, [
        const DicomWindow(40, 400, name: 'Soft'),
        const DicomWindow(300, 1500, name: 'Lung'),
      ]);
      expect(image.voiFunction, DicomVoiFunction.sigmoid);
      final frame = image.decodeFrame(0);
      expect(frame.rescaleSlope, 2);
      expect(frame.rescaleIntercept, -1024);
      expect(frame.voiFunction, DicomVoiFunction.sigmoid);
      expect(frame.paddingValue, 3);
    });

    test('defaults: slope 1, intercept 0, no windows, linear', () {
      final image = nativeImage([0, 1, 2, 3]);
      expect(image.rescaleSlope, 1);
      expect(image.rescaleIntercept, 0);
      expect(image.windows, isEmpty);
      expect(image.voiFunction, DicomVoiFunction.linear);
      expect(image.decodeFrame(0).paddingValue, isNull);
    });

    test('windows without explanations have no names', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        windowCenter: '40',
        windowWidth: '400',
      );
      expect(image.windows, [const DicomWindow(40, 400)]);
    });

    test('padding value is mapped like the stored values (signed, masked)', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsStored: 12,
        pixelRepresentation: 1,
        padding: -2000,
      );
      expect(image.decodeFrame(0).paddingValue, -2000);
    });

    test('MONOCHROME1 is flagged and keeps stored values', () {
      final image = nativeImage([0, 100, 200, 255], photometric: 'MONOCHROME1');
      final frame = image.decodeFrame(0);
      expect(frame.isMonochrome1, isTrue);
      expect(storedValues(frame), [0, 100, 200, 255]);
      expect(image.isColor, isFalse);
    });

    test('multi-frame: every frame is read and sliced separately', () {
      final image = nativeImage([
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
        11,
        12,
      ], frames: 3);
      expect(image.frameCount, 3);
      expect(storedValues(image.decodeFrame(0)), [1, 2, 3, 4]);
      expect(storedValues(image.decodeFrame(1)), [5, 6, 7, 8]);
      expect(storedValues(image.decodeFrame(2)), [9, 10, 11, 12]);
      expect(image.encodedFrame(1), packSamples([5, 6, 7, 8], 2));
    });

    test('multi-frame 8 bit, 3x1 frames (frames are not word aligned)', () {
      final image = nativeImage(
        [1, 2, 3, 4, 5, 6, 7, 8, 9],
        bitsAllocated: 8,
        cols: 3,
        rows: 1,
        frames: 3,
        vr: 'OB',
      );
      expect(storedValues(image.decodeFrame(1)), [4, 5, 6]);
      expect(storedValues(image.decodeFrame(2)), [7, 8, 9]);
    });

    test('pixel data longer than the frames is accepted', () {
      final image = nativeImage([1, 2, 3, 4, 99, 99], frames: 1);
      expect(storedValues(image.decodeFrame(0)), [1, 2, 3, 4]);
    });

    test('a raw big endian dataset without file meta information', () {
      const enc = Enc.explicitBe;
      final bytes = concat([
        imageElements(enc, bitsAllocated: 16, bitsStored: 16),
        nativePixelData(packSamples([1, 258, 3, 65535], 2, little: false), enc),
      ]);
      final image = DicomImage.parse(bytes);
      expect(image.transferSyntaxUid, implicitLeSyntax);
      expect(storedValues(image.decodeFrame(0)), [1, 258, 3, 65535]);
    });

    test('a raw implicit little endian dataset', () {
      const enc = Enc.implicitLe;
      final bytes = concat([
        imageElements(enc),
        nativePixelData(packSamples([1, 258, 3, 65535], 2), enc),
      ]);
      expect(storedValues(DicomImage.parse(bytes).decodeFrame(0)), [
        1,
        258,
        3,
        65535,
      ]);
    });
  });

  group('native color', () {
    test('RGB interleaved', () {
      final image = nativeImage(
        [255, 0, 0, 0, 255, 0, 0, 0, 255, 10, 20, 30],
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
        planar: 0,
        vr: 'OB',
      );
      expect(image.isColor, isTrue);
      final frame = image.decodeFrame(0);
      expect(frame.isColor, isTrue);
      expect(frame.values, isNull);
      expect(frame.rgb, [255, 0, 0, 0, 255, 0, 0, 0, 255, 10, 20, 30]);
    });

    test('RGB without Planar Configuration is interleaved', () {
      final image = nativeImage(
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
        vr: 'OB',
      );
      expect(image.planarConfiguration, 0);
      expect(image.decodeFrame(0).rgb, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
    });

    test('RGB planar', () {
      final image = nativeImage(
        [
          1, 2, 3, 4, // red plane
          5, 6, 7, 8, // green plane
          9, 10, 11, 12, // blue plane
        ],
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
        planar: 1,
        vr: 'OB',
      );
      expect(image.planarConfiguration, 1);
      expect(image.decodeFrame(0).rgb, [1, 5, 9, 2, 6, 10, 3, 7, 11, 4, 8, 12]);
    });

    test('RGB planar, two frames', () {
      final image = nativeImage(
        [
          ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
          ...[21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32],
        ],
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
        planar: 1,
        frames: 2,
        vr: 'OB',
      );
      expect(image.decodeFrame(1).rgb, [
        21,
        25,
        29,
        22,
        26,
        30,
        23,
        27,
        31,
        24,
        28,
        32,
      ]);
    });

    test('RGB in a big endian dataset (OB) is not swapped', () {
      final image = nativeImage(
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
        enc: Enc.explicitBe,
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
        vr: 'OB',
      );
      expect(image.decodeFrame(0).rgb, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
    });

    test(
      '8 bit data in an OW element of a big endian dataset is word swapped',
      () {
        final image = nativeImage(
          [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
          enc: Enc.explicitBe,
          bitsAllocated: 8,
          samplesPerPixel: 3,
          photometric: 'RGB',
          swapPixelPairs: true,
        );
        expect(image.decodeFrame(0).rgb, [
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          9,
          10,
          11,
          12,
        ]);
        expect(image.encodedFrame(0), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
      },
    );

    test('8 bit gray in an OW element of a big endian dataset', () {
      final image = nativeImage(
        [10, 20, 30, 40],
        enc: Enc.explicitBe,
        bitsAllocated: 8,
        swapPixelPairs: true,
      );
      expect(storedValues(image.decodeFrame(0)), [10, 20, 30, 40]);
    });

    test('YBR_FULL converts to RGB', () {
      final samples = [
        128, 128, 128, // gray
        76, 85, 255, // red
        150, 44, 21, // green
        0, 0, 0, // extremes are clamped
      ];
      final image = nativeImage(
        samples,
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL',
        planar: 0,
        vr: 'OB',
      );
      expect(image.photometricInterpretation, 'YBR_FULL');
      expect(image.isColor, isTrue);
      expect(image.decodeFrame(0).rgb, [
        128, 128, 128, //
        254, 0, 0,
        0, 255, 1,
        ...ybrToRgb(0, 0, 0),
      ]);
      expect(ybrToRgb(0, 0, 0), [0, 135, 0]);
    });

    test('YBR_FULL planar', () {
      final image = nativeImage(
        [
          ...[128, 76, 150, 255], // Y
          ...[128, 85, 44, 0], // Cb
          ...[128, 255, 21, 255], // Cr
        ],
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL',
        planar: 1,
        vr: 'OB',
      );
      expect(image.decodeFrame(0).rgb, [
        128, 128, 128, //
        254, 0, 0,
        0, 255, 1,
        ...ybrToRgb(255, 0, 255),
      ]);
    });

    test('YBR_FULL_422: Y1 Y2 Cb Cr for every two pixels', () {
      // 4 x 2 image: each row is two groups.
      final samples = [
        ...[76, 100, 85, 255, 150, 160, 44, 21], // row 0
        ...[200, 200, 128, 128, 30, 40, 100, 150], // row 1
      ];
      final image = nativeImage(
        samples,
        bitsAllocated: 8,
        cols: 4,
        rows: 2,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL_422',
        planar: 0,
        vr: 'OB',
      );
      final expected = [
        ...ybrToRgb(76, 85, 255), ...ybrToRgb(100, 85, 255), //
        ...ybrToRgb(150, 44, 21), ...ybrToRgb(160, 44, 21),
        ...ybrToRgb(200, 128, 128), ...ybrToRgb(200, 128, 128),
        ...ybrToRgb(30, 100, 150), ...ybrToRgb(40, 100, 150),
      ];
      final frame = image.decodeFrame(0);
      expect(frame.rgb, expected);
      expect(image.encodedFrame(0).length, 16);
    });

    test('YBR_FULL_422 with an odd width pads the last pair', () {
      // 3 x 1: Y1 Y2 Cb Cr, Y3 (Y4 unused) Cb Cr.
      final image = nativeImage(
        [76, 100, 85, 255, 150, 0, 44, 21],
        bitsAllocated: 8,
        cols: 3,
        rows: 1,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL_422',
        vr: 'OB',
      );
      expect(image.decodeFrame(0).rgb, [
        ...ybrToRgb(76, 85, 255),
        ...ybrToRgb(100, 85, 255),
        ...ybrToRgb(150, 44, 21),
      ]);
    });

    test('YBR_FULL_422 multi-frame', () {
      final image = nativeImage(
        [
          ...[76, 100, 85, 255],
          ...[10, 20, 30, 40],
        ],
        bitsAllocated: 8,
        cols: 2,
        rows: 1,
        frames: 2,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL_422',
        vr: 'OB',
      );
      expect(image.decodeFrame(1).rgb, [
        ...ybrToRgb(10, 30, 40),
        ...ybrToRgb(20, 30, 40),
      ]);
    });

    test('16 bit RGB keeps the 8 most significant stored bits', () {
      final image = nativeImage(
        [0xFFFF, 0x8000, 0x00FF, 0x0100, 0x1234, 0xFE00],
        cols: 2,
        rows: 1,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.decodeFrame(0).rgb, [255, 128, 0, 1, 0x12, 0xFE]);
    });

    test('16 bit RGB with 8 bits stored uses the value as is', () {
      final image = nativeImage(
        [255, 128, 0, 1, 0x12, 0xFE],
        cols: 2,
        rows: 1,
        bitsStored: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.decodeFrame(0).rgb, [255, 128, 0, 1, 0x12, 0xFE]);
    });

    test('16 bit RGB, 12 bits stored', () {
      final image = nativeImage(
        [4095, 2048, 0, 16, 0xF000 | 4095, 255],
        cols: 2,
        rows: 1,
        bitsStored: 12,
        samplesPerPixel: 3,
        photometric: 'RGB',
      );
      expect(image.decodeFrame(0).rgb, [255, 128, 0, 1, 255, 15]);
    });
  });

  group('palette color', () {
    final red = [for (var i = 0; i < 4; i++) i * 1000];
    final green = [for (var i = 0; i < 4; i++) 65535 - i * 1000];
    final blue = [1, 2, 3, 4].map((v) => v * 256).toList();

    test('16 bit entries are scaled to 8 bits', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            Enc.explicitLe,
            red: red,
            green: green,
            blue: blue,
            first: 0,
          ),
        ],
      );
      expect(image.isColor, isTrue);
      final frame = image.decodeFrame(0);
      expect(frame.isColor, isTrue);
      expect(frame.rgb, [
        0, 255, 1, //
        3, 252, 2,
        7, 248, 3,
        11, 244, 4,
      ]);
    });

    test('8 bit entries stored packed', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            Enc.explicitLe,
            red: [10, 20, 30, 40],
            green: [11, 21, 31, 41],
            blue: [12, 22, 32, 255],
            first: 0,
            bits: 8,
          ),
        ],
      );
      expect(image.decodeFrame(0).rgb, [
        10, 11, 12, 20, 21, 22, 30, 31, 32, 40, 41, 255, //
      ]);
    });

    test('8 bit entries stored one per word', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            Enc.explicitLe,
            red: [10, 20, 30, 40],
            green: [11, 21, 31, 41],
            blue: [12, 22, 32, 255],
            first: 0,
            bits: 8,
            wordPerEntry: true,
          ),
        ],
      );
      expect(image.decodeFrame(0).rgb, [
        10, 11, 12, 20, 21, 22, 30, 31, 32, 40, 41, 255, //
      ]);
    });

    test('first mapped value: lower values use entry 0, higher the last', () {
      final image = nativeImage(
        [0, 10, 11, 30],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            Enc.explicitLe,
            red: [100, 200],
            green: [101, 201],
            blue: [102, 202],
            first: 10,
            bits: 8,
          ),
        ],
      );
      expect(image.decodeFrame(0).rgb, [
        100, 101, 102, 100, 101, 102, 200, 201, 202, 200, 201, 202, //
      ]);
    });

    test('16 bit pixel indexes and 65536 entries (descriptor 0)', () {
      final ramp = [for (var i = 0; i < 65536; i++) i];
      final image = nativeImage(
        [0, 256, 40000, 65535],
        photometric: 'PALETTE COLOR',
        extra: [
          paletteElements(
            Enc.explicitLe,
            red: ramp,
            green: ramp.reversed.toList(),
            blue: ramp,
            first: 0,
            declaredEntries: 0,
          ),
        ],
      );
      expect(image.decodeFrame(0).rgb, [
        0, 255, 0, //
        1, 254, 1,
        156, 99, 156,
        255, 0, 255,
      ]);
    });

    test('big endian palette data', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        enc: Enc.explicitBe,
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            Enc.explicitBe,
            red: red,
            green: green,
            blue: blue,
            first: 0,
          ),
        ],
      );
      expect(image.decodeFrame(0).rgb!.sublist(0, 6), [0, 255, 1, 3, 252, 2]);
    });

    test('missing lookup tables fail clearly', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
      );
      expect(
        () => image.decodeFrame(0),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            contains('PALETTE COLOR'),
          ),
        ),
      );
    });

    test('short lookup table data fails clearly', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            Enc.explicitLe,
            red: [1, 2],
            green: [1, 2],
            blue: [1, 2],
            first: 0,
            declaredEntries: 256,
          ),
        ],
      );
      expect(() => image.decodeFrame(0), throwsA(isA<DicomImageException>()));
    });
  });

  group('frameFromPixels', () {
    test('uses the dataset attributes by default', () {
      final image = nativeImage([0, 1, 2, 3]);
      final frame = image.frameFromPixels(packSamples([9, 8, 7, 6], 2));
      expect(storedValues(frame), [9, 8, 7, 6]);
    });

    test('8 bit RGB from an external decoder', () {
      final image = encapsulatedImage(
        '1.2.840.10008.1.2.4.50',
        encapsulatedPixelData([
          [1, 2],
        ], Enc.explicitLe),
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL_422',
      );
      final frame = image.frameFromPixels(
        Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]),
        photometricInterpretation: 'RGB',
      );
      expect(frame.rgb, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
    });

    test('overrides bits allocated and signedness', () {
      final image = nativeImage([0, 1, 2, 3]);
      final frame = image.frameFromPixels(
        Uint8List.fromList([0x80, 0x7F, 0xFF, 0x01]),
        bitsAllocated: 8,
        isSigned: true,
      );
      expect(storedValues(frame), [-128, 127, -1, 1]);
    });

    test('rejects too little data', () {
      final image = nativeImage([0, 1, 2, 3]);
      expect(
        () => image.frameFromPixels(Uint8List(3)),
        throwsA(isA<DicomImageException>()),
      );
    });

    test('keeps rescale and padding of the dataset', () {
      final image = nativeImage([0, 1, 2, 3], slope: '2', padding: 7);
      final frame = image.frameFromPixels(packSamples([1, 2, 3, 4], 2));
      expect(frame.rescaleSlope, 2);
      expect(frame.paddingValue, 7);
    });
  });
}
