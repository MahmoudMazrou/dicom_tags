# dicom_tags_codecs

[![pub package](https://img.shields.io/pub/v/dicom_tags_codecs.svg)](https://pub.dev/packages/dicom_tags_codecs)
[![CI](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml/badge.svg)](https://github.com/MahmoudMazrou/dicom_tags/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Native JPEG 2000 and High-Throughput JPEG 2000 (HTJ2K) decoding for
[`dicom_tags`](https://pub.dev/packages/dicom_tags), the pure-Dart DICOM reader.
It wraps [OpenJPEG](https://github.com/uclouvain/openjpeg) 2.5.4 through
`dart:ffi`, builds it for you with Dart build hooks, and plugs into
`DicomImage` as a `DicomFrameDecoder`.

## What it decodes

| Transfer syntax | UID |
| --- | --- |
| JPEG 2000 Lossless Only | `1.2.840.10008.1.2.4.90` |
| JPEG 2000 | `1.2.840.10008.1.2.4.91` |
| JPEG 2000 Part 2 Multi-component, lossless | `1.2.840.10008.1.2.4.92` |
| JPEG 2000 Part 2 Multi-component | `1.2.840.10008.1.2.4.93` |
| HTJ2K Lossless Only | `1.2.840.10008.1.2.4.201` |
| HTJ2K with RPCL Lossless | `1.2.840.10008.1.2.4.202` |
| HTJ2K | `1.2.840.10008.1.2.4.203` |

- 1 to 4 components, 1 to 16 bits per sample, signed or unsigned, many frames.
- The color transform of the codestream (`YBR_RCT`, `YBR_ICT`) is reversed:
  the result is reported as `RGB`.
- Raw codestreams (`FF 4F FF 51`, what DICOM stores) and JP2 files.
- Signed data coded as unsigned (and the other way round) is reinterpreted with
  the dataset's Pixel Representation, as pydicom does.

Not supported, reported as an error and never a crash: precision above 16 bits,
more than 4 components, subsampled components, components with different
precision, images above 2^28 samples. Only decoding is offered, no encoding.

## Platforms

| Platform | Status |
| --- | --- |
| Android (arm64-v8a, armeabi-v7a, x86_64) | supported, 16 KB page aligned |
| iOS (device and simulator) | supported |
| macOS | supported |
| Windows | supported |
| Linux | supported |
| Dart VM (`dart run`, `dart test`, servers) | supported |
| Web | not supported: the package compiles, `canDecode` returns false |

Needs Dart 3.10 or newer (Flutter 3.38), the first versions with stable build
hooks, and a C compiler on the build machine: Xcode command line tools, the
Android NDK (installed by Flutter), Visual Studio with the C++ workload on
Windows, `clang` or `gcc` on Linux. There is nothing else to set up.

## Usage

```yaml
dependencies:
  dicom_tags: ^0.2.0
  dicom_tags_codecs: ^0.1.0
```

Pass the decoder where you decode:

```dart
import 'package:dicom_tags/dicom_tags.dart';
import 'package:dicom_tags_codecs/dicom_tags_codecs.dart';

final image = DicomImage.parse(bytes);
final rgba = image.renderRgba(
  0,
  decoders: const [DicomJpeg2000Decoder()],
);
```

or register it once per isolate and forget about it:

```dart
DicomTagsCodecs.register();
final rgba = DicomImage.parse(bytes).renderRgba(0);
```

`DicomJpeg2000Decoder` is `const`, holds no native state and opens the library
lazily in each isolate, so a viewer can hand `decoders: const
[DicomJpeg2000Decoder()]` to whatever isolate decodes its frames. Decoding
blocks the calling isolate; do it off the UI isolate:

```dart
final rgba = await Isolate.run(
  () => DicomImage.parse(bytes).renderRgba(frame,
      decoders: const [DicomJpeg2000Decoder()]),
);
```

`DicomJpeg2000Decoder(threads: 4)` lets OpenJPEG use several threads for one
frame. It pays off for large images (see below) and costs for small ones; the
default is one.

Without DICOM, decode a codestream directly:

```dart
final r = decodeJpeg2000(codestream);
print('${r.width} x ${r.height}, ${r.components} x ${r.precision} bit');
final samples = r.pixels; // interleaved, 8 bit or 16 bit little endian
```

Check `isJpeg2000Supported` where the web is a target.

## Performance

Decode of one frame of the public ophthalmic studies on dicomlibrary.com (8-bit
gray, lossy JPEG 2000), Apple M1 Pro, Dart VM. Measured with
`DicomJpeg2000Decoder.decode` after a warm-up, best of 10.

| Frame | Codestream | 1 thread | 4 threads |
| --- | --- | --- | --- |
| 512 x 664 | 121 KB | 17 ms | 5 ms |
| 512 x 1024 | 120 KB | 22 ms | 6 ms |
| 1024 x 1024 | 513 KB | 68 ms | 20 ms |

Tiny images (under about 100 x 100) are faster on one thread.

## Verified against

- Every J2K and HTJ2K file in the pydicom test data (lossless, lossy, 8 and 16
  bit, signed, RGB with RCT and ICT, HTJ2K) and the ophthalmic sample studies
  of dicomlibrary.com (4 files, 151 frames) decode to exactly the pixels that
  pydicom with `pylibjpeg-openjpeg` produces
  (`example/integration_test/real_files_test.dart`).
- The ophthalmic studies decode to the same pixels on macOS, the iOS simulator
  and an Android emulator (arm64), inside the `dicom_tags_viewer` example.
- `example/integration_test/decode_test.dart` (exact RGB and HTJ2K decoding,
  decoding on a worker isolate) passes on macOS, the iOS simulator and an
  Android emulator.
- Release builds: iOS (device), and an Android APK whose libraries are 16 KB
  page aligned for arm64-v8a, armeabi-v7a and x86_64.

## Third-party software

Decoding is done by OpenJPEG 2.5.4 (BSD 2-Clause), vendored unmodified in
`src/third_party/openjpeg`. Its license and copyright notices are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Everything else is MIT, see
[LICENSE](LICENSE).
