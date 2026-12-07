## 0.1.0

- Initial release.
- Reads DICOM Part 10 files and raw datasets (no preamble).
- Implicit VR LE, Explicit VR LE, Explicit VR BE and all encapsulated syntaxes.
- Sequences with defined and undefined length, with a nesting depth cap.
- Value decoding for string, numeric, `AT`, `DA` and `PN` VRs.
- Built-in dictionary of about 100 common tags and `DicomTag` constants.
- `stopBeforePixelData` (default) for fast metadata-only reads.
- `DicomParseException` with byte offset for truncated or invalid input.
