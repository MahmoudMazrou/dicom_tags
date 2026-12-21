// ignore_for_file: avoid_print
import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';

import '../test/support/builder.dart';
import '../test/support/jpeg_dct_encoder.dart';
import '../test/support/jpeg_lossless_encoder.dart';
import '../test/support/jpeg_ls_encoder.dart';
import '../test/support/rle_encoder.dart';

/// Measures decoding and rendering of a synthetic 512 x 512, 16 bit frame,
/// and decoding of lossy JPEG and JPEG-LS frames.
///
/// Run with: `dart run benchmark/render_benchmark.dart`
/// (use `dart compile exe` for AOT numbers).
void main() {
  const size = 512;
  final random = Random(1);
  // A smooth gradient with noise, like CT values (-1024 to about 3000).
  final samples = [
    for (var y = 0; y < size; y++)
      for (var x = 0; x < size; x++)
        ((x + y) * 3 + random.nextInt(40) + 28000) & 0xFFFF,
  ];

  const enc = Enc.explicitLe;
  final attributes = imageElements(enc, rows: size, cols: size, bitsStored: 12);

  DicomImage build(String syntax, Uint8List pixelElement) =>
      DicomImage.parse(imageFile(syntax, attributes, pixelElement));

  final native = build(
    '1.2.840.10008.1.2.1',
    nativePixelData(packSamples(samples, 2), enc),
  );
  final rle = build(
    '1.2.840.10008.1.2.5',
    encapsulatedPixelData([
      rleFrame([samples], 2),
    ], enc),
  );
  final jpeg = build(
    '1.2.840.10008.1.2.4.70',
    encapsulatedPixelData([
      encodeJpegLossless(
        samples,
        width: size,
        height: size,
        predictor: 1,
      ),
    ], enc),
  );

  // JPEG-LS of the same samples.
  final jls = build(
    '1.2.840.10008.1.2.4.80',
    encapsulatedPixelData([
      encodeJpegLs([samples], width: size, height: size, precision: 16),
    ], enc),
  );

  // Baseline JPEG: 512 x 512 gray, and a 1536 x 1152 color photograph-like
  // frame (YBR_FULL_422).
  List<int> smooth(int w, int h, int seed) => [
        for (var y = 0; y < h; y++)
          for (var x = 0; x < w; x++)
            (128 +
                    70 * sin(x / (23.0 + seed)) * cos(y / (31.0 + seed)) +
                    random.nextInt(9))
                .round()
                .clamp(0, 255),
      ];
  final grayJpeg = DicomImage.parse(
    imageFile(
      '1.2.840.10008.1.2.4.50',
      imageElements(enc, rows: size, cols: size, bitsAllocated: 8),
      encapsulatedPixelData([
        encodeJpegBaseline([smooth(size, size, 0)], width: size, height: size),
      ], enc),
    ),
  );
  const cw = 1536;
  const ch = 1152;
  final colorJpeg = DicomImage.parse(
    imageFile(
      '1.2.840.10008.1.2.4.50',
      imageElements(
        enc,
        rows: ch,
        cols: cw,
        bitsAllocated: 8,
        samples: 3,
        photometric: 'YBR_FULL_422',
        planar: 0,
      ),
      encapsulatedPixelData([
        encodeJpegBaseline(
          [smooth(cw, ch, 0), smooth(cw, ch, 9), smooth(cw, ch, 17)],
          width: cw,
          height: ch,
        ),
      ], enc),
    ),
  );

  print('Frame   : $size x $size, 16 bit allocated, 12 bit stored '
      '(${samples.length} pixels)');
  final frame = native.decodeFrame(0);

  var sink = 0;
  sink += _time('decode native      ', 100, () => native.decodeFrame(0).width);
  sink += _time('decode RLE         ', 50, () => rle.decodeFrame(0).width);
  sink += _time('decode JPEG Lossless', 20, () => jpeg.decodeFrame(0).width);
  sink += _time('decode JPEG-LS 16b  ', 10, () => jls.decodeFrame(0).width);
  sink += _time(
    'decode JPEG gray   ',
    20,
    () => grayJpeg.decodeFrame(0).width,
  );
  sink += _time(
    'decode JPEG YBR 1536x1152',
    5,
    () => colorJpeg.decodeFrame(0).width,
  );
  sink += _time(
    'toRgba (window)    ',
    200,
    () => frame.toRgba(window: DicomWindow.lung).length,
  );
  sink += _time(
    'range + autoWindow ',
    200,
    () => DicomFrame.monochrome(
      width: size,
      height: size,
      values: frame.values!,
    ).autoWindow.width.toInt(),
  );
  sink += _time(
    'renderRgba (native)',
    100,
    () => native.renderRgba(0, window: DicomWindow.bone).length,
  );
  final wide = DicomFrame.monochrome(
    width: size,
    height: size,
    values: Int32List.fromList([
      for (final v in samples) v * 100000, // above 16 bits: no table
    ]),
  );
  sink += _time(
    'toRgba (32 bit)    ',
    50,
    () => wide.toRgba(window: const DicomWindow(1000000000, 2000000000)).length,
  );
  if (sink < 0) print(sink); // Keeps the loops from being optimised away.
}

int _time(String label, int runs, int Function() work) {
  var sink = 0;
  for (var i = 0; i < runs ~/ 4 + 1; i++) {
    sink += work();
  }
  final watch = Stopwatch()..start();
  for (var i = 0; i < runs; i++) {
    sink += work();
  }
  watch.stop();
  final ms = watch.elapsedMicroseconds / runs / 1000;
  print('$label: ${ms.toStringAsFixed(2)} ms per frame ($runs runs)');
  return sink;
}
