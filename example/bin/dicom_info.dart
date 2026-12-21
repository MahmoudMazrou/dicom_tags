// ignore_for_file: avoid_print
/// Example for `package:dicom_tags`: print the header of a DICOM file and,
/// with a second argument, render its first frame to a PPM image.
///
/// Run from example/ with `dart run bin/dicom_info.dart path/to/file.dcm [image.ppm]`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dicom_tags/dicom_tags.dart';

/// Prints the header tags of a DICOM file as a table.
///
/// Parses the file given on the command line with [DicomTags.parse] (header
/// only), then prints the main fields and every tag. With an output path it
/// also decodes frame 0 with [DicomImage] and writes it as a PPM image.
///
/// Usage: dart run bin/dicom_info.dart path/to/file.dcm [image.ppm]
void main(List<String> args) {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'Usage: dart run bin/dicom_info.dart <file.dcm> [image.ppm]',
    );
    exitCode = 64;
    return;
  }

  final bytes = File(args.first).readAsBytesSync();
  final DicomTags dicom;
  try {
    dicom = DicomTags.parse(bytes);
  } on DicomParseException catch (e) {
    stderr.writeln('Not a readable DICOM file: $e');
    exitCode = 1;
    return;
  }

  print('Patient   : ${dicom.patientName ?? '-'} (${dicom.patientId ?? '-'})');
  print('Study     : ${dicom.studyDescription ?? '-'} on ${dicom.studyDate}');
  print('Modality  : ${dicom.modality ?? '-'}');
  print(
    'Image     : ${dicom.columns} x ${dicom.rows}, '
    '${dicom.bitsAllocated} bit, pixel data: ${dicom.hasPixelData}',
  );
  print('Syntax    : ${dicom.transferSyntaxUid ?? 'unknown'}');
  print('');
  _printTable(dicom, 0);

  if (args.length == 2) _render(bytes, args[1]);
}

/// Renders frame 0 of the DICOM file in [bytes] to a PPM file at [path].
void _render(List<int> bytes, String path) {
  try {
    final image = DicomImage.parse(bytes);
    if (!image.canDecode) {
      stderr.writeln(
        '${image.compression.name} is not decoded by this '
        'package; use encodedFrame with an external decoder.',
      );
      exitCode = 1;
      return;
    }
    // The first window stored in the file, or the range of the frame.
    final rgba = image.renderRgba(0);
    final out = BytesBuilder()
      ..add('P6\n${image.columns} ${image.rows}\n255\n'.codeUnits);
    for (var i = 0; i < rgba.length; i += 4) {
      out.add([rgba[i], rgba[i + 1], rgba[i + 2]]); // PPM has no alpha
    }
    File(path).writeAsBytesSync(out.takeBytes());
    print('Frame 0 written to $path');
  } on DicomParseException catch (e) {
    stderr.writeln('Cannot read the pixel data: $e');
    exitCode = 1;
  } on DicomImageException catch (e) {
    stderr.writeln('Cannot render the image: $e');
    exitCode = 1;
  }
}

void _printTable(DicomTags dicom, int depth) {
  final indent = '  ' * depth;
  for (final e in dicom.elements) {
    final value = e.displayValue;
    final shown = value.length > 60 ? '${value.substring(0, 57)}...' : value;
    print(
      '$indent${e.tagString}  ${e.vr}  '
      '${(e.keyword ?? '').padRight(32 - indent.length)}  $shown',
    );
    for (final item in e.items) {
      print('$indent  -- item');
      _printTable(item, depth + 2);
    }
  }
}
