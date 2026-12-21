## 0.1.0

First release.

- `DicomViewer`: image widget with pinch zoom (1x to 20x), pan, double-tap
  zoom, window/level and probe tools, mouse wheel and trackpad frame
  scrolling, keyboard control, corner overlays and accessibility labels.
  Pixel Spacing and Pixel Aspect Ratio are respected. Patient name and ID are
  hidden unless `showPatientInfo` is set.
- `DicomViewerController`: loads a file, a series or a parsed `DicomImage`;
  frame navigation, cine playback, window presets, invert and a value probe.
  Frames are decoded on a background isolate and kept in a bounded LRU cache.
- `DicomViewerToolbar`: tool toggle, window presets, invert, reset,
  play/pause and a frame slider.
- `DicomThumbnail`: small preview of a file or series for galleries.
- Formats: everything `dicom_tags` 0.2.0 decodes (native, RLE, JPEG Lossless,
  JPEG Baseline and Extended, JPEG-LS), on a background isolate. JPEG 2000
  and HTJ2K with `dicom_tags_codecs`.
- `decoders` on `DicomViewerController` and `DicomThumbnail`: plug-in
  decoders, sent to the decoding isolate. They default to
  `DicomFrameDecoder.registered`.
- Enhanced multi-frame images: per-frame rescale and windows.
- Example app with public sample images downloaded at runtime.
