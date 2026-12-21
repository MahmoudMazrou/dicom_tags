# dicom_tags

[![pub package](https://img.shields.io/pub/v/dicom_tags.svg)](https://pub.dev/packages/dicom_tags)
[![CI](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml/badge.svg)](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Read DICOM header tags and decode images in pure Dart. No dependencies, runs everywhere.**

```dart
final dicom = DicomTags.parse(bytes);
print('${dicom.patientName} - ${dicom.modality} - ${dicom.rows}x${dicom.columns}');
print(dicom[DicomTag.studyDescription]?.value);
```

## Installation

```sh
dart pub add dicom_tags
```

## Features

- Pure Dart, no Flutter, no `dart:io`, no native code: mobile, web, server, CLI.
- Metadata first: stops before Pixel Data by default, so listing screens stay fast.
- Images when you want them: uncompressed, RLE, JPEG (Lossless, Baseline, Extended, progressive) and JPEG-LS pixel data, windowing and RGBA rendering. See [Images](#images).
- Part 10 files (preamble + `DICM`) and raw datasets without a preamble.
- Implicit VR LE, Explicit VR LE, Explicit VR BE and every encapsulated syntax.
- Sequences with defined or undefined length, nested into `List<DicomTags>`.
- Typed values: numbers, `DateTime` for dates, `PersonName` for names, bytes for binary.
- Typed getters for common tags (`patientName`, `modality`, `rows`, `pixelSpacing`, ...).
- Built-in dictionary of about 110 common tags, plus `DicomTag` constants.
- Defensive: bad input throws `DicomParseException` with the byte offset. Never loops forever or allocates from a bad length.
- Tolerant of common real-world mistakes: elements with an invalid VR in an Explicit VR dataset, and datasets whose VR style or byte order differs from the meta header, are read the way mature toolkits read them.
- Companion packages: [`dicom_tags_viewer`](https://pub.dev/packages/dicom_tags_viewer) (Flutter viewer widget) and [`dicom_tags_codecs`](https://pub.dev/packages/dicom_tags_codecs) (native JPEG 2000 and HTJ2K).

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

## Images

`DicomImage` decodes the pixels of a dataset and renders them to RGBA, ready for
`ui.decodeImageFromPixels` in Flutter or a canvas on the web.

```dart
import 'package:dicom_tags/dicom_tags.dart';

final image = DicomImage.parse(bytes); // parses with Pixel Data

print('${image.columns} x ${image.rows}, ${image.frameCount} frame(s)');

// A CT slice with the lung window (Hounsfield units).
final rgba = image.renderRgba(0, window: DicomWindow.lung);

// Or work with the values: stored values, slope and intercept.
final frame = image.decodeFrame(0);
print(frame.range);            // (min: -1024.0, max: 3071.0), padding excluded
print(frame.valueAt(256, 256)); // modality value, for example HU
final thumbnail = frame.downscale(128).toRgba(window: image.defaultWindow(frame));

// The slices of a study, grouped by series and sorted by position.
final series = DicomSeries.group([for (final b in files) DicomTags.parse(b)]);
```

`renderRgba` uses the first window stored in the file when you do not pass one,
and the frame's value range otherwise. `MONOCHROME1` is shown inverted, and
`invert: true` flips the result. Color images ignore windows.

Enhanced multi-frame files (Enhanced CT, MR, ...) keep rescale and windows in
their functional groups: `rescaleSlope`, `windows` and the other getters report
frame 0, and `frameInfo(i)` / `windowsOf(i)` give the values of frame `i`.

Every frame is decoded on demand, so a multi-frame file costs nothing until you
ask for a frame. Decoding problems throw `DicomImageException` (never a
`RangeError`), also for truncated or damaged pixel data.

### Decoding on another isolate

`DicomImage` and `DicomTags` hold views into the file buffer, so sending them
to an isolate copies the whole file. Send `image.pixelInfo` (a small immutable
`DicomPixelInfo` with copied palette tables) and a copy of one encoded frame
instead:

```dart
final info = image.pixelInfo;
final bytes = Uint8List.fromList(image.encodedFrame(0)); // copy: it is a view
final frame = await Isolate.run(() => info.decode(bytes)); // same as decodeFrame(0)
```

### Plug-in decoders

JPEG 2000 and the video syntaxes are not decoded by the core. `image.canDecode`
tells you, and you can plug in a decoder by implementing `DicomFrameDecoder`.
It must be sendable to other isolates, so keep native handles out of its fields
and open them lazily:

```dart
class MyJpeg2000Decoder extends DicomFrameDecoder {
  const MyJpeg2000Decoder();

  @override
  String get name => 'MyJpeg2000';

  @override
  bool canDecode(DicomPixelInfo info) =>
      info.compression == DicomCompression.jpeg2000;

  @override
  DicomDecodedPixels decode(DicomPixelInfo info, Uint8List encodedFrame) {
    final pixels = nativeDecode(encodedFrame); // little endian, interleaved
    return DicomDecodedPixels(pixels, photometricInterpretation: 'RGB');
  }
}

DicomFrameDecoder.register(const MyJpeg2000Decoder()); // once per isolate
final frame = image.decodeFrame(0);                    // built-in codecs first
// or without registering:
final same = image.decodeFrame(0, decoders: const [MyJpeg2000Decoder()]);
```

The null fields of `DicomDecodedPixels` mean "as in the dataset". Rescale and VOI
of the frame still apply. Exceptions from a decoder are wrapped in
`DicomImageException` with the decoder's name. `canDecodeWith(decoders)` checks
without decoding. For JPEG 2000 and HTJ2K there is a ready decoder:
[`dicom_tags_codecs`](https://pub.dev/packages/dicom_tags_codecs) (OpenJPEG through
`dart:ffi`, on Android, iOS and desktop).

If you prefer to decode outside the package, `image.encodedFrame(0)` returns the
codestream and `image.frameFromPixels(pixels, ...)` turns the result into a
frame.

### What is supported

| Transfer syntax | Decoded | Checked against |
| --- | --- | --- |
| Implicit VR LE, Explicit VR LE, Explicit VR BE | Yes | pydicom, real files |
| RLE Lossless (`1.2.840.10008.1.2.5`) | Yes | pydicom, real files |
| JPEG Lossless (`.4.57`, `.4.70`) | Yes | pydicom with libjpeg, real files; selection values 2 to 7 and restart intervals against libjpeg |
| Deflated Explicit VR LE | No (`UnsupportedError` when parsing) | |
| JPEG Baseline (`.4.50`) and Extended (`.4.51`) | Yes: sequential and progressive Huffman DCT, 8 and 12 bit, restart intervals, any sampling factors, 1 to 4 components | Bit exact against libjpeg-turbo (`djpeg`) on generated streams (every sampling mode, progressive, restarts, 8 and 12 bit) and the 4 real study files; pydicom with libjpeg on real DICOM files (at most 1 on gray, 3 to 5 on subsampled color, where pydicom converts YCbCr itself) |
| JPEG-LS (`.4.80`, `.4.81`) | Yes: 2 to 16 bit, 1 to 3 components, interleave none, line and sample, preset parameters | Exact against pydicom with libjpeg on all 12 JPEG-LS files of its test data, and ffmpeg |
| JPEG 2000, HTJ2K | With [`dicom_tags_codecs`](https://pub.dev/packages/dicom_tags_codecs) or another [plug-in decoder](#plug-in-decoders) | |
| Other (video) | No | |

All 1115 files of the six public sample studies on dicomlibrary.com (CT and
OT uncompressed, MR JPEG Lossless, XC JPEG Baseline color, PX, and JPEG 2000
ophthalmic studies with `dicom_tags_codecs`) decode on the Dart VM, the iOS
simulator and an Android emulator, to identical pixels on all three.

| Pixel data | Supported |
| --- | --- |
| Bits Allocated 8, 16, 32; Bits Stored below Bits Allocated; signed and unsigned | Yes. Unused high bits are ignored. Unsigned 32-bit values above 2^31 - 1 saturate |
| Bits Allocated 1 (bit packed) | No |
| `MONOCHROME1`, `MONOCHROME2` | Yes |
| `RGB`, `YBR_FULL`, `YBR_FULL_422` (converted to RGB) | Yes, planar and interleaved. Samples wider than 8 bits keep their top 8 stored bits |
| `PALETTE COLOR` (8 or 16 bit tables) | Yes. Segmented tables are not supported |
| `YBR_PARTIAL_420`, `YBR_ICT`, `YBR_RCT`, other | No |
| Multi-frame | Yes |
| Float Pixel Data and Double Float Pixel Data | No |

Windowing follows PS3.3 C.11.2: `LINEAR`, `LINEAR_EXACT` and `SIGMOID`. The
modality value is `stored * slope + intercept`. Pixel Padding Value is left out
of `range` and `autoWindow`. Point transforms in JPEG Lossless are implemented
as in ITU-T T.81 but only covered by round trip tests: no real file with one was
available. JPEG-LS restart markers and DNL, arithmetic coded and hierarchical
JPEG, JPEG-LS mapping tables and point transforms are not supported (JPEG-LS
restarts follow the standard as read, with no real file to check them against).

Color JPEG streams come out as RGB: YCbCr is converted unless an Adobe marker
says the samples already are RGB; when the stream has no marker at all, the
dataset's Photometric Interpretation decides (`RGB` is kept, `YBR_*` converted).
JPEG chroma is upsampled like libjpeg (triangle filter), so results match it.

`benchmark/render_benchmark.dart` measures a synthetic 512 x 512, 16-bit frame
(Apple silicon Mac, Dart 3.13, JIT): `toRgba` takes about 0.7 ms, decoding
takes about 1 ms (uncompressed), 2 ms (RLE) and 10 ms (JPEG Lossless), 19 ms for JPEG-LS. A 512 x 512 baseline JPEG gray frame decodes in about 3 ms and a 1536 x 1152 YBR 4:2:2 frame in about 45 ms (the benchmark's own simple encoder makes the streams).

## Flutter example

Load a file with [`file_picker`](https://pub.dev/packages/file_picker) (or from
assets with `rootBundle.load`) and show the tags in a `ListView`. This package
does not depend on Flutter or `file_picker`.

```dart
final result = await FilePicker.platform.pickFiles(withData: true);
final bytes = result?.files.single.bytes; // from assets: (await rootBundle.load(path)).buffer.asUint8List()
if (bytes == null) return;

final dicom = DicomTags.parse(bytes);

ListView.builder(
  itemCount: dicom.elements.length,
  itemBuilder: (context, i) {
    final e = dicom.elements[i];
    return ListTile(
      dense: true,
      title: Text(e.keyword ?? e.tagString),
      subtitle: Text(e.displayValue),
      trailing: Text(e.vr),
    );
  },
);
```

## Reading only the header of large files

The header sits at the start of the file, so there is no need to load a whole
multi-hundred-MB study. Read the first few hundred KB and parse that:

```dart
import 'dart:io';

Future<DicomTags> readHeader(String path, {int kb = 256}) async {
  final file = await File(path).open();
  try {
    final bytes = await file.read(kb * 1024);
    return DicomTags.parse(bytes); // stops before Pixel Data by default
  } finally {
    await file.close();
  }
}
```

If the header is longer than the bytes you read, `parse` throws
`DicomParseException`. Retry with a larger `kb`.

## Performance

`benchmark/parse_benchmark.dart` parses a synthetic Explicit VR Little Endian
dataset of 512 elements (8.8 KB, a mix of `LO`, `US` and `DS`) 20,000 times
after a warm-up.

```sh
dart run benchmark/parse_benchmark.dart
```

Measured on the author's machine (Apple silicon Mac, Dart 3.13, JIT): about
**163 us per parse** (roughly 0.3 us per element). An AOT build
(`dart compile exe`) measured about 154 us. Your numbers will vary.

## Supported transfer syntaxes

| Transfer syntax | UID | Supported |
| --- | --- | --- |
| Implicit VR Little Endian | `1.2.840.10008.1.2` | Yes |
| Explicit VR Little Endian | `1.2.840.10008.1.2.1` | Yes |
| Explicit VR Big Endian | `1.2.840.10008.1.2.2` | Yes |
| JPEG, JPEG-LS, JPEG 2000, RLE, other encapsulated | `1.2.840.10008.1.2.4.*`, `1.2.840.10008.1.2.5` | Yes (header; pixels of RLE, JPEG Lossless, Baseline, Extended and JPEG-LS are decoded, see [Images](#images)) |
| Deflated Explicit VR Little Endian | `1.2.840.10008.1.2.1.99` | No, throws `UnsupportedError` |

## Limitations

- Pixels: JPEG 2000 is not decoded by the core: add [`dicom_tags_codecs`](https://pub.dev/packages/dicom_tags_codecs), see [Plug-in decoders](#plug-in-decoders).
- Deflated transfer syntax is not supported yet.
- Character sets: `ISO_IR 192` is decoded as UTF-8, everything else as Latin-1. ISO 2022 code extensions, Greek, Cyrillic, Arabic, Japanese, Korean and Chinese legacy sets are not converted.
- Dates (`DA`) are returned as UTC midnight `DateTime`. `TM` and `DT` stay strings.
- 64-bit `SV`/`UV` values lose precision above 2^53 on the web, and `UV` above 2^63 wraps on the VM.
- Read-only: no writing, anonymizing or de-identification.
- The built-in dictionary is small on purpose. Other tags still parse (VR from the file, `UN` for implicit VR).
- The whole input must be in memory. See [Reading only the header of large files](#reading-only-the-header-of-large-files).

## Why another DICOM package?

- **Pure Dart.** No Flutter dependency, no FFI, no native libraries.
- **Web support.** Nothing from `dart:io` in the library, and 64-bit reads avoid `ByteData.getInt64`.
- **No native deps.** Nothing to build per platform.
- **MIT licensed.** Use it in commercial apps.
- **Metadata first.** Built for gallery and listing screens: parse the header, skip the pixels, move on. Decode them only for the images you open.

## Example

```sh
dart run example/main.dart path/to/file.dcm
dart run example/main.dart path/to/file.dcm image.ppm   # also renders frame 0
```

## Contributing

Issues and pull requests are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).
Please do not attach real patient data to issues. Security reports:
[SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE).

---

Made by Mahmoud Mazrou -
[GitHub](https://github.com/MahmoudMazrou) -
[LinkedIn](https://www.linkedin.com/in/mahmoud-said-mazrou-9a5a081b9/)
