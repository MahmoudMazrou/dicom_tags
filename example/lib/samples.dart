import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

/// Credit line shown in the app and in the README.
const String sampleCredit =
    'Sample images: pydicom-data (github.com/pydicom/pydicom-data)';

const String _baseUrl =
    'https://raw.githubusercontent.com/pydicom/pydicom-data/'
    'abc42b90985fb6cf385aa4af766d2c9c94a257a4/data_store/data/';

/// One image of the gallery: a public sample that is downloaded on demand, or
/// a file the user opened.
class SampleItem extends ChangeNotifier {
  /// A public sample downloaded from the pydicom-data repository.
  SampleItem.remote({
    required this.title,
    required this.detail,
    required String file,
  }) : url = Uri.parse('$_baseUrl$file');

  /// Files chosen by the user.
  SampleItem.local({
    required this.title,
    required this.detail,
    required List<Uint8List> this.files,
  }) : url = null;

  /// Short description of the image.
  final String title;

  /// Transfer syntax and size information.
  final String detail;

  /// Where the sample comes from, or `null` for local files.
  final Uri? url;

  /// The downloaded or opened files, kept in memory.
  List<Uint8List>? files;

  /// Bytes received so far while downloading.
  int received = 0;

  /// Total size when the server reports it.
  int? total;

  /// The last download error, or `null`.
  Object? error;

  /// Whether a download is running.
  bool isLoading = false;

  /// Whether the image is available.
  bool get isReady => files != null;

  /// Downloads the sample. Does nothing when it is already there or running.
  Future<void> download(http.Client client) async {
    final target = url;
    if (target == null || isReady || isLoading) return;
    isLoading = true;
    error = null;
    received = 0;
    total = null;
    notifyListeners();
    try {
      final response = await client.send(http.Request('GET', target));
      if (response.statusCode != 200) {
        throw http.ClientException(
          'The server answered ${response.statusCode}',
          target,
        );
      }
      total = response.contentLength;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        bytes.add(chunk);
        received += chunk.length;
        notifyListeners();
      }
      files = [bytes.takeBytes()];
    } catch (e) {
      error = e;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}

/// The public samples. Pixel data formats and sizes were checked against the
/// pinned files.
List<SampleItem> publicSamples() => [
  SampleItem.remote(
    title: 'CT head',
    detail: '512x512, Explicit VR Little Endian',
    file: '693_UNCI.dcm',
  ),
  SampleItem.remote(
    title: 'Enhanced CT',
    detail: '2 frames, Explicit VR Little Endian',
    file: 'eCT_Supplemental.dcm',
  ),
  SampleItem.remote(
    title: 'MR shoulder',
    detail: '1024x1024, Explicit VR Little Endian',
    file: 'MR2_UNCI.dcm',
  ),
  SampleItem.remote(
    title: 'MR abdomen',
    detail: '484x484, Explicit VR Little Endian',
    file: 'MR-SIEMENS-DICOM-WithOverlays.dcm',
  ),
  SampleItem.remote(
    title: 'MR, 10 frames',
    detail: 'RLE Lossless',
    file: 'emri_small_RLE.dcm',
  ),
  SampleItem.remote(
    title: 'CR chest',
    detail: 'MONOCHROME1, Explicit VR Little Endian',
    file: 'RG1_UNCI.dcm',
  ),
  SampleItem.remote(
    title: 'CR leg',
    detail: 'MONOCHROME1, Explicit VR Little Endian',
    file: 'RG3_UNCI.dcm',
  ),
  SampleItem.remote(
    title: 'Ultrasound color Doppler',
    detail: 'RGB, Explicit VR Little Endian',
    file: 'US1_UNCI.dcm',
  ),
  SampleItem.remote(
    title: 'Echo',
    detail: '8-bit, JPEG Lossless',
    file: 'JPGLosslessP14SV1_1s_1f_8b.dcm',
  ),
  SampleItem.remote(
    title: 'Nuclear medicine bone scan',
    detail: '16-bit, JPEG Lossless',
    file: 'JPEG-LL.dcm',
  ),
  SampleItem.remote(
    title: 'Color multi-frame',
    detail: '120 frames, JPEG Baseline',
    file: 'color3d_jpeg_baseline.dcm',
  ),
];
