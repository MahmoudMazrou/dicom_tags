/// Read DICOM header tags in pure Dart, without decoding pixels.
///
/// [DicomTags.parse] reads a DICOM Part 10 file (or a raw dataset) and returns
/// a [DicomTags] with typed getters for common tags, lookup by numeric tag, and
/// nested sequences. By default parsing stops before Pixel Data, so it is cheap
/// even for large files. Works on mobile, web and server (no `dart:io`).
///
/// ```dart
/// import 'package:dicom_tags/dicom_tags.dart';
///
/// final dicom = DicomTags.parse(bytes);
/// print(dicom.patientName);
/// print(dicom[DicomTag.modality]?.value);
/// ```
///
/// Bad input throws [DicomParseException]. Names are looked up through
/// [DicomDictionary] and [DicomTag].
library;

export 'src/dicom_dictionary.dart';
export 'src/dicom_element.dart';
export 'src/dicom_tag.dart';
export 'src/dicom_tags.dart';
export 'src/exceptions.dart';
export 'src/person_name.dart';
