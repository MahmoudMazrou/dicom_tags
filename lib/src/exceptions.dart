/// Thrown when the input is not valid or complete DICOM data.
class DicomParseException implements Exception {
  /// Creates an exception with a [message] and the byte [offset] where the
  /// problem was detected.
  const DicomParseException(this.message, this.offset);

  /// Human readable description of the problem.
  final String message;

  /// Byte offset (from the start of the input) where parsing failed.
  final int offset;

  @override
  String toString() => 'DicomParseException: $message (at offset $offset)';
}
