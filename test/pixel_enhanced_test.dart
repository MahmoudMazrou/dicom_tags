import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';

/// Pixel Value Transformation Sequence with one item.
Uint8List rescaleGroup(Enc enc, String slope, String intercept) => seqEl(
      0x00289145,
      [
        concat([
          strEl(0x00281052, 'DS', intercept, enc),
          strEl(0x00281053, 'DS', slope, enc),
          strEl(0x00281054, 'LO', 'HU', enc),
        ]),
      ],
      enc,
    );

/// Frame VOI LUT Sequence with one item.
Uint8List voiGroup(
  Enc enc,
  String center,
  String width, {
  String? name,
  String? function,
}) =>
    seqEl(
      0x00289132,
      [
        concat([
          strEl(0x00281050, 'DS', center, enc),
          strEl(0x00281051, 'DS', width, enc),
          if (name != null) strEl(0x00281055, 'LO', name, enc),
          if (function != null) strEl(0x00281056, 'CS', function, enc),
        ]),
      ],
      enc,
    );

Uint8List shared(Enc enc, List<Uint8List> parts) =>
    seqEl(0x52009229, [concat(parts)], enc);

Uint8List perFrame(Enc enc, List<List<Uint8List>> frames) => seqEl(
      0x52009230,
      [for (final f in frames) concat(f)],
      enc,
    );

