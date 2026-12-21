import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';

// A video syntax: nothing built in decodes it.
const _j2k = '1.2.840.10008.1.2.4.102';

/// Pretends to decode an MPEG-4 frame: the "codestream" is the pixels.
class _FakeJ2k extends DicomFrameDecoder {
  const _FakeJ2k({this.fail = false, this.asRgb = false});
  final bool fail;
  final bool asRgb;

  @override
  String get name => 'FakeJ2k';

  @override
  bool canDecode(DicomPixelInfo info) =>
      info.compression == DicomCompression.other;

  @override
  DicomDecodedPixels decode(DicomPixelInfo info, Uint8List encodedFrame) {
    if (fail) throw StateError('boom');
    if (asRgb) {
      return DicomDecodedPixels(
        encodedFrame,
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometricInterpretation: 'RGB',
      );
    }
    return DicomDecodedPixels(encodedFrame);
  }
}

class _Other extends DicomFrameDecoder {
  const _Other();
  @override
  String get name => 'Other';
  @override
  bool canDecode(DicomPixelInfo info) => false;
  @override
  DicomDecodedPixels decode(DicomPixelInfo info, Uint8List encodedFrame) =>
      throw const DicomImageException('never called');
}

DicomImage _image(
  List<int> payload, {
  String photometric = 'MONOCHROME2',
  int samples = 1,
  int bits = 16,
}) => encapsulatedImage(
  _j2k,
  encapsulatedPixelData([payload], Enc.explicitLe),
  cols: 2,
  rows: 2,
  bitsAllocated: bits,
  samplesPerPixel: samples,
  photometric: photometric,
  extra: [strEl(0x00281052, 'DS', '-10', Enc.explicitLe)],
);

void main() {
  final pixels = [1, 0, 2, 0, 3, 0, 4, 0];

  test('nothing is registered at first', () {
    expect(DicomFrameDecoder.registered, isEmpty);
    final image = _image(pixels);
    expect(image.canDecode, isFalse);
    expect(image.canDecodeWith(null), isFalse);
    expect(() => image.decodeFrame(0), throwsA(isA<DicomImageException>()));
  });

  test('explicit decoders', () {
    final image = _image(pixels);
    expect(image.canDecodeWith(const [_Other()]), isFalse);
    expect(image.canDecodeWith(const [_Other(), _FakeJ2k()]), isTrue);
    final frame = image.decodeFrame(0, decoders: const [_Other(), _FakeJ2k()]);
    expect(storedValues(frame), [1, 2, 3, 4]);
    // The rescale intercept of the dataset applies to the decoded pixels.
    expect(frame.rescaleIntercept, -10);
    expect(
      image
          .renderRgba(0, window: DicomWindow.bone, decoders: const [_FakeJ2k()])
          .length,
      16,
    );
  });

  test('DicomPixelInfo.decode takes the decoders too', () {
    final image = _image(pixels);
    final frame = image.pixelInfo.decode(
      Uint8List.fromList(pixels),
      decoders: const [_FakeJ2k()],
    );
    expect(storedValues(frame), [1, 2, 3, 4]);
    expect(image.pixelInfo.canDecodeWith(const [_FakeJ2k()]), isTrue);
  });

  test('the decoder can change the layout', () {
    final image = _image(
      [for (var i = 0; i < 12; i++) i * 10],
      photometric: 'YBR_FULL',
      samples: 3,
      bits: 8,
    );
    final frame = image.decodeFrame(0, decoders: const [_FakeJ2k(asRgb: true)]);
    expect(frame.isColor, isTrue);
    expect(frame.rgb!.toList(), [for (var i = 0; i < 12; i++) i * 10]);
  });

  test('decoder failures name the decoder', () {
    final image = _image(pixels);
    expect(
      () => image.decodeFrame(0, decoders: const [_FakeJ2k(fail: true)]),
      throwsA(
        isA<DicomImageException>().having(
          (e) => e.message,
          'message',
          allOf(contains('FakeJ2k'), contains('boom')),
        ),
      ),
    );
    // Short output is an image error as well.
    expect(
      () => _image([1, 2]).decodeFrame(0, decoders: const [_FakeJ2k()]),
      throwsA(isA<DicomImageException>()),
    );
  });

  test('registration is per runtime type and the list is read only', () {
    DicomFrameDecoder.register(const _FakeJ2k());
    DicomFrameDecoder.register(const _FakeJ2k(fail: true));
    expect(DicomFrameDecoder.registered, hasLength(1));
    expect(
      () => DicomFrameDecoder.registered.add(const _Other()),
      throwsUnsupportedError,
    );
    final image = _image(pixels);
    expect(image.canDecode, isTrue);
    expect(storedValues(image.decodeFrame(0)), [1, 2, 3, 4]);
    // Explicit decoders replace the registered ones.
    expect(image.canDecodeWith(const []), isFalse);
    expect(
      () => image.decodeFrame(0, decoders: const []),
      throwsA(isA<DicomImageException>()),
    );
  });
}
