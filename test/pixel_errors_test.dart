import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';
import 'support/jpeg_lossless_encoder.dart';
import 'support/rle_encoder.dart';

Matcher imageError([String? text]) => throwsA(
      isA<DicomImageException>().having(
        (e) => e.message,
        'message',
        text == null ? isNotEmpty : contains(text),
      ),
    );

/// Parses a dataset made of [attributes] and a native pixel element.
DicomImage fromAttributes(Uint8List attributes, {List<int>? pixels}) {
  const enc = Enc.explicitLe;
  return DicomImage.parse(
    imageFile(
      explicitLeSyntax,
      attributes,
      nativePixelData(pixels ?? List.filled(8, 1), enc),
    ),
  );
}

void main() {
  const enc = Enc.explicitLe;

  group('DicomCompression', () {
    const table = <String?, DicomCompression>{
      null: DicomCompression.none,
      '1.2.840.10008.1.2': DicomCompression.none,
      '1.2.840.10008.1.2.1': DicomCompression.none,
      '1.2.840.10008.1.2.2': DicomCompression.none,
      '1.2.840.10008.1.2.1.99': DicomCompression.deflate,
      '1.2.840.10008.1.2.5': DicomCompression.rle,
      '1.2.840.10008.1.2.4.50': DicomCompression.jpegBaseline,
      '1.2.840.10008.1.2.4.51': DicomCompression.jpegExtended,
      '1.2.840.10008.1.2.4.57': DicomCompression.jpegLossless,
      '1.2.840.10008.1.2.4.70': DicomCompression.jpegLossless,
      '1.2.840.10008.1.2.4.80': DicomCompression.jpegLs,
      '1.2.840.10008.1.2.4.81': DicomCompression.jpegLs,
      '1.2.840.10008.1.2.4.90': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.91': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.92': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.93': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.201': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.202': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.203': DicomCompression.jpeg2000,
      '1.2.840.10008.1.2.4.100': DicomCompression.other,
      '1.2.840.10008.1.2.4.102': DicomCompression.other,
      '1.2.840.10008.1.2.4.52': DicomCompression.other,
      '1.2.840.10008.1.2.4.94': DicomCompression.other,
      '1.2.840.10008.1.2.1.98': DicomCompression.other,
      '1.2.3.4.5': DicomCompression.other,
    };

    table.forEach((uid, expected) {
      test('${uid ?? 'null'} is $expected', () {
        expect(DicomCompression.fromTransferSyntax(uid), expected);
      });
    });

    test('padding around the UID is ignored', () {
      expect(
        DicomCompression.fromTransferSyntax('1.2.840.10008.1.2.5 '),
        DicomCompression.rle,
      );
    });

    test('isEncapsulated', () {
      expect(DicomCompression.none.isEncapsulated, isFalse);
      expect(DicomCompression.deflate.isEncapsulated, isFalse);
      for (final c in [
        DicomCompression.rle,
        DicomCompression.jpegBaseline,
        DicomCompression.jpegExtended,
        DicomCompression.jpegLossless,
        DicomCompression.jpegLs,
        DicomCompression.jpeg2000,
        DicomCompression.other,
      ]) {
        expect(c.isEncapsulated, isTrue, reason: '$c');
      }
    });
  });

  group('canDecode', () {
    final decodable = {
      '1.2.840.10008.1.2': true,
      '1.2.840.10008.1.2.1': true,
      '1.2.840.10008.1.2.2': true,
      '1.2.840.10008.1.2.5': true,
      '1.2.840.10008.1.2.4.57': true,
      '1.2.840.10008.1.2.4.70': true,
      '1.2.840.10008.1.2.4.50': true,
      '1.2.840.10008.1.2.4.51': true,
      '1.2.840.10008.1.2.4.80': true,
      '1.2.840.10008.1.2.4.81': true,
      '1.2.840.10008.1.2.4.90': false,
      '1.2.840.10008.1.2.4.91': false,
      '1.2.840.10008.1.2.4.201': false,
      '1.2.840.10008.1.2.4.100': false,
    };
    decodable.forEach((uid, expected) {
      test('$uid: $expected', () {
        final native = !DicomCompression.fromTransferSyntax(uid).isEncapsulated;
        final image = native
            ? DicomImage.parse(
                imageFile(
                  uid,
                  imageElements(syntaxEnc(uid)),
                  nativePixelData(
                    List.filled(8, 0),
                    syntaxEnc(uid),
                  ),
                ),
              )
            : encapsulatedImage(
                uid,
                encapsulatedPixelData([
                  [1, 2, 3, 4],
                ], enc),
              );
        expect(image.canDecode, expected);
        expect(image.transferSyntaxUid, uid);
        if (!expected) {
          expect(
            () => image.decodeFrame(0),
            imageError(uid),
          );
          expect(() => image.renderRgba(0), imageError(uid));
          // The encoded bytes are still available for an external decoder.
          expect(image.encodedFrame(0), [1, 2, 3, 4]);
        }
      });
    });

    test('the message names the syntax and the way out', () {
      final image = encapsulatedImage(
        '1.2.840.10008.1.2.4.90',
        encapsulatedPixelData([
          [1, 2],
        ], enc),
      );
      expect(
        () => image.decodeFrame(0),
        imageError('JPEG 2000 (1.2.840.10008.1.2.4.90)'),
      );
      expect(() => image.decodeFrame(0), imageError('frameFromPixels'));
    });

    test('a dataset without a transfer syntax is Implicit VR Little Endian',
        () {
      final image = DicomImage.parse(
        concat([
          imageElements(Enc.implicitLe),
          nativePixelData(List.filled(8, 0), Enc.implicitLe),
        ]),
      );
      expect(image.transferSyntaxUid, '1.2.840.10008.1.2');
      expect(image.compression, DicomCompression.none);
      expect(image.canDecode, isTrue);
    });
  });

  group('image attributes', () {
    test('Pixel Data is required', () {
      final tags = DicomTags.parse(
        part10(explicitLeSyntax, imageElements(enc)),
        stopBeforePixelData: false,
      );
      expect(() => DicomImage(tags), imageError('no Pixel Data'));
    });

    test('a dataset parsed without pixel data says how to fix it', () {
      final bytes = imageFile(
        explicitLeSyntax,
        imageElements(enc),
        nativePixelData(List.filled(8, 0), enc),
      );
      expect(
        () => DicomImage(DicomTags.parse(bytes)),
        imageError('stopBeforePixelData'),
      );
    });

    test('Rows are required', () {
      expect(
        () => fromAttributes(imageElements(enc, rows: null)),
        imageError('Rows'),
      );
    });

    test('Columns are required', () {
      final attributes = concat([
        usEl(0x00280002, 1, enc),
        strEl(0x00280004, 'CS', 'MONOCHROME2', enc),
        usEl(0x00280010, 2, enc),
        usEl(0x00280100, 16, enc),
      ]);
      expect(() => fromAttributes(attributes), imageError('Columns'));
    });

    test('Bits Allocated is required', () {
      final attributes = concat([
        usEl(0x00280002, 1, enc),
        strEl(0x00280004, 'CS', 'MONOCHROME2', enc),
        usEl(0x00280010, 2, enc),
        usEl(0x00280011, 2, enc),
      ]);
      expect(() => fromAttributes(attributes), imageError('Bits Allocated'));
    });

    test('Photometric Interpretation is required', () {
      final attributes = concat([
        usEl(0x00280002, 1, enc),
        usEl(0x00280010, 2, enc),
        usEl(0x00280011, 2, enc),
        usEl(0x00280100, 16, enc),
      ]);
      expect(() => fromAttributes(attributes), imageError('Photometric'));
    });

    test('zero Rows or Columns', () {
      expect(
        () => fromAttributes(imageElements(enc, rows: 0)),
        imageError('Rows'),
      );
      expect(
        () => fromAttributes(imageElements(enc, cols: 0)),
        imageError('Columns'),
      );
    });

    test('Bits Stored above Bits Allocated', () {
      expect(
        () => fromAttributes(
            imageElements(enc, bitsAllocated: 8, bitsStored: 12)),
        imageError('Bits Stored'),
      );
    });

    test('High Bit that does not fit', () {
      expect(
        () => fromAttributes(imageElements(enc, bitsStored: 12, highBit: 10)),
        imageError('High Bit'),
      );
      expect(
        () => fromAttributes(imageElements(enc, bitsStored: 12, highBit: 16)),
        imageError('High Bit'),
      );
    });

    test('Number of Frames below 1', () {
      expect(
        () => fromAttributes(imageElements(enc, frames: 0)),
        imageError('Number of Frames'),
      );
    });

    test('Samples per Pixel below 1', () {
      expect(
        () => fromAttributes(imageElements(enc, samples: 0)),
        imageError('Samples'),
      );
    });

    test('the attributes are exposed', () {
      final image = fromAttributes(
        imageElements(
          enc,
          rows: 3,
          cols: 5,
          bitsAllocated: 16,
          bitsStored: 12,
          highBit: 11,
          pixelRepresentation: 1,
          photometric: 'MONOCHROME1',
          frames: 4,
        ),
      );
      expect(image.rows, 3);
      expect(image.columns, 5);
      expect(image.samplesPerPixel, 1);
      expect(image.bitsAllocated, 16);
      expect(image.bitsStored, 12);
      expect(image.highBit, 11);
      expect(image.isSigned, isTrue);
      expect(image.photometricInterpretation, 'MONOCHROME1');
      expect(image.planarConfiguration, 0);
      expect(image.frameCount, 4);
      expect(image.isColor, isFalse);
      expect(image.tags.hasPixelData, isTrue);
    });
  });

  group('unsupported or damaged native pixel data', () {
    test('1 bit pixels are reported when decoding, not when opening', () {
      final image = fromAttributes(imageElements(enc, bitsAllocated: 1));
      expect(image.bitsAllocated, 1);
      expect(() => image.decodeFrame(0), imageError('Bits Allocated 1'));
      expect(() => image.encodedFrame(0), imageError('Bits Allocated 1'));
    });

    test('64 bit pixels are not supported', () {
      final image = fromAttributes(imageElements(enc, bitsAllocated: 64));
      expect(() => image.decodeFrame(0), imageError('Bits Allocated 64'));
    });

    test('truncated pixel data', () {
      final image = fromAttributes(
        imageElements(enc, rows: 4, cols: 4),
        pixels: List.filled(20, 0), // needs 32
      );
      expect(() => image.decodeFrame(0), imageError('truncated'));
      expect(() => image.renderRgba(0), imageError('truncated'));
    });

    test('empty pixel data', () {
      final image = fromAttributes(imageElements(enc), pixels: const []);
      expect(() => image.decodeFrame(0), imageError('truncated'));
    });

    test('later frames missing', () {
      final image = fromAttributes(
        imageElements(enc, frames: 3),
        pixels: List.filled(16, 0), // two frames of 8 bytes
      );
      expect(image.decodeFrame(1).width, 2);
      expect(() => image.decodeFrame(2), imageError('truncated'));
    });

    test('an unknown Photometric Interpretation', () {
      final image = fromAttributes(
        imageElements(enc,
            photometric: 'YBR_PARTIAL_420', samples: 3, bitsAllocated: 8),
        pixels: List.filled(64, 0),
      );
      expect(
        () => image.decodeFrame(0),
        imageError('YBR_PARTIAL_420'),
      );
    });

    test('RGB with one sample per pixel', () {
      final image = fromAttributes(imageElements(enc, photometric: 'RGB'));
      expect(() => image.decodeFrame(0), imageError('3 samples'));
    });

    test('MONOCHROME2 with three samples per pixel', () {
      final image = fromAttributes(imageElements(enc, samples: 3));
      expect(() => image.decodeFrame(0), imageError('1 sample'));
    });

    test('YBR_FULL_422 deeper than 8 bits', () {
      final image = fromAttributes(
        imageElements(enc, samples: 3, photometric: 'YBR_FULL_422'),
        pixels: List.filled(64, 0),
      );
      expect(() => image.decodeFrame(0), imageError('YBR_FULL_422'));
    });

    test('a frame above the size limit', () {
      final image = fromAttributes(
        imageElements(enc, rows: 60000, cols: 60000, bitsAllocated: 32),
      );
      expect(() => image.decodeFrame(0), imageError('too large'));
    });

    test('compressed pixel data with a native layout', () {
      final image = encapsulatedImage(
        rleSyntax,
        nativePixelData(List.filled(16, 1), enc),
      );
      expect(() => image.decodeFrame(0), imageError());
    });

    test('RLE with YBR_FULL_422 is refused', () {
      final image = encapsulatedImage(
        rleSyntax,
        encapsulatedPixelData([
          rleFrame([List.filled(4, 1)], 1)
        ], enc),
        bitsAllocated: 8,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL_422',
      );
      expect(() => image.decodeFrame(0), imageError('YBR_FULL_422'));
    });
  });

  group('never a RangeError, whatever the bytes', () {
    final random = Random(99);

    Uint8List palette() => imageFile(
          explicitLeSyntax,
          imageElements(
            enc,
            bitsAllocated: 8,
            photometric: 'PALETTE COLOR',
            rows: 4,
            cols: 4,
            extra: [
              paletteElements(
                enc,
                red: List.generate(256, (i) => i * 256),
                green: List.generate(256, (i) => i * 100),
                blue: List.generate(256, (i) => 65535 - i),
                first: 0,
              ),
            ],
          ),
          nativePixelData(List.generate(16, (i) => i * 3), enc, vr: 'OB'),
        );

    final samples = <String, Uint8List>{
      'native 16 bit': imageFile(
        explicitLeSyntax,
        imageElements(enc, rows: 4, cols: 4, bitsStored: 12),
        nativePixelData(packSamples(List.generate(16, (i) => i * 100), 2), enc),
      ),
      'native big endian RGB': imageFile(
        explicitBeSyntax,
        imageElements(
          Enc.explicitBe,
          rows: 4,
          cols: 4,
          bitsAllocated: 8,
          samples: 3,
          photometric: 'YBR_FULL_422',
        ),
        nativePixelData(
          List.generate(32, (i) => i * 5),
          Enc.explicitBe,
        ),
      ),
      'palette': palette(),
      'RLE': imageFile(
        rleSyntax,
        imageElements(enc, rows: 4, cols: 4, bitsAllocated: 8),
        encapsulatedPixelData([
          rleFrame([List.generate(16, (i) => i * 9)], 1),
        ], enc),
      ),
      'JPEG Lossless': imageFile(
        jpegLosslessSyntax,
        imageElements(enc, rows: 4, cols: 4),
        encapsulatedPixelData([
          encodeJpegLossless(
            List.generate(16, (i) => i * 700),
            width: 4,
            height: 4,
            predictor: 4,
            restartInterval: 4,
          ),
        ], enc),
      ),
      'multi-frame with offsets': imageFile(
        jpegLosslessSyntax,
        imageElements(enc, rows: 2, cols: 2, frames: 2),
        encapsulatedWithTable(
          [
            encodeJpegLossless([1, 2, 3, 4], width: 2, height: 2),
            encodeJpegLossless([5, 6, 7, 8], width: 2, height: 2),
          ],
          [
            0,
            8 + encodeJpegLossless([1, 2, 3, 4], width: 2, height: 2).length,
          ],
          enc,
        ),
      ),
    };

    samples.forEach((name, good) {
      test('damaged $name', () {
        for (var round = 0; round < 400; round++) {
          final bad = Uint8List.fromList(good);
          for (var k = 0; k < 1 + random.nextInt(4); k++) {
            // Mostly the part after the preamble, so headers get hit too.
            bad[132 + random.nextInt(bad.length - 132)] = random.nextInt(256);
          }
          final cut = random.nextInt(5) == 0
              ? 132 + random.nextInt(bad.length - 132)
              : bad.length;
          try {
            final image = DicomImage.parse(Uint8List.sublistView(bad, 0, cut));
            for (var f = 0; f < image.frameCount.clamp(1, 4); f++) {
              image.renderRgba(f);
            }
          } on DicomParseException {
            // the parser refused it
          } on DicomImageException {
            // the image code refused it
          }
        }
      });
    });
  });
}

/// The encoding that goes with a native transfer syntax.
Enc syntaxEnc(String uid) {
  switch (uid) {
    case '1.2.840.10008.1.2':
      return Enc.implicitLe;
    case '1.2.840.10008.1.2.2':
      return Enc.explicitBe;
    default:
      return Enc.explicitLe;
  }
}
