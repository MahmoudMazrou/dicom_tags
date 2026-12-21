<h1 align="center">dicom_tags</h1>

<p align="center">
  <b>DICOM for Flutter in one package: read tags, decode every common image format, and show it.</b><br>
  CT, MR, X-ray, ultrasound, nuclear medicine. Android, iOS, web, macOS, Windows and Linux.
</p>

<p align="center">
  <a href="https://pub.dev/packages/dicom_tags"><img src="https://img.shields.io/pub/v/dicom_tags.svg" alt="pub package"></a>
  <a href="https://pub.dev/packages/dicom_tags/score"><img src="https://img.shields.io/pub/points/dicom_tags" alt="pub points"></a>
  <a href="https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml"><img src="https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
</p>

![MR, CT, NM and ultrasound images decoded and rendered by dicom_tags](https://raw.githubusercontent.com/MahmoudMazrou/dicom_tags/main/doc/screenshots/gallery.png)

<sub>Every image above was decoded and rendered by this package alone, from public DICOM test files
(see <a href="#image-credits">image credits</a>).</sub>

## Why dicom_tags

- **One package, everything included.** Tag parsing, image decoding (JPEG 2000 too), windowing and a ready Flutter viewer widget. One dependency, one import.
- **Metadata first.** Parsing stops before Pixel Data by default, so gallery and listing screens stay fast (about 0.16 ms for a 512-element header).
- **Real image decoding.** Uncompressed, RLE, JPEG Lossless, JPEG Baseline/Extended (sequential and progressive) and JPEG-LS in pure Dart, checked against libjpeg-turbo and pydicom. JPEG 2000 and HTJ2K through bundled OpenJPEG, built for you.
- **Flutter viewer.** `DicomViewer` with zoom, pan, window/level by drag, cine playback, series scrolling, a pixel probe (HU) and thumbnails. Decoding runs off the UI isolate.
- **Clinical windowing.** VOI LUT functions from PS3.3 C.11.2 (`LINEAR`, `LINEAR_EXACT`, `SIGMOID`), CT presets, rescale to Hounsfield units, `MONOCHROME1` inversion, palette color.
- **Tested on real studies.** All 1115 files (1261 frames) of the six public sample studies on dicomlibrary.com decode to identical pixels on the Dart VM, the iOS simulator and an Android emulator.
- **Defensive.** Bad input throws `DicomParseException` or `DicomImageException` with a clear message. It never loops forever and never allocates from a corrupt length.
- **MIT licensed.** Free for commercial apps.

## Supported formats

### Transfer syntaxes

| Format | Transfer syntax UID | Tags | Pixels |
| --- | --- | :---: | :---: |
| Implicit VR Little Endian | `1.2.840.10008.1.2` | ✅ | ✅ |
| Explicit VR Little Endian | `1.2.840.10008.1.2.1` | ✅ | ✅ |
| Explicit VR Big Endian | `1.2.840.10008.1.2.2` | ✅ | ✅ |
| RLE Lossless | `1.2.840.10008.1.2.5` | ✅ | ✅ |
| JPEG Baseline (8-bit) | `1.2.840.10008.1.2.4.50` | ✅ | ✅ |
| JPEG Extended (12-bit) | `1.2.840.10008.1.2.4.51` | ✅ | ✅ |
| JPEG Lossless, Non-Hierarchical | `1.2.840.10008.1.2.4.57` | ✅ | ✅ |
| JPEG Lossless, First-Order Prediction (SV1) | `1.2.840.10008.1.2.4.70` | ✅ | ✅ |
| JPEG-LS Lossless | `1.2.840.10008.1.2.4.80` | ✅ | ✅ |
| JPEG-LS Near-Lossless | `1.2.840.10008.1.2.4.81` | ✅ | ✅ |
| JPEG 2000 Lossless and lossy | `1.2.840.10008.1.2.4.90`, `.4.91` | ✅ | ✅ ¹ |
| JPEG 2000 Part 2 Multi-component | `1.2.840.10008.1.2.4.92`, `.4.93` | ✅ | ✅ ¹ |
| High-Throughput JPEG 2000 (HTJ2K) | `1.2.840.10008.1.2.4.201` to `.4.203` | ✅ | ✅ ¹ |
| Video (MPEG-2, MPEG-4, HEVC) | `1.2.840.10008.1.2.4.1xx` | ✅ | 🧩 |
| Deflated Explicit VR Little Endian | `1.2.840.10008.1.2.1.99` | ✅ | ✅ ² |

✅ built in · 🧩 through your own [plug-in decoder](#plug-in-decoders) · ❌ not supported (throws a clear exception)

¹ Native OpenJPEG 2.5.4, on Android, iOS, macOS, Windows and Linux. Not on the web, where `isJpeg2000Supported` is false.

² The dataset is inflated in pure Dart when parsing (every platform, web included), then read like Explicit VR Little Endian. Streams wrapped in a zlib header are accepted too.

### Pixel data

| Attribute | Supported |
| --- | --- |
| Bits Allocated | 8, 16, 32 (Bits Stored below Bits Allocated, signed and unsigned). Not 1 (bit packed) |
| Photometric Interpretation | `MONOCHROME1`, `MONOCHROME2`, `RGB`, `YBR_FULL`, `YBR_FULL_422`, `PALETTE COLOR` (8 or 16 bit tables) |
| Planar Configuration | Interleaved and planar |
| Frames | Single and multi-frame, Enhanced CT/MR functional groups, Basic and Extended Offset Tables |
| Not supported | `YBR_PARTIAL_420`, segmented palettes, Float and Double Float Pixel Data |

## Installation

```sh
flutter pub add dicom_tags
```

Requires Flutter 3.38 (Dart 3.10) or newer. The JPEG 2000 decoder is compiled
from C by a Dart build hook when you build your app, with the compiler Flutter
already uses: Xcode on Apple platforms, the Android NDK, Visual Studio with the
C++ workload on Windows, `clang` or `gcc` on Linux. There is nothing else to set up.

| Import | What you get |
| --- | --- |
| `package:dicom_tags/dicom_tags.dart` | Tags, images, windowing, JPEG 2000. No Flutter UI, so it also runs in isolates, tests and `dart run` scripts |
| `package:dicom_tags/viewer.dart` | Everything above plus the Flutter widgets: `DicomViewer`, `DicomViewerController`, `DicomViewerToolbar`, `DicomThumbnail` |

## Quick start

```dart
import 'package:dicom_tags/dicom_tags.dart';

final dicom = DicomTags.parse(bytes); // Uint8List or List<int>

print(dicom.patientName);                    // PersonName? (family, given, ...)
print(dicom.modality);                       // CT
print('${dicom.columns} x ${dicom.rows}');   // 512 x 512
print(dicom[DicomTag.studyDescription]?.value);
```

Show a file in a Flutter app:

```dart
import 'package:dicom_tags/viewer.dart';

DicomViewer(bytes: bytes) // zoom, pan, window/level, cine, all built in
```

## Reading tags

```dart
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

- Part 10 files (preamble + `DICM`) and raw datasets without a preamble.
- Sequences with defined or undefined length, nested into `List<DicomTags>`.
- Typed values: numbers, `DateTime` for dates, `PersonName` for names, bytes for binary.
- Multi-valued elements return a `List`, single values the value itself, empty elements `null`.
- Built-in dictionary of about 110 common tags plus `DicomTag` constants. Other tags still parse.
- Tolerant of common real-world mistakes: elements with an invalid VR in an Explicit VR dataset, and datasets whose VR style or byte order differs from the meta header, are read the way mature toolkits read them.

### Show the tags in Flutter

Load a file with [`file_picker`](https://pub.dev/packages/file_picker) (or from
assets with `rootBundle.load`) and show the tags in a `ListView`.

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

### Reading only the header of large files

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

## Decoding images

`DicomImage` decodes the pixels of a dataset and renders them to RGBA, ready for
`ui.decodeImageFromPixels` in Flutter or a canvas on the web.

```dart
final image = DicomImage.parse(bytes); // parses with Pixel Data

print('${image.columns} x ${image.rows}, ${image.frameCount} frame(s)');

// A CT slice with the lung window (Hounsfield units).
final rgba = image.renderRgba(0, window: DicomWindow.lung);

// Or work with the values: stored values, slope and intercept.
final frame = image.decodeFrame(0);
print(frame.range);             // (min: -1024.0, max: 3071.0), padding excluded
print(frame.valueAt(256, 256)); // modality value, for example HU
final thumbnail = frame.downscale(128).toRgba(window: image.defaultWindow(frame));

// The slices of a study, grouped by series and sorted by position.
final series = DicomSeries.group([for (final b in files) DicomTags.parse(b)]);
```

### Windowing

![The same CT slice with the stored, lung, soft tissue and bone windows](https://raw.githubusercontent.com/MahmoudMazrou/dicom_tags/main/doc/screenshots/windowing.png)

```dart
image.renderRgba(0);                                  // first window stored in the file
image.renderRgba(0, window: DicomWindow.bone);        // a CT preset
image.renderRgba(0, window: const DicomWindow(40, 400)); // any center / width
image.renderRgba(0, invert: true);                    // flip black and white
```

When no window is given, `renderRgba` uses the first window stored in the file,
or the value range of the frame. Presets: `brain`, `subdural`, `stroke`, `lung`,
`mediastinum`, `abdomen`, `liver`, `bone` (all in `DicomWindow.ctPresets`).
`MONOCHROME1` is shown inverted. Color images ignore windows. The modality value
is `stored * slope + intercept`, and Pixel Padding Value is left out of `range`
and `autoWindow`.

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

The video syntaxes are not decoded by the package. `image.canDecode` tells you,
and you can plug in a decoder by implementing `DicomFrameDecoder` (this also
lets you replace the built-in JPEG 2000 decoder).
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
without decoding. Your decoders are tried before the built-in JPEG 2000 decoder.

If you prefer to decode outside the package, `image.encodedFrame(0)` returns the
codestream and `image.frameFromPixels(pixels, ...)` turns the result into a
frame.

## Flutter viewer

```dart
import 'package:dicom_tags/viewer.dart';

DicomViewer(bytes: bytes) // a single file you already have as bytes
```

The viewer paints on a black background and fills the space it is given. Use a
controller to load a series, drive playback or build your own controls. You own
the controller and dispose it.

```dart
final controller = DicomViewerController();

await controller.loadBytes(bytes);  // one file; a multi-frame image shows its frames as slices
await controller.loadSeries(files); // or a series, grouped and sorted by slice position

controller.applyPreset(DicomWindow.lung);
controller.toggleInvert();
controller.setTool(DicomViewerTool.windowLevel);
controller.togglePlay(); // cine, wraps around

Column(
  children: [
    Expanded(child: DicomViewer(controller: controller)),
    DicomViewerToolbar(controller: controller),
  ],
)
```

Loading failures (invalid data, unsupported format) are reported through
`controller.error` and shown by the viewer; the load methods do not throw.
Thumbnails decode and downscale on a background isolate, so they suit grids:

```dart
DicomThumbnail(bytes: bytes)          // middle frame
DicomThumbnail.series(files: files)   // middle slice
```

`DicomViewer` accepts `overlayBuilder`, `loadingBuilder` and `errorBuilder`.
Set `showPatientInfo: true` to show the patient name and ID in the default
overlay; they are hidden by default.

| Input | Action |
| ----- | ------ |
| Pinch, mouse wheel (single image) | Zoom, 1x to 20x |
| Drag (pan tool) | Pan |
| Double tap | Toggle 3x zoom |
| Drag (window/level tool) | Horizontal: width. Vertical: center |
| Secondary mouse button drag | Window/level in any tool |
| Touch or drag (probe tool) | Show the value under the pointer, such as HU |
| Mouse wheel, trackpad scroll (series) | Previous / next frame |
| Arrow keys (focused) | Previous / next frame |
| Space (focused) | Play / pause |

The viewer is not a medical device and is not intended for diagnosis.

## JPEG 2000

JPEG 2000 and HTJ2K files decode like any other: `DicomImage.parse(bytes).renderRgba(0)`
and `DicomViewer` just work, with no setup. Decoding is done by OpenJPEG 2.5.4,
vendored in `src/third_party/openjpeg` and compiled into your app by the build
hook. The Android libraries are 16 KB page aligned, as Google Play requires.

```dart
DicomJpeg2000Decoder(threads: 4) // several threads for one large frame
decodeJpeg2000(codestream)       // a bare codestream, without DICOM
isJpeg2000Supported              // false on the web
```

1 to 4 components, 1 to 16 bits per sample, signed or unsigned, raw codestreams
and JP2 files. The `YBR_RCT` / `YBR_ICT` color transform is reversed, so color
comes out as `RGB`.

| Frame (8-bit gray, lossy) | 1 thread | 4 threads |
| --- | ---: | ---: |
| 512 x 664 | 17 ms | 5 ms |
| 512 x 1024 | 22 ms | 6 ms |
| 1024 x 1024 | 68 ms | 20 ms |

<sub>Apple M1 Pro, Dart VM, one frame of the public ophthalmic studies on dicomlibrary.com.</sub>

## Platform support

| Feature | Android | iOS | Web | macOS | Windows | Linux |
| --- | :-: | :-: | :-: | :-: | :-: | :-: |
| Tags, images, windowing | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| JPEG 2000, HTJ2K | ✅ | ✅ | ❌ | ✅ | ✅ | ✅ |
| `DicomViewer` and thumbnails | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

The tag and image code uses no `dart:io` and reads 64-bit values without
`ByteData.getInt64`, so the same code runs in the browser.

## Accuracy

| Codec | Checked against |
| --- | --- |
| Uncompressed, RLE Lossless | pydicom, real files |
| JPEG Lossless | pydicom with libjpeg, real files; selection values 2 to 7 and restart intervals against libjpeg |
| JPEG Baseline and Extended | Bit exact against libjpeg-turbo (`djpeg`) on generated streams (every sampling mode, progressive, restarts, 8 and 12 bit) and real study files |
| JPEG-LS | Exact against pydicom with libjpeg on all 12 JPEG-LS files of its test data, and ffmpeg |
| JPEG 2000, HTJ2K | Exact against pydicom with `pylibjpeg-openjpeg` on every J2K and HTJ2K file of its test data and the dicomlibrary.com ophthalmic studies |

All 1115 files of the six public sample studies on dicomlibrary.com (CT and OT
uncompressed, MR JPEG Lossless, XC JPEG Baseline color, PX, and JPEG 2000
ophthalmic studies) decode on the Dart VM, the iOS simulator and an Android
emulator, to identical pixels on all three, and every frame shows in the viewer.

Color JPEG streams come out as RGB: YCbCr is converted unless an Adobe marker
says the samples already are RGB; when the stream has no marker, the dataset's
Photometric Interpretation decides. Chroma is upsampled like libjpeg (triangle
filter), so results match it.

## Performance

Measured on an Apple silicon Mac, Dart 3.13, JIT. Your numbers will vary.

| Task | Time |
| --- | ---: |
| Parse a 512-element header (8.8 KB) | ~0.16 ms |
| Render a 512 x 512 16-bit frame to RGBA (`toRgba`) | ~0.7 ms |
| Decode 512 x 512 uncompressed | ~1 ms |
| Decode 512 x 512 RLE | ~2 ms |
| Decode 512 x 512 JPEG Baseline, gray | ~3 ms |
| Decode 512 x 512 JPEG Lossless | ~10 ms |
| Decode 512 x 512 JPEG-LS | ~19 ms |
| Decode 1536 x 1152 JPEG Baseline, YBR 4:2:2 | ~45 ms |

```sh
dart run benchmark/parse_benchmark.dart
dart run benchmark/render_benchmark.dart
```

## Limitations

- Pixels: video syntaxes, bit-packed and float pixel data are not decoded, and JPEG 2000 is not decoded on the web. JPEG-LS restart markers, arithmetic and hierarchical JPEG are not supported.
- Deflated datasets are inflated as a whole, so reading only the start of a deflated file is not possible.
- Character sets: `ISO_IR 192` is decoded as UTF-8, everything else as Latin-1. ISO 2022 code extensions, Greek, Cyrillic, Arabic, Japanese, Korean and Chinese legacy sets are not converted.
- Dates (`DA`) are returned as UTC midnight `DateTime`. `TM` and `DT` stay strings.
- 64-bit `SV`/`UV` values lose precision above 2^53 on the web, and `UV` above 2^63 wraps on the VM.
- Read-only: no writing, anonymizing or de-identification.
- The built-in dictionary is small on purpose. Other tags still parse (VR from the file, `UN` for implicit VR).
- The whole input must be in memory. See [Reading only the header of large files](#reading-only-the-header-of-large-files).

## Example

`example/` is a Flutter app with public sample images (CT, MR, CR, ultrasound,
nuclear medicine, JPEG 2000) and an action to open your own files.

```sh
cd example
flutter run
dart run bin/dicom_info.dart path/to/file.dcm image.ppm   # command line: print tags, render frame 0
```

## Image credits

The images in this README were decoded and rendered with `dicom_tags` from the
public test files shipped with [pydicom](https://github.com/pydicom/pydicom):
`examples_overlay.dcm` (MR), `CT_small.dcm` (CT, from the NEMA WG04 data sets),
`JPGExtended.dcm` (NM) and `examples_ybr_color.dcm` (ultrasound, frame 16).
They contain no real patient data.

## Migrating from dicom_tags_viewer and dicom_tags_codecs

Both packages are now part of `dicom_tags` and are discontinued. Replace them
with `dicom_tags: ^0.3.0`, import `package:dicom_tags/viewer.dart` instead of
`package:dicom_tags_viewer/dicom_tags_viewer.dart`, and
`package:dicom_tags/dicom_tags.dart` instead of
`package:dicom_tags_codecs/dicom_tags_codecs.dart`. `DicomTagsCodecs.register()`
still works but is no longer needed.

## Contributing

Issues and pull requests are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).
Please do not attach real patient data to issues. Security reports:
[SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE). OpenJPEG is BSD 2-Clause, see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

<p align="center">
  Made by <b>Mahmoud Mazrou</b> ·
  <a href="https://github.com/MahmoudMazrou">GitHub</a> ·
  <a href="https://www.linkedin.com/in/mahmoud-said-mazrou-9a5a081b9/">LinkedIn</a>
</p>
