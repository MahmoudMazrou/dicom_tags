# dicom_tags example

A Flutter app that opens public DICOM sample images (CT, MR, CR, ultrasound,
nuclear medicine; native, RLE, JPEG Lossless, JPEG Baseline and JPEG 2000) in
`DicomViewer` with `DicomViewerToolbar`. Use the folder icon to open your own
files.

```sh
flutter run
```

The samples are downloaded when you tap a card and are not bundled with the
app. Sample images: pydicom-data (github.com/pydicom/pydicom-data).

## Command line

`bin/dicom_info.dart` prints the tags of a file and can render its first frame
to a PPM image:

```sh
dart run bin/dicom_info.dart path/to/file.dcm
dart run bin/dicom_info.dart path/to/file.dcm image.ppm
```

## Integration tests

```sh
flutter test integration_test/jpeg2000_decode_test.dart   # JPEG 2000 on a device
flutter test integration_test/all_files_test.dart        # every file pushed with tool/push_samples.sh
```
