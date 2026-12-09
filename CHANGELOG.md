## 0.1.0

First release.

- Reads DICOM Part 10 files and raw datasets without a preamble.
- Transfer syntaxes: Implicit VR Little Endian, Explicit VR Little Endian,
  Explicit VR Big Endian, and all encapsulated syntaxes (header only).
- Sequences (`SQ`) with defined and undefined length, nested as
  `List<DicomTags>`, with a configurable depth cap (`maxSequenceDepth`).
- Value decoding for string, integer, floating point, `AT`, `DA` (`DateTime`)
  and `PN` (`PersonName`) VRs; binary VRs as `Uint8List`.
- Typed getters for common tags: `patientName`, `patientId`, `studyDate`,
  `modality`, `rows`, `columns`, `pixelSpacing`, `windowCenter`, and more.
- Built-in dictionary of about 100 common tags and `DicomTag` constants.
- `stopBeforePixelData` (default `true`) for fast metadata-only reads.
- `DicomTags.isDicom` to sniff the `DICM` magic.
- `DicomParseException` with the byte offset for truncated or invalid input.
- Pure Dart: works on Android, iOS, web, desktop and server; no dependencies.
