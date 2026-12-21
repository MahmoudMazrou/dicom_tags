import 'dart:isolate';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';

/// One rendered frame and what is known about the file.
class RenderedFrame {
  const RenderedFrame({
    required this.rgba,
    required this.width,
    required this.height,
    required this.frameCount,
    required this.description,
    required this.decodeMicros,
  });

  final Uint8List rgba;
  final int width;
  final int height;
  final int frameCount;
  final String description;
  final int decodeMicros;
}

/// Renders [frame] of [file] to RGBA. Runs synchronously: call it through
/// [renderFrameInIsolate] from the UI.
RenderedFrame renderFrame(Uint8List file, int frame) {
  final image = DicomImage.parse(file);
  final sw = Stopwatch()..start();
  // The decoder is const and holds no native state: it can be used in any
  // isolate. Passing it explicitly makes this independent of register().
  final rgba = image.renderRgba(
    frame,
    decoders: const [DicomJpeg2000Decoder()],
  );
  sw.stop();
  final info = image.pixelInfo;
  return RenderedFrame(
    rgba: rgba,
    width: image.columns,
    height: image.rows,
    frameCount: image.frameCount,
    description:
        '${image.columns} x ${image.rows}, '
        '${info.samplesPerPixel} x ${info.bitsStored} bit '
        '${info.photometricInterpretation}\n'
        '${image.transferSyntaxUid} (${image.compression.name})',
    decodeMicros: sw.elapsedMicroseconds,
  );
}

/// Decodes on a worker isolate so the UI stays smooth.
Future<RenderedFrame> renderFrameInIsolate(Uint8List file, int frame) =>
    Isolate.run(() => renderFrame(file, frame));
