// Decodes real JPEG 2000 DICOM files and compares them with a reference
// produced by pydicom and pylibjpeg-openjpeg.
//
// Run with the directory that holds the files and an `expected.txt` with lines
// `name frames bytes sum weightedSum` (or `name ERROR` for files that must be
// rejected), for example:
//
//   flutter test integration_test/real_files_test.dart -d <device> \
//       --dart-define=J2K_DIR=/path/to/dir
//
// The test is skipped when J2K_DIR is not set. The files are not part of the
// package.
import 'dart:io';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const dir = String.fromEnvironment('J2K_DIR');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('real files match the reference decoder', (tester) async {
    final expected = File('$dir/expected.txt').readAsLinesSync();
    final threads = const int.fromEnvironment('J2K_THREADS', defaultValue: 1);
    final decoder = DicomJpeg2000Decoder(threads: threads);
    final failures = <String>[];
    var totalMs = 0.0;
    for (final line in expected.where((l) => l.trim().isNotEmpty)) {
      final parts = line.split(' ');
      final name = parts[0];
      final sw = Stopwatch()..start();
      try {
        final image = DicomImage.parse(File('$dir/$name').readAsBytesSync());
        final info = image.pixelInfo;
        var s1 = 0, s2 = 0, index = 0, frames = 0;
        final decode = Stopwatch();
        for (var f = 0; f < image.frameCount; f++) {
          final encoded = image.encodedFrame(f);
          decode.start();
          final out = decoder.decode(info, encoded);
          decode.stop();
          final p = out.pixels;
          for (var i = 0; i < p.length; i++) {
            final b = p[i];
            s1 += b;
            s2 += (index + i) * b;
          }
          index += p.length;
          frames++;
        }
        s1 &= 0xFFFFFFFF;
        s2 &= 0xFFFFFFFF;
        totalMs += decode.elapsedMicroseconds / 1000;
        final ok =
            parts[1] != 'ERROR' &&
            frames == int.parse(parts[1]) &&
            index == int.parse(parts[2]) &&
            s1 == int.parse(parts[3]) &&
            s2 == int.parse(parts[4]);
        // ignore: avoid_print
        print(
          '${ok ? 'OK    ' : 'WRONG '} $name frames=$frames '
          'decode=${(decode.elapsedMicroseconds / 1000).toStringAsFixed(0)} ms '
          '(${(decode.elapsedMicroseconds / 1000 / frames).toStringAsFixed(1)} ms/frame) '
          'sw=${sw.elapsedMilliseconds}',
        );
        if (!ok) failures.add('$name differs from the reference');
      } catch (e) {
        final shouldFail = parts[1] == 'ERROR';
        // ignore: avoid_print
        print(
          '${shouldFail ? 'OK    ' : 'ERROR '} $name -> '
          '${'$e'.split('\n').first}',
        );
        if (!shouldFail) failures.add('$name: $e');
      }
    }
    // ignore: avoid_print
    print(
      'total decode time ${totalMs.toStringAsFixed(0)} ms, threads=$threads',
    );
    expect(failures, isEmpty);
  });
}
