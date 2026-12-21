## 0.4.0

- Deflated Explicit VR Little Endian (`1.2.840.10008.1.2.1.99`): the dataset
  after the file meta group is inflated when parsing, with a pure-Dart DEFLATE
  decoder (RFC 1951) that also runs on the web. Tags and native pixels then
  read as usual, and `DicomImage.canDecode` is true. Streams wrapped in a zlib
  header are accepted too. Damaged streams throw `DicomParseException` at the
  start of the dataset (previously every deflated file threw
  `UnsupportedError`). Output is capped at 1 GiB.
- The published package no longer picks up untracked build files from old
  `viewer/` and `codecs/` folders or from the example.

## 0.3.0

One package for everything: `dicom_tags_viewer` and `dicom_tags_codecs` are now
part of `dicom_tags`, and both are discontinued.

- **Flutter viewer** (was `dicom_tags_viewer` 0.1.0): `DicomViewer`,
  `DicomViewerController`, `DicomViewerToolbar` and `DicomThumbnail` in
  `package:dicom_tags/viewer.dart`, which also exports the whole core library.
- **JPEG 2000 and HTJ2K built in** (was `dicom_tags_codecs` 0.1.0): OpenJPEG
  2.5.4 is compiled by a build hook and used by `DicomImage`, `DicomPixelInfo`,
  the viewer and thumbnails with no registration. `canDecode` is true for
  JPEG 2000 where the native library is available (not on the web).
  `DicomJpeg2000Decoder`, `decodeJpeg2000`, `isJpeg2000Supported` and
  `DicomTagsCodecs.register` are exported from `package:dicom_tags/dicom_tags.dart`.
  Explicit and registered decoders are still tried first.
- The viewer names the MPEG-2, MPEG-4 and HEVC syntaxes in its "not supported"
  message.
- The example is now a Flutter app (`example/`), and the command line example
  moved to `example/bin/dicom_info.dart`.
- Breaking: the package now depends on Flutter and needs Flutter 3.38
  (Dart 3.10) or newer, and a C compiler on the build machine (the one Flutter
  already uses). Pure Dart programs without Flutter can stay on 0.2.0.

## 0.2.0

Images: the package now decodes and renders pixel data, still in pure Dart
with no dependencies.

- `DicomImage`: pixel attributes, `decodeFrame`, `renderRgba`, `encodedFrame`
  and `frameFromPixels` (feed it the output of an external decoder).
- Decodes uncompressed pixel data (Implicit VR LE, Explicit VR LE, Explicit VR
  BE) with 8, 16 and 32 bits allocated, Bits Stored below Bits Allocated
  (unused high bits are ignored, signed values are sign extended), several
  frames, `MONOCHROME1`, `MONOCHROME2`, `RGB`, `YBR_FULL`, `YBR_FULL_422`
  and `PALETTE COLOR`, planar and interleaved.
- RLE Lossless (8, 16 and 32 bit, 1 and 3 samples).
- JPEG Lossless (process 14, selection values 1 to 7, point transform,
  restart intervals, precision 2 to 16, 1 to 3 components), transfer syntaxes
  `1.2.840.10008.1.2.4.57` and `.70`.
- JPEG Baseline and Extended (`.4.50`, `.4.51`), in pure Dart: sequential and
  progressive Huffman DCT, 8 and 12 bit, restart intervals, any sampling
  factors (libjpeg style chroma upsampling), 1 to 4 components, Adobe APP14.
  Color is returned as RGB. Output is bit exact with libjpeg-turbo.
- JPEG-LS (`.4.80`, `.4.81`): lossless and near-lossless, 2 to 16 bit, 1 to 3
  components, interleave none, line and sample, custom preset parameters.
- `DicomFrameDecoder`, `DicomDecodedPixels`: plug in a decoder for syntaxes the
  core does not decode (for example JPEG 2000 through a native library).
  `decodeFrame`, `renderRgba` and `DicomPixelInfo.decode` take `decoders`;
  `canDecodeWith` checks; `canDecode` is true for built-in or registered.
- Frames are found with the Basic Offset Table, the Extended Offset Table, or
  by fragment layout.
- `DicomFrame`: stored values with rescale slope and intercept, `range`,
  `autoWindow`, `valueAt`, `toRgba` and `downscale`. Pixel Padding Value is
  left out of `range` and `autoWindow` (new optional `paddingValue`).
- Windowing as in PS3.3 C.11.2: `LINEAR`, `LINEAR_EXACT` and `SIGMOID`, with
  `DicomWindow` and CT presets. `toRgba` uses a lookup table over the stored
  values (see `benchmark/render_benchmark.dart`).
- `DicomSeries.group`: groups instances by Series Instance UID and sorts
  slices along the image normal.
- `DicomCompression.fromTransferSyntax` and `DicomImage.canDecode`. JPEG 2000
  and the other syntaxes throw a `DicomImageException` that names the syntax
  unless a decoder is registered.
- New `DicomTag` constants and dictionary entries: Pixel Padding Value,
  Window Center & Width Explanation, VOI LUT Function, palette color lookup
  table descriptors and data, Extended Offset Table and its lengths.
- `DicomPixelInfo` (`DicomImage.pixelInfo`): the attributes needed to decode a
  frame, with no view into the file buffer. `info.decode(encodedFrame)` equals
  `decodeFrame`, and the pair is cheap to send to another isolate.
- Enhanced multi-frame images: rescale and VOI windows are read from the
  per-frame, then shared, functional groups, then the top level
  (`frameInfo`, `windowsOf`, `defaultWindow(frame, index:)`).
- `DicomImageException` for missing, invalid or unsupported pixel data.
- Parser: an element whose VR bytes are not a known VR in an Explicit VR
  dataset is read as Implicit VR (dictionary VR, 4-byte length) instead of
  failing, and a dataset whose first element shows another VR style or byte
  order than the meta header is read as it is stored. Truly broken data still
  throws `DicomParseException`.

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
