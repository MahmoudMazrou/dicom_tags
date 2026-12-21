/// Native JPEG 2000 and High-Throughput JPEG 2000 decoding for `dicom_tags`.
///
/// [DicomJpeg2000Decoder] plugs into `DicomImage` through the `decoders`
/// argument, or globally with [DicomTagsCodecs.register]. [decodeJpeg2000]
/// decodes a bare codestream without DICOM.
///
/// ```dart
/// import 'package:dicom_tags/dicom_tags.dart';
/// import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';
///
/// DicomTagsCodecs.register();
/// final rgba = DicomImage.parse(bytes).renderRgba(0);
/// ```
///
/// The decoder runs on Android, iOS, macOS, Windows, Linux and the Dart VM.
/// On the web the package compiles, but [isJpeg2000Supported] is false and no
/// frame is decoded.
library;

export 'src/dicom_jpeg2000_decoder.dart'
    show DicomJpeg2000Decoder, DicomTagsCodecs;
export 'src/jpeg2000.dart'
    show decodeJpeg2000, isJpeg2000Supported, openJpegVersion;
export 'src/jpeg2000_image.dart' show Jpeg2000Exception, Jpeg2000Image;
