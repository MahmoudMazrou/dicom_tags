import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/jpeg_lossless_encoder.dart';
import 'support/rle_encoder.dart';

void expectSameFrame(DicomFrame a, DicomFrame b) {
  expect(a.width, b.width);
  expect(a.height, b.height);
  expect(a.values, b.values);
  expect(a.rgb, b.rgb);
  expect(a.rescaleSlope, b.rescaleSlope);
  expect(a.rescaleIntercept, b.rescaleIntercept);
  expect(a.isMonochrome1, b.isMonochrome1);
  expect(a.voiFunction, b.voiFunction);
  expect(a.paddingValue, b.paddingValue);
}

/// Decoding through the info matches decodeFrame for every frame.
void expectInfoMatches(DicomImage image) {
  final info = image.pixelInfo;
  expect(identical(info, image.pixelInfo), isTrue);
  expect(info.canDecode, image.canDecode);
  for (var i = 0; i < image.frameCount; i++) {
    expectSameFrame(
      info.decode(Uint8List.fromList(image.encodedFrame(i))),
      image.decodeFrame(i),
    );
  }
}

void main() {
  const enc = Enc.explicitLe;

  group('DicomPixelInfo', () {
    for (final e in [Enc.implicitLe, Enc.explicitLe, Enc.explicitBe]) {
      test('native 16 bit, multi-frame, ${syntaxOf(e)}', () {
        final image = nativeImage(
          [for (var i = 0; i < 12; i++) i * 700 - 3000],
          enc: e,
          bitsStored: 12,
          pixelRepresentation: 1,
          frames: 3,
          slope: '2',
          intercept: '-5',
          padding: 0,
          voiFunction: 'SIGMOID',
        );
        expectInfoMatches(image);
        final info = image.pixelInfo;
        expect(info.rows, 2);
        expect(info.columns, 2);
        expect(info.bitsStored, 12);
        expect(info.highBit, 11);
        expect(info.isSigned, isTrue);
        expect(info.rescaleSlope, 2);
        expect(info.rescaleIntercept, -5);
        expect(info.voiFunction, DicomVoiFunction.sigmoid);
        expect(info.paddingValue, 0);
        expect(info.isBigEndian, !e.little);
        expect(info.transferSyntaxUid, syntaxOf(e));
        expect(info.compression, DicomCompression.none);
      });
    }

    test(
      'native RGB, planar, and 8 bit data in an OW element of a BE file',
      () {
        expectInfoMatches(
          nativeImage(
            [for (var i = 0; i < 24; i++) i * 9],
            enc: Enc.explicitBe,
            bitsAllocated: 8,
            samplesPerPixel: 3,
            photometric: 'YBR_FULL',
            planar: 1,
            frames: 2,
            swapPixelPairs: true,
          ),
        );
      },
    );

    test('RLE', () {
      final image = encapsulatedImage(
        rleSyntax,
        encapsulatedPixelData([
          rleFrame([
            [1, 2, 3, 4],
          ], 2),
          rleFrame([
            [9, 8, 7, 6],
          ], 2),
        ], enc),
        frames: 2,
      );
      expectInfoMatches(image);
      expect(image.pixelInfo.compression, DicomCompression.rle);
    });

    test('JPEG Lossless', () {
      final image = encapsulatedImage(
        jpegLosslessSyntax,
        encapsulatedPixelData([
          encodeJpegLossless([100, 200, 300, 400], width: 2, height: 2),
          encodeJpegLossless([5, 4, 3, 2], width: 2, height: 2, predictor: 4),
        ], enc),
        frames: 2,
      );
      expectInfoMatches(image);
    });

    test('formats the core cannot decode', () {
      final image = encapsulatedImage(
        '1.2.840.10008.1.2.4.102',
        encapsulatedPixelData([
          [1, 2],
        ], enc),
      );
      final info = image.pixelInfo;
      expect(info.canDecode, isFalse);
      expect(
        () => info.decode(Uint8List(2)),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            contains('1.2.840.10008.1.2.4.102'),
          ),
        ),
      );
    });

    test('palette tables are copies, not views of the file', () {
      final red = [for (var i = 0; i < 256; i++) i];
      final image = nativeImage(
        [0, 1, 2, 3],
        bitsAllocated: 8,
        photometric: 'PALETTE COLOR',
        vr: 'OB',
        extra: [
          paletteElements(
            enc,
            red: red,
            green: red,
            blue: red,
            first: 0,
            bits: 8,
          ),
        ],
      );
      final fileBuffer = image.tags[DicomTag.pixelData]!.rawBytes.buffer;
      final info = image.pixelInfo;
      for (final table in [
        info.paletteRed,
        info.paletteGreen,
        info.paletteBlue,
      ]) {
        expect(table, isNotNull);
        expect(identical(table!.buffer, fileBuffer), isFalse);
        expect(table.lengthInBytes, table.buffer.lengthInBytes);
        expect(table.offsetInBytes, 0);
      }
      expectInfoMatches(image);
    });

    test('holds no typed data other than the palette', () {
      final image = nativeImage([0, 1, 2, 3]);
      final info = image.pixelInfo;
      expect(info.paletteRed, isNull);
      expect(info.paletteGreen, isNull);
      expect(info.paletteBlue, isNull);
    });

    test('invalid attributes are refused', () {
      expect(
        () => DicomPixelInfo(
          rows: 0,
          columns: 1,
          samplesPerPixel: 1,
          bitsAllocated: 8,
          bitsStored: 8,
          highBit: 7,
          isSigned: false,
          photometricInterpretation: 'MONOCHROME2',
          transferSyntaxUid: syntaxOf(enc),
        ),
        throwsA(isA<DicomImageException>()),
      );
    });

    test('can be built by hand', () {
      final info = DicomPixelInfo(
        rows: 1,
        columns: 2,
        samplesPerPixel: 1,
        bitsAllocated: 8,
        bitsStored: 8,
        highBit: 7,
        isSigned: false,
        photometricInterpretation: 'MONOCHROME2',
        transferSyntaxUid: syntaxOf(enc),
      );
      expect(info.decode(Uint8List.fromList([7, 9])).values, [7, 9]);
    });

    test('decode of a short frame is a DicomImageException', () {
      final info = nativeImage([0, 1, 2, 3]).pixelInfo;
      expect(
        () => info.decode(Uint8List(3)),
        throwsA(isA<DicomImageException>()),
      );
    });
  });
}
