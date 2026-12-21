/// VOI LUT Function `(0028,1056)`: how a window maps values to gray levels.
enum DicomVoiFunction {
  /// `LINEAR`, the default (PS3.3 C.11.2.1.2.1).
  linear,

  /// `LINEAR_EXACT` (PS3.3 C.11.2.1.3.2).
  linearExact,

  /// `SIGMOID` (PS3.3 C.11.2.1.3.1).
  sigmoid;

  /// Parses the tag value; unknown or missing values give [linear].
  static DicomVoiFunction parse(String? value) {
    switch (value?.trim().toUpperCase()) {
      case 'LINEAR_EXACT':
        return linearExact;
      case 'SIGMOID':
        return sigmoid;
      default:
        return linear;
    }
  }
}

/// A VOI window: the range of modality values shown from black to white.
///
/// Matches Window Center `(0028,1050)` and Window Width `(0028,1051)`. For CT
/// the values are in Hounsfield units.
class DicomWindow {
  /// Creates a window with a [center], a [width] and an optional [name].
  const DicomWindow(this.center, this.width, {this.name});

  /// Window center (level).
  final double center;

  /// Window width. Values below 1 are treated as 1.
  final double width;

  /// Display name, such as the Window Center & Width Explanation
  /// `(0028,1055)` or a preset name.
  final String? name;

  /// CT brain window.
  static const brain = DicomWindow(40, 80, name: 'Brain');

  /// CT subdural window.
  static const subdural = DicomWindow(75, 215, name: 'Subdural');

  /// CT stroke window.
  static const stroke = DicomWindow(40, 40, name: 'Stroke');

  /// CT lung window.
  static const lung = DicomWindow(-600, 1500, name: 'Lung');

  /// CT mediastinum window.
  static const mediastinum = DicomWindow(50, 350, name: 'Mediastinum');

  /// CT abdomen (soft tissue) window.
  static const abdomen = DicomWindow(50, 400, name: 'Abdomen');

  /// CT liver window.
  static const liver = DicomWindow(30, 150, name: 'Liver');

  /// CT bone window.
  static const bone = DicomWindow(400, 1800, name: 'Bone');

  /// Common CT presets, in Hounsfield units.
  static const List<DicomWindow> ctPresets = [
    brain,
    subdural,
    stroke,
    lung,
    mediastinum,
    abdomen,
    liver,
    bone,
  ];

  /// A copy with the given fields replaced.
  DicomWindow copyWith({double? center, double? width, String? name}) =>
      DicomWindow(
        center ?? this.center,
        width ?? this.width,
        name: name ?? this.name,
      );

  @override
  bool operator ==(Object other) =>
      other is DicomWindow &&
      other.center == center &&
      other.width == width &&
      other.name == name;

  @override
  int get hashCode => Object.hash(center, width, name);

  @override
  String toString() =>
      'DicomWindow(${name == null ? '' : '$name, '}'
      'C $center, W $width)';
}
