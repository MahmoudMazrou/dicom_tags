# Deflate test data

`image_dfl.dcm` is from the pydicom test files (`pydicom/data/test_files`): a
512 x 512, 8-bit OT image stored as Deflated Explicit VR Little Endian. No
patient data. The expected values in `test/deflate_test.dart` come from
pydicom 3 (`dcmread(...).pixel_array`).
