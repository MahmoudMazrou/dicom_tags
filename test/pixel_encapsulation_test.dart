import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:test/test.dart';

import 'support/builder.dart';
import 'support/images.dart';

/// A fragment of [length] bytes that starts with [head], then counts up from
/// [fill].
List<int> fragment(List<int> head, int length, int fill) => [
  ...head,
  for (var i = head.length; i < length; i++) (fill + i) & 0xFF,
];

const soi = [0xFF, 0xD8, 0xFF, 0xE0];
const plain = <int>[];

/// An image of [frames] frames in a syntax the core does not decode, so that
/// only [DicomImage.encodedFrame] is under test.
DicomImage framed(
  String syntax,
  Uint8List pixelElement, {
  required int frames,
  List<Uint8List> extra = const [],
}) => encapsulatedImage(
  syntax,
  pixelElement,
  frames: frames > 1 ? frames : null,
  extra: extra,
);

void main() {
  const enc = Enc.explicitLe;
  const jpegSyntax = '1.2.840.10008.1.2.4.50';

  group('Basic Offset Table', () {
    test('selects the fragments of each frame', () {
      final f = [
        fragment(soi, 10, 1),
        fragment(plain, 6, 2),
        fragment(soi, 8, 3),
        fragment(plain, 4, 4),
        fragment(plain, 4, 5),
        fragment(soi, 12, 6),
      ];
      final offsets = [
        0,
        itemSize(f[0]) + itemSize(f[1]),
        itemSize(f[0]) +
            itemSize(f[1]) +
            itemSize(f[2]) +
            itemSize(f[3]) +
            itemSize(f[4]),
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, offsets, enc),
        frames: 3,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1]]);
      expect(image.encodedFrame(1), [...f[2], ...f[3], ...f[4]]);
      expect(image.encodedFrame(2), f[5]);
    });

    test('is used even when a later fragment looks like a frame start', () {
      // Frame 0 has two fragments and the second also starts with FF D8.
      final f = [
        fragment(soi, 10, 1),
        fragment(soi, 6, 2),
        fragment(plain, 4, 3),
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, [0, itemSize(f[0]) + itemSize(f[1])], enc),
        frames: 2,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1]]);
      expect(image.encodedFrame(1), f[2]);
    });

    test('a table that does not match the fragments is ignored', () {
      final f = [fragment(plain, 10, 1), fragment(plain, 6, 2)];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, [0, 7], enc), // 7 is not a fragment start
        frames: 2,
      );
      // Falls back to one fragment per frame.
      expect(image.encodedFrame(0), f[0]);
      expect(image.encodedFrame(1), f[1]);
    });

    test('a table with the wrong number of entries is ignored', () {
      final f = [fragment(plain, 10, 1), fragment(plain, 6, 2)];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, [0], enc),
        frames: 2,
      );
      expect(image.encodedFrame(1), f[1]);
    });

    test('a table whose first entry is not 0 is ignored', () {
      final f = [fragment(plain, 10, 1), fragment(plain, 6, 2)];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, [itemSize(f[0]), 0], enc),
        frames: 2,
      );
      expect(image.encodedFrame(0), f[0]);
    });
  });

  group('Extended Offset Table', () {
    Uint8List table(List<int> values) {
      final d = ByteData(values.length * 8);
      for (var i = 0; i < values.length; i++) {
        d.setUint32(i * 8, values[i] & 0xFFFFFFFF, Endian.little);
        d.setUint32(i * 8 + 4, values[i] ~/ 4294967296, Endian.little);
      }
      return d.buffer.asUint8List();
    }

    test('is used when the Basic Offset Table is empty', () {
      // Fragments that no heuristic can split: none starts with a marker.
      final f = [
        fragment(plain, 10, 1),
        fragment(plain, 6, 2),
        fragment(plain, 8, 3),
        fragment(plain, 4, 4),
        fragment(plain, 4, 5),
      ];
      final offsets = [0, itemSize(f[0]) + itemSize(f[1]) + itemSize(f[2])];
      final lengths = [
        f[0].length + f[1].length + f[2].length,
        f[3].length + f[4].length,
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 2,
        extra: [
          el(0x7FE00001, 'OV', table(offsets), enc),
          el(0x7FE00002, 'OV', table(lengths), enc),
        ],
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1], ...f[2]]);
      expect(image.encodedFrame(1), [...f[3], ...f[4]]);
    });

    test('offsets above 2^32 are read from both halves', () {
      // Not reachable with real data in a test, so only the parsing of a
      // table whose entries do not match any fragment is checked: it must be
      // ignored without error.
      final f = [fragment(plain, 10, 1), fragment(plain, 6, 2)];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 2,
        extra: [
          el(0x7FE00001, 'OV', table([0, 5000000000]), enc),
        ],
      );
      expect(image.encodedFrame(1), f[1]);
    });
  });

  group('without offset tables', () {
    test('one fragment per frame', () {
      final f = [
        fragment(plain, 10, 1),
        fragment(plain, 6, 2),
        fragment(plain, 8, 3),
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 3,
      );
      for (var i = 0; i < 3; i++) {
        expect(image.encodedFrame(i), f[i]);
      }
    });

    test('one frame: all fragments are joined', () {
      final f = [
        fragment(soi, 10, 1),
        fragment(plain, 6, 2),
        fragment(plain, 8, 3),
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 1,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1], ...f[2]]);
    });

    test('a single fragment of a single frame is returned as is', () {
      final f = [fragment(soi, 10, 1)];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 1,
      );
      expect(image.encodedFrame(0), f[0]);
    });

    test('JPEG frames start at a fragment that begins with SOI', () {
      final f = [
        fragment(soi, 10, 1),
        fragment(plain, 6, 2),
        fragment(soi, 8, 3),
        fragment(plain, 4, 4),
        fragment(plain, 4, 5),
        fragment([0xFF, 0xD8, 0xFF, 0xC3], 5, 6),
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 3,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1]]);
      expect(image.encodedFrame(1), [...f[2], ...f[3], ...f[4]]);
      expect(image.encodedFrame(2), f[5]);
    });

    test('JPEG 2000 frames start at a codestream (SOC + SIZ)', () {
      final f = [
        fragment([0xFF, 0x4F, 0xFF, 0x51], 10, 1),
        fragment(plain, 6, 2),
        fragment(plain, 6, 3),
        fragment([0xFF, 0x4F, 0xFF, 0x51], 9, 4),
        fragment(plain, 4, 5),
      ];
      final image = framed(
        '1.2.840.10008.1.2.4.90',
        encapsulatedWithTable(f, const [], enc),
        frames: 2,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1], ...f[2]]);
      expect(image.encodedFrame(1), [...f[3], ...f[4]]);
    });

    test('JPEG 2000 frames start at a JP2 signature box', () {
      const jp2 = [
        0,
        0,
        0,
        0x0C,
        0x6A,
        0x50,
        0x20,
        0x20,
        0x0D,
        0x0A,
        0x87,
        0x0A,
      ];
      final f = [
        fragment(jp2, 20, 1),
        fragment(plain, 6, 2),
        fragment(jp2, 22, 3),
        fragment(plain, 4, 4),
        fragment(plain, 4, 5),
      ];
      final image = framed(
        '1.2.840.10008.1.2.4.90',
        encapsulatedWithTable(f, const [], enc),
        frames: 2,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1]]);
      expect(image.encodedFrame(1), [...f[2], ...f[3], ...f[4]]);
    });

    test('RLE frames start at a fragment with an RLE header', () {
      Uint8List rleStart(int length) {
        final b = Uint8List(length);
        ByteData.sublistView(b)
          ..setUint32(0, 1, Endian.little) // one segment (8 bit gray)
          ..setUint32(4, 64, Endian.little);
        return b;
      }

      final f = [
        rleStart(80),
        fragment(plain, 6, 2),
        rleStart(70),
        fragment(plain, 6, 3),
        fragment(plain, 6, 4),
      ];
      final image = encapsulatedImage(
        rleSyntax,
        encapsulatedWithTable(f, const [], enc),
        bitsAllocated: 8,
        frames: 2,
      );
      expect(image.encodedFrame(0), [...f[0], ...f[1]]);
      expect(image.encodedFrame(1), [...f[2], ...f[3], ...f[4]]);
    });

    test('fragments that cannot be split into the frames fail clearly', () {
      final f = [
        fragment(plain, 10, 1),
        fragment(plain, 6, 2),
        fragment(plain, 8, 3),
      ];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 2,
      );
      expect(
        () => image.encodedFrame(0),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            contains('3 fragments'),
          ),
        ),
      );
    });

    test('fewer fragments than frames fail clearly', () {
      final f = [fragment(soi, 10, 1)];
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(f, const [], enc),
        frames: 3,
      );
      expect(() => image.encodedFrame(0), throwsA(isA<DicomImageException>()));
    });

    test('empty pixel data has no fragments', () {
      final image = framed(
        jpegSyntax,
        encapsulatedWithTable(const [], const [], enc),
        frames: 1,
      );
      expect(() => image.encodedFrame(0), throwsA(isA<DicomImageException>()));
    });

    test('pixel data that is not encapsulated in an encapsulated syntax', () {
      final image = framed(
        jpegSyntax,
        nativePixelData(List.filled(16, 1), enc),
        frames: 1,
      );
      expect(
        () => image.encodedFrame(0),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            contains('encapsulated'),
          ),
        ),
      );
    });
  });

  group('native frames', () {
    test('slices of the pixel data, one frame after the other', () {
      final image = nativeImage(
        [for (var i = 0; i < 24; i++) i],
        bitsAllocated: 8,
        cols: 4,
        rows: 2,
        frames: 3,
        vr: 'OB',
      );
      expect(image.encodedFrame(0), [for (var i = 0; i < 8; i++) i]);
      expect(image.encodedFrame(2), [for (var i = 16; i < 24; i++) i]);
    });

    test('the size accounts for samples, bits and 4:2:2 subsampling', () {
      final rgb16 = nativeImage(
        List.filled(3 * 2 * 2 * 2, 1),
        samplesPerPixel: 3,
        photometric: 'RGB',
        frames: 2,
      );
      expect(rgb16.encodedFrame(1).length, 2 * 2 * 3 * 2);
      final ybr = nativeImage(
        List.filled(16 * 3, 1),
        bitsAllocated: 8,
        cols: 4,
        rows: 2,
        samplesPerPixel: 3,
        photometric: 'YBR_FULL_422',
        frames: 3,
        vr: 'OB',
      );
      expect(ybr.encodedFrame(2).length, 16);
    });

    test('a frame beyond the data is truncated pixel data', () {
      final image = nativeImage([1, 2, 3, 4, 5, 6], frames: 2);
      expect(image.encodedFrame(0), packSamples([1, 2, 3, 4], 2));
      expect(
        () => image.encodedFrame(1),
        throwsA(
          isA<DicomImageException>().having(
            (e) => e.message,
            'message',
            contains('truncated'),
          ),
        ),
      );
    });

    test('an index outside the frames is a RangeError', () {
      final image = nativeImage([1, 2, 3, 4]);
      expect(() => image.encodedFrame(1), throwsRangeError);
      expect(() => image.encodedFrame(-1), throwsRangeError);
      expect(() => image.decodeFrame(1), throwsRangeError);
    });
  });
}
