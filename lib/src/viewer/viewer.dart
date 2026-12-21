import 'dart:async';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'viewer_controller.dart';

/// Builds the overlay drawn over the image, in place of the default corner
/// texts. [zoom] is the current zoom factor (1 is fit to view).
typedef DicomViewerOverlayBuilder =
    Widget Function(
      BuildContext context,
      DicomViewerController controller,
      double zoom,
    );

/// Builds what is shown while the first frame loads.
typedef DicomViewerLoadingBuilder = Widget Function(BuildContext context);

/// Builds what is shown when loading or decoding fails.
typedef DicomViewerErrorBuilder =
    Widget Function(BuildContext context, Object error);

const double _maxZoom = 20;
const double _doubleTapZoom = 3;

/// Pixels of trackpad scrolling per frame step.
const double _trackpadStep = 24;

/// A DICOM image with zoom, pan, window/level, probe and frame scrolling.
///
/// Give it either a [controller] (to load files, drive playback or build your
/// own controls) or [bytes] of a DICOM file (the viewer then owns its
/// controller).
///
/// Gestures: pinch or the mouse wheel to zoom a single image, drag to pan,
/// double tap to toggle 3x zoom. With the window/level tool (or the secondary
/// mouse button) a drag changes the window: horizontal for width, vertical
/// for center. With a series, the mouse wheel and trackpad scroll change the
/// frame. When focused, the arrow keys change frame and space toggles
/// playback.
class DicomViewer extends StatefulWidget {
  /// Creates a viewer for either a [controller] or [bytes].
  const DicomViewer({
    super.key,
    this.controller,
    this.bytes,
    this.showPatientInfo = false,
    this.overlayBuilder,
    this.loadingBuilder,
    this.errorBuilder,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
  }) : assert(
         (controller == null) != (bytes == null),
         'Provide either a controller or bytes',
       );

  /// The controller to show. The caller owns it and disposes it.
  final DicomViewerController? controller;

  /// A DICOM file to show with a controller owned by the viewer.
  final Uint8List? bytes;

  /// Whether the default overlay shows the patient name and ID. They are
  /// hidden by default.
  final bool showPatientInfo;

  /// Replaces the default corner overlay.
  final DicomViewerOverlayBuilder? overlayBuilder;

  /// Replaces the default loading indicator.
  final DicomViewerLoadingBuilder? loadingBuilder;

  /// Replaces the default error message.
  final DicomViewerErrorBuilder? errorBuilder;

  /// Focus node for keyboard control. The viewer creates one when omitted.
  final FocusNode? focusNode;

  /// Whether to take keyboard focus when first built.
  final bool autofocus;

  /// Accessibility label of the image. Defaults to a description of the
  /// modality and frame.
  final String? semanticLabel;

  @override
  State<DicomViewer> createState() => _DicomViewerState();
}

class _DicomViewerState extends State<DicomViewer> {
  late DicomViewerController _controller;
  DicomViewerController? _owned;
  FocusNode? _ownedFocus;
  final TransformationController _transform = TransformationController();
  final Set<int> _pointers = {};
  Offset _doubleTapPosition = Offset.zero;
  bool _secondaryDrag = false;
  double _scrollAccumulator = 0;
  int _seenResetCount = 0;
  bool _wasLoading = false;

