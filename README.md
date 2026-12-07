# dicom_tags

[![pub package](https://img.shields.io/pub/v/dicom_tags.svg)](https://pub.dev/packages/dicom_tags)
[![CI](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml/badge.svg)](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Read DICOM header tags in pure Dart. Fast, tiny, no pixel decoding, runs everywhere.**

```dart
final dicom = DicomTags.parse(bytes);
print('${dicom.patientName} - ${dicom.modality} - ${dicom.rows}x${dicom.columns}');
print(dicom[DicomTag.studyDescription]?.value);
```

## Features

- Pure Dart, no Flutter, no `dart:io`, no native code: mobile, web, server, CLI.
- Metadata first: stops before Pixel Data by default, so listing screens stay fast.
- Part 10 files (preamble + `DICM`) and raw datasets without a preamble.
- Implicit VR LE, Explicit VR LE, Explicit VR BE and every encapsulated syntax.
- Sequences with defined or undefined length, nested into `List<DicomTags>`.
- Typed values: numbers, `DateTime` for dates, `PersonName` for names, bytes for binary.
- Typed getters for common tags (`patientName`, `modality`, `rows`, `pixelSpacing`, ...).
- Built-in dictionary of about 100 common tags, plus `DicomTag` constants.
- Defensive: bad input throws `DicomParseException` with the byte offset. Never loops forever or allocates from a bad length.

## Usage

```dart
import 'package:dicom_tags/dicom_tags.dart';

final dicom = DicomTags.parse(bytes); // Uint8List or List<int>

dicom.patientName;          // PersonName? (family, given, toString)
dicom.studyDate;            // DateTime? (UTC)
dicom.pixelSpacing;         // List<double>?
dicom[DicomTag.modality];   // DicomElement? (tag, vr, keyword, value, rawBytes)
dicom.value(0x00100020);    // lookup by numeric tag
dicom.sequence(DicomTag.referencedImageSequence); // List<DicomTags>
dicom.hasPixelData;         // Pixel Data was reached

DicomTags.isDicom(bytes);   // preamble + "DICM" sniff
DicomTags.parse(bytes, stopBeforePixelData: false); // also read Pixel Data bytes
```

Multi-valued elements return a `List`, single values return the value itself.
Empty elements have a `null` value.

## Supported transfer syntaxes

| Transfer syntax | UID | Supported |
| --- | --- | --- |
| Implicit VR Little Endian | `1.2.840.10008.1.2` | Yes |
| Explicit VR Little Endian | `1.2.840.10008.1.2.1` | Yes |
| Explicit VR Big Endian | `1.2.840.10008.1.2.2` | Yes |
| JPEG, JPEG-LS, JPEG 2000, RLE, other encapsulated | `1.2.840.10008.1.2.4.*`, `1.2.840.10008.1.2.5` | Yes (header only, pixels are not decoded) |
| Deflated Explicit VR Little Endian | `1.2.840.10008.1.2.1.99` | No, throws `UnsupportedError` |

## Limitations

- No pixel decoding, rendering or windowing. This package reads metadata only.
- Deflated transfer syntax is not supported yet.
- Character sets: `ISO_IR 192` is decoded as UTF-8, everything else as Latin-1. ISO 2022 code extensions, Greek, Cyrillic, Arabic, Japanese, Korean and Chinese legacy sets are not converted.
- Dates (`DA`) are returned as UTC midnight `DateTime`. `TM` and `DT` stay strings.
- 64-bit `SV`/`UV` values lose precision above 2^53 on the web, and `UV` above 2^63 wraps on the VM.
- Read-only: no writing, anonymizing or de-identification.
- The built-in dictionary is small on purpose. Other tags still parse (VR from the file, `UN` for implicit VR).
- The whole input must be in memory. Reading only the first few hundred KB of a file is usually enough for the header.

## Why another DICOM package?

- **Pure Dart.** No Flutter dependency, no FFI, no native libraries.
- **Web support.** Nothing from `dart:io` in the library, and 64-bit reads avoid `ByteData.getInt64`.
- **No native deps.** Nothing to build per platform.
- **MIT licensed.** Use it in commercial apps.
- **Metadata first.** Built for gallery and listing screens: parse the header, skip the pixels, move on.

## Example

```sh
dart run example/main.dart path/to/file.dcm
```

## Contributing

Issues and pull requests are welcome at
[github.com/MahmoudMazrou/dicom_tags](https://github.com/MahmoudMazrou/dicom_tags).
Please do not attach real patient data to issues.

## License

MIT, see [LICENSE](LICENSE).

---

Made by Mahmoud Mazrou -
[GitHub](https://github.com/MahmoudMazrou) -
[LinkedIn](https://www.linkedin.com/in/mahmoud-said-mazrou-9a5a081b9/)
