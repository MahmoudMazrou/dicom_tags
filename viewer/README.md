# dicom_tags_viewer

[![pub package](https://img.shields.io/pub/v/dicom_tags_viewer.svg)](https://pub.dev/packages/dicom_tags_viewer)
[![CI](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml/badge.svg)](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A DICOM image viewer widget for Flutter, built on the pure-Dart
[`dicom_tags`](https://pub.dev/packages/dicom_tags) package. It shows
single images, multi-frame images and series, with zoom, pan, window/level,
cine playback and thumbnails. The viewer itself is plain Dart and Flutter, with
no platform code. Add
[`dicom_tags_codecs`](https://pub.dev/packages/dicom_tags_codecs) to show JPEG
2000 as well (native, Android, iOS and desktop).

## Platforms

| Android | iOS | Web | macOS | Windows | Linux |
| :-----: | :-: | :-: | :---: | :-----: | :---: |
|   yes   | yes | yes |  yes  |   yes   |  yes  |

Requires Dart 3.4 and Flutter 3.22 or newer.

## Quick start

```yaml
dependencies:
  dicom_tags_viewer: ^0.1.0
```

```dart
import 'package:dicom_tags_viewer/dicom_tags_viewer.dart';

// A file you already have as bytes:
DicomViewer(bytes: bytes)
```

The viewer paints on a black background and fills the space it is given.

## Using a controller

Use a controller to load several files, drive playback or build your own
controls. You own the controller and dispose it.

```dart
final controller = DicomViewerController();

// One file (a multi-frame image shows its frames as slices):
await controller.loadBytes(bytes);

// Or the files of a series. They are grouped by series and sorted by slice
// position; the first series is shown unless you pass seriesIndex.
await controller.loadSeries(files);

controller.applyPreset(DicomWindow.lung); // from package:dicom_tags
controller.toggleInvert();
controller.setTool(DicomViewerTool.windowLevel);
controller.togglePlay(); // cine, wraps around

Column(
  children: [
    Expanded(child: DicomViewer(controller: controller)),
    DicomViewerToolbar(controller: controller),
  ],
)

// later
controller.dispose();
```

Loading failures (invalid data, unsupported format) are reported through
`controller.error` and shown by the viewer; the load methods do not throw.

### Thumbnails

```dart
DicomThumbnail(bytes: bytes)                    // middle frame
DicomThumbnail.series(files: files)             // middle slice
```

Decoding and downscaling run on a background isolate, so thumbnails are
suitable for grids.

### Customizing

`DicomViewer` accepts `overlayBuilder`, `loadingBuilder` and `errorBuilder`.
Set `showPatientInfo: true` to show the patient name and ID in the default
overlay; they are hidden by default. Overlay texts and tooltips are in
English.

## Gestures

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

## Supported formats

| Pixel data | Status |
| ---------- | ------ |
| Native (uncompressed), monochrome, RGB, YBR and palette color | Supported |
| RLE Lossless, JPEG Lossless | Supported, decoded by `dicom_tags` |
| JPEG Baseline, JPEG Extended (8 and 12 bit), progressive JPEG | Supported, decoded by `dicom_tags` |
| JPEG-LS lossless and near-lossless | Supported, decoded by `dicom_tags` |
| JPEG 2000, High-Throughput JPEG 2000 | Supported with `dicom_tags_codecs` (not on the web) |
| Video syntaxes (MPEG, HEVC) | Not supported |

Tested with all 1115 files of the six public sample studies on
dicomlibrary.com (CT, MR, OT, color XC, JPEG 2000 ophthalmic tomography with
151 frames, PX) on the iOS simulator and an Android emulator: every frame is
shown, and the decoded pixels are identical to those on the desktop.

Decoding runs on a background isolate. Unsupported data shows the error
`Transfer syntax <uid> (<name>) is not supported yet`. The viewer is not a
medical device and is not intended for diagnosis.

### JPEG 2000

```yaml
dependencies:
  dicom_tags_viewer: ^0.1.0
  dicom_tags_codecs: ^0.1.0
```

```dart
import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';

void main() {
  DicomTagsCodecs.register(); // before the first controller or thumbnail
  runApp(const MyApp());
}
```

Controllers and thumbnails take the decoders registered when they are created
and send them to their decoding isolate. You can also pass them yourself:
`DicomViewerController(decoders: const [DicomJpeg2000Decoder()])`. Any
`DicomFrameDecoder` from `dicom_tags` works the same way.

## Example

`example/` is an app with public sample images (CT, MR, CR, ultrasound,
nuclear medicine; native, RLE, JPEG Lossless and JPEG Baseline). They are
downloaded when you tap a card and are not bundled. It also has an action to
open your own files, and registers the JPEG 2000 decoder.

`example/integration_test/all_files_test.dart` opens every file in a folder on
a phone or simulator and shows every frame through the controller;
`example/tool/push_samples.sh` copies the folder there.

Sample images: pydicom-data (github.com/pydicom/pydicom-data)

```sh
cd example
flutter run
```

## License

MIT. See [LICENSE](LICENSE).
