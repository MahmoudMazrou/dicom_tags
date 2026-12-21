import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_viewer/dicom_tags_viewer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_decoder.dart';
import 'support/samples.dart';

/// Lets real async work (isolates, image decoding) finish, then rebuilds.
Future<void> settle(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() => waitFor(condition));
  await tester.pump();
}

/// Pumps with real time passing until [finder] matches.
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 1000 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: SizedBox(width: 400, height: 400, child: child)),
    );

void main() {
  group('DicomViewer', () {
    testWidgets('shows the loading builder, then the image', (tester) async {
      await tester.pumpWidget(
        host(
          DicomViewer(
            bytes: ctWithWindow(),
            loadingBuilder: (_) => const Text('loading'),
          ),
        ),
      );
      expect(find.text('loading'), findsOneWidget);
      await pumpUntilFound(tester, find.byType(RawImage));
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.text('loading'), findsNothing);
      expect(find.text('CT'), findsOneWidget);
      expect(find.text('W 200  C 100'), findsOneWidget);
      expect(find.text('Zoom 1.0x'), findsOneWidget);
    });

    testWidgets('hides patient info unless asked', (tester) async {
      final controller = DicomViewerController();
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.loadBytes(ctWithWindow()));
      await settle(tester, () => controller.renderedImage != null);

      await tester.pumpWidget(host(DicomViewer(controller: controller)));
      expect(find.textContaining('Patient'), findsNothing);
      expect(find.text('ID-1'), findsNothing);

      await tester.pumpWidget(
        host(DicomViewer(controller: controller, showPatientInfo: true)),
      );
      expect(find.textContaining('Patient'), findsOneWidget);
      expect(find.text('ID-1'), findsOneWidget);
    });

    testWidgets('shows the error builder', (tester) async {
      await tester.pumpWidget(
        host(
          DicomViewer(
            bytes: jpeg2000File(),
            errorBuilder: (_, error) => Text('failed: $error'),
          ),
        ),
      );
      await pumpUntilFound(tester, find.textContaining('is not supported yet'));
      expect(find.textContaining('is not supported yet'), findsOneWidget);
      expect(find.byType(RawImage), findsNothing);
    });

    testWidgets('default error view shows the message', (tester) async {
      await tester.pumpWidget(host(DicomViewer(bytes: jpeg2000File())));
      await pumpUntilFound(tester, find.textContaining('is not supported yet'));
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.textContaining('is not supported yet'), findsOneWidget);
    });

    testWidgets('uses the overlay builder', (tester) async {
      final controller = DicomViewerController();
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.loadBytes(ctWithWindow()));
      await settle(tester, () => controller.renderedImage != null);
      await tester.pumpWidget(
        host(
          DicomViewer(
            controller: controller,
            overlayBuilder: (_, c, zoom) =>
                Text('custom ${c.frameCount} $zoom'),
          ),
        ),
      );
      expect(find.text('custom 1 1.0'), findsOneWidget);
      expect(find.text('Zoom 1.0x'), findsNothing);
    });

    group('with a series', () {
      late DicomViewerController controller;

      setUp(() => controller = DicomViewerController());
      tearDown(() => controller.dispose());

      Future<void> pumpSeries(WidgetTester tester) async {
        await tester.runAsync(
          () => controller.loadSeries(smallCtSeries(slices: 5)),
        );
        await settle(tester, () => controller.renderedImage != null);
        await tester.pumpWidget(
          host(DicomViewer(controller: controller, autofocus: true)),
        );
        await tester.pump();
      }

      testWidgets('arrow keys and space control playback', (tester) async {
        await pumpSeries(tester);
        expect(find.text('Frame 1/5'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        expect(controller.frameIndex, 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        expect(controller.frameIndex, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        expect(controller.isPlaying, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        expect(controller.isPlaying, isFalse);
      });

      testWidgets('the mouse wheel changes frames', (tester) async {
        await pumpSeries(tester);
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        final center = tester.getCenter(find.byType(DicomViewer));
        await tester.sendEventToBinding(mouse.hover(center));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
        expect(controller.frameIndex, 1);
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -40)));
        expect(controller.frameIndex, 0);
      });

      testWidgets('window/level tool: a drag changes width and center',
          (tester) async {
        await pumpSeries(tester);
        controller.setTool(DicomViewerTool.windowLevel);
        await tester.pump();
        final before = controller.window!;
        await tester.drag(find.byType(DicomViewer), const Offset(60, 0));
        expect(controller.window!.width, greaterThan(before.width));
        final wide = controller.window!;
        await tester.drag(find.byType(DicomViewer), const Offset(0, -60));
        expect(controller.window!.center, lessThan(wide.center));
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('probe tool shows the value under the finger',
          (tester) async {
        await pumpSeries(tester);
        controller.setTool(DicomViewerTool.probe);
        await tester.pump();
        final gesture = await tester
            .startGesture(tester.getCenter(find.byType(DicomViewer)));
        await tester.pump();
        expect(controller.probeValue, isNotNull);
        expect(find.textContaining('HU'), findsOneWidget);
        await gesture.up();
        await tester.pump(const Duration(seconds: 1));
        expect(controller.probeValue, isNull);
      });

      testWidgets('double tap toggles zoom, reset restores it', (tester) async {
        await pumpSeries(tester);
        final center = tester.getCenter(find.byType(DicomViewer));
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(find.text('Zoom 3.0x'), findsOneWidget);
        controller.resetView();
        await tester.pump();
        expect(find.text('Zoom 1.0x'), findsOneWidget);
      });

      testWidgets('exposes semantics', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpSeries(tester);
        await tester.pump();
        final node = tester.getSemantics(find.byType(DicomViewer));
        expect(node.label, contains('DICOM image'));
        expect(node.value, 'Frame 1 of 5');
        expect(node.increasedValue, 'Frame 2 of 5');
        expect(
          node.getSemanticsData().hasAction(SemanticsAction.increase),
          isTrue,
        );
        handle.dispose();
      });
    });

    testWidgets('keeps the aspect ratio of non-square pixels', (tester) async {
      final controller = DicomViewerController();
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.loadBytes(ctWithWindow()));
      await settle(tester, () => controller.renderedImage != null);
      await tester.pumpWidget(host(DicomViewer(controller: controller)));
      final size = tester.getSize(find.byType(RawImage));
      expect(size.width / size.height, closeTo(2, 1e-6));
    });
  });

  group('DicomViewerToolbar', () {
    late DicomViewerController controller;

    setUp(() => controller = DicomViewerController());
    tearDown(() => controller.dispose());

    Future<void> pumpToolbar(WidgetTester tester, Uint8List bytes) async {
      await tester.runAsync(() => controller.loadBytes(bytes));
      await settle(tester, () => controller.renderedImage != null);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DicomViewerToolbar(controller: controller)),
        ),
      );
    }

    testWidgets('switches tools, inverts and resets', (tester) async {
      await pumpToolbar(tester, ctWithWindow());
      await tester.tap(find.byTooltip('Window and level'));
      await tester.pump();
      expect(controller.tool, DicomViewerTool.windowLevel);
      await tester.tap(find.byTooltip('Invert'));
      await tester.pump();
      expect(controller.invert, isTrue);
      await tester.tap(find.byTooltip('Reset view'));
      await tester.pump();
      expect(controller.invert, isFalse);
    });

    testWidgets('presets menu applies a window', (tester) async {
      await pumpToolbar(tester, ctWithWindow());
      await tester.tap(find.byTooltip('Window presets'));
      await tester.pumpAndSettle();
      expect(find.text('C 100, W 200'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<DicomWindow>,
          'Lung (C -600, W 1500)',
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.window, DicomWindow.lung);
    });

    testWidgets('frame controls only appear for several frames',
        (tester) async {
      await pumpToolbar(tester, ctWithWindow());
      expect(find.byType(Slider), findsNothing);
      expect(find.byTooltip('Play'), findsNothing);

      controller = DicomViewerController();
      await pumpToolbar(tester, smallCine(frames: 6));
      expect(find.byType(Slider), findsOneWidget);
      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      expect(controller.isPlaying, isTrue);
      expect(find.byTooltip('Pause'), findsOneWidget);
      controller.pause();
      await tester.pump();
      controller.setFrame(2);
      await tester.pump();
      expect(find.text('3/6'), findsOneWidget);
    });

    testWidgets('is disabled until an image is shown', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DicomViewerToolbar(controller: controller)),
        ),
      );
      final invert = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.invert_colors_outlined),
      );
      expect(invert.onPressed, isNull);
    });
  });

  group('DicomThumbnail', () {
    testWidgets('shows the placeholder, then the image', (tester) async {
      await tester.pumpWidget(
        host(
          DicomThumbnail(
            bytes: smallCine(),
            placeholderBuilder: (_) => const Text('wait'),
          ),
        ),
      );
      expect(find.text('wait'), findsOneWidget);
      await pumpUntilFound(tester, find.byType(RawImage));
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.text('wait'), findsNothing);
    });

    testWidgets('series thumbnail shows an image', (tester) async {
      await tester.pumpWidget(
        host(DicomThumbnail.series(files: smallCtSeries())),
      );
      await pumpUntilFound(tester, find.byType(RawImage));
      expect(find.byType(RawImage), findsOneWidget);
    });

    testWidgets('shows an error icon for unreadable data', (tester) async {
      await tester.pumpWidget(
        host(DicomThumbnail(bytes: Uint8List.fromList([1, 2, 3]))),
      );
      await pumpUntilFound(tester, find.byIcon(Icons.broken_image_outlined));
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });

    testWidgets('uses the decoders it is given', (tester) async {
      await tester.pumpWidget(
        host(
          DicomThumbnail(
            bytes: jpeg2000File(),
            decoders: const [FakeJpeg2000Decoder(7)],
          ),
        ),
      );
      await pumpUntilFound(tester, find.byType(RawImage));
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
    });

    testWidgets('shows an error icon for unsupported syntaxes', (tester) async {
      await tester.pumpWidget(host(DicomThumbnail(bytes: jpeg2000File())));
      await pumpUntilFound(tester, find.byIcon(Icons.broken_image_outlined));
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });
  });
}
