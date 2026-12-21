/// Thrown when pixel data is missing, invalid or in an unsupported format.
class DicomImageException implements Exception {
  /// Creates an exception with a [message].
  const DicomImageException(this.message);

  /// Human readable description of the problem.
  final String message;

  @override
  String toString() => 'DicomImageException: $message';
}
