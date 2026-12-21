import 'dart:math';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_viewer/dicom_tags_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_decoder.dart';
import 'support/samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DicomViewerController controller;

  setUp(() => controller = DicomViewerController());
  tearDown(() => controller.dispose());

  Future<void> loadedBytes(Uint8List bytes) async {
    await controller.loadBytes(bytes);
    await waitFor(
        () => controller.renderedImage != null || controller.error != null);
  }

  Future<void> rendered(int index) =>
      waitFor(() => controller.renderedFrameIndex == index);

  group('loading', () {
    test('loadBytes shows a single image', () async {
      expect(controller.image, isNull);
      await loadedBytes(ctWithWindow());
      expect(controller.error, isNull);
      expect(controller.isLoading, isFalse);
      expect(controller.frameCount, 1);
      expect(controller.frameIndex, 0);
      expect(controller.image!.tags.modality, 'CT');
      expect(controller.renderedImage, isNotNull);
      expect(controller.window, const DicomWindow(100, 200));
    });

    test('uses Pixel Spacing for the display aspect ratio', () async {
      await loadedBytes(ctWithWindow());
      // 16 columns of 2 mm by 16 rows of 1 mm.
      expect(controller.displayAspectRatio, closeTo(2, 1e-9));
    });

    test('multi-frame pixels are decoded per frame', () async {
      const frames = 4;
      final pixels = Uint16List(4 * 4 * frames);
      for (var f = 0; f < frames; f++) {
        for (var i = 0; i < 16; i++) {
          pixels[f * 16 + i] = f * 1000 + i;
        }
      }
      await loadedBytes(
        writeDicomImage(
          rows: 4,
          columns: 4,
          pixelData: pixels.buffer.asUint8List(),
          numberOfFrames: frames,
        ),
      );
      expect(controller.frameCount, frames);
      for (var f = 0; f < frames; f++) {
        controller.setFrame(f);
        await rendered(f);
        expect(controller.frame!.valueAt(0, 0), f * 1000);
        expect(controller.frame!.valueAt(3, 3), f * 1000 + 15);
      }
    });

    test('a multi-frame image gives one frame per slice', () async {
      await loadedBytes(smallCine(frames: 8));
      expect(controller.frameCount, 8);
    });

    test('loadSeries sorts slices by position', () async {
      await controller.loadSeries(smallCtSeries(slices: 6));
      await waitFor(() => controller.renderedImage != null);
      expect(controller.seriesCount, 1);
      expect(controller.frameCount, 6);
      int instanceAt(int frame) {
        controller.setFrame(frame);
        return controller.image!.tags.value(DicomTag.instanceNumber) as int;
      }

      expect(instanceAt(0), 1);
      expect(instanceAt(5), 6);
    });

    test('loadSeries skips files that are not DICOM images', () async {
      await controller.loadSeries([
        Uint8List.fromList(List.filled(200, 7)),
        ...smallCtSeries(slices: 3),
      ]);
      await waitFor(() => controller.renderedImage != null);
      expect(controller.frameCount, 3);
    });

    test('loadSeries reports files without images', () async {
      await controller.loadSeries([Uint8List(10)]);
      expect(controller.error, isA<DicomImageException>());
      expect(controller.isLoading, isFalse);
    });

    test('loadImage shows a parsed image', () async {
      final image = DicomImage.parse(smallCine(frames: 3));
      await controller.loadImage(image);
      await waitFor(() => controller.renderedImage != null);
      expect(controller.frameCount, 3);
      expect(controller.image, isNotNull);
    });

    test('invalid bytes set an error', () async {
      await loadedBytes(Uint8List.fromList([1, 2, 3]));
      expect(controller.error, isNotNull);
      expect(controller.renderedImage, isNull);
      expect(controller.isLoading, isFalse);
    });

    test('an unsupported transfer syntax sets a clear error', () async {
      await loadedBytes(jpeg2000File());
      final error = controller.error;
      expect(error, isA<DicomImageException>());
      final message = (error! as DicomImageException).message;
      expect(message, contains('1.2.840.10008.1.2.4.90'));
      expect(message, contains('JPEG 2000'));
      expect(message, endsWith('is not supported yet'));
      expect(controller.isLoading, isFalse);
    });

    test('explicit decoders decode inside the isolate', () async {
      controller.dispose();
      controller = DicomViewerController(
        decoders: const [FakeJpeg2000Decoder(1234)],
      );
      await loadedBytes(jpeg2000File());
      expect(controller.error, isNull);
      expect(controller.frame!.valueAt(0, 0), 1234);
      expect(controller.frame!.valueAt(3, 3), 1234);
    });

    test('registered decoders are captured at construction', () {
      expect(DicomViewerController().decoders, DicomFrameDecoder.registered);
    });

    test('a new load replaces the previous state', () async {
      await loadedBytes(smallCine());
      controller.setFrame(3);
      controller.toggleInvert();
      await loadedBytes(ctWithWindow());
      expect(controller.frameCount, 1);
      expect(controller.frameIndex, 0);
      expect(controller.invert, isFalse);
    });
  });

  group('frames', () {
    setUp(() async => loadedBytes(smallCine(frames: 5)));

    test('setFrame clamps and renders the frame', () async {
      controller.setFrame(3);
      expect(controller.frameIndex, 3);
      await rendered(3);
      controller.setFrame(99);
      expect(controller.frameIndex, 4);
      controller.setFrame(-5);
      expect(controller.frameIndex, 0);
    });

    test('next and previous stay in range unless asked to wrap', () async {
      controller.previousFrame();
      expect(controller.frameIndex, 0);
      controller.previousFrame(wrap: true);
      expect(controller.frameIndex, 4);
      controller.nextFrame();
      expect(controller.frameIndex, 4);
      controller.nextFrame(wrap: true);
      expect(controller.frameIndex, 0);
      controller.nextFrame();
      expect(controller.frameIndex, 1);
      await rendered(1);
    });

    test('cine playback wraps around and can be paused', () async {
      controller.setFps(60);
      controller.setFrame(4);
      await rendered(4);
      controller.play();
      expect(controller.isPlaying, isTrue);
      await waitFor(() => controller.frameIndex == 0);
      await waitFor(() => controller.frameIndex == 1);
      controller.togglePlay();
      expect(controller.isPlaying, isFalse);
      final stopped = controller.frameIndex;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(controller.frameIndex, stopped);
    });

    test('fps is limited to 1 to 60', () {
      controller.setFps(500);
      expect(controller.fps, 60);
      controller.setFps(0);
      expect(controller.fps, 1);
    });

    test('a single image does not play', () async {
      await loadedBytes(ctWithWindow());
      controller.play();
      expect(controller.isPlaying, isFalse);
    });
  });

  group('window and level', () {
    test('presets list file windows first, then CT presets', () async {
      await loadedBytes(ctWithWindow());
      final presets = controller.presets;
      expect(presets.first, const DicomWindow(100, 200));
      expect(presets.sublist(1), DicomWindow.ctPresets);
    });

    test('non-CT images only offer the windows in the file', () async {
      await loadedBytes(smallCine());
      expect(controller.presets, isEmpty);
    });

    test('applyPreset and resetWindow', () async {
      await loadedBytes(ctWithWindow());
      final before = controller.renderedImage;
      controller.applyPreset(DicomWindow.lung);
      expect(controller.window, DicomWindow.lung);
      await waitFor(() => !identical(controller.renderedImage, before));
      controller.resetWindow();
      expect(controller.window, const DicomWindow(100, 200));
    });

    test('setWindow raises the width to at least 1', () async {
      await loadedBytes(ctWithWindow());
      controller.setWindow(const DicomWindow(0, 0));
      expect(controller.window!.width, 1);
    });

    test('toggleInvert re-renders from the cache', () async {
      await loadedBytes(ctWithWindow());
      final before = controller.renderedImage;
      controller.toggleInvert();
      expect(controller.invert, isTrue);
      await waitFor(() => !identical(controller.renderedImage, before));
      controller.toggleInvert();
      expect(controller.invert, isFalse);
    });

    test('adjustWindow scales with the value range', () async {
      Future<double> widthPerHundredPixels(Uint8List file) async {
        await loadedBytes(file);
        final range = controller.frame!.range;
        final before = controller.window!.width;
        controller.adjustWindow(100, 0);
        return (controller.window!.width - before) / (range.max - range.min);
      }

      final eightBit = await widthPerHundredPixels(smallCine());
      final sixteenBit = await widthPerHundredPixels(smallCtSeries().first);
      expect(eightBit, closeTo(0.2, 1e-6));
      expect(sixteenBit, closeTo(eightBit, 1e-6));
    });

    test('adjustWindow moves the center with vertical drags', () async {
      await loadedBytes(ctWithWindow());
      final before = controller.window!;
      controller.adjustWindow(0, -50);
      expect(controller.window!.center, lessThan(before.center));
      expect(controller.window!.width, before.width);
    });

    test('adjustWindow never makes the width smaller than 1', () async {
      await loadedBytes(ctWithWindow());
      controller.adjustWindow(-1e9, 0);
      expect(controller.window!.width, 1);
    });

    test('resetView restores window and inversion and signals the view',
        () async {
      await loadedBytes(ctWithWindow());
      controller.applyPreset(DicomWindow.bone);
      controller.toggleInvert();
      final count = controller.viewResetCount;
      controller.resetView();
      expect(controller.window, const DicomWindow(100, 200));
      expect(controller.invert, isFalse);
      expect(controller.viewResetCount, count + 1);
    });

    test('adjustWindow ignores color images', () async {
      await loadedBytes(smallRgb());
      final before = controller.window;
      controller.adjustWindow(50, 50);
      expect(controller.window, before);
    });
  });

  group('tools and probe', () {
    test('setTool switches and notifies', () {
      var notified = 0;
      controller.addListener(() => notified++);
      controller.setTool(DicomViewerTool.windowLevel);
      expect(controller.tool, DicomViewerTool.windowLevel);
      expect(notified, 1);
      controller.setTool(DicomViewerTool.windowLevel);
      expect(notified, 1);
    });

    test('probeAt reads the modality value', () async {
      await loadedBytes(ctWithWindow());
      controller.setTool(DicomViewerTool.probe);
      controller.probeAt(3, 2);
      expect(controller.probePixel, const Point<int>(3, 2));
      // Stored value 2 * 16 + 3 = 35 times 8, intercept -1024.
      expect(controller.probeValue, 35 * 8 - 1024);
      controller.probeAt(99, 99);
      expect(controller.probeValue, isNull);
    });

    test('leaving the probe tool clears the value', () async {
      await loadedBytes(ctWithWindow());
      controller.setTool(DicomViewerTool.probe);
      controller.probeAt(1, 1);
      expect(controller.probeValue, isNotNull);
      controller.setTool(DicomViewerTool.pan);
      expect(controller.probeValue, isNull);
    });
  });

  test('dispose stops playback and releases images', () async {
    await loadedBytes(smallCine());
    controller.play();
    controller.dispose();
    expect(controller.isPlaying, isFalse);
    controller = DicomViewerController();
  });
}
