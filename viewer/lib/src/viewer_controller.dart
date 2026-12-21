import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dicom_tags/dicom_tags.dart';
import 'package:flutter/foundation.dart';

import 'frame_codec.dart';

/// What a one-finger (or primary mouse button) drag does in a `DicomViewer`.
enum DicomViewerTool {
  /// Pan the image.
  pan,

  /// Horizontal drag changes the window width, vertical drag the center.
  windowLevel,

  /// Show the modality value (such as Hounsfield units) under the pointer.
  probe,
}

class _DecodeRequest {
  const _DecodeRequest(this.info, this.encoded, this.decoders);
  final DicomPixelInfo info;
  final Uint8List encoded;
  final List<DicomFrameDecoder> decoders;
}

// Decoder registrations do not cross isolates, so the list is passed along.
DicomFrame _decodeJob(_DecodeRequest request) =>
    request.info.decode(request.encoded, decoders: request.decoders);

class _Slice {
  const _Slice(this.image, this.frame);
  final DicomImage image;
  final int frame;
}

/// State and actions of a `DicomViewer`: loading, frames, window/level,
/// cine playback and tools.
///
/// ```dart
/// final controller = DicomViewerController();
/// await controller.loadBytes(bytes);
/// controller.applyPreset(DicomWindow.lung);
/// ```
///
/// Frames are decoded on a background isolate and kept in a bounded LRU
/// cache, so changing only the window or the inversion re-renders from the
/// cache. Call [dispose] when done.
class DicomViewerController extends ChangeNotifier {
  /// Creates a controller.
  ///
  /// [cacheBytes] bounds the decoded frames kept in memory (at least two
  /// frames are always kept). [fps] is the cine speed in frames per second.
  ///
  /// [decoders] decode formats the core does not (for example JPEG 2000). They
  /// default to `DicomFrameDecoder.registered` at the time of construction, and
  /// are sent to the decoding isolate, so they must be sendable.
  DicomViewerController({
    this.cacheBytes = 128 * 1024 * 1024,
    double fps = 10,
    DicomViewerTool tool = DicomViewerTool.pan,
    List<DicomFrameDecoder>? decoders,
  })  : decoders = List.unmodifiable(decoders ?? DicomFrameDecoder.registered),
        _fps = fps.clamp(1, 60).toDouble(),
        _tool = tool;

  /// Approximate memory budget of the decoded frame cache, in bytes.
  final int cacheBytes;

  /// The extra decoders used for frames the core cannot decode itself.
  final List<DicomFrameDecoder> decoders;

  // Loaded content.
  List<DicomSeries> _series = const [];
  int _seriesIndex = 0;
  List<_Slice> _slices = const [];

  // State.
  bool _isLoading = false;
  Object? _error;
  int _frameIndex = 0;
  DicomWindow? _window;
  DicomWindow? _defaultWindow;
  bool _invert = false;
  DicomViewerTool _tool;
  double _fps;
  Timer? _timer;
  ui.Image? _renderedImage;
  DicomFrame? _frame;
  int? _renderedIndex;
  ({double min, double max})? _range;
  math.Point<int>? _probePixel;
  double? _probeValue;
  int _viewResetCount = 0;

  // Pipeline.
  final LinkedHashMap<int, DicomFrame> _cache =
      LinkedHashMap<int, DicomFrame>();
  int _cacheUsed = 0;
  final Map<int, Future<DicomFrame>> _inFlight = {};
  int _loadGeneration = 0;
  bool _working = false;
  bool _dirty = false;
  int _lastStep = 1;
  bool _disposed = false;

  /// Whether a load is in progress and the first frame is not shown yet.
  bool get isLoading => _isLoading;

  /// The last error, or `null`. It is cleared by the next load or by the next
  /// frame that renders successfully.
  Object? get error => _error;

  /// Series found by [loadSeries], in display order. Empty after [loadBytes]
  /// or [loadImage].
  List<DicomSeries> get series => List.unmodifiable(_series);

  /// Number of series found by [loadSeries], 0 otherwise.
  int get seriesCount => _series.length;

  /// Index of the series being shown (see [selectSeries]).
  int get seriesIndex => _seriesIndex;

