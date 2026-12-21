/// Read DICOM header tags and decode images in pure Dart.
///
/// [DicomTags.parse] reads a DICOM Part 10 file (or a raw dataset) and returns
/// a [DicomTags] with typed getters for common tags, lookup by numeric tag, and
/// nested sequences. By default parsing stops before Pixel Data, so it is cheap
/// even for large files.
///
/// [DicomImage] goes further: it decodes uncompressed, RLE Lossless, JPEG
/// (Lossless, Baseline, Extended, progressive) and JPEG-LS pixel data into
/// [DicomFrame]s (stored values plus rescale, or 8-bit RGB), applies VOI
/// windows ([DicomWindow]) and renders RGBA. JPEG 2000 and HTJ2K are decoded
/// by the bundled OpenJPEG library ([DicomJpeg2000Decoder]) on Android, iOS,
/// macOS, Windows and Linux. Other syntaxes go through a [DicomFrameDecoder]
/// you register, or through [DicomImage.encodedFrame] and
/// [DicomImage.frameFromPixels]. [DicomSeries.group] sorts the slices of a
/// series.
///
/// For the Flutter viewer widgets, import `package:dicom_tags/viewer.dart`.
///
/// ```dart
/// import 'package:dicom_tags/dicom_tags.dart';
///
/// final dicom = DicomTags.parse(bytes);
/// print(dicom.patientName);
/// print(dicom[DicomTag.modality]?.value);
///
/// final image = DicomImage.parse(bytes);
/// final rgba = image.renderRgba(0, window: DicomWindow.lung);
/// ```
///
/// Bad input throws [DicomParseException] when parsing and
/// [DicomImageException] when reading pixels. Names are looked up through
/// [DicomDictionary] and [DicomTag].
library;

export 'src/codecs/dicom_jpeg2000_decoder.dart'
    show DicomJpeg2000Decoder, DicomTagsCodecs;
export 'src/codecs/jpeg2000.dart'
    show decodeJpeg2000, isJpeg2000Supported, openJpegVersion;
export 'src/codecs/jpeg2000_image.dart' show Jpeg2000Exception, Jpeg2000Image;
export 'src/dicom_dictionary.dart';
export 'src/dicom_element.dart';
export 'src/dicom_tag.dart';
export 'src/dicom_tags.dart';
export 'src/exceptions.dart';
export 'src/person_name.dart';
export 'src/pixel/dicom_compression.dart';
export 'src/pixel/dicom_frame.dart';
export 'src/pixel/dicom_frame_decoder.dart';
export 'src/pixel/dicom_image.dart';
export 'src/pixel/dicom_pixel_info.dart' show DicomPixelInfo;
export 'src/pixel/dicom_series.dart';
export 'src/pixel/dicom_window.dart';