void main() {
  for (final enc in [Enc.explicitLe, Enc.implicitLe, Enc.explicitBe]) {
    final label = syntaxOf(enc);

    test('shared groups only ($label)', () {
      final image = nativeImage(
        [0, 1, 2, 3, 4, 5, 6, 7],
        enc: enc,
        frames: 2,
        extra: [
          shared(enc, [
            rescaleGroup(enc, '1', '-1024'),
            voiGroup(enc, '49', '102', name: 'Soft', function: 'LINEAR_EXACT'),
          ]),
        ],
      );
      expect(image.rescaleSlope, 1);
      expect(image.rescaleIntercept, -1024);
      expect(image.rescaleType, 'HU');
      expect(image.windows, [const DicomWindow(49, 102, name: 'Soft')]);
      expect(image.voiFunction, DicomVoiFunction.linearExact);
      expect(identical(image.frameInfo(1), image.pixelInfo), isTrue);
      expect(image.windowsOf(1), image.windows);
      final frame = image.decodeFrame(1);
      expect(frame.rescaleIntercept, -1024);
      expect(frame.voiFunction, DicomVoiFunction.linearExact);
      expect(frame.valueAt(0, 0), 4 - 1024);
      expect(
          image.defaultWindow(frame), const DicomWindow(49, 102, name: 'Soft'));
    });
  }

  test('per-frame groups that differ', () {
    const enc = Enc.explicitLe;
    final image = nativeImage(
      [10, 20, 30, 40, 10, 20, 30, 40],
      frames: 2,
      extra: [
        perFrame(enc, [
          [rescaleGroup(enc, '1', '-1024'), voiGroup(enc, '40', '400')],
          [
            rescaleGroup(enc, '2', '-500'),
            voiGroup(enc, '300', '1500', function: 'SIGMOID'),
          ],
        ]),
      ],
    );
    // Frame 0 is what the plain getters report.
    expect(image.rescaleSlope, 1);
    expect(image.rescaleIntercept, -1024);
    expect(image.windows, [const DicomWindow(40, 400)]);
    expect(image.voiFunction, DicomVoiFunction.linear);

    final info1 = image.frameInfo(1);
    expect(identical(info1, image.pixelInfo), isFalse);
    expect(identical(info1, image.frameInfo(1)), isTrue);
    expect(info1.rescaleSlope, 2);
    expect(info1.rescaleIntercept, -500);
    expect(info1.voiFunction, DicomVoiFunction.sigmoid);
    expect(info1.rows, image.pixelInfo.rows);
    expect(image.windowsOf(1), [const DicomWindow(300, 1500)]);

    final f0 = image.decodeFrame(0);
    final f1 = image.decodeFrame(1);
    expect(f0.valueAt(0, 0), 10 - 1024);
    expect(f1.valueAt(0, 0), 20 - 500);
    expect(f1.voiFunction, DicomVoiFunction.sigmoid);
    expect(image.defaultWindow(f1, index: 1), const DicomWindow(300, 1500));
    expect(image.defaultWindow(f1), const DicomWindow(40, 400));
    // Rendering uses the window of the frame being shown.
    final rgba = image.renderRgba(1);
    expect(rgba, f1.toRgba(window: const DicomWindow(300, 1500)));
  });

  test('per-frame values win over shared ones, shared fill the gaps', () {
    const enc = Enc.explicitLe;
    final image = nativeImage(
      [1, 2, 3, 4, 1, 2, 3, 4],
      frames: 2,
      extra: [
        shared(enc, [
          rescaleGroup(enc, '1', '-1024'),
          voiGroup(enc, '49', '102'),
        ]),
        perFrame(enc, [
          [rescaleGroup(enc, '3', '7')],
          <Uint8List>[], // frame 1 has nothing of its own
        ]),
      ],
    );
    expect(image.frameInfo(0).rescaleSlope, 3);
    expect(image.frameInfo(0).rescaleIntercept, 7);
    expect(image.windowsOf(0), [const DicomWindow(49, 102)]);
    expect(image.frameInfo(1).rescaleSlope, 1);
    expect(image.frameInfo(1).rescaleIntercept, -1024);
    expect(image.decodeFrame(0).valueAt(1, 0), 2 * 3 + 7);
  });

  test('neither: the top level is used', () {
    final image = nativeImage(
      [1, 2, 3, 4, 1, 2, 3, 4],
      frames: 2,
      slope: '2',
      intercept: '5',
      windowCenter: '10',
      windowWidth: '20',
      voiFunction: 'SIGMOID',
    );
    expect(image.rescaleSlope, 2);
    expect(image.rescaleIntercept, 5);
    expect(image.rescaleType, isNull);
    expect(image.windowsOf(1), [const DicomWindow(10, 20)]);
    expect(image.voiFunction, DicomVoiFunction.sigmoid);
    expect(identical(image.frameInfo(1), image.pixelInfo), isTrue);
  });

  test('groups win over the top level, which stays the fallback', () {
    const enc = Enc.explicitLe;
    final image = nativeImage(
      [1, 2, 3, 4, 1, 2, 3, 4],
      frames: 2,
      slope: '2',
      intercept: '5',
      windowCenter: '10',
      windowWidth: '20',
      extra: [
        shared(enc, [rescaleGroup(enc, '1', '-1024')]), // no VOI group
      ],
    );
    expect(image.rescaleSlope, 1);
    expect(image.rescaleIntercept, -1024);
    expect(image.windows, [const DicomWindow(10, 20)]);
  });

  test('neither groups nor top level: defaults', () {
    final image = nativeImage([1, 2, 3, 4]);
    expect(image.rescaleSlope, 1);
    expect(image.rescaleIntercept, 0);
    expect(image.windowsOf(0), isEmpty);
  });

  test('frame index must be a frame', () {
    final image = nativeImage([1, 2, 3, 4]);
    expect(() => image.frameInfo(1), throwsRangeError);
    expect(() => image.windowsOf(-1), throwsRangeError);
  });

  test('more frames than per-frame items still decodes', () {
    const enc = Enc.explicitLe;
    final image = nativeImage(
      [1, 2, 3, 4, 1, 2, 3, 4],
      frames: 2,
      extra: [
        perFrame(enc, [
          [rescaleGroup(enc, '4', '0')],
        ]),
      ],
    );
    expect(image.frameInfo(0).rescaleSlope, 4);
    expect(image.frameInfo(1).rescaleSlope, 1);
  });
}
