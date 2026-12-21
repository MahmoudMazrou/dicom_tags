import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/images.dart';

DicomFrame gray(
  List<int> values, {
  int? width,
  int height = 1,
  double slope = 1,
  double intercept = 0,
  bool mono1 = false,
  DicomVoiFunction fn = DicomVoiFunction.linear,
  int? padding,
}) => DicomFrame.monochrome(
  width: width ?? values.length ~/ height,
  height: height,
  values: Int32List.fromList(values),
  rescaleSlope: slope,
  rescaleIntercept: intercept,
  isMonochrome1: mono1,
  voiFunction: fn,
  paddingValue: padding,
);

/// Gray levels of an RGBA buffer (the red channel).
List<int> grays(Uint8List rgba) => [
  for (var i = 0; i < rgba.length; i += 4) rgba[i],
];

void main() {
  group('DicomVoiFunction.parse', () {
    test('known values, unknown values and null', () {
      expect(DicomVoiFunction.parse('LINEAR'), DicomVoiFunction.linear);
      expect(
        DicomVoiFunction.parse('LINEAR_EXACT'),
        DicomVoiFunction.linearExact,
      );
      expect(DicomVoiFunction.parse('SIGMOID'), DicomVoiFunction.sigmoid);
      expect(DicomVoiFunction.parse(' sigmoid '), DicomVoiFunction.sigmoid);
      expect(DicomVoiFunction.parse('NONSENSE'), DicomVoiFunction.linear);
      expect(DicomVoiFunction.parse(null), DicomVoiFunction.linear);
    });
  });

  group('DicomWindow', () {
    test('copyWith, equality and presets', () {
      const w = DicomWindow(40, 400, name: 'x');
      expect(w.copyWith(center: 1), const DicomWindow(1, 400, name: 'x'));
      expect(w.copyWith(width: 2), const DicomWindow(40, 2, name: 'x'));
      expect(w.copyWith(name: 'y'), const DicomWindow(40, 400, name: 'y'));
      expect(w.copyWith(), w);
      expect(w.hashCode, const DicomWindow(40, 400, name: 'x').hashCode);
      expect(w == const DicomWindow(40, 400), isFalse);
      expect(DicomWindow.ctPresets, contains(DicomWindow.lung));
      expect(DicomWindow.lung.center, -600);
      expect(DicomWindow.lung.width, 1500);
      expect(w.toString(), contains('x'));
    });
  });

  group('windowing, exact values (PS3.3 C.11.2.1)', () {
    test('LINEAR, center 40 width 400', () {
      final f = gray([-1000, -160, -159, 40, 239, 240, 5000]);
      expect(grays(f.toRgba(window: const DicomWindow(40, 400))), [
        0,
        0,
        1,
        128,
        255,
        255,
        255,
      ]);
    });

    test('LINEAR_EXACT, center 40 width 400', () {
      final f = gray([
        -1000,
        -160,
        -159,
        40,
        240,
        241,
      ], fn: DicomVoiFunction.linearExact);
      expect(grays(f.toRgba(window: const DicomWindow(40, 400))), [
        0,
        0,
        1,
        128,
        255,
        255,
      ]);
    });

    test('SIGMOID, center 40 width 400', () {
      final f = gray([
        -100000,
        -60,
        40,
        140,
        100000,
      ], fn: DicomVoiFunction.sigmoid);
      expect(grays(f.toRgba(window: const DicomWindow(40, 400))), [
        0,
        69,
        128,
        186,
        255,
      ]);
    });

    test('LINEAR and LINEAR_EXACT differ by the half-pixel shift', () {
      // Window 0..4 (center 2, width 4): LINEAR uses center - 0.5 and width
      // - 1, LINEAR_EXACT uses center and width.
      final values = [0, 1, 2, 3, 4];
      final linear = grays(
        gray(values).toRgba(window: const DicomWindow(2, 4)),
      );
      final exact = grays(
        gray(
          values,
          fn: DicomVoiFunction.linearExact,
        ).toRgba(window: const DicomWindow(2, 4)),
      );
      // LINEAR: ((x - 1.5) / 3 + 0.5) * 255, clamped.
      expect(linear, [0, 85, 170, 255, 255]);
      // LINEAR_EXACT: ((x - 2) / 4 + 0.5) * 255, clamped.
      expect(exact, [0, 64, 128, 191, 255]);
    });

    test('width below 1 is 1 (LINEAR)', () {
      for (final w in [0.2, 0.0, 1.0]) {
        final f = gray([98, 99, 100, 101]);
        expect(grays(f.toRgba(window: DicomWindow(100, w))), [0, 0, 255, 255]);
      }
    });

    test('width below 1 is 1 (LINEAR_EXACT and SIGMOID)', () {
      final exact = gray([99, 100, 101], fn: DicomVoiFunction.linearExact);
      expect(grays(exact.toRgba(window: const DicomWindow(100, 0.2))), [
        0,
        128,
        255,
      ]);
      final sigmoid = gray([100], fn: DicomVoiFunction.sigmoid);
      expect(grays(sigmoid.toRgba(window: const DicomWindow(100, 0))), [128]);
    });

    test('modality value = stored * slope + intercept', () {
      // Stored 512 is 0 HU with slope 2 and intercept -1024.
      final f = gray(
        [0, 512, 1024],
        slope: 2,
        intercept: -1024,
        fn: DicomVoiFunction.linearExact,
      );
      expect(grays(f.toRgba(window: const DicomWindow(0, 100))), [0, 128, 255]);
    });

    test('negative slope', () {
      final f = gray(
        [0, 100, 200],
        slope: -1,
        intercept: 100,
        fn: DicomVoiFunction.linearExact,
      );
      // Modality values 100, 0, -100.
      expect(grays(f.toRgba(window: const DicomWindow(0, 200))), [255, 128, 0]);
    });

    test('output is opaque gray RGBA', () {
      final rgba = gray([0, 255]).toRgba(window: const DicomWindow(128, 255));
      expect(rgba.length, 8);
      for (var i = 0; i < 2; i++) {
        expect(rgba[i * 4], rgba[i * 4 + 1]);
        expect(rgba[i * 4], rgba[i * 4 + 2]);
        expect(rgba[i * 4 + 3], 255);
      }
    });

    test('the lookup table agrees with the formulas for every function', () {
      final random = Random(5);
      final values = [
        for (var i = 0; i < 64 * 64; i++) random.nextInt(65536) - 32768,
      ];
      const window = DicomWindow(-200, 3000);
      for (final fn in DicomVoiFunction.values) {
        final frame = gray(values, width: 64, height: 64, slope: 1.5, fn: fn);
        final rgba = frame.toRgba(window: window);
        for (var i = 0; i < values.length; i++) {
          final x = values[i] * 1.5;
          final double y;
          switch (fn) {
            case DicomVoiFunction.linear:
              final c = window.center - 0.5;
              final w = window.width - 1;
              y = x <= c - w / 2
                  ? 0
                  : (x > c + w / 2 ? 255 : ((x - c) / w + 0.5) * 255);
            case DicomVoiFunction.linearExact:
              y = x <= window.center - window.width / 2
                  ? 0
                  : (x > window.center + window.width / 2
                        ? 255
                        : ((x - window.center) / window.width + 0.5) * 255);
            case DicomVoiFunction.sigmoid:
              y = 255 / (1 + exp(-4 * (x - window.center) / window.width));
          }
          expect(rgba[i * 4], y.round(), reason: '$fn at $x');
        }
      }
    });

    test('values wider than 16 bits are windowed per pixel', () {
      final f = gray([
        -2147483648,
        50000,
        100000,
        2147483647,
      ], fn: DicomVoiFunction.linearExact);
      expect(grays(f.toRgba(window: const DicomWindow(100000, 200000))), [
        0,
        64,
        128,
        255,
      ]);
    });

    test('a frame of one value renders without error', () {
      final f = gray(List.filled(6, 1000), width: 3, height: 2);
      expect(grays(f.toRgba()), everyElement(anyOf(0, 255, 128)));
      // LINEAR, center 1000, width 10: ((1000 - 999.5) / 9 + 0.5) * 255.
      expect(
        grays(f.toRgba(window: const DicomWindow(1000, 10))),
        everyElement(142),
      );
    });

    test('NaN and infinite windows do not throw', () {
      final f = gray([1, 2, 3]);
      expect(
        () => f.toRgba(window: const DicomWindow(double.nan, double.nan)),
        returnsNormally,
      );
      expect(
        () => f.toRgba(
          window: const DicomWindow(double.infinity, double.infinity),
        ),
        returnsNormally,
      );
    });
  });

  group('MONOCHROME1 and invert', () {
    const window = DicomWindow(100, 200);

    test('MONOCHROME2 is not inverted by default', () {
      final f = gray([0, 100, 200], fn: DicomVoiFunction.linearExact);
      expect(grays(f.toRgba(window: window)), [0, 128, 255]);
    });

    test('invert flips MONOCHROME2', () {
      final f = gray([0, 100, 200], fn: DicomVoiFunction.linearExact);
      expect(grays(f.toRgba(window: window, invert: true)), [255, 127, 0]);
    });

    test('MONOCHROME1 is shown inverted', () {
      final f = gray(
        [0, 100, 200],
        mono1: true,
        fn: DicomVoiFunction.linearExact,
      );
      expect(grays(f.toRgba(window: window)), [255, 127, 0]);
    });

    test('invert on MONOCHROME1 inverts again', () {
      final f = gray(
        [0, 100, 200],
        mono1: true,
        fn: DicomVoiFunction.linearExact,
      );
      expect(grays(f.toRgba(window: window, invert: true)), [0, 128, 255]);
    });
  });

  group('color frames', () {
    final color = DicomFrame.color(
      width: 2,
      height: 1,
      rgb: Uint8List.fromList([10, 20, 30, 250, 128, 0]),
    );

    test('ignore the window', () {
      expect(color.toRgba(window: const DicomWindow(0, 1)), [
        10,
        20,
        30,
        255,
        250,
        128,
        0,
        255,
      ]);
      expect(color.toRgba(), [10, 20, 30, 255, 250, 128, 0, 255]);
    });

    test('honor invert', () {
      expect(color.toRgba(invert: true), [
        245,
        235,
        225,
        255,
        5,
        127,
        255,
        255,
      ]);
    });

    test('range, window and luminance', () {
      expect(color.isColor, isTrue);
      expect(color.range, (min: 0.0, max: 255.0));
      expect(color.autoWindow, const DicomWindow(127.5, 255));
      expect(
        color.valueAt(0, 0),
        closeTo(0.299 * 10 + 0.587 * 20 + 0.114 * 30, 1e-9),
      );
      expect(color.valueAt(1, 0), closeTo(0.299 * 250 + 0.587 * 128, 1e-9));
    });
  });

  group('range, autoWindow and valueAt', () {
    test('range follows slope and intercept', () {
      final f = gray([-5, 10, 100], slope: 2, intercept: 1);
      expect(f.range, (min: -9.0, max: 201.0));
      expect(f.autoWindow, const DicomWindow(96, 210));
    });

    test('negative slope swaps the ends', () {
      final f = gray([0, 50, 105], slope: -1);
      expect(f.range, (min: -105.0, max: 0.0));
    });

    test('padding is excluded from the range and the auto window', () {
      final f = gray([-2000, 10, 20, -2000, 15], padding: -2000);
      expect(f.range, (min: 10.0, max: 20.0));
      expect(f.autoWindow, const DicomWindow(15, 10));
      // Without the padding value the same pixels span 2020.
      expect(gray([-2000, 10, 20, -2000, 15]).range.min, -2000);
    });

    test('padding is still rendered', () {
      final f = gray([-2000, 10, 20], padding: -2000);
      expect(grays(f.toRgba())[0], 0);
    });

    test('a frame that is all padding keeps its own range', () {
      final f = gray([7, 7, 7, 7], padding: 7);
      expect(f.range, (min: 7.0, max: 7.0));
    });

    test('padding in the unsigned range of 16 bits', () {
      final f = gray([0, 0, 100, 400], padding: 0);
      expect(f.range, (min: 100.0, max: 400.0));
    });

    test('the auto window maps the range ends to black and white', () {
      final f = gray([100, 150, 400, 250], width: 2, height: 2);
      final out = grays(f.toRgba());
      expect(out[0], 0);
      expect(out[2], 255);
      expect(out[1], inInclusiveRange(30, 90));
    });

    test('valueAt applies slope and intercept', () {
      final f = gray(
        [1, 2, 3, 4, 5, 6],
        width: 3,
        height: 2,
        slope: 2,
        intercept: -10,
      );
      expect(f.valueAt(0, 0), -8);
      expect(f.valueAt(2, 0), -4);
      expect(f.valueAt(1, 1), 0);
      expect(f.valueAt(2, 1), 2);
    });

    test('valueAt outside the frame is a RangeError', () {
      final f = gray([1, 2, 3, 4], width: 2, height: 2);
      expect(() => f.valueAt(2, 0), throwsRangeError);
      expect(() => f.valueAt(0, 2), throwsRangeError);
      expect(() => f.valueAt(-1, 0), throwsRangeError);
    });
  });

  group('DicomFrame construction', () {
    test('rejects a wrong number of values', () {
      expect(
        () => DicomFrame.monochrome(width: 2, height: 2, values: Int32List(3)),
        throwsArgumentError,
      );
      expect(
        () => DicomFrame.color(width: 2, height: 2, rgb: Uint8List(11)),
        throwsArgumentError,
      );
    });

    test('rejects an empty size', () {
      expect(
        () => DicomFrame.monochrome(width: 0, height: 2, values: Int32List(0)),
        throwsArgumentError,
      );
    });
  });

  group('downscale', () {
    test('averages blocks of stored values', () {
      final f = gray(
        [
          0, 2, 10, 20, //
          4, 6, 30, 40,
          100, 100, 1, 1,
          100, 100, 1, 3,
        ],
        width: 4,
        height: 4,
      );
      final small = f.downscale(2);
      expect(small.width, 2);
      expect(small.height, 2);
      expect(storedValues(small), [3, 25, 100, 2]); // 1.5 rounds up
    });

    test('returns the same frame when it is small enough', () {
      final f = gray([1, 2, 3, 4], width: 2, height: 2);
      expect(identical(f.downscale(2), f), isTrue);
      expect(identical(f.downscale(100), f), isTrue);
    });

    test('keeps the aspect ratio and fits maxSize', () {
      final f = gray(List.filled(6 * 3, 5), width: 6, height: 3);
      final small = f.downscale(3);
      expect(small.width, 3);
      expect(small.height, 1);
      final tall = gray(
        List.filled(3 * 10, 5),
        width: 3,
        height: 10,
      ).downscale(4);
      expect(tall.height, 4);
      expect(tall.width, 1);
      final odd = gray(List.filled(7 * 5, 5), width: 7, height: 5).downscale(3);
      expect(odd.width, 3);
      expect(odd.height, 2);
    });

    test('every source pixel lands in exactly one block', () {
      // A frame of ones keeps value 1 whatever the block sizes are.
      final f = gray(List.filled(37 * 23, 1), width: 37, height: 23);
      final small = f.downscale(5);
      expect(storedValues(small), everyElement(1));
    });

    test('keeps slope, intercept, photometric, VOI function and padding', () {
      final f = gray(
        List.filled(16, 3),
        width: 4,
        height: 4,
        slope: 2,
        intercept: -5,
        mono1: true,
        fn: DicomVoiFunction.sigmoid,
        padding: 9,
      );
      final small = f.downscale(2);
      expect(small.rescaleSlope, 2);
      expect(small.rescaleIntercept, -5);
      expect(small.isMonochrome1, isTrue);
      expect(small.voiFunction, DicomVoiFunction.sigmoid);
      expect(small.paddingValue, 9);
    });

    test('padding does not dilute a block that has real pixels', () {
      final f = gray(
        [
          -1000, -1000, 7, 9, //
          -1000, 100, 7, 9,
          -1000, -1000, -1000, -1000,
          -1000, -1000, -1000, -1000,
        ],
        width: 4,
        height: 4,
        padding: -1000,
      );
      final small = f.downscale(2);
      expect(storedValues(small), [100, 8, -1000, -1000]);
    });

    test('negative values round to the nearest integer', () {
      final f = gray([-1, -2, -3, -4], width: 2, height: 2);
      expect(storedValues(f.downscale(1)), [-3]); // -2.5 rounds away from 0
    });

    test('averages RGB', () {
      final rgb = Uint8List.fromList([
        ...[0, 0, 0, 10, 20, 30, 100, 0, 0, 0, 0, 0],
        ...[10, 20, 30, 20, 30, 40, 0, 0, 0, 100, 0, 0],
      ]);
      final f = DicomFrame.color(width: 4, height: 2, rgb: rgb);
      final small = f.downscale(2);
      expect(small.width, 2);
      expect(small.height, 1);
      expect(small.rgb, [10, 18, 25, 50, 0, 0]);
    });

    test('rejects a size below 1', () {
      expect(() => gray([1]).downscale(0), throwsArgumentError);
    });
  });

  group('DicomImage rendering', () {
    test('defaultWindow is the first file window', () {
      final image = nativeImage(
        [0, 1, 2, 3],
        windowCenter: '40\\300',
        windowWidth: '400\\1500',
      );
      final frame = image.decodeFrame(0);
      expect(image.defaultWindow(frame), const DicomWindow(40, 400));
    });

    test('defaultWindow falls back to the auto window', () {
      final image = nativeImage([10, 20, 30, 40], slope: '2', intercept: '-5');
      final frame = image.decodeFrame(0);
      expect(image.defaultWindow(frame), frame.autoWindow);
      expect(frame.autoWindow, const DicomWindow(45, 60));
    });

    test('defaultWindow excludes the padding value', () {
      final image = nativeImage([0, 100, 200, 300], padding: 0);
      final frame = image.decodeFrame(0);
      expect(image.defaultWindow(frame), const DicomWindow(200, 200));
    });

    test('renderRgba uses the file window and its VOI function', () {
      final image = nativeImage(
        [-1000, 40, 1000, 240],
        pixelRepresentation: 1,
        windowCenter: '40',
        windowWidth: '400',
        voiFunction: 'LINEAR_EXACT',
      );
      expect(grays(image.renderRgba(0)), [0, 128, 255, 255]);
    });

    test('renderRgba takes an explicit window and invert', () {
      final image = nativeImage([0, 100, 200, 300]);
      final rgba = image.renderRgba(
        0,
        window: const DicomWindow(150, 300),
        invert: true,
      );
      expect(
        grays(rgba)[0],
        255 -
            grays(image.renderRgba(0, window: const DicomWindow(150, 300)))[0],
      );
    });

    test('renderRgba of a MONOCHROME1 image is inverted', () {
      final normal = nativeImage([0, 200, 100, 50]);
      final mono1 = nativeImage([0, 200, 100, 50], photometric: 'MONOCHROME1');
      const window = DicomWindow(100, 200);
      final a = grays(normal.renderRgba(0, window: window));
      final b = grays(mono1.renderRgba(0, window: window));
      expect(b, [for (final v in a) 255 - v]);
    });

    test('renderRgba of a color image ignores windows', () {
      final image = nativeImage(
        [10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120],
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'RGB',
        windowCenter: '1',
        windowWidth: '1',
        vr: 'OB',
      );
      final rgba = image.renderRgba(0);
      expect(rgba.sublist(0, 8), [10, 20, 30, 255, 40, 50, 60, 255]);
    });

    test('a 512 x 512 16 bit frame renders and hits the table path', () {
      final random = Random(1);
      final values = [
        for (var i = 0; i < 512 * 512; i++) random.nextInt(4096) - 1024,
      ];
      final frame = gray(values, width: 512, height: 512);
      final rgba = frame.toRgba(window: DicomWindow.lung);
      expect(rgba.length, 512 * 512 * 4);
      expect(rgba[3], 255);
    });
  });

  group('Pixel padding in a dataset', () {
    test('signed 16 bit padding of -2000', () {
      final image = nativeImage(
        [-2000, -1000, 0, 400],
        pixelRepresentation: 1,
        padding: -2000,
      );
      final frame = image.decodeFrame(0);
      expect(frame.paddingValue, -2000);
      expect(frame.range, (min: -1000.0, max: 400.0));
    });

    test('padding is applied before the rescale', () {
      final image = nativeImage(
        [0, 5, 10, 20],
        slope: '3',
        intercept: '1',
        padding: 0,
      );
      expect(image.decodeFrame(0).range, (min: 16.0, max: 61.0));
    });
  });

  test('dataset DicomWindow values come out as doubles', () {
    final image = nativeImage(
      [0, 1, 2, 3],
      windowCenter: '-600.5',
      windowWidth: '1500',
    );
    expect(image.windows.single.center, -600.5);
  });

  test('decoding and rendering leave the parsed pixel data untouched', () {
    final image = nativeImage([1, 2, 3, 4], bitsStored: 12);
    final raw = image.tags[DicomTag.pixelData]!.rawBytes;
    final before = Uint8List.fromList(raw);
    image.decodeFrame(0).toRgba();
    image.renderRgba(0);
    expect(raw, before);
  });
}
