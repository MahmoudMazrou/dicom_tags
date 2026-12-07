import 'dart:typed_data';

import 'dicom_dictionary.dart';
import 'dicom_tags.dart';

/// One data element of a DICOM dataset.
class DicomElement {
  /// Creates an element.
  const DicomElement({
    required this.tag,
    required this.vr,
    required this.value,
    required this.rawBytes,
    required this.offset,
    this.items = const [],
  });

  /// Tag as `(group << 16) | element`.
  final int tag;

  /// Value representation (two letters). Taken from the file for explicit VR,
  /// from the built-in dictionary for implicit VR (`UN` when unknown).
  final String vr;

  /// Decoded value, or `null` when the element is empty.
  ///
  /// Single-valued elements hold the value itself, multi-valued elements a
  /// `List`. Types by VR: `String`, `int`, `double`, `DateTime` (DA),
  /// `PersonName` (PN), `Uint8List` (binary VRs) and `List<DicomTags>` (SQ).
  final Object? value;

  /// Undecoded value bytes (a view into the input, not a copy).
  final Uint8List rawBytes;

  /// Byte offset of the element header in the input.
  final int offset;

  /// Items of a sequence (`SQ`). Empty for other VRs.
  final List<DicomTags> items;

  /// Whether this element is a sequence.
  bool get isSequence => vr == 'SQ';

  /// Keyword from the built-in dictionary, or `null` when unknown.
  String? get keyword => DicomDictionary.keywordOf(tag);

  /// Tag formatted as `(GGGG,EEEE)`.
  String get tagString => formatTag(tag);

  /// The value as a list: empty when there is no value, one entry for a
  /// single value.
  List<Object?> get values {
    final v = value;
    if (v == null) return const [];
    if (v is Uint8List) return [v];
    if (v is List) return v;
    return [v];
  }

  /// Short text for display: binary data and sequences are summarised.
  String get displayValue {
    final v = value;
    if (v == null) return '';
    if (isSequence) {
      return '<${items.length} item${items.length == 1 ? '' : 's'}>';
    }
    if (v is Uint8List) return '<${v.length} bytes>';
    if (v is List) return v.join('\\');
    return v.toString();
  }

  /// Formats [tag] as `(GGGG,EEEE)`.
  static String formatTag(int tag) {
    String hex(int v) => v.toRadixString(16).toUpperCase().padLeft(4, '0');
    return '(${hex(tag >> 16)},${hex(tag & 0xFFFF)})';
  }

  @override
  String toString() => '$tagString $vr ${keyword ?? '?'}: $displayValue';
}
