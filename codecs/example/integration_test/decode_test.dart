import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';
import 'package:dicom_tags_codecs_example/decode.dart';
import 'package:dicom_tags_codecs_example/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

int texture(int x, int y, int c, int bits) =>
    ((x * 5 + y * 3 + c * 40) ^ ((x * y) >> 3 & 15)) & ((1 << bits) - 1);

Future<Uint8List> asset(String name) async {
  final data = await rootBundle.load('assets/$name');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the native library loads and reports OpenJPEG', (tester) async {
    expect(isJpeg2000Supported, isTrue);
    expect(openJpegVersion, '2.5.4');
  });

  testWidgets('decodes an RGB JPEG 2000 DICOM exactly (YBR_RCT to RGB)', (
    tester,
  ) async {
    final frame = renderFrame(await asset('dicom_rgb8_rct.dcm'), 0);
    expect([frame.width, frame.height], [61, 47]);
    for (var y = 0; y < 47; y += 3) {
      for (var x = 0; x < 61; x += 2) {
        final o = (y * 61 + x) * 4;
        expect(
          [frame.rgba[o], frame.rgba[o + 1], frame.rgba[o + 2]],
          [texture(x, y, 0, 8), texture(x, y, 1, 8), texture(x, y, 2, 8)],
        );
      }
    }
  });

  testWidgets('decodes High-Throughput JPEG 2000 on a worker isolate', (
    tester,
  ) async {
    final frame = await renderFrameInIsolate(
      await asset('dicom_ht_gray8.dcm'),
      0,
    );
    expect(frame.rgba.length, 61 * 47 * 4);
    // Grayscale renders as R == G == B and is not a flat image.
    expect(frame.rgba[0], frame.rgba[1]);
    expect(frame.rgba.toSet().length, greaterThan(20));
  });

  testWidgets('the example app shows a sample', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    await tester.tap(find.text('RGB, YBR_RCT, JPEG 2000 lossless'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(find.byKey(const Key('frame')), findsOneWidget);
    expect(find.textContaining('61 x 47'), findsOneWidget);
  });
}