  /// The image the current frame belongs to: with a series, the instance of
  /// the current slice. `null` before something is loaded.
  DicomImage? get image => _slices.isEmpty ? null : _slices[_frameIndex].image;

  /// Frames of a multi-frame image, or slices of a series (the sum of the
  /// frames of all instances).
  int get frameCount => _slices.length;

  /// Zero-based index of the current frame.
  int get frameIndex => _frameIndex;

  /// Index of the frame that [renderedImage] shows. It trails [frameIndex]
  /// while a new frame is being decoded.
  int? get renderedFrameIndex => _renderedIndex;

  /// The decoded current frame, once it is shown.
  DicomFrame? get frame => _frame;

  /// The current window, or `null` before the first frame is decoded.
  DicomWindow? get window => _window;

  /// Windows stored for the current frame (enhanced images may have
  /// different windows per frame).
  List<DicomWindow> get frameWindows {
    final current = image;
    if (current == null) return const [];
    return current.windowsOf(_slices[_frameIndex].frame);
  }

  /// [frameWindows], followed by the CT presets when the modality is CT.
  List<DicomWindow> get presets {
    final current = image;
    if (current == null) return const [];
    return [
      ...frameWindows,
      if (current.tags.modality == 'CT') ...DicomWindow.ctPresets,
    ];
  }

  /// Whether the display is inverted.
  bool get invert => _invert;

  /// The active drag tool.
  DicomViewerTool get tool => _tool;

  /// Whether cine playback is running.
  bool get isPlaying => _timer != null;

  /// Cine speed in frames per second.
  double get fps => _fps;

  /// The modality value under the probe, or `null`.
  double? get probeValue => _probeValue;

  /// The image pixel under the probe, or `null`.
  math.Point<int>? get probePixel => _probePixel;

  /// The rendered current frame. Owned by the controller: do not dispose it.
  ui.Image? get renderedImage => _renderedImage;

  /// Incremented by [resetView]; the viewer resets zoom and pan when it
  /// changes.
  int get viewResetCount => _viewResetCount;

  /// Width divided by height of the current frame as displayed, taking Pixel
  /// Spacing or Pixel Aspect Ratio into account.
  double get displayAspectRatio {
    final f = _frame;
    final current = image;
    final width = f?.width ?? current?.columns;
    final height = f?.height ?? current?.rows;
    if (width == null || height == null || width == 0 || height == 0) {
      return 1;
    }
    // Height of a pixel divided by its width.
    var pixelRatio = 1.0;
    final spacing = current?.tags.pixelSpacing;
    if (spacing != null && spacing.length >= 2) {
      if (spacing[0] > 0 && spacing[1] > 0) {
        pixelRatio = spacing[0] / spacing[1];
      }
    } else if (current != null) {
      final raw = current.tags.value(DicomTag.pixelAspectRatio);
      if (raw is List && raw.length >= 2) {
        final vertical = _toDouble(raw[0]);
        final horizontal = _toDouble(raw[1]);
        if (vertical != null &&
            horizontal != null &&
            vertical > 0 &&
            horizontal > 0) {
          pixelRatio = vertical / horizontal;
        }
      }
    }
    return width / (height * pixelRatio);
  }

