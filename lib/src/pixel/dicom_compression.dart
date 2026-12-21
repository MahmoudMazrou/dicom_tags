/// How the pixel data of a dataset is encoded, derived from its transfer
/// syntax.
enum DicomCompression {
  /// Uncompressed (native) pixel data: Implicit VR LE, Explicit VR LE or
  /// Explicit VR BE.
  none,

  /// Deflated Explicit VR Little Endian: the dataset after the file meta
  /// group is deflated. It is inflated when parsing, so its pixels are native.
  deflate,

  /// RLE Lossless.
  rle,

  /// JPEG Baseline (process 1), 8-bit lossy.
  jpegBaseline,

  /// JPEG Extended (processes 2 and 4), up to 12-bit lossy.
  jpegExtended,

  /// JPEG Lossless (process 14), including selection value 1.
  jpegLossless,

  /// JPEG-LS, lossless or near-lossless.
  jpegLs,

  /// JPEG 2000 and High-Throughput JPEG 2000, lossless or lossy.
  jpeg2000,

  /// Any other encapsulated syntax (MPEG-2, MPEG-4, HEVC, ...).
  other;

  /// The compression used by [transferSyntaxUid]. A `null` UID (a raw dataset
  /// without file meta information) means Implicit VR Little Endian, so
  /// [none].
  static DicomCompression fromTransferSyntax(String? transferSyntaxUid) {
    final uid = transferSyntaxUid?.trim();
    switch (uid) {
      case null:
      case '':
      case '1.2.840.10008.1.2': // Implicit VR Little Endian
      case '1.2.840.10008.1.2.1': // Explicit VR Little Endian
      case '1.2.840.10008.1.2.2': // Explicit VR Big Endian
        return none;
      case '1.2.840.10008.1.2.1.99':
        return deflate;
      case '1.2.840.10008.1.2.5':
        return rle;
      case '1.2.840.10008.1.2.4.50':
        return jpegBaseline;
      case '1.2.840.10008.1.2.4.51':
        return jpegExtended;
      case '1.2.840.10008.1.2.4.57':
      case '1.2.840.10008.1.2.4.70':
        return jpegLossless;
      case '1.2.840.10008.1.2.4.80':
      case '1.2.840.10008.1.2.4.81':
        return jpegLs;
      case '1.2.840.10008.1.2.4.90':
      case '1.2.840.10008.1.2.4.91':
      case '1.2.840.10008.1.2.4.92':
      case '1.2.840.10008.1.2.4.93':
      case '1.2.840.10008.1.2.4.201':
      case '1.2.840.10008.1.2.4.202':
      case '1.2.840.10008.1.2.4.203':
        return jpeg2000;
      default:
        return other;
    }
  }

  /// Whether pixel data with this compression is stored as encapsulated
  /// fragments.
  bool get isEncapsulated => this != none && this != deflate;
}
