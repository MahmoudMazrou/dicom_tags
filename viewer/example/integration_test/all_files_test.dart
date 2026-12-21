// Opens every DICOM file in a folder on the device and shows every frame
// through DicomViewerController, the same path the viewer widget uses: core
// codecs on a background isolate, the native JPEG 2000 decoder, the engine
// JPEG codec as a fallback, windowing and the conversion to a ui.Image.
//
// Put the files on the device with tool/push_samples.sh, then run:
//
//   flutter test integration_test/all_files_test.dart -d <device> --no-uninstall
//
// Files are read from DICOM_DIR when it is set
// (--dart-define=DICOM_DIR=/path/on/device), otherwise from the folder that
// push_samples.sh fills: `dicom` in the app documents directory
// (getApplicationDocumentsDirectory). Every subfolder is a study in the
// summary, with a checksum of the decoded pixels of the whole study to compare
// with another platform. The test fails when a file with pixel data cannot be
// shown.
//
// Every frame is also drawn on the screen by a DicomViewer, with the study,
// file and frame numbers on top, so the run can be watched on the device.
import 'dart:async';
import 'dart:io';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_viewer/dicom_tags_viewer.dart';
import 'package:dicom_tags_viewer_example/decoders.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

const _dirDefine = String.fromEnvironment('DICOM_DIR');

Future<Directory> _samplesDir() async {
  if (_dirDefine.isNotEmpty) return Directory(_dirDefine);
  final base = await getApplicationDocumentsDirectory();
  return Directory('${base.path}/dicom');
}

/// What the screen shows: the controller of the current file and a caption.
typedef _Screen = ({DicomViewerController? controller, String caption});

final ValueNotifier<_Screen> _screen = ValueNotifier((
  controller: null,
  caption: 'Starting',
));