  static double? _toDouble(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value');

  // ---------------------------------------------------------------- loading

  /// Parses and shows a single DICOM file. A multi-frame image shows its
  /// frames as slices.
  ///
  /// Failures (invalid data, unsupported syntax) are reported through
  /// [error], not thrown.
  Future<void> loadBytes(Uint8List bytes) async {
    final generation = _begin();
    try {
      // Parsing only indexes the elements (pixel data stays a view), so it
      // is cheaper on this isolate than copying the file to another one.
      final tags = DicomTags.parse(bytes, stopBeforePixelData: false);
      _setSources(
        [
          DicomSeries(
            seriesInstanceUid: tags.seriesInstanceUid,
            instances: [tags],
            modality: tags.modality,
          ),
        ],
        0,
        keepSeriesList: false,
      );
    } catch (e) {
      _failIfCurrent(generation, e);
    }
  }

  /// Parses [files], groups them with [DicomSeries.group] and shows the
  /// series at [seriesIndex] (the first by default), one slice per instance
  /// or frame. Files that are not DICOM images are skipped.
  ///
  /// Failures are reported through [error], not thrown.
  Future<void> loadSeries(List<Uint8List> files, {int seriesIndex = 0}) async {
    final generation = _begin();
    try {
      final datasets = <DicomTags>[];
      final clock = Stopwatch()..start();
      for (final file in files) {
        try {
          final tags = DicomTags.parse(file, stopBeforePixelData: false);
          if (tags.hasPixelData) datasets.add(tags);
        } catch (_) {
          // Not a readable DICOM image (for example a DICOMDIR): skip it.
        }
        // Give the UI a chance to draw between files.
        if (clock.elapsedMilliseconds >= 8) {
          await Future<void>.delayed(Duration.zero);
          if (_stale(generation)) return;
          clock.reset();
        }
      }
      final grouped = DicomSeries.group(datasets);
      if (grouped.isEmpty) {
        throw const DicomImageException('No DICOM images found in the files');
      }
      _setSources(grouped, seriesIndex.clamp(0, grouped.length - 1));
    } catch (e) {
      _failIfCurrent(generation, e);
    }
  }

  /// Shows an already parsed [image] (parsed with pixel data).
  Future<void> loadImage(DicomImage image) async {
    final generation = _begin();
    try {
      _setSources(
        [
          DicomSeries(
            seriesInstanceUid: image.tags.seriesInstanceUid,
            instances: [image.tags],
            modality: image.tags.modality,
          ),
        ],
        0,
        keepSeriesList: false,
        images: [image],
      );
    } catch (e) {
      _failIfCurrent(generation, e);
    }
  }

  /// Shows another series found by [loadSeries].
  void selectSeries(int index) {
    if (_series.isEmpty || index < 0 || index >= _series.length) return;
    if (index == _seriesIndex) return;
    final all = _series;
    final generation = _begin(keepSeries: true);
    try {
      _setSources(all, index);
    } catch (e) {
      _failIfCurrent(generation, e);
    }
  }

  int _begin({bool keepSeries = false}) {
    _loadGeneration++;
    if (!keepSeries) {
      _series = const [];
      _seriesIndex = 0;
    }
    _stopTimer();
    _cache.clear();
    _cacheUsed = 0;
    _inFlight.clear();
    _disposeRendered();
    _slices = const [];
    _frame = null;
    _renderedIndex = null;
    _range = null;
    _window = null;
    _defaultWindow = null;
    _invert = false;
    _frameIndex = 0;
    _probePixel = null;
    _probeValue = null;
    _error = null;
    _isLoading = true;
    _notify();
    return _loadGeneration;
  }

  bool _stale(int generation) => _disposed || generation != _loadGeneration;

  void _failIfCurrent(int generation, Object error) {
    if (!_stale(generation)) _fail(error);
  }

  void _setSources(
    List<DicomSeries> series,
    int index, {
    bool keepSeriesList = true,
    List<DicomImage>? images,
  }) {
    final instances = series[index].instances;
    final built = images ??
        [
          for (final tags in instances)
            if (_tryImage(tags) case final DicomImage image) image,
        ];
    if (built.isEmpty) {
      throw const DicomImageException('No DICOM images found in the files');
    }
    _series = keepSeriesList ? series : const [];
    _seriesIndex = index;
    _slices = [
      for (final image in built)
        for (var f = 0; f < image.frameCount; f++) _Slice(image, f),
    ];
    _notify();
    _requestRender();
  }

  static DicomImage? _tryImage(DicomTags tags) {
    try {
      return DicomImage(tags);
    } on DicomImageException {
      return null;
    }
  }

  void _fail(Object error) {
    _stopTimer();
    _error = error;
    _isLoading = false;
    _notify();
  }

  // ------------------------------------------------------------ navigation

  /// Shows frame [index], clamped to the valid range.
  void setFrame(int index) {
    if (_slices.isEmpty) return;
    final target = index.clamp(0, _slices.length - 1);
    if (target == _frameIndex) return;
    _lastStep = target > _frameIndex ? 1 : -1;
    _frameIndex = target;
    _notify();
    _requestRender();
  }

  /// Shows the next frame. At the last frame it stays there, or goes back to
  /// the first with [wrap].
  void nextFrame({bool wrap = false}) {
    if (_slices.isEmpty) return;
    final last = _slices.length - 1;
    setFrame(_frameIndex < last ? _frameIndex + 1 : (wrap ? 0 : last));
  }

  /// Shows the previous frame. At the first frame it stays there, or goes to
  /// the last with [wrap].
  void previousFrame({bool wrap = false}) {
    if (_slices.isEmpty) return;
    final last = _slices.length - 1;
    setFrame(_frameIndex > 0 ? _frameIndex - 1 : (wrap ? last : 0));
  }

  /// Starts cine playback at [fps]; it wraps from the last frame to the
  /// first. Does nothing with fewer than two frames.
  void play() {
    if (_timer != null || _slices.length < 2) return;
    _startTimer();
    _notify();
  }

  /// Stops cine playback.
  void pause() {
    if (_timer == null) return;
    _stopTimer();
    _notify();
  }

  /// Plays when paused and pauses when playing.
  void togglePlay() => isPlaying ? pause() : play();

  /// Sets the cine speed, between 1 and 60 frames per second.
  void setFps(double value) {
    final next = value.clamp(1, 60).toDouble();
    if (next == _fps) return;
    _fps = next;
    if (_timer != null) _startTimer();
    _notify();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      Duration(microseconds: (1000000 / _fps).round()),
      (_) {
        // Skip a tick while the previous frame is still being prepared.
        if (!_working) nextFrame(wrap: true);
      },
    );
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  // -------------------------------------------------------- window / level

  /// Sets the window. The width is raised to at least 1.
  void setWindow(DicomWindow window) {
    if (_slices.isEmpty) return;
    _window = window.width < 1 ? window.copyWith(width: 1) : window;
    _notify();
    _requestRender();
  }

  /// Applies a window from [presets] or [DicomWindow.ctPresets].
  void applyPreset(DicomWindow preset) => setWindow(preset);

  /// Goes back to the window chosen when the image was first shown.
  void resetWindow() {
    final window = _defaultWindow;
    if (window != null) setWindow(window);
  }

  /// Changes the window by a drag of ([dx], [dy]) logical pixels: horizontal
  /// movement changes the width (right is wider), vertical movement the
  /// center (up is brighter).
  ///
  /// The step is relative to the value range of the current frame (the full
  /// range is covered by about 500 pixels), so it feels the same for 8-bit
  /// and 16-bit images. Does nothing for color images.
  void adjustWindow(double dx, double dy) {
    final window = _window;
    final range = _range;
    if (window == null || range == null || _frame?.isColor == true) return;
    final span = math.max(range.max - range.min, 1.0);
    final step = span / 500;
    _window = DicomWindow(
      window.center + dy * step,
      math.max(1, window.width + dx * step),
    );
    _notify();
    _requestRender();
  }

  /// Inverts the display.
  void toggleInvert() {
    if (_slices.isEmpty) return;
    _invert = !_invert;
    _notify();
    _requestRender();
  }

  /// Selects the drag tool.
  void setTool(DicomViewerTool tool) {
    if (tool == _tool) return;
    _tool = tool;
    if (tool != DicomViewerTool.probe) _clearProbe();
    _notify();
  }

  /// Resets window, inversion, zoom and pan.
  void resetView() {
    _invert = false;
    _viewResetCount++;
    final window = _defaultWindow;
    if (window != null) _window = window;
    _notify();
    _requestRender();
  }

  // ----------------------------------------------------------------- probe

  /// Reads the modality value at image pixel ([x], [y]) of the current frame.
  /// Positions outside the image clear the probe.
  void probeAt(int x, int y) {
    final f = _frame;
    if (f == null || x < 0 || y < 0 || x >= f.width || y >= f.height) {
      clearProbe();
      return;
    }
    final point = math.Point<int>(x, y);
    final value = f.valueAt(x, y);
    if (point == _probePixel && value == _probeValue) return;
    _probePixel = point;
    _probeValue = value;
    _notify();
  }

  /// Clears the probe value.
  void clearProbe() {
    if (_probePixel == null) return;
    _clearProbe();
    _notify();
  }

  void _clearProbe() {
    _probePixel = null;
    _probeValue = null;
  }

  // -------------------------------------------------------------- pipeline

  void _requestRender() {
    _dirty = true;
    if (!_working) unawaited(_pump());
  }

  /// Renders the latest requested state. Requests that arrive while a render
  /// is running are merged into one more pass, so a drag never queues up.
  Future<void> _pump() async {
    _working = true;
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        if (_slices.isEmpty) continue;
        final generation = _loadGeneration;
        final index = _frameIndex;
        final DicomFrame frame;
        try {
          frame = await _frameAt(index);
        } catch (e) {
          _failIfCurrent(generation, e);
          continue;
        }
        if (_stale(generation)) continue;
        if (_window == null) {
          _defaultWindow = _slices[index].image.defaultWindow(
                frame,
                index: _slices[index].frame,
              );
          _window = _defaultWindow;
        }
        // Rendering stays on this isolate: for a 4096 x 4096 frame it takes about
        // 40 ms, less than copying the frame to another isolate and back.
        final rgba = frame.toRgba(window: _window, invert: _invert);
        final rendered = await _toUiImage(rgba, frame.width, frame.height);
        if (_stale(generation)) {
          rendered.dispose();
          continue;
        }
        final old = _renderedImage;
        _renderedImage = rendered;
        if (!identical(frame, _frame)) _range = frame.range;
        _frame = frame;
        _renderedIndex = index;
        _isLoading = false;
        _error = null;
        final probe = _probePixel;
        if (probe != null && probe.x < frame.width && probe.y < frame.height) {
          _probeValue = frame.valueAt(probe.x, probe.y);
        } else {
          _clearProbe();
        }
        old?.dispose();
        _notify();
        _prefetch(index);
      }
    } catch (e) {
      _fail(e);
    } finally {
      _working = false;
    }
  }

  Future<DicomFrame> _frameAt(int index) {
    final cached = _cache.remove(index);
    if (cached != null) {
      _cache[index] = cached;
      return Future.value(cached);
    }
    return _inFlight[index] ??= _decodeAndStore(index, _loadGeneration);
  }

  Future<DicomFrame> _decodeAndStore(int index, int generation) async {
    try {
      final slice = _slices[index];
      final DicomFrame frame;
      final info = slice.image.frameInfo(slice.frame);
      if (info.canDecodeWith(decoders)) {
        // Send the small description and a copy of this frame's bytes only;
        // the encoded frame is a view into the whole file.
        frame = await compute(
          _decodeJob,
          _DecodeRequest(
            info,
            Uint8List.fromList(slice.image.encodedFrame(slice.frame)),
            decoders,
          ),
        );
      } else {
        frame = await decodeWithFallback(slice.image, slice.frame);
      }
      if (!_stale(generation)) _store(index, frame);
      return frame;
    } finally {
      if (generation == _loadGeneration) {
        // ignore: unawaited_futures
        _inFlight.remove(index);
      }
    }
  }

  void _store(int index, DicomFrame frame) {
    _cache[index] = frame;
    _cacheUsed += _bytesOf(frame);
    while (_cacheUsed > cacheBytes && _cache.length > 2) {
      final oldest = _cache.keys.first;
      _cacheUsed -= _bytesOf(_cache.remove(oldest)!);
    }
  }

  static int _bytesOf(DicomFrame frame) =>
      (frame.values?.lengthInBytes ?? 0) + (frame.rgb?.lengthInBytes ?? 0);

  void _prefetch(int index) {
    if (kIsWeb || _slices.length < 2) return;
    final count = _slices.length;
    final next = (index + _lastStep + count) % count;
    if (_cache.containsKey(next) || _inFlight.containsKey(next)) return;
    unawaited(_frameAt(next).then<void>((_) {}, onError: (Object _) {}));
  }

  static Future<ui.Image> _toUiImage(Uint8List rgba, int width, int height) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }

  void _disposeRendered() {
    _renderedImage?.dispose();
    _renderedImage = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTimer();
    _cache.clear();
    _inFlight.clear();
    _disposeRendered();
    super.dispose();
  }
}