  FocusNode get _focusNode =>
      widget.focusNode ??
      (_ownedFocus ??= FocusNode(debugLabel: 'DicomViewer'));

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(DicomViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        (widget.controller == null &&
            !identical(oldWidget.bytes, widget.bytes))) {
      _detach();
      _attach();
    }
    if (oldWidget.focusNode != widget.focusNode && widget.focusNode != null) {
      _ownedFocus?.dispose();
      _ownedFocus = null;
    }
  }

  void _attach() {
    final given = widget.controller;
    if (given != null) {
      _controller = given;
    } else {
      _controller = _owned = DicomViewerController();
      unawaited(_controller.loadBytes(widget.bytes!));
    }
    _seenResetCount = _controller.viewResetCount;
    _wasLoading = _controller.isLoading;
    _controller.addListener(_onControllerChanged);
    _transform.value = Matrix4.identity();
  }

  void _detach() {
    _controller.removeListener(_onControllerChanged);
    _owned?.dispose();
    _owned = null;
  }

  @override
  void dispose() {
    _detach();
    _transform.dispose();
    _ownedFocus?.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final reset = _controller.viewResetCount != _seenResetCount;
    final loadStarted = _controller.isLoading && !_wasLoading;
    _seenResetCount = _controller.viewResetCount;
    _wasLoading = _controller.isLoading;
    if (reset || loadStarted) _transform.value = Matrix4.identity();
  }

  double get _zoom => _transform.value.getMaxScaleOnAxis();

  // ---------------------------------------------------------------- input

  void _onPointerDown(PointerDownEvent event, Rect imageRect) {
    _pointers.add(event.pointer);
    _focusNode.requestFocus();
    _secondaryDrag =
        event.kind == PointerDeviceKind.mouse &&
        event.buttons == kSecondaryMouseButton;
    if (_pointers.length > 1) {
      _controller.clearProbe();
    } else {
      _probe(event.localPosition, imageRect);
    }
  }

  void _onPointerMove(PointerMoveEvent event, Rect imageRect) {
    if (_pointers.length != 1) return;
    if (_secondaryDrag || _controller.tool == DicomViewerTool.windowLevel) {
      _controller.adjustWindow(event.delta.dx, event.delta.dy);
    } else {
      _probe(event.localPosition, imageRect);
    }
  }

  void _onPointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    _secondaryDrag = false;
    if (event.kind != PointerDeviceKind.mouse) _controller.clearProbe();
  }

  void _onPointerHover(PointerHoverEvent event, Rect imageRect) =>
      _probe(event.localPosition, imageRect);

  void _probe(Offset local, Rect imageRect) {
    if (_controller.tool != DicomViewerTool.probe || _secondaryDrag) return;
    final frame = _controller.frame;
    if (frame == null || imageRect.isEmpty) return;
    if (!imageRect.contains(local)) {
      _controller.clearProbe();
      return;
    }
    _controller.probeAt(
      ((local.dx - imageRect.left) / imageRect.width * frame.width).floor(),
      ((local.dy - imageRect.top) / imageRect.height * frame.height).floor(),
    );
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || _controller.frameCount < 2) return;
    // Registered first (this widget is below the InteractiveViewer), so the
    // wheel changes frames instead of zooming.
    GestureBinding.instance.pointerSignalResolver.register(event, (signal) {
      final dy = (signal as PointerScrollEvent).scrollDelta.dy;
      if (dy > 0) {
        _controller.nextFrame();
      } else if (dy < 0) {
        _controller.previousFrame();
      }
    });
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    // Two-finger trackpad scroll steps frames unless zoomed in, where it
    // pans. Pinches (scale != 1) are left to the InteractiveViewer.
    if (_controller.frameCount < 2 || event.scale != 1 || _zoom > 1.01) return;
    _scrollAccumulator -= event.panDelta.dy;
    while (_scrollAccumulator >= _trackpadStep) {
      _scrollAccumulator -= _trackpadStep;
      _controller.nextFrame();
    }
    while (_scrollAccumulator <= -_trackpadStep) {
      _scrollAccumulator += _trackpadStep;
      _controller.previousFrame();
    }
  }

  void _onPanZoomEnd(PointerPanZoomEndEvent event) => _scrollAccumulator = 0;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown) {
      _controller.nextFrame();
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp) {
      _controller.previousFrame();
    } else if (key == LogicalKeyboardKey.space && event is KeyDownEvent) {
      _controller.togglePlay();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _onDoubleTap() {
    if (_zoom > 1.01) {
      _transform.value = Matrix4.identity();
      return;
    }
    final f = _doubleTapPosition;
    const s = _doubleTapZoom;
    // Scale by s around the tapped point.
    _transform.value = Matrix4(
      s,
      0,
      0,
      0, //
      0,
      s,
      0,
      0,
      0,
      0,
      1,
      0,
      f.dx * (1 - s),
      f.dy * (1 - s),
      0,
      1,
    );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      image: true,
      label: widget.semanticLabel ?? 'DICOM image',
      child: Focus(
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        onKeyEvent: _onKey,
        child: ColoredBox(
          color: Colors.black,
          child: ListenableBuilder(
            listenable: _controller,
            builder: _buildContent,
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, Widget? _) {
    final error = _controller.error;
    if (error != null) {
      return widget.errorBuilder?.call(context, error) ??
          _DefaultError(error: error);
    }
    if (_controller.renderedImage == null) {
      if (_controller.isLoading) {
        return widget.loadingBuilder?.call(context) ?? const _DefaultLoading();
      }
      return const SizedBox.expand();
    }
    final count = _controller.frameCount;
    final index = _controller.frameIndex;
    String frameLabel(int i) => 'Frame ${i + 1} of $count';
    return Semantics(
      value: count > 1 ? frameLabel(index) : null,
      increasedValue: count > 1
          ? frameLabel((index + 1).clamp(0, count - 1))
          : null,
      decreasedValue: count > 1
          ? frameLabel((index - 1).clamp(0, count - 1))
          : null,
      onIncrease: count > 1 ? _controller.nextFrame : null,
      onDecrease: count > 1 ? _controller.previousFrame : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(builder: _buildImage),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _transform,
                builder: (context, _) =>
                    widget.overlayBuilder?.call(context, _controller, _zoom) ??
                    _DefaultOverlay(
                      controller: _controller,
                      zoom: _zoom,
                      showPatientInfo: widget.showPatientInfo,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImage(BuildContext context, BoxConstraints constraints) {
    final size = constraints.biggest;
    if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
    final aspect = _controller.displayAspectRatio;
    final fitted = applyBoxFit(
      BoxFit.contain,
      Size(aspect, 1),
      size,
    ).destination;
    final imageRect = Alignment.center.inscribe(fitted, Offset.zero & size);
    final image = _controller.renderedImage!;
    return InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: _maxZoom,
      panEnabled: _controller.tool == DicomViewerTool.pan,
      trackpadScrollCausesScale: false,
      child: SizedBox.fromSize(
        size: size,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _onPointerDown(e, imageRect),
          onPointerMove: (e) => _onPointerMove(e, imageRect),
          onPointerHover: (e) => _onPointerHover(e, imageRect),
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerEnd,
          onPointerSignal: _onPointerSignal,
          onPointerPanZoomUpdate: _onPanZoomUpdate,
          onPointerPanZoomEnd: _onPanZoomEnd,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTapDown: (d) => _doubleTapPosition = d.localPosition,
            onDoubleTap: _onDoubleTap,
            child: Center(
              child: SizedBox.fromSize(
                size: fitted,
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  isAntiAlias: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const Color _textColor = Color(0xCCFFFFFF);

class _DefaultLoading extends StatelessWidget {
  const _DefaultLoading();

  @override
  Widget build(BuildContext context) => const Center(
    child: CircularProgressIndicator(
      color: _textColor,
      semanticsLabel: 'Loading image',
    ),
  );
}

class _DefaultError extends StatelessWidget {
  const _DefaultError({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final e = error;
    final message = e is DicomImageException ? e.message : e.toString();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: _textColor, size: 32),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _textColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DefaultOverlay extends StatelessWidget {
  const _DefaultOverlay({
    required this.controller,
    required this.zoom,
    required this.showPatientInfo,
  });

  final DicomViewerController controller;
  final double zoom;
  final bool showPatientInfo;

  @override
  Widget build(BuildContext context) {
    final image = controller.image;
    final window = controller.window;
    final tags = image?.tags;
    final isCt = tags?.modality == 'CT';
    final style =
        (Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12))
            .copyWith(
              color: _textColor,
              shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
            );

    final topStart = <String>[
      if (tags?.modality != null) tags!.modality!,
      if (showPatientInfo && tags?.patientName != null)
        tags!.patientName.toString(),
      if (showPatientInfo && tags?.patientId != null) tags!.patientId!,
    ];
    final topEnd = <String>[
      if (window != null && image?.isColor == false)
        'W ${_number(window.width)}  C ${_number(window.center)}',
      if (controller.invert) 'Inverted',
    ];
    final bottomStart = <String>[
      if (controller.frameCount > 1)
        'Frame ${controller.frameIndex + 1}/${controller.frameCount}',
    ];
    final value = controller.probeValue;
    final pixel = controller.probePixel;
    final bottomEnd = <String>[
      if (value != null && pixel != null)
        '${_number(value)}${isCt ? ' HU' : ''} (${pixel.x}, ${pixel.y})',
      'Zoom ${zoom.toStringAsFixed(1)}x',
    ];

    Widget corner(
      AlignmentGeometry alignment,
      List<String> lines,
      CrossAxisAlignment cross,
    ) {
      if (lines.isEmpty) return const SizedBox.shrink();
      return Align(
        alignment: alignment,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: cross,
          children: [for (final line in lines) Text(line, style: style)],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(8),
      child: DefaultTextStyle(
        style: style,
        child: Stack(
          children: [
            corner(
              AlignmentDirectional.topStart,
              topStart,
              CrossAxisAlignment.start,
            ),
            corner(AlignmentDirectional.topEnd, topEnd, CrossAxisAlignment.end),
            corner(
              AlignmentDirectional.bottomStart,
              bottomStart,
              CrossAxisAlignment.start,
            ),
            corner(
              AlignmentDirectional.bottomEnd,
              bottomEnd,
              CrossAxisAlignment.end,
            ),
          ],
        ),
      ),
    );
  }

  static String _number(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}
