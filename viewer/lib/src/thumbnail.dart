import 'dart:async';
import 'dart:ui' as ui;

import 'package:dicom_tags/dicom_tags.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'frame_codec.dart';

class _ThumbnailRequest {
  const _ThumbnailRequest(
    this.info,
    this.encoded,
    this.window,
    this.maxSize,
    this.decoders,
  );
  final DicomPixelInfo info;
  final Uint8List encoded;
  final DicomWindow? window;
  final int maxSize;
  final List<DicomFrameDecoder> decoders;
}

class _Pixels {
  const _Pixels(this.width, this.height, this.rgba);
  final int width;
  final int height;
  final Uint8List rgba;
}

// Decoder registrations do not cross isolates, so the list is passed along.
_Pixels _decodeJob(_ThumbnailRequest request) => _render(
      request.info.decode(request.encoded, decoders: request.decoders),
      request.window,
      request.maxSize,
    );

_Pixels _render(DicomFrame frame, DicomWindow? stored, int maxSize) {
  final window = stored ?? frame.autoWindow;
  final small = frame.downscale(maxSize);
  return _Pixels(small.width, small.height, small.toRgba(window: window));
}

/// Parses [files] here (parsing only indexes the elements) and picks the
/// image and frame to show.
(DicomImage, int) _select(List<Uint8List> files, int? frame) {
  if (files.length == 1) {
    final image = DicomImage.parse(files.first);
    return (
      image,
      (frame ?? image.frameCount ~/ 2).clamp(0, image.frameCount - 1),
    );
  }
  final headers = <DicomTags>[];
  final index = <DicomTags, int>{};
  for (var i = 0; i < files.length; i++) {
    try {
      final header = DicomTags.parse(files[i], stopBeforePixelData: false);
      if (!header.hasPixelData) continue;
      headers.add(header);
      index[header] = i;
    } catch (_) {
      // Skip files that are not readable DICOM.
    }
  }
  final grouped = DicomSeries.group(headers);
  if (grouped.isEmpty) {
    throw const DicomImageException('No DICOM images found in the files');
  }
  final slices = grouped.first.instances;
  final chosen =
      slices[(frame ?? slices.length ~/ 2).clamp(0, slices.length - 1)];
  return (DicomImage(chosen), 0);
}

/// A small preview of a DICOM image, for galleries and lists.
///
/// Shows the middle frame (or slice) by default. Decoding and downscaling run
/// on a background isolate (parsing happens on the UI isolate), and a [placeholderBuilder] is shown meanwhile.
/// When the data cannot be read or its format is not supported, an error
/// icon (or the [errorBuilder] result) is shown instead.
///
/// For a series, use [DicomThumbnail.series]: the files are grouped and sorted
/// like [DicomSeries.group] and the middle slice of the first series is shown.
class DicomThumbnail extends StatefulWidget {
  /// A thumbnail of one DICOM file. For a multi-frame image, [frame] selects
  /// the frame (the middle one by default).
  const DicomThumbnail({
    super.key,
    required Uint8List bytes,
    this.frame,
    this.maxSize = 256,
    this.fit = BoxFit.cover,
    this.placeholderBuilder,
    this.errorBuilder,
    this.semanticLabel,
    this.decoders,
  })  : _files = null,
        _bytes = bytes;

  /// A thumbnail of a series made of [files]. [slice] selects the slice
  /// (the middle one by default).
  const DicomThumbnail.series({
    super.key,
    required List<Uint8List> files,
    int? slice,
    this.maxSize = 256,
    this.fit = BoxFit.cover,
    this.placeholderBuilder,
    this.errorBuilder,
    this.semanticLabel,
    this.decoders,
  })  : _files = files,
        _bytes = null,
        frame = slice;

  final Uint8List? _bytes;
  final List<Uint8List>? _files;

  /// Frame or slice to show; the middle one when `null`.
  final int? frame;

  /// Longest side of the decoded image, in pixels.
  final int maxSize;

  /// How the image fills the widget.
  final BoxFit fit;

  /// Shown while decoding.
  final WidgetBuilder? placeholderBuilder;

  /// Shown when the image cannot be decoded.
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  /// Accessibility label of the image.
  final String? semanticLabel;

  /// Extra decoders (for example JPEG 2000). Defaults to
  /// `DicomFrameDecoder.registered` when decoding starts. They are sent to the
  /// decoding isolate, so they must be sendable.
  final List<DicomFrameDecoder>? decoders;

  @override
  State<DicomThumbnail> createState() => _DicomThumbnailState();
}

class _DicomThumbnailState extends State<DicomThumbnail> {
  ui.Image? _image;
  Object? _error;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(DicomThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget._bytes, widget._bytes) ||
        !identical(oldWidget._files, widget._files) ||
        oldWidget.frame != widget.frame ||
        oldWidget.maxSize != widget.maxSize) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _token++;
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_token;
    try {
      final (image, frameIndex) = _select(
        widget._files ?? [widget._bytes!],
        widget.frame,
      );
      final window = image.windowsOf(frameIndex).firstOrNull;
      final _Pixels prepared;
      final decoders = List<DicomFrameDecoder>.unmodifiable(
        widget.decoders ?? DicomFrameDecoder.registered,
      );
      final info = image.frameInfo(frameIndex);
      if (info.canDecodeWith(decoders)) {
        // Only the small description and this frame's bytes cross to the
        // isolate, not the whole file.
        prepared = await compute(
          _decodeJob,
          _ThumbnailRequest(
            info,
            Uint8List.fromList(image.encodedFrame(frameIndex)),
            window,
            widget.maxSize,
            decoders,
          ),
        );
      } else {
        final frame = await decodeWithFallback(image, frameIndex);
        prepared = _render(frame, window, widget.maxSize);
      }
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        prepared.rgba,
        prepared.width,
        prepared.height,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      final decoded = await completer.future;
      if (!mounted || token != _token) {
        decoded.dispose();
        return;
      }
      final old = _image;
      setState(() {
        _image = decoded;
        _error = null;
      });
      old?.dispose();
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _image?.dispose();
        _image = null;
        _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.semanticLabel ?? 'DICOM thumbnail';
    final error = _error;
    final image = _image;
    final Widget child;
    if (error != null) {
      child = widget.errorBuilder?.call(context, error) ??
          const ColoredBox(
            color: Colors.black,
            child: Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.white54),
            ),
          );
    } else if (image == null) {
      child = widget.placeholderBuilder?.call(context) ??
          const ColoredBox(color: Colors.black12);
    } else {
      child = ColoredBox(
        color: Colors.black,
        child: RawImage(
          image: image,
          fit: widget.fit,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(child: child),
    );
  }
}
