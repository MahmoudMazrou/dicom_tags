import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';

/// The decoders passed to every controller and thumbnail: the native JPEG 2000
/// decoder (where the platform supports it) next to the core's own codecs.
///
/// Initialized on first use, which registers the decoder in this isolate.
final List<DicomFrameDecoder> appDecoders = _register();

List<DicomFrameDecoder> _register() {
  DicomTagsCodecs.register();
  return DicomFrameDecoder.registered;
}