/// The app shown during the run.
class _Stage extends StatelessWidget {
  const _Stage();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: ValueListenableBuilder<_Screen>(
          valueListenable: _screen,
          builder: (context, screen, _) => Stack(
            fit: StackFit.expand,
            children: [
              if (screen.controller case final controller?)
                DicomViewer(controller: controller),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SafeArea(
                  child: Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      screen.caption,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The controller on the screen. It stays there until the next file has a
/// frame ready, so the screen never goes blank between files.
DicomViewerController? _shown;

/// Puts [controller] on the screen and disposes the one it replaces.
Future<void> _present(DicomViewerController controller, String caption) async {
  _screen.value = (controller: controller, caption: caption);
  if (identical(_shown, controller)) return;
  await _drawn();
  _shown?.dispose();
  _shown = controller;
}

/// Waits until the current screen is drawn (or a short time at most).
Future<void> _drawn() => SchedulerBinding.instance.endOfFrame.timeout(
  const Duration(milliseconds: 200),
  onTimeout: () {},
);

/// What happened to one file.
class _Result {
  _Result(this.study, this.name);

  final String study;
  final String name;
  String modality = '';
  String syntax = '';
  String photometric = '';
  String size = '';
  int frames = 0;
  int shown = 0;
  int milliseconds = 0;
  int checksum = 0;
  bool skipped = false;
  String? error;
}

/// Folds the decoded values of [frame] into [hash] (32-bit, order dependent).
int _fold(int hash, DicomFrame frame) {
  final List<int> data = frame.values ?? frame.rgb!;
  var h = hash;
  for (var i = 0; i < data.length; i++) {
    h = (h * 31 + data[i]) & 0xFFFFFFFF;
  }
  return h;
}

/// Shows frame [index] and waits until it is on screen or fails.
Future<void> _show(DicomViewerController controller, int index) {
  bool done() =>
      controller.error != null ||
      (!controller.isLoading &&
          controller.renderedFrameIndex == index &&
          controller.renderedImage != null);
  if (index != controller.frameIndex) controller.setFrame(index);
  if (done()) return Future.value();
  final completer = Completer<void>();
  void listener() {
    if (done() && !completer.isCompleted) completer.complete();
  }

  controller.addListener(listener);
  return completer.future
      .timeout(const Duration(minutes: 2))
      .whenComplete(() => controller.removeListener(listener));
}

Future<_Result> _check(File file, String study, String caption) async {
  final result = _Result(study, file.uri.pathSegments.last);
  final bytes = await file.readAsBytes();
  final DicomTags tags;
  try {
    tags = DicomTags.parse(bytes, stopBeforePixelData: false);
  } catch (e) {
    if (DicomTags.isDicom(bytes)) {
      result.error = 'parse: $e';
    } else {
      result.skipped = true;
    }
    return result;
  }
  if (!tags.hasPixelData) {
    // DICOMDIR, structured reports and the like have nothing to show.
    result.skipped = true;
    return result;
  }
  result
    ..modality = tags.modality ?? ''
    ..syntax = tags.transferSyntaxUid ?? ''
    ..photometric = tags.photometricInterpretation ?? ''
    ..size = '${tags.columns}x${tags.rows}';

  final controller = DicomViewerController(decoders: appDecoders);
  final clock = Stopwatch()..start();
  try {
    await controller.loadBytes(bytes);
    result.frames = controller.frameCount;
    for (var i = 0; i < controller.frameCount; i++) {
      await _show(controller, i);
      final error = controller.error;
      if (error != null) {
        result.error = 'frame $i: $error';
        break;
      }
      clock.stop();
      await _present(
        controller,
        controller.frameCount > 1
            ? '$caption\nframe ${i + 1} of ${controller.frameCount}'
            : caption,
      );
      clock.start();
      final frame = controller.frame!;
      final image = controller.renderedImage!;
      if (image.width != frame.width || image.height != frame.height) {
        result.error =
            'frame $i: rendered ${image.width}x${image.height}, '
            'decoded ${frame.width}x${frame.height}';
        break;
      }
      clock.stop();
      result.checksum = _fold(result.checksum, frame);
      clock.start();
      result.shown++;
    }
    if (controller.frameCount == 0 && result.error == null) {
      result.error = 'no frames';
    }
  } catch (e) {
    result.error = '$e';
  } finally {
    result.milliseconds = clock.elapsedMilliseconds;
    // A controller that never reached the screen is not needed any more.
    if (!identical(_shown, controller)) controller.dispose();
  }
  return result;
}

String _pad(Object value, int width) => '$value'.padRight(width);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Draw frames as they are scheduled, so the run is visible on the screen.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('every file in the samples folder is shown', (tester) async {
    final dir = await _samplesDir();
    expect(
      dir.existsSync(),
      isTrue,
      reason: '${dir.path} not found: run tool/push_samples.sh first',
    );
    final files =
        dir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => !f.uri.pathSegments.last.startsWith('.'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, isNotEmpty, reason: '${dir.path} is empty');

    await tester.pumpWidget(const _Stage());
    final results = <_Result>[];
    final total = <String, int>{};
    for (final file in files) {
      final relative = file.path.substring(dir.path.length + 1);
      final slash = relative.indexOf('/');
      final study = slash < 0 ? '.' : relative.substring(0, slash);
      total[study] = (total[study] ?? 0) + 1;
    }
    await tester.runAsync(() async {
      final seen = <String, int>{};
      for (final file in files) {
        final relative = file.path.substring(dir.path.length + 1);
        final slash = relative.indexOf('/');
        final study = slash < 0 ? '.' : relative.substring(0, slash);
        seen[study] = (seen[study] ?? 0) + 1;
        final failed = results.where((r) => r.error != null).length;
        final caption =
            '${study.toUpperCase()}  file ${seen[study]} of ${total[study]}'
            '   (all: ${results.length + 1} of ${files.length}, '
            'failed: $failed)';
        final result = await _check(file, study, caption);
        results.add(result);
        if (result.error != null) {
          // ignore: avoid_print
          print('FAILED $relative: ${result.error}');
        }
      }
      // Leave the result on the screen for a moment, then clean up.
      final failed = results.where((r) => r.error != null).length;
      final frames = results.fold<int>(0, (s, r) => s + r.shown);
      _screen.value = (
        controller: _shown,
        caption:
            'Done: ${results.length} files, $frames frames, '
            '$failed failed',
      );
      await Future<void>.delayed(const Duration(seconds: 3));
      _screen.value = (controller: null, caption: 'Done');
      await _drawn();
      _shown?.dispose();
      _shown = null;
    });

    // One line per study, then one per distinct format inside it.
    final lines = <String>[
      '${_pad('study', 8)}${_pad('files', 7)}${_pad('frames', 8)}'
          '${_pad('failed', 8)}${_pad('skipped', 9)}${_pad('ms/frame', 10)}'
          'checksum',
    ];
    final studies = {for (final r in results) r.study};
    for (final study in studies) {
      final rs = results.where((r) => r.study == study).toList();
      final images = rs.where((r) => !r.skipped).toList();
      final frames = images.fold<int>(0, (s, r) => s + r.shown);
      final ms = images.fold<int>(0, (s, r) => s + r.milliseconds);
      final checksum = images.fold<int>(
        0,
        (s, r) => (s * 31 + r.checksum) & 0xFFFFFFFF,
      );
      lines.add(
        '${_pad(study, 8)}${_pad(images.length, 7)}${_pad(frames, 8)}'
        '${_pad(images.where((r) => r.error != null).length, 8)}'
        '${_pad(rs.length - images.length, 9)}'
        '${_pad(frames == 0 ? '-' : (ms / frames).toStringAsFixed(1), 10)}'
        '${checksum.toRadixString(16).padLeft(8, '0')}',
      );
      final formats = <String, int>{};
      for (final r in images) {
        final key = '${r.modality} ${r.syntax} ${r.photometric} ${r.size}';
        formats[key] = (formats[key] ?? 0) + 1;
      }
      formats.forEach((key, count) => lines.add('    $count x $key'));
    }
    // ignore: avoid_print
    print('\n${lines.join('\n')}\n');

    final failed = [
      for (final r in results)
        if (r.error != null) '${r.study}/${r.name}: ${r.error}',
    ];
    expect(failed, isEmpty);
    expect(results.where((r) => !r.skipped), isNotEmpty);
  }, timeout: const Timeout(Duration(hours: 1)));
}
