import 'dart:typed_data';

import 'dicom_element.dart';
import 'dicom_tag.dart';
import 'parser.dart';
import 'person_name.dart';

/// A parsed DICOM dataset: header tags only, no pixel decoding.
///
/// ```dart
/// final dicom = DicomTags.parse(bytes);
/// print(dicom.patientName);
/// ```
class DicomTags {
  /// Builds a dataset from already parsed [elements].
  ///
  /// Mostly useful for tests; use [DicomTags.parse] to read bytes.
  DicomTags.fromElements(
    Iterable<DicomElement> elements, {
    this.hasPixelData = false,
  }) : elements = List.unmodifiable(elements),
       _index = _buildIndex(elements);

  /// Parses DICOM [bytes] (a Part 10 file or a raw dataset).
  ///
  /// With [stopBeforePixelData] (the default) parsing ends when Pixel Data
  /// `(7FE0,0010)` is reached, so large files are cheap to read. Set it to
  /// `false` to also read the pixel element (as undecoded [DicomElement.rawBytes])
  /// and any elements after it.
  ///
  /// [maxSequenceDepth] limits sequence nesting.
  ///
  /// Deflated Explicit VR Little Endian datasets are inflated first; offsets
  /// in exceptions past the file meta group then count in the inflated bytes.
  ///
  /// Throws [DicomParseException] for truncated or invalid input.
  static DicomTags parse(
    List<int> bytes, {
    bool stopBeforePixelData = true,
    int maxSequenceDepth = 16,
  }) => DicomParser(
    bytes,
    stopBeforePixelData: stopBeforePixelData,
    maxDepth: maxSequenceDepth,
  ).parse();

  /// Quick check for a Part 10 file: 128 byte preamble followed by `DICM`.
  static bool isDicom(List<int> bytes) =>
      bytes.length >= 132 &&
      bytes[128] == 0x44 &&
      bytes[129] == 0x49 &&
      bytes[130] == 0x43 &&
      bytes[131] == 0x4D;

  /// All elements in file order (file meta elements first).
  final List<DicomElement> elements;

  /// Whether Pixel Data `(7FE0,0010)` was reached at the top level.
  final bool hasPixelData;

  final Map<int, DicomElement> _index;

  static Map<int, DicomElement> _buildIndex(Iterable<DicomElement> elements) {
    final map = <int, DicomElement>{};
    for (final e in elements) {
      map.putIfAbsent(e.tag, () => e);
    }
    return map;
  }

  /// The element with [tag], or `null`.
  DicomElement? operator [](int tag) => _index[tag];

  /// Whether the dataset contains [tag].
  bool contains(int tag) => _index.containsKey(tag);

  /// The decoded value of [tag] (see [DicomElement.value]), or `null`.
  dynamic value(int tag) => _index[tag]?.value;

  /// The items of the sequence [tag]; empty when absent or not a sequence.
  List<DicomTags> sequence(int tag) => _index[tag]?.items ?? const [];

  Object? _first(int tag) {
    final v = _index[tag]?.value;
    if (v is List && v is! Uint8List) return v.isEmpty ? null : v.first;
    return v;
  }

  String? _string(int tag) {
    final v = _first(tag);
    return v is String ? v : null;
  }

  int? _int(int tag) {
    final v = _first(tag);
    if (v is int) return v;
    if (v is double) return v.toInt();
    return null;
  }

  double? _double(int tag) {
    final v = _first(tag);
    return v is num ? v.toDouble() : null;
  }

  DateTime? _date(int tag) {
    final v = _first(tag);
    return v is DateTime ? v : null;
  }

  /// Patient's Name `(0010,0010)`.
  PersonName? get patientName {
    final v = _first(DicomTag.patientName);
    return v is PersonName ? v : null;
  }

  /// Patient ID `(0010,0020)`.
  String? get patientId => _string(DicomTag.patientId);

  /// Study Date `(0008,0020)`, as a UTC `DateTime` at midnight.
  DateTime? get studyDate => _date(DicomTag.studyDate);

  /// Modality `(0008,0060)`, for example `CT`.
  String? get modality => _string(DicomTag.modality);

  /// Study Description `(0008,1030)`.
  String? get studyDescription => _string(DicomTag.studyDescription);

  /// Study Instance UID `(0020,000D)`.
  String? get studyInstanceUid => _string(DicomTag.studyInstanceUid);

  /// Series Instance UID `(0020,000E)`.
  String? get seriesInstanceUid => _string(DicomTag.seriesInstanceUid);

  /// SOP Instance UID `(0008,0018)`.
  String? get sopInstanceUid => _string(DicomTag.sopInstanceUid);

  /// Transfer Syntax UID `(0002,0010)`; `null` for raw datasets without a
  /// file meta group.
  String? get transferSyntaxUid => _string(DicomTag.transferSyntaxUid);

  /// Rows `(0028,0010)`.
  int? get rows => _int(DicomTag.rows);

  /// Columns `(0028,0011)`.
  int? get columns => _int(DicomTag.columns);

  /// Number of Frames `(0028,0008)`; `null` when absent (a single frame).
  int? get numberOfFrames => _int(DicomTag.numberOfFrames);

  /// Bits Allocated `(0028,0100)`.
  int? get bitsAllocated => _int(DicomTag.bitsAllocated);

  /// Pixel Spacing `(0028,0030)` as `[row spacing, column spacing]` in mm.
  List<double>? get pixelSpacing {
    final v = _index[DicomTag.pixelSpacing]?.value;
    if (v is double) return [v];
    if (v is List<double>) return v;
    return null;
  }

  /// Photometric Interpretation `(0028,0004)`, for example `MONOCHROME2`.
  String? get photometricInterpretation =>
      _string(DicomTag.photometricInterpretation);

  /// Window Center `(0028,1050)` (first value when there are several).
  double? get windowCenter => _double(DicomTag.windowCenter);

  /// Window Width `(0028,1051)` (first value when there are several).
  double? get windowWidth => _double(DicomTag.windowWidth);

  @override
  String toString() =>
      'DicomTags(${elements.length} elements, modality: $modality, '
      'patient: $patientName)';
}
