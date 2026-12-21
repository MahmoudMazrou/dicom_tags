# Test data

Synthetic 61 x 47 images, written for these tests, no patient data.

Pixel patterns (see `test/dicom_tags_codecs_test.dart`):

- `texture(x, y, c, bits) = ((x*5 + y*3 + c*40) ^ ((x*y) >> 3 & 15)) & (2^bits - 1)`,
  coded losslessly in `gray8_lossless.j2k`, `gray8_lossless.jp2`,
  `gray12_lossless.j2k`, `gray12s_lossless.j2k` (minus 2048, signed),
  `rgb8_rct.j2k` (color transform), `rgb8_nomct.j2k` and, High-Throughput,
  `ht_gray8_lossless.j2c`, `ht_gray12_lossless.j2c`, `ht_rgb8_lossless.j2c`.
- `smooth(x, y, c) = x*2 + y + c*20`, coded lossy (ICT, 8:1) in
  `rgb8_ict_lossy.j2k`.
- `dicom_*.dcm` wrap three of those codestreams in DICOM files.

The codestreams come from OpenJPEG 2.5 (through pylibjpeg-openjpeg) and OpenJPH
0.3x (High-Throughput), two encoders independent of the decoder under test.
