// ignore_for_file: avoid_print
/// Example for `package:dicom_tags`: print the header of a DICOM file.
///
/// Run with `dart run example/main.dart path/to/file.dcm`.
library;

import 'dart:io';

import 'package:dicom_tags/dicom_tags.dart';

/// Prints the header tags of a DICOM file as a table.
///
/// Parses the file given on the command line with [DicomTags.parse] (header
/// only, no pixel decoding), then prints the main fields and every tag.
///
/// Usage: dart run example/main.dart path/to/file.dcm
void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run example/main.dart <file.dcm>');
    exitCode = 64;
    return;
  }

  final bytes = File(args.single).readAsBytesSync();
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
  print('Image     : ${dicom.columns} x ${dicom.rows}, '
      '${dicom.bitsAllocated} bit, pixel data: ${dicom.hasPixelData}');
  print('Syntax    : ${dicom.transferSyntaxUid ?? 'unknown'}');
  print('');
  _printTable(dicom, 0);
}

void _printTable(DicomTags dicom, int depth) {
  final indent = '  ' * depth;
  for (final e in dicom.elements) {
    final value = e.displayValue;
    final shown = value.length > 60 ? '${value.substring(0, 57)}...' : value;
    print('$indent${e.tagString}  ${e.vr}  '
        '${(e.keyword ?? '').padRight(32 - indent.length)}  $shown');
    for (final item in e.items) {
      print('$indent  -- item');
      _printTable(item, depth + 2);
    }
  }
}
