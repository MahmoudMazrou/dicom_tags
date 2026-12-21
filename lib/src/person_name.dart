/// A DICOM person name (VR `PN`), for example `Doe^John^Q^Dr^Jr`.
///
/// Only the first (alphabetic) component group is split into parts. The
/// ideographic and phonetic groups, when present, are kept as raw strings.
class PersonName {
  /// Creates a person name from its parts.
  const PersonName({
    this.family = '',
    this.given = '',
    this.middle = '',
    this.prefix = '',
    this.suffix = '',
    this.ideographic,
    this.phonetic,
    String? raw,
  }) : _raw = raw;

  /// Parses a DICOM `PN` string such as `Doe^John`.
  factory PersonName.parse(String raw) {
    final groups = raw.split('=');
    final parts = groups.first.split('^');
    String part(int i) => i < parts.length ? parts[i].trim() : '';
    String? group(int i) =>
        i < groups.length && groups[i].trim().isNotEmpty ? groups[i] : null;
    return PersonName(
      family: part(0),
      given: part(1),
      middle: part(2),
      prefix: part(3),
      suffix: part(4),
      ideographic: group(1),
      phonetic: group(2),
      raw: raw,
    );
  }

  /// Family name (empty when absent).
  final String family;

  /// Given name (empty when absent).
  final String given;

  /// Middle name (empty when absent).
  final String middle;

  /// Name prefix, for example `Dr` (empty when absent).
  final String prefix;

  /// Name suffix, for example `Jr` (empty when absent).
  final String suffix;

  /// Raw ideographic component group, if present.
  final String? ideographic;

  /// Raw phonetic component group, if present.
  final String? phonetic;

  final String? _raw;

  /// The name in DICOM format, for example `Doe^John`.
  String get raw =>
      _raw ??
      [
        family,
        given,
        middle,
        prefix,
        suffix,
      ].join('^').replaceFirst(RegExp(r'\^+$'), '');

  /// Display form: prefix, given, middle, family, suffix separated by spaces.
  @override
  String toString() => [
    prefix,
    given,
    middle,
    family,
    suffix,
  ].where((p) => p.isNotEmpty).join(' ');

  @override
  bool operator ==(Object other) => other is PersonName && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;
}
